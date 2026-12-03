"""Bazel rules for Lean 4: a module per target, compiled through `lean --setup`.

`lean --setup <json>` is how lake drives lean: the JSON names the module and maps every
module it imports, directly or not, to the files that module compiled to (`importArts`), so
lean searches no path. A target lists only the modules it imports; its LeanInfo carries the
rest. Sources are read where they are, in Bazel's sandbox, under whatever name the target
gives them.

- `lean_library`: one Lean source, compiled to its `.olean` (and `.ilean`).
- `lean_prebuilt_module`: a module compiled elsewhere (Mathlib's cache, through
  `extensions.bzl`), wrapped as a dependency.
- `lean_proof_test`: replays modules' proofs through Lean's kernel again (`leanchecker`),
  apart from the compile, and fails on a declaration that rests on an axiom it does not
  allow, a `sorry` among them.
- `lean_binary`: an executable, its `main` from a module: every module it imports, directly
  or not, compiled from its C and linked by `leanc`, the release's compiler. Only what a
  binary needs builds C objects; building a `lean_library` type-checks it and writes its C.
"""

load(":toolchain.bzl", "TOOLCHAIN_TYPE")

LeanInfo = provider(
    doc = """A Lean module and the modules it imports, with the files an importer reads.

An importer reads an imported module at one of three levels, as Lean's `importModulesCore`
does: `data`, the `.olean` alone (a plain import of a module-system module); `ir`, with the
`.ir.sig` and `.ir` a `meta import` runs at compile time; and `all`, every file (`import
all`, and anything a non-module file imports). A non-module module has one file, its
`.olean`, at every level. Each depset of entries comes with the depset of the files an
importer reads for them, so an action's inputs are exactly what lean opens, and a change to
a module's private part (a proof, a private definition) rebuilds only what reads it.""",
    fields = {
        "module": "The module's name (`Foo.Order.Lattice`).",
        "c": "The module's C (`lean -c`), for an executable, or None.",
        "is_module": "Whether the module is a module-system file (its header says `module`).",
        "transitive": "depset of entries, struct(module, olean, server, private, ir_sig, ir): this " +
                      "module and every module it imports, directly or not. A module-system module " +
                      "has all five files; another only `.olean`.",
        "files": "depset: the files of `transitive`, at the `all` level.",
        "ir_files": "depset: the files of `transitive`, at the `ir` level (a `meta import` of this module).",
        "exported": "depset of entries whose data a plain import of this module reads: it, and what " +
                    "its public imports reach.",
        "exported_files": "depset: their files, at the `data` level.",
        "meta_ir": "depset of entries whose IR a plain import of this module reads: all that its " +
                   "exported modules `public meta import`.",
        "meta_ir_files": "depset: their files, at the `ir` level.",
        "all_chain": "depset of entries `import all` of this module reads entirely: it, and on " +
                     "through its own `import all`s.",
        "all_chain_files": "depset: their files, at the `all` level.",
        "all_data": "depset of entries whose data `import all` of this module also reads: what " +
                    "each of its imports exports.",
        "all_data_files": "depset: their files, at the `data` level.",
        "all_ir": "depset of entries whose IR `import all` of this module also reads.",
        "all_ir_files": "depset: their files, at the `ir` level.",
    },
)

def _entry(module, olean, server = None, private = None, ir_sig = None, ir = None):
    return struct(module = module, olean = olean, server = server, private = private, ir_sig = ir_sig, ir = ir)

def _levels(e):
    """An entry's files at each level: struct(data, ir, all)."""
    ir = [f for f in [e.ir_sig, e.ir] if f]
    return struct(
        data = [e.olean],
        ir = [e.olean] + ir,
        all = [f for f in [e.olean, e.server, e.private] if f] + ir,
    )

def _arts(e, oleans, irs):
    parts = [[f.path for f in oleans]]
    if irs:
        parts.append([f.path for f in irs])
    return json.encode(e.module) + ": " + json.encode(parts)

def _arts_all(e):
    """`"Name": [[olean, server, private], [ir.sig, ir]]`: every part, as `import all` reads."""
    return _arts(e, [f for f in [e.olean, e.server, e.private] if f], [f for f in [e.ir_sig, e.ir] if f])

