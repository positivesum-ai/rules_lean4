# rules_lean4

Bazel rules for Lean 4, the Lean toolchain, and prebuilt lake dependencies (Mathlib and
the packages it requires). They build a Lean package one module per target:

```bash
bazel build //proofs/...                 # type-check every module
bazel test //proofs/...                  # and replay each through the kernel (leanchecker)
bazel build //proofs/Foo/Order:Lattice   # one module and what it imports
bazel run //proofs:main < input          # an executable, compiled and linked
```

Lake builds nothing: the package's lakefile is kept for the editor (`lake serve`) and for
`repin`.

## Rules (`defs.bzl`)

- `lean_library(name, src, module, deps, options, is_module, private_deps, meta_deps,
  import_all_deps)`: one Lean file, compiled to its `.olean` and `.ilean`, and for a
  module-system file (`is_module`) to the four other parts below. `deps` are the modules it
  imports directly, of every kind; `LeanInfo` carries the rest.
- `lean_proof_test(name, deps)`: runs `leanchecker` on each module, which replays its
  declarations through Lean's kernel against its imports, apart from the compile.
- `lean_prebuilt_module`: a module compiled elsewhere, by its files. The package
  repositories below are made of these.
- `lean_binary(name, main)`: an executable, its `main` from the module `main`, as lake
  links a `lean_exe`. Tag it `manual`, so `//...` type-checks without compiling C.

Each compile is `lean <src> --setup <json> -o <olean> -i <ilean>`, as lake drives lean. The
setup JSON gives the module's name and maps every module it imports, directly or not, to
the files it compiled to (`importArts`). So lean searches no `LEAN_PATH`, the source is read
where it is, any directory layout works, and the action is sandboxed with exactly its
imports as inputs. The JSON is written at execution from the provider's depset; analysis
never flattens the import closure.

The same action writes the module's C (`-c`), which only a `lean_binary` reads. The binary's
aspect compiles the C of every module it imports, directly or not, once per module (a
`lean_library`'s, or for a prebuilt module the C from Mathlib's cache, about 1,600 modules
for an executable importing a large part of Mathlib), with `leanc -c -O3 -DNDEBUG -DLEAN_EXPORTING` as lake does;
then `leanc` links them with the release's static libraries (Init, Std, Lean, Lake, gmp,
libuv, OpenSSL). `leanc` is the release's own clang, with its own headers, linker and
sysroot (`cc_files`), so no C toolchain of the host's is used. The first binary compiles
them all; Bazel caches them for the next.

## The module system

A file whose header starts `module` is a module-system file. It compiles to five parts: the
`.olean` (what it exports: its public declarations, a definition's value only where
`@[expose]`d, no proofs), `.olean.server` and `.olean.private` (the rest), and `.ir.sig` and
`.ir` (its compiled code, which a `meta import` runs at compile time). Set `is_module = True`;
the compile fails, saying so, if the source is one and the target does not say it.

Its imports are of kinds, each kind a subset of `deps`: `private_deps` (an import without
`public`, which its importers do not see), `meta_deps` (`meta import`) and `import_all_deps`
(`import all`, which reads the private part). An importer reads each module at a level, as
Lean's `importModulesCore` decides and as lake rebuilds:

| what imports it                        | reads                             |
| -------------------------------------- | --------------------------------- |
| a plain import, and its public imports | the `.olean`                      |
| a `meta import`, and its whole closure | the `.olean`, `.ir.sig` and `.ir` |
| `import all`, or any non-module file   | every part                        |

The setup lists each module once, at the widest level any import path reaches it, and the
action's inputs are those files alone. So a change to a module's private part (a proof, an
unexposed body, a private definition) leaves its `.olean` the same, and a module that
imports it plainly is an action cache hit; only its `meta`, `import all` and non-module
importers rebuild. A non-module file reads every part of everything it imports, and its
imports are of no kind (setting one fails). A module cannot import a non-module file (Lean
refuses). `compiler.postponeCompile` (code generation in a separate `leanir` step) is not
supported: the option fails the target.

`e2e/modules` exercises it: a public chain, private imports, `import all`,
`public meta import` with an elaborator run at compile time, a plain file importing
modules, the proof test, and an executable whose `main` is in a module-system file
(`cd e2e/modules && bazel test //...`).

## Toolchain and packages (`extensions.bzl`)

```starlark
bazel_dep(name = "rules_lean4", version = "...")

lean = use_extension("@rules_lean4//lean:extensions.bzl", "lean")
lean.toolchain(version = "4.36.0", sha256 = {"darwin_aarch64": "...", ...})
lean.packages(lock = "//proofs:lean.lock.json")
use_repo(lean, "lean_toolchains", "mathlib")
register_toolchains("@lean_toolchains//:all")
```

- `toolchain`: the Lean release from GitHub, checked against its sha256. One repository per
  platform; only the exec platform's is fetched.
