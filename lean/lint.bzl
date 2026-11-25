"""A rules_lint aspect for Lean: Batteries' environment linters (`#lint`) over each module.

What Mathlib's `lake lint` runs (Batteries' `runLinter`): every `@[env_linter]` in the
environment (unused arguments, a `simp` lemma's normal form, missing docstrings on
definitions, ...), over the declarations of one `lean_library`'s module alone, so each
module is linted once, by its own action. The linters are Batteries' and any its imports
register (Mathlib's, where it imports them). A finding is silenced at its declaration with
`@[nolint <linter>]`.

It also shakes the module's imports, as `lake shake` does: an import nothing used comes
through, that another import brings in already, or whose uses all come through the others,
is to remove, unless its line ends `-- shake: keep`. In a module-system file, a `public
import` no public declaration needs (as the module's `.olean` exports it) is to make
private, and a `meta import` is kept (what runs at compile time names no constant).

    lean = lint_lean_aspect(linters = Label("@batteries//:Batteries.Tactic.Lint"))

The lint is a generated file, `import Batteries.Tactic.Lint` and the module, elaborated by
`lean --setup` as a `lean_library` is: its errors (the findings) are the report.
"""

load("@bazel_skylib//rules:common_settings.bzl", "BuildSettingInfo")
load(":defs.bzl", "LeanInfo", "lean_setup")
load(":toolchain.bzl", "TOOLCHAIN_TYPE")

_MNEMONIC = "AspectRulesLintLean"

# rules_lint's contract with `aspect lint`, kept here so these rules need no dependency on
# rules_lint (whose own dependencies are many): the report files are
# `<target>.<mnemonic>.out` (for people) and `.report` (for tools), each with an
# `.exit_code` unless the action itself fails on a finding, returned in the output groups
# `rules_lint_human` and `rules_lint_machine`.
def _output_files(target, ctx):
    name = target.label.name + "." + _MNEMONIC + "."
    human = ctx.actions.declare_file(name + "out")
    machine = ctx.actions.declare_file(name + "report")
    codes = [None, None]
    if not ctx.attr._fail_on_violation[BuildSettingInfo].value:
        codes = [ctx.actions.declare_file(name + "out.exit_code"), ctx.actions.declare_file(name + "report.exit_code")]
    outputs = struct(
        human = struct(out = human, exit_code = codes[0]),
        machine = struct(out = machine, exit_code = codes[1]),
    )
    return outputs, OutputGroupInfo(
        rules_lint_human = depset([f for f in [human, codes[0]] if f]),
        rules_lint_machine = depset([f for f in [machine, codes[1]] if f]),
        # Run the lint even when its reports are not asked for.
        _validation = depset([human]),
    )

def _noop_lint_action(ctx, outputs):
    """The reports of a target with nothing to lint: empty, and exit code 0."""
    files = [outputs.human.out, outputs.machine.out]
    codes = [f for f in [outputs.human.exit_code, outputs.machine.exit_code] if f]
    ctx.actions.run_shell(
        outputs = files + codes,
        command = " && ".join(["touch " + f.path for f in files] + ["echo 0 > " + f.path for f in codes]),
    )