def _arts_ir(e):
    """`"Name": [[olean], [ir.sig, ir]]`: the data and the IR a `meta import` runs."""
    return _arts(e, [e.olean], [f for f in [e.ir_sig, e.ir] if f])

def _arts_data(e):
    """`"Name": [[olean]]`: the data a plain import of a module-system module reads."""
    return _arts(e, [e.olean], [])

def _lean_info(module, c, is_module, entry, deps):
    """The LeanInfo of a module, from its imports: a list of struct(info, public, meta, all)."""
    own = _levels(entry)
    pub = [d for d in deps if d.public]
    return LeanInfo(
        module = module,
        c = c,
        is_module = is_module,
        transitive = depset([entry], transitive = [d.info.transitive for d in deps]),
        files = depset(own.all, transitive = [d.info.files for d in deps]),
        ir_files = depset(own.ir, transitive = [d.info.ir_files for d in deps]),
        exported = depset([entry], transitive = [d.info.exported for d in pub]),
        exported_files = depset(own.data, transitive = [d.info.exported_files for d in pub]),
        meta_ir = depset(transitive = [d.info.transitive if d.meta else d.info.meta_ir for d in pub]),
        meta_ir_files = depset(transitive = [d.info.ir_files if d.meta else d.info.meta_ir_files for d in pub]),
        all_chain = depset([entry], transitive = [d.info.all_chain for d in deps if d.all]),
        all_chain_files = depset(own.all, transitive = [d.info.all_chain_files for d in deps if d.all]),
        all_data = depset(transitive = [d.info.all_data if d.all else d.info.exported for d in deps]),
        all_data_files = depset(transitive = [d.info.all_data_files if d.all else d.info.exported_files for d in deps]),
        all_ir = depset(transitive = [_ir(d) for d in deps]),
        all_ir_files = depset(transitive = [_ir_files(d) for d in deps]),
    )

def _ir(d):
    """The entries whose IR an import reads, under `import all` of the importer."""
    if d.meta:
        return d.info.transitive
    return d.info.all_ir if d.all else d.info.meta_ir

def _ir_files(d):
    if d.meta:
        return d.info.ir_files
    return d.info.all_ir_files if d.all else d.info.meta_ir_files

def _imports(is_module, deps, private_deps, meta_deps, import_all_deps, what):
    """Each import's LeanInfo and kind: struct(info, public, meta, all)."""
    labels = {d.label: True for d in deps}
    kinds = {}
    for attr, ts in [("private_deps", private_deps), ("meta_deps", meta_deps), ("import_all_deps", import_all_deps)]:
        for t in ts:
            if t.label not in labels:
                fail("{}: {} lists {}, which is not in deps".format(what, attr, t.label))
            kinds.setdefault(t.label, []).append(attr)
    if not is_module and kinds:
        fail("{}: only a module-system file (`module`) has private, meta or `import all` imports".format(what))
    return [
        struct(
            info = d[LeanInfo],
            public = "private_deps" not in kinds.get(d.label, []),
            meta = "meta_deps" in kinds.get(d.label, []),
            all = "import_all_deps" in kinds.get(d.label, []),
        )
        for d in deps
    ]

def _option(value):
    if value in ("true", "false"):
        return value == "true"
    if value.isdigit():
        return int(value)
    return value