- `packages`: a repository per lake package in the lock (`@mathlib`, `@batteries`, `@aesop`,
  `@qq`, ...), a target per module named for it (`@mathlib//:Mathlib.Order.Lattice`), its
  deps its imports. Each module's files come from its `.ltar` in Mathlib's cache
  (`https://cache.mathlib.org/mathlib4-master/f/<hash>.ltar`), fetched by Bazel's
  downloader against the lock's sha256 and unpacked with the toolchain's `leantar`.
  The repository cache keeps them, and no lake, git or second toolchain runs.

## The lock (`lean.lock.json`)

It lists the dependency modules the package reaches (a package of a few dozen files using
algebra, order theory and analysis reaches about 1,600 of Mathlib's 9,135 and its
dependencies' at v4.36.0), each with its cache hash, the sha256 of its `.ltar`, its lake
package and its imports, with a module-system file's import kinds (`private`, `meta`,
`all`), which the packages' targets carry as a `lean_library`'s do. `repin.py` writes it from a lake checkout: it follows the import
lines from the package's files through the packages' sources, and asks Mathlib's own cache
tool for each module's file (`lake exe cache lookup`; the hashing is its own). Rerun it
after bumping Mathlib (with `lean-toolchain` and `lean.toolchain`'s version and hashes) or
importing a Mathlib module the lock doesn't have yet:

```bash
(cd proofs && lake update && lake exe cache get)   # if not done
bazel run @rules_lean4//lean/repin -- proofs
bazel run gazelle -- proofs       # regenerate the package's BUILD files
```

## Lint (`lint.bzl`)

`lint_lean_aspect` is a rules_lint-compatible aspect (it writes rules_lint's report files
and output groups, so `aspect lint` runs it, without depending on rules_lint):

```starlark
load("@rules_lean4//lean:lint.bzl", "lint_lean_aspect")

lean = lint_lean_aspect(linters = Label("@batteries//:Batteries.Tactic.Lint"))
```

It runs Batteries' environment linters, `#lint` (what Mathlib's `lake lint` runs),
over each `lean_library`'s own declarations. Each module's lint is a generated file that
imports `Batteries.Tactic.Lint` and the module and runs the linters, elaborated as a
module is; its errors are the report. A finding is silenced at its declaration with
`@[nolint <linter>]`; `disabled` turns a linter off everywhere (`defsWithUnderscore`, say,
where names follow another language's fields). `--@rules_lean4//lean:lint_fail_on_violation`
fails the action on a finding instead of writing its exit code for `aspect lint`.

The same file shakes the module's imports, as `lake shake` does (which works only on
module-system files; this one works on both): an import is to remove if nothing used comes
through it (beyond `Init`), if another import brings it in already (`keep_implied` allows
those, as `--keep-implied`), or if everything used through it comes through the other
imports too. In a module-system file a `meta import` is kept (what runs at compile time
names no constant), and a `public import` is to make private (`import X`) if nothing the
module exports needs it, read from the module's own `.olean`: its public declarations'
types, and values where exposed (`keep_public` turns that off). Making an import private
can break an importer that saw a module through it; that one then imports it itself. Uses are the constants the module's declarations name, so an
import needed only for notation, a tactic or an attribute shows as unused: keep it with
`import X -- shake: keep` (after any modifiers: `public import X -- shake: keep`). A module with no declarations of its own (a library's root,
which gathers it) is not shaken. After removing imports, `bazel run gazelle` drops their deps.
Removing a module's import can break a module downstream that used it without importing
it; that one then imports it itself.

## Gazelle (`gazelle/lean.axl`)

An Aspect CLI (Orion) extension, read from `ORION_EXTENSIONS_DIR`: keep a copy of
`@rules_lean4//gazelle:lean.axl` there. `# gazelle:lean_root proofs` in `proofs/BUILD`
enables it: a module's name is its path
below that directory. Every directory gets a `lean_library` per file and a `proofs_test`.
A module-system file's is `is_module`, its imports listed by kind from their modifiers.

Gazelle does not delete the target of a file that is gone: an Orion extension can delete a
target by name (`ctx.targets.remove`), but it is shown only its directory's sources, never
the BUILD file's rules, so it cannot tell which are stale (Bazel then fails on one, `missing
input file`). `prune.sh` does it, with buildozer: `bazel run @rules_lean4//lean/prune` deletes
each `lean_library` whose source is gone, in every package git tracks, and its place in
the `proofs_test` (the test too, with the last of them). Run it before gazelle, which
then drops the deps on it.
Imports of this package resolve through gazelle's index. A dependency's resolve by its
top-level namespace (`Mathlib` → `@mathlib`, in the extension's `EXTERNAL`), and the
toolchain's own (`Init`, `Std`, `Lean`, `Lake`) need no target.

## Not yet

- `compiler.postponeCompile`, lake's split of code generation into a `leanir` step.
- `leanchecker` 4.36 crashes when one run checks several modules, so the test runs it once
  per module.