_LINT = """\
import Batteries.Tactic.Lint
import %{module}

/-! Batteries' environment linters, and a shake of the imports, over `%{module}` alone. -/

namespace BazelLint
open Lean

/-- The modules `i` reaches through imports, itself included. -/
partial def reach (env : Environment) (seen : Std.HashSet ModuleIdx) (i : ModuleIdx) :
    Std.HashSet ModuleIdx := Id.run do
  if seen.contains i then return seen
  let mut seen := seen.insert i
  for imp in env.header.moduleData[i.toNat]!.imports do
    if let some j := env.getModuleIdx? imp.module then
      seen := reach env seen j
  return seen

/-- The imports a source keeps whatever shake finds: `import X -- shake: keep`, with any
modifiers (`public meta import all X -- shake: keep`). -/
def kept (src : String) : List Name :=
  (src.splitOn "\\n").filterMap fun line => do
    let [code, _] := line.splitOn "-- shake: keep" | none
    let words := (code.splitOn " ").filter (· != "") |>.dropWhile
      (["public", "meta", "private"].contains ·)
    let "import" :: rest := words | none
    let m :: _ := rest.filter (· != "all") | none
    return m.toName

/-- An import of the module being shaken. -/
structure Imp where
  /-- The module it names. -/
  name : Name
  /-- That module's index in the environment. -/
  idx : ModuleIdx
  /-- What it brings in: the modules it reaches. -/
  reached : Std.HashSet ModuleIdx
  /-- Kept whatever shake finds (`-- shake: keep`). -/
  kept : Bool
  /-- `public import`: the module's importers see it too (every import of a plain file). -/
  isPublic : Bool
  /-- `meta import`: used at compile time, which no constant shows. -/
  isMeta : Bool

/-- Shake's findings, as `lake shake` reports them: each import nothing used comes through
(beyond the prelude, `Init`, which every module has), each that another import brings in
already, and each whose uses all come through the other imports too. Imports are taken in
order, each against those not removed yet, so no two are removed for each other. Uses are
the constants the module's declarations name; a `meta import` is kept, and covers nothing.

With `exported`, the constants the module exports (its `.olean`, for a module-system file),
each `public import` none of them needs, or whose uses among them all come through the
other public imports, is to make private. -/
def shake (env : Environment) (idx : ModuleIdx) (decls : Array Name) (keep : List Name)
    (keepImplied : Bool) (exported : Option (Array ConstantInfo)) : Array MessageData := Id.run do
  let modulesOf (cs : Array ConstantInfo) : Std.HashSet ModuleIdx := Id.run do
    let mut uses := {}
    for ci in cs do
      for c in ci.getUsedConstantsAsSet do
        if let some j := env.getModuleIdxFor? c then uses := uses.insert j
    return uses
  let prelude := (env.getModuleIdx? `Init).map (reach env {}) |>.getD {}
  let used := (modulesOf (decls.filterMap env.find?)).toList.filter (!prelude.contains ·)
  let imports := env.header.moduleData[idx.toNat]!.imports.toList.filterMap fun i => do
    if i.module == `Init then none
    let j ← env.getModuleIdx? i.module
    return { name := i.module, idx := j, reached := reach env {} j, kept := keep.contains i.module,
             isPublic := i.isExported, isMeta := i.isMeta : Imp }
  let mut removed : List Name := []
  let mut found := #[]
  for i in imports do
    if i.kept || i.isMeta then continue
    let others := imports.filter fun o => o.name != i.name && !o.isMeta && !removed.contains o.name
    let through := used.filter i.reached.contains
    if through.isEmpty then
      found := found.push m!"remove `import {i.name}`: nothing it brings in is used"
      removed := i.name :: removed
    else if let some o := others.find? (·.reached.contains i.idx) then
      if !keepImplied then
        found := found.push m!"remove `import {i.name}`: `import {o.name}` brings it in"
        removed := i.name :: removed
    else if through.all fun u => others.any (·.reached.contains u) then
      found := found.push m!"remove `import {i.name}`: what it brings in that is used comes through the other imports"
      removed := i.name :: removed
  let some exported := exported | return found
  let needed := (modulesOf exported).toList.filter (!prelude.contains ·)
  let mut demoted : List Name := []
  for i in imports do
    if i.kept || i.isMeta || !i.isPublic || removed.contains i.name then continue
    let others := imports.filter fun o =>
      o.isPublic && !o.isMeta && o.name != i.name && !removed.contains o.name && !demoted.contains o.name
    let through := needed.filter i.reached.contains
    if through.all fun u => others.any (·.reached.contains u) then
      found := found.push m!"make `public import {i.name}` private (`import {i.name}`): no public declaration needs it"
      demoted := i.name :: demoted
  return found

end BazelLint

open Lean Elab Command Batteries.Tactic.Lint in
run_cmd do
  let env ← getEnv
  let some idx := env.getModuleIdx? `%{module}
    | throwError "%{module} is not imported"
  let decls := env.constants.map₁.fold (init := #[]) fun decls name _ =>
    if env.getModuleIdxFor? name == some idx then decls.push name else decls
  let disabled : List Name := [%{disabled}]
  let linters := (← liftCoreM <| getChecks (slow := true) none none).filter
    (!disabled.contains ·.name)
  let results ← liftCoreM <| lintCore decls linters
  if results.any (!·.2.isEmpty) then
    logError (← liftCoreM <| formatLinterResults results decls (groupByFilename := false)
      "in %{module}" (runSlowLinters := true) .medium linters.size)
  -- A module of imports alone (a library's root) gathers its imports, used or not.
  if %{shake} && !decls.isEmpty then
    let keep := BazelLint.kept (← IO.FS.readFile "%{src}")
    -- A module-system file's `.olean` holds what it exports alone: its public declarations,
    -- a definition's value only where exposed, a theorem's not.
    let exported ← if %{shake_public} && env.header.moduleData[idx.toNat]!.isModule then
        some <$> (·.1.constants) <$> readModuleData "%{olean}"
      else pure none
    let found := BazelLint.shake env idx decls keep %{keep_implied} exported
    unless found.isEmpty do
      logError (m!"shake: {found.size} of the imports of %{module} to remove or make private " ++
        m!"(`-- shake: keep` after an import keeps it):\\n" ++ MessageData.joinSep found.toList "\\n")
"""