def lean_setup(ctx, out, module, imports, options = {}, ir = None, data = None, is_module = False):
    """Writes `lean --setup`'s JSON for a module to `out`.

    Written at execution from the depsets (one line an entry), so analysis never flattens the
    import closure. `imports` are read entirely (every file); a module-system importer also
    reads `ir` (with IR) and `data` (the `.olean` alone). A module in more than one is listed
    once, at the widest (lean rejects a key twice): the levels are written widest first and
    a later line for a module already listed is dropped.

    Args:
        ctx: a rule or aspect context.
        out: the File to write.
        module: the module's name.
        imports: depset of LeanInfo entries read at the `all` level.
        options: Lean options, name to string value.
        ir: depset of entries read at the `ir` level, or None.
        data: depset of entries read at the `data` level, or None.
        is_module: whether the module is a module-system file.
    """
    header = "{{\"name\": {}, \"isModule\": {}, \"dynlibs\": [], \"plugins\": [], \"options\": {},".format(
        json.encode(module),
        json.encode(is_module),
        json.encode({k: _option(v) for k, v in options.items()}),
    )
    content = ctx.actions.args()
    content.set_param_file_format("multiline")
    if ir == None and data == None:
        content.add(header)
        content.add("\"importArts\": {")
        content.add_joined(imports, join_with = ",\n", map_each = _arts_all, omit_if_empty = False)
        content.add("}}")
        ctx.actions.write(out, content)
        return
    raw = ctx.actions.declare_file(out.basename + ".arts", sibling = out)
    content.add_all(imports, map_each = _arts_all)
    content.add_all(ir or depset(), map_each = _arts_ir)
    content.add_all(data or depset(), map_each = _arts_data)
    ctx.actions.write(raw, content)
    ctx.actions.run_shell(
        command = """
{ printf '%s\\n"importArts": {\\n' "$1"
  awk '{ k = substr($0, 1, index($0, ":")); if (!(k in seen)) { seen[k] = 1; printf "%s%s", (n++ ? ",\\n" : ""), $0 } }' "$2"
  printf '\\n}}\\n'
} >"$3"
""",
        arguments = [header, raw.path, out.path],
        inputs = [raw],
        outputs = [out],
        mnemonic = "LeanSetup",
        progress_message = "Writing the setup of Lean module %s" % module,
    )

_POSTPONE = "compiler.postponeCompile"

def _lean_library_impl(ctx):
    lean = ctx.toolchains[TOOLCHAIN_TYPE].lean
    what = str(ctx.label)
    if _option(ctx.attr.options.get(_POSTPONE, "false")) == True:
        fail("{}: {} (code generation in a separate `leanir` step) is not supported".format(what, _POSTPONE))
    is_module = ctx.attr.is_module
    deps = _imports(is_module, ctx.attr.deps, ctx.attr.private_deps, ctx.attr.meta_deps, ctx.attr.import_all_deps, what)

    name = ctx.label.name
    olean = ctx.actions.declare_file(name + ".olean")
    ilean = ctx.actions.declare_file(name + ".ilean")
    c = ctx.actions.declare_file(name + ".c")
    setup = ctx.actions.declare_file(name + ".setup.json")

    # Lean writes a module-system file's other parts beside its .olean.
    parts = struct(server = None, private = None, ir_sig = None, ir = None)
    if is_module:
        parts = struct(
            server = ctx.actions.declare_file(name + ".olean.server"),
            private = ctx.actions.declare_file(name + ".olean.private"),
            ir_sig = ctx.actions.declare_file(name + ".ir.sig"),
            ir = ctx.actions.declare_file(name + ".ir"),
        )

    if is_module:
        # Lean's import levels: everything along `import all`, IR where a `meta import` runs
        # code, the .olean alone for the rest.
        alls = [d for d in deps if d.all]
        imports = depset(transitive = [d.info.all_chain for d in alls])
        ir = depset(transitive = [_ir(d) for d in deps])
        data = depset(transitive = [d.info.all_data if d.all else d.info.exported for d in deps])
        lean_setup(ctx, setup, ctx.attr.module, imports, ctx.attr.options, ir = ir, data = data, is_module = True)
        read = [d.info.all_chain_files for d in alls] + [_ir_files(d) for d in deps] + [
            d.info.all_data_files if d.all else d.info.exported_files
            for d in deps
        ]
    else:
        # A non-module file reads all of every module it reaches.
        lean_setup(ctx, setup, ctx.attr.module, depset(transitive = [d.info.transitive for d in deps]), ctx.attr.options)
        read = [d.info.files for d in deps]

    # The C comes from the same elaboration, for an executable that imports the module: a
    # lean_binary compiles it, nothing else does.
    outputs = [olean, ilean, c] + [f for f in [parts.server, parts.private, parts.ir_sig, parts.ir] if f]
    ctx.actions.run_shell(
        command = """
lean="$1" olean="$2"
shift 2
"$lean" "$@" || exit
if [ -e "$olean.server" ] && [ "$IS_MODULE" != 1 ]; then
  echo "$TARGET: its source is a module-system file (\\`module\\`): set is_module = True" >&2
  exit 1
fi
""",
        arguments = [lean.lean.path, olean.path, ctx.file.src.path, "--setup", setup.path, "-o", olean.path, "-i", ilean.path, "-c", c.path],
        env = {"IS_MODULE": "1" if is_module else "0", "TARGET": what},
        inputs = depset([ctx.file.src, setup], transitive = [lean.files] + read),
        outputs = outputs,
        tools = [lean.lean],
        mnemonic = "LeanCompile",
        progress_message = "Checking Lean module %s" % ctx.attr.module,
        toolchain = TOOLCHAIN_TYPE,
    )

    entry = _entry(ctx.attr.module, olean, parts.server, parts.private, parts.ir_sig, parts.ir)
    return [
        DefaultInfo(files = depset([olean, ilean] + [f for f in [parts.server, parts.private, parts.ir_sig, parts.ir] if f])),
        OutputGroupInfo(c = depset([c])),
        _lean_info(ctx.attr.module, c, is_module, entry, deps),
    ]

_IMPORT_ATTRS = {
    "deps": attr.label_list(providers = [LeanInfo], doc = "The modules it imports (directly), of every kind."),
    "private_deps": attr.label_list(
        providers = [LeanInfo],
        doc = "Of `deps`, those a module-system file imports without `public`: its importers do not see them.",
    ),
    "meta_deps": attr.label_list(
        providers = [LeanInfo],
        doc = "Of `deps`, those imported `meta`: their code runs at compile time, so their IR is read.",
    ),
    "import_all_deps": attr.label_list(
        providers = [LeanInfo],
        doc = "Of `deps`, those imported `import all`: their private part is read too.",
    ),
}

lean_library = rule(
    implementation = _lean_library_impl,
    doc = """A Lean module, type-checked and compiled to its .olean. Building it checks its proofs.

A module-system file (`module`, `is_module = True`) also writes its `.olean.server`,
`.olean.private`, `.ir.sig` and `.ir`; the kinds of its imports (`private_deps`,
`meta_deps`, `import_all_deps`) say which of its imports' files it reads.""",
    attrs = dict(_IMPORT_ATTRS, **{
        "src": attr.label(allow_single_file = [".lean"], mandatory = True, doc = "The module's source."),
        "module": attr.string(mandatory = True, doc = "The module's name, as its importers write it."),
        "is_module": attr.bool(doc = "Whether the source is a module-system file (its header says `module`)."),
        "options": attr.string_dict(doc = "Lean options (`set_option`), as `{\"maxHeartbeats\": \"400000\"}`."),
    }),
    toolchains = [TOOLCHAIN_TYPE],
    provides = [LeanInfo],
)

def _lean_prebuilt_module_impl(ctx):
    f = ctx.file
    is_module = f.olean_server != None
    deps = _imports(is_module, ctx.attr.deps, ctx.attr.private_deps, ctx.attr.meta_deps, ctx.attr.import_all_deps, str(ctx.label))
    entry = _entry(ctx.attr.module, f.olean, f.olean_server, f.olean_private, f.ir_sig, f.ir)
    return [
        DefaultInfo(files = depset(_levels(entry).all)),
        _lean_info(ctx.attr.module, f.c, is_module, entry, deps),
    ]

_SUFFIXES = {"olean": ".olean", "server": ".olean.server", "private": ".olean.private", "ir_sig": ".ir.sig", "ir": ".ir"}

def _runfiles_path(f):
    """A file's path under the runfiles root: `<repo>/<path>`, `_main` for this one."""
    return f.short_path[3:] if f.short_path.startswith("../") else "_main/" + f.short_path

# Lean's standard axioms: what `#print axioms` shows of a proof by classical reasoning.
STANDARD_AXIOMS = ["propext", "Classical.choice", "Quot.sound"]