def _lean_lint_aspect_impl(target, ctx):
    if ctx.rule.kind != "lean_library" or LeanInfo not in target:
        return []
    outputs, info = _output_files(target, ctx)
    toolchain = ctx.toolchains[TOOLCHAIN_TYPE]
    if not toolchain:
        _noop_lint_action(ctx, outputs)
        return [info]
    lean = toolchain.lean
    module = target[LeanInfo].module
    linters = ctx.attr._linters[LeanInfo]
    source = ctx.rule.file.src
    olean = [f for f in target[DefaultInfo].files.to_list() if f.extension == "olean"][0]

    src = ctx.actions.declare_file(target.label.name + ".lint.lean")
    subs = {
        "%{module}": module,
        "%{disabled}": ", ".join(["`" + n for n in ctx.attr._disabled]),
        "%{shake}": "true" if ctx.attr._shake else "false",
        "%{keep_implied}": "true" if ctx.attr._keep_implied else "false",
        "%{shake_public}": "false" if ctx.attr._keep_public else "true",
        "%{src}": source.path,
        "%{olean}": olean.path,
    }
    content = _LINT
    for k, v in subs.items():
        content = content.replace(k, v)
    ctx.actions.write(src, content)
    setup = ctx.actions.declare_file(target.label.name + ".lint.setup.json")
    imports = depset(transitive = [target[LeanInfo].transitive, linters.transitive])
    lean_setup(ctx, setup, module + ".Lint", imports)

    # The report is lean's output; its exit code is the lint's, kept for `aspect lint` to read,
    # or the action's own under --@rules_lean4//lean:lint_fail_on_violation.
    exit_code = outputs.human.exit_code
    ctx.actions.run_shell(
        command = """
"$1" "$2" --setup "$3" >"$4" 2>&1 && status=0 || status=$?
cp "$4" "$5"
if [ -n "$6" ]; then echo "$status" >"$6"; echo "$status" >"$7"; else exit "$status"; fi
""",
        arguments = [
            lean.lean.path,
            src.path,
            setup.path,
            outputs.human.out.path,
            outputs.machine.out.path,
            exit_code.path if exit_code else "",
            outputs.machine.exit_code.path if exit_code else "",
        ],
        inputs = depset([src, setup, source, olean], transitive = [lean.files, target[LeanInfo].files, linters.files]),
        outputs = [f for f in [outputs.human.out, outputs.machine.out, exit_code, outputs.machine.exit_code] if f],
        tools = [lean.lean],
        mnemonic = _MNEMONIC,
        progress_message = "Linting %{label} with Batteries' #lint and shake",
    )
    return [info]

def lint_lean_aspect(linters, disabled = [], shake = True, keep_implied = False, keep_public = False):
    """The aspect, linting every lean_library it visits.

    Args:
        linters: the module of the linter framework (and its default linters) to import:
            `Label("@batteries//:Batteries.Tactic.Lint")`, from the repository your
            `lean.packages` lock makes (the rules cannot name it themselves).
        disabled: linters not to run (`defsWithUnderscore`), by name.
        shake: also flag the imports a module does not need, as `lake shake` does.
        keep_implied: let a module import what another of its imports brings in already
            (`lake shake --keep-implied`).
        keep_public: leave a module-system file's `public import`s public, needed by its public
            declarations or not.
    """
    return aspect(
        implementation = _lean_lint_aspect_impl,
        attrs = {
            "_fail_on_violation": attr.label(
                default = Label("//lean:lint_fail_on_violation"),
                providers = [BuildSettingInfo],
            ),
            "_linters": attr.label(default = linters, providers = [LeanInfo]),
            "_disabled": attr.string_list(default = disabled),
            "_shake": attr.bool(default = shake),
            "_keep_implied": attr.bool(default = keep_implied),
            "_keep_public": attr.bool(default = keep_public),
        },
        toolchains = [config_common.toolchain_type(TOOLCHAIN_TYPE, mandatory = False)],
    )