def _lean_proof_test_impl(ctx):
    lean = ctx.toolchains[TOOLCHAIN_TYPE].lean
    infos = [d[LeanInfo] for d in ctx.attr.deps]
    for axiom in ctx.attr.axioms:
        if not axiom or [c for c in axiom.elems() if c.isspace()]:
            fail("{}: axioms lists `{}`, which is not a declaration's name".format(ctx.label, axiom))

    # The axioms allowed, one a line, for the checker to read: a name is not the shell's.
    allowed = ctx.actions.declare_file(ctx.label.name + ".axioms")
    ctx.actions.write(allowed, "".join([a + "\n" for a in ctx.attr.axioms]))

    # leanchecker finds modules on LEAN_PATH, by name: one tree of every module's files,
    # as runfiles symlinks (no actions).
    tree = {}
    for e in depset(transitive = [i.transitive for i in infos]).to_list():
        stem = "lean_path/" + e.module.replace(".", "/")
        for field, suffix in _SUFFIXES.items():
            f = getattr(e, field)
            if f:
                tree[stem + suffix] = f

    # leanchecker names the modules to check by resolving their .olean files' real paths
    # against LEAN_PATH, which a symlink defeats: the modules under test are copied into a
    # real directory, after the tree on LEAN_PATH (which lookups by name go to first), with
    # the parts a module-system module's .olean is read with.
    script = ctx.actions.declare_file(ctx.label.name + ".sh")
    ctx.actions.write(script, is_executable = True, content = """#!/usr/bin/env bash
set -euo pipefail
runfiles="${{RUNFILES_DIR:-${{TEST_SRCDIR:-$0.runfiles}}}}"
targets="$(mktemp -d "${{TEST_TMPDIR:-${{TMPDIR:-/tmp}}}}/lean_targets.XXXXXX")"
for stem in {stems}; do
  mkdir -p "$targets/$(dirname "$stem")"
  for suffix in {suffixes}; do
    if [[ -e "$runfiles/lean_path/$stem$suffix" ]]; then
      cp "$runfiles/lean_path/$stem$suffix" "$targets/$stem$suffix"
    fi
  done
done
export LEAN_PATH="$runfiles/lean_path:$targets"
# Init, Std and Lean are the toolchain's (else leanchecker asks a `lean` on PATH for them).
checker="$(readlink -f "$runfiles/{checker}")"
export LEAN_SYSROOT="${{checker%/bin/*}}"
# One module a run: leanchecker 4.36 replays several at once in parallel and crashes.
for module in {modules}; do
  "$checker" --verbose "$module"
done
# The kernel accepts any axiom, `sorryAx` (a `sorry`) among them: what each declaration
# rests on is checked apart, from the same files.
LEAN_PATH="$runfiles/lean_path" "$runfiles/{axioms}" "$runfiles/{allowed}" {modules}
""".format(
        checker = _runfiles_path(lean.leanchecker),
        axioms = _runfiles_path(ctx.executable._axioms),
        allowed = _runfiles_path(allowed),
        stems = " ".join([i.module.replace(".", "/") for i in infos]),
        suffixes = " ".join(_SUFFIXES.values()),
        modules = " ".join([i.module for i in infos]),
    ))
    return [DefaultInfo(
        executable = script,
        runfiles = ctx.runfiles(files = [lean.leanchecker, ctx.executable._axioms, allowed], transitive_files = lean.files, root_symlinks = tree),
    )]

lean_proof_test = rule(
    implementation = _lean_proof_test_impl,
    doc = """Replays modules' declarations through Lean's kernel again, with leanchecker.

Building a lean_library already type-checks it; this checks the .olean it wrote, apart from
the elaborator that wrote it, as Mathlib's CI does. A module's own declarations, against
its imports as they are (`leanchecker`, not `--fresh`).

The kernel accepts a proof that rests on any axiom, and a `sorry` is one (`sorryAx`). So the
test then walks what each of the modules' declarations rests on, through their imports too,
and fails on an axiom that is not in `axioms`, naming the declaration and the axiom: a
`sorry`, an `axiom` of your own, the one `native_decide` declares for each use.

The walk is a Lean program (`//lean:axioms`), compiled and linked once for a toolchain.""",
    attrs = {
        "deps": attr.label_list(providers = [LeanInfo], mandatory = True, doc = "The modules to check."),
        "axioms": attr.string_list(
            default = STANDARD_AXIOMS,
            doc = "The axioms the modules' declarations may rest on, by name: Lean's standard three " +
                  "by default (`STANDARD_AXIOMS`: `propext`, `Classical.choice`, `Quot.sound`). " +
                  "The list replaces the default, so `[]` allows none. `native_decide` in it allows " +
                  "the axioms that tactic declares, one for each use, whatever Lean names them.",
        ),
        "_axioms": attr.label(default = Label("//lean:axioms"), executable = True, cfg = "target"),
    },
    test = True,
    toolchains = [TOOLCHAIN_TYPE],
)

lean_prebuilt_module = rule(
    implementation = _lean_prebuilt_module_impl,
    doc = "A Lean module compiled elsewhere, by its files: a module-system module if it has an `.olean.server`.",
    attrs = dict({
        "module": attr.string(mandatory = True),
        "olean": attr.label(allow_single_file = True, mandatory = True),
        "olean_server": attr.label(allow_single_file = True),
        "olean_private": attr.label(allow_single_file = True),
        "ir_sig": attr.label(allow_single_file = True),
        "ir": attr.label(allow_single_file = True),
        "c": attr.label(allow_single_file = True, doc = "Its C, for linking an executable."),
    }, **_IMPORT_ATTRS),
    provides = [LeanInfo],
)

# ── Executables ──────────────────────────────────────────────────────────────

LeanObjectsInfo = provider(
    doc = "The compiled C of a module and of every module it imports: what an executable links.",
    fields = {"objects": "depset of object files"},
)

def _lean_objects_impl(target, ctx):
    """Compiles a module's C once, for every binary that links it, with lake's flags."""
    deps = [d[LeanObjectsInfo].objects for d in getattr(ctx.rule.attr, "deps", []) if LeanObjectsInfo in d]
    info = target[LeanInfo]
    if not info.c:
        fail("{}: no C to link (a lean_prebuilt_module without `c`)".format(target.label))
    leanc = ctx.toolchains[TOOLCHAIN_TYPE].lean
    obj = ctx.actions.declare_file(target.label.name + ".o")
    ctx.actions.run(
        executable = leanc.leanc,
        arguments = ["-c", "-o", obj.path, info.c.path, "-O3", "-DNDEBUG", "-DLEAN_EXPORTING"],
        inputs = depset([info.c], transitive = [leanc.cc_files]),
        outputs = [obj],
        mnemonic = "LeanCC",
        progress_message = "Compiling Lean module %s's C" % info.module,
        toolchain = TOOLCHAIN_TYPE,
    )
    return [LeanObjectsInfo(objects = depset([obj], transitive = deps))]

_lean_objects = aspect(
    implementation = _lean_objects_impl,
    attr_aspects = ["deps"],
    required_providers = [LeanInfo],
    toolchains = [TOOLCHAIN_TYPE],
)

def _lean_binary_impl(ctx):
    lean = ctx.toolchains[TOOLCHAIN_TYPE].lean
    out = ctx.actions.declare_file(ctx.label.name)
    args = ctx.actions.args()
    args.add("-o", out)
    args.add_all(ctx.attr.main[LeanObjectsInfo].objects)
    args.use_param_file("@%s", use_always = True)
    ctx.actions.run(
        executable = lean.leanc,
        arguments = [args],
        inputs = depset(transitive = [ctx.attr.main[LeanObjectsInfo].objects, lean.cc_files]),
        outputs = [out],
        # As lake links: no warning for objects built for a newer macOS than the default.
        env = {"MACOSX_DEPLOYMENT_TARGET": "99.0"},
        mnemonic = "LeanLink",
        progress_message = "Linking Lean executable %{label}",
        toolchain = TOOLCHAIN_TYPE,
    )
    return [DefaultInfo(executable = out, files = depset([out]))]

lean_binary = rule(
    implementation = _lean_binary_impl,
    doc = """An executable whose `main` is a module's, as `lake build` links a `lean_exe`.

Every module `main` imports, directly or not, is linked: its C (a lean_library's, or the
prebuilt C from Mathlib's cache) compiled once per module with `leanc -O3`, with the
release's static libraries (Init, Std, Lean, Lake). Tag it `manual` to leave it out of
`//...`: nothing compiles C until a binary is asked for.""",
    attrs = {
        "main": attr.label(
            mandatory = True,
            providers = [LeanInfo],
            aspects = [_lean_objects],
            doc = "The module that defines `main`.",
        ),
    },
    executable = True,
    toolchains = [TOOLCHAIN_TYPE],
)
