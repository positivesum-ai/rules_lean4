# rules_lean4

Bazel rules for [Lean 4](https://lean-lang.org): one Lean module per target, the Lean
release as a hermetic toolchain, and Mathlib (and the packages it requires) as prebuilt
modules from Mathlib's own cache, so nothing of Mathlib is compiled.

> [!NOTE]
> These are not official rules. They are a community project, not affiliated with or
> endorsed by the [Lean FRO](https://lean-fro.org), the Lean or Mathlib projects, or Bazel.
> They are open to everyone: issues, ideas and pull requests are welcome (`CONTRIBUTING.md`).

```bash
bazel build //proofs/...                 # type-check every module
bazel test //proofs/...                  # replay each through the kernel, and fail on a `sorry`
bazel build //proofs/Foo/Order:Lattice   # one module and what it imports
bazel run //proofs:main                  # an executable, compiled and linked
```

- **Fine-grained and sandboxed.** Each module is its own action whose inputs are exactly
  the files of what it imports. A change to a module-system file's private part (a proof,
  an unexposed body) leaves its `.olean` the same, so its plain importers are cache hits.
- **No lake at build time.** Lake builds nothing: Mathlib's modules come from its cache,
  each `.ltar` fetched by Bazel's downloader against a sha256 in your lock. Your lakefile
  stays for the editor (`lake serve`) and for writing the lock.
- **Hermetic executables.** `lean_binary` compiles C with the release's own `leanc` (its
  clang, headers, linker and sysroot), not the host's C toolchain.
- **Lint and gazelle.** Batteries' `#lint` and an import shake as a lint aspect, and a
  gazelle extension that writes the BUILD files from your `import` lines.

Supported: macOS and Linux, on aarch64 and x86_64; Bazel 8 and 9. Windows is not.

## Quick start

`MODULE.bazel`:

```starlark
bazel_dep(name = "positivesum_rules_lean4", version = "0.1.1", repo_name = "rules_lean4")

lean = use_extension("@rules_lean4//lean:extensions.bzl", "lean")
lean.toolchain(version = "4.36.0")                # as your lean-toolchain says
lean.packages(lock = "//proofs:lean.lock.json")   # if you use Mathlib
use_repo(lean, "mathlib")
```

The module is `positivesum_rules_lean4` in the Bazel Central Registry; `repo_name` keeps its
labels `@rules_lean4`, as they are written here and by the gazelle extension.

`proofs/BUILD`, beside your `lakefile.toml` (here `srcDir = "src"`):

```starlark
load("@rules_lean4//lean:defs.bzl", "lean_binary", "lean_library", "lean_proof_test")
load("@rules_lean4//lean:lock.bzl", "lean_lock")

lean_lock(
    name = "lean_lock",
    lakefile = "lakefile.toml",
    src_root = "src",
)
```

Write the lock, from a lake checkout of your dependencies:

```bash
(cd proofs && lake update && lake exe cache get)
bazel run //proofs:lean_lock.update
```

Until the lock exists (or while it is for another Lean, or lacks a module it imports),
`@mathlib` and the other package repositories still exist but fail when fetched, saying
what to run; the update target needs none of them.

Then each module is a target (the gazelle extension writes them for you):

```starlark
lean_library(
    name = "Lattice",
    src = "Lattice.lean",
    module = "Foo.Order.Lattice",
    deps = ["@mathlib//:Mathlib.Order.Lattice"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [":Lattice"],
)
```

`e2e/mathlib` is a complete example: a lake package in `lean/` with its sources below
`lean/src`, its lock, generated BUILD files, an executable and the lint.

## Rules (`@rules_lean4//lean:defs.bzl`)

- `lean_library(name, src, module, deps, options, is_module, private_deps, meta_deps,
  import_all_deps)`: one Lean file, compiled to its `.olean` and `.ilean`, and for a
  module-system file (`is_module`) to the four other parts below. `deps` are the modules it
  imports directly, of every kind; `LeanInfo` carries the rest.
- `lean_proof_test(name, deps, axioms)`: runs `leanchecker` on each module, which replays its
  declarations through Lean's kernel against its imports, apart from the compile. Then it
  checks the axioms each declaration rests on against `axioms` (below).
- `lean_prebuilt_module`: a module compiled elsewhere, by its files. The package
  repositories below are made of these.
- `lean_binary(name, main)`: an executable, its `main` from the module `main`, as lake
  links a `lean_exe`. Tag it `manual` if `//...` should type-check without compiling C.

Each compile is `lean <src> --setup <json> -o <olean> -i <ilean>`, as lake drives lean. The
setup JSON gives the module's name and maps every module it imports, directly or not, to
the files it compiled to (`importArts`). So lean searches no `LEAN_PATH`, the source is read
where it is, any directory layout works, and the action is sandboxed with exactly its
imports as inputs. The JSON is written at execution from the provider's depset; analysis
never flattens the import closure.

The same action writes the module's C (`-c`), which only a `lean_binary` reads. The binary's
aspect compiles the C of every module it imports, directly or not, once per module (a
`lean_library`'s, or for a prebuilt module the C from Mathlib's cache), with
`leanc -c -O3 -DNDEBUG -DLEAN_EXPORTING` as lake does; then `leanc` links them with the
release's static libraries (Init, Std, Lean, Lake, gmp, libuv, OpenSSL). The first binary
compiles them all (about 1,600 modules for one that imports a broad slice of Mathlib);
Bazel caches them for the next.

## `sorry` and axioms

Lean's kernel accepts a proof that rests on any axiom, and a `sorry` is one: it elaborates to
`sorryAx`, the compile only warns, and `leanchecker` replays it without complaint. So
`lean_proof_test` also walks what each declaration of its modules rests on (its type and
value, and those of every constant they name, through imports too) and fails on an axiom
that `axioms` does not list:

```
Foo.Order.Lattice: 1 declaration rests on axioms that are not allowed:
  sup_comm: sorryAx (a `sorry`)
Allowed (lean_proof_test's `axioms`): propext, Classical.choice, Quot.sound.
```

`axioms` defaults to Lean's standard three (`STANDARD_AXIOMS` in `defs.bzl`), which is what
`#print axioms` shows of a proof by classical reasoning. So by default the test fails on a
`sorry`, on an `axiom` of your own, and on `native_decide`, in the module or in anything its
declarations use. The list replaces the default: `axioms = []` allows none (constructive
proofs only), and `axioms = STANDARD_AXIOMS + ["Foo.choice_of_units"]` allows one of your
own, by its full name. `native_decide` declares an axiom for each use, under a name Lean
makes up, so the entry `"native_decide"` allows them all. Gazelle leaves the attribute as
you set it.

The failure names the declarations you wrote, and counts those Lean generated for them (an
inductive's constructors and recursors, a definition's `match_1`) or that are named under
them. The walk reads the declarations themselves, at every part of a module-system module (a
theorem's proof is in its private part), never the axioms an `.olean` records for them. It
sees what is in the environment: an `example` leaves nothing there, so a `sorry` in one is a
compile warning alone (`options = {"warningAsError": "true"}` on the `lean_library` fails
the compile on it).

The walk is a Lean program, `@rules_lean4//lean:axioms`, compiled and linked once for a
toolchain (about 100 MB, as any executable that links Lean). A test's modules are imported
together and walked once; where they cannot be (two executables' `main` modules in one
directory), each is walked apart.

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
action's inputs are those files alone. So a change to a module's private part leaves its
`.olean` the same, and a module that imports it plainly is an action cache hit; only its
`meta`, `import all` and non-module importers rebuild. A non-module file reads every part of
everything it imports, and its imports are of no kind (setting one fails). A module cannot
import a non-module file (Lean refuses). `compiler.postponeCompile` (code generation in a
separate `leanir` step) is not supported: the option fails the target.

`e2e/modules` exercises it: a public chain, private imports, `import all`,
`public meta import` with an elaborator run at compile time, a plain file importing
modules, the proof test (and, in `Axioms`, what it fails on), and an executable whose
`main` is in a module-system file.

## The toolchain and packages (`@rules_lean4//lean:extensions.bzl`)

- `lean.toolchain(version, sha256 = {})`: the Lean release from GitHub, checked against its
  sha256, one repository per platform (only the exec platform's is fetched). The sha256s of
  the releases in `lean/versions.bzl` are known; for another, give them. The root module's
  version wins; without one, the newest any module asks for; without any, the default.
  rules_lean4 registers the toolchains.
- `lean.packages(lock)`: a repository per lake package in the lock (`@mathlib`,
  `@batteries`, `@aesop`, `@qq`, ...), a target per module named for it
  (`@mathlib//:Mathlib.Order.Lattice`), its deps its imports, with their kinds. Each
  module's files come from its `.ltar` in Mathlib's cache, fetched against the lock's
  sha256 and unpacked with the toolchain's `leantar`; the repository cache keeps them, and
  no lake, git or second toolchain runs. A missing lock, one for another Lean, or one
  lacking a module it imports does not fail the extension (its update target needs the
  toolchain): the root module's makes its package repositories fail when fetched, naming
  the target to run; another module's is skipped with a warning. Several locks may bring the same package: at one revision their
  modules are merged; at two, the root module's wins over another module's, and two of the
  root's make that repository fail when fetched.

## The lock (`@rules_lean4//lean:lock.bzl`)

The lock lists the dependency modules your package reaches, not all of Mathlib (a package
of a few dozen files using algebra, order theory and analysis reaches about 1,600 of the
9,135 modules of Mathlib and its dependencies), each with its cache hash, the sha256 of its
`.ltar`, its lake package and its imports with their kinds.

```starlark
lean_lock(
    name = "lean_lock",
    lakefile = "lakefile.toml",   # its directory has lake-manifest.json, lean-toolchain, .lake/
    src_root = "src",             # where module names start (lake's srcDir; gazelle's lean_root)
    srcs = [...],                 # optional: files or filegroups of your sources
    exclude = ["scratch/*"],      # without srcs: files below src_root that are not modules
    extra_modules = [],           # modules no source imports, e.g. a linter's
    lock = "lean.lock.json",      # the default
)
```

`lakefile` and `lock` are files of this BUILD file's package or labels in another
(`//proofs:lakefile.toml`); there, export them and `lean-toolchain`
(`exports_files(["lean-toolchain", "lean.lock.json"])`). `src_root` is a path relative to
this package.

- `bazel run //proofs:lean_lock.update` writes it. It follows the import lines from your
  sources (`srcs`, or every `.lean` below `src_root`) through the dependencies' sources in
  `.lake/packages`, and asks Mathlib's own cache tool for each module's file
  (`lake exe cache lookup`; the hashing is Mathlib's). It runs Bazel's Lean, and checks your
  `lean-toolchain` names the same version; `lake` comes from PATH (or the `lake`
  attribute). Rerun it after `lake update`, a Mathlib bump (with `lean.toolchain`'s version),
  or a new import the lock doesn't have yet.
- `bazel test //proofs:lean_lock_test`, made when `srcs` are given: with no lake and no
  network, the lock has every module your sources import from outside the package and the
  toolchain, and the lock, `lean-toolchain` and Bazel's Lean are one version. Its failure
  names the update target to run.

## Lint (`@rules_lean4//lean:lint.bzl`)

```starlark
load("@rules_lean4//lean:lint.bzl", "lint_lean_aspect")

lean = lint_lean_aspect(linters = Label("@batteries//:Batteries.Tactic.Lint"))
```

The linters are a module of your lock: `use_repo(lean, "batteries")` in MODULE.bazel, and
`extra_modules = ["Batteries.Tactic.Lint"]` in your `lean_lock` unless something you import
brings it already (Mathlib does).

```bash
bazel build //... --aspects=//:linters.bzl%lean --output_groups=rules_lint_human
```

It runs Batteries' environment linters, `#lint` (what Mathlib's `lake lint` runs), over
each `lean_library`'s own declarations. Each module's lint is a generated file that imports
the linters and the module and runs them, elaborated as a module is; its errors are the
report. A finding is silenced at its declaration with `@[nolint <linter>]`; `disabled` turns
a linter off everywhere. It writes rules_lint's report files and output groups, so
[`aspect lint`](https://github.com/aspect-build/rules_lint) runs it, without rules_lint as
a dependency. `--@rules_lean4//lean:lint_fail_on_violation` fails the build on a finding.

The same file shakes the module's imports, as `lake shake` does (which works only on
module-system files; this one works on both): an import is to remove if nothing used comes
through it (beyond `Init`), if another import brings it in already (`keep_implied` allows
those, as `--keep-implied`), or if everything used through it comes through the other
imports too. In a module-system file a `meta import` is kept (what runs at compile time
names no constant), and a `public import` is to make private (`import X`) if nothing the
module exports needs it (`keep_public` turns that off). Uses are the constants the module's
declarations name, so an import needed only for notation, a tactic or an attribute shows as
unused: keep it with `import X -- shake: keep`. A module with no declarations of its own (a
library's root) is not shaken.

## Gazelle (`@rules_lean4//gazelle:lean.axl`)

An [Aspect CLI](https://github.com/aspect-build/aspect-gazelle) (Orion) extension, read
from the directory `ORION_EXTENSIONS_DIR` names: keep a copy of
`@rules_lean4//gazelle:lean.axl` there (bazel_lib's `write_source_file` keeps it current),
and set the variable in your `gazelle` target, not only in a shell (direnv's `.envrc`, say).
A relative path is read from the workspace root:

```starlark
load("@bazel_lib//lib:write_source_files.bzl", "write_source_file")
load("@gazelle//:def.bzl", "gazelle")

write_source_file(
    name = "lean_axl",
    in_file = "@rules_lean4//gazelle:lean.axl",
    out_file = ".aspect/gazelle/lean.axl",
)

gazelle(
    name = "gazelle",
    env = {"ORION_EXTENSIONS_DIR": ".aspect/gazelle"},
    gazelle = "@multitool//tools/gazelle",
)
```

Without it gazelle runs without the extension, and does not fail: it warns
`unknown directive: gazelle:lean_root` and writes no Lean targets, so a new file gets
none and a new import no dep.

- `# gazelle:lean_root proofs/src`, in that directory's BUILD or one above it, enables it:
  a module's name is its path below that directory (`.` for the workspace root). Every
  directory below gets a `lean_library` per file and a `proofs_test`; a module-system
  file's is `is_module`, its imports listed by kind from their modifiers. Directories not
  below it are left alone. Keep gazelle out of lake's `.lake` (`.gitignore` it, as `lake new`
  does, or `# gazelle:exclude **/.lake`). A new directory's BUILD file takes gazelle's
  default name, `BUILD.bazel`, unless `# gazelle:build_file_name BUILD` says otherwise.
- Imports of your package resolve through gazelle's index; a dependency's by its top-level
  namespace (`Mathlib` → `@mathlib`, and the packages Mathlib requires);
  `# gazelle:lean_external Foo=foo,Bar=bar` adds others. The toolchain's own (`Init`,
  `Std`, `Lean`, `Lake`) need no target.

Gazelle does not delete the target of a file that is gone (an Orion extension is shown a
directory's sources, never its BUILD file's rules). `bazel run @rules_lean4//lean/prune`
does: it deletes each `lean_library` whose source is gone, in every package git tracks, and
its place in the `proofs_test`. Run it before gazelle, which then drops the deps on it.

## Not yet

- `compiler.postponeCompile`, lake's split of code generation into a `leanir` step.
- `leanchecker` 4.36 crashes when one run checks several modules, so the test runs it once
  per module.
- Policies for what is not an axiom but is trusted all the same: `unsafe`, `partial`,
  `@[extern]` and `@[implemented_by]`.
- A gazelle extension for gazelle without the Aspect CLI.
- Lake packages that are not in Mathlib's cache.

Any of these, or anything else, is a welcome contribution.

## Contributing

rules_lean4 is an open-source community project, and contributions from anyone are welcome:
bug reports and feature requests as GitHub issues, and fixes, new Lean releases and features
as pull requests. `CONTRIBUTING.md` covers the layout, the tests and adding a Lean release.

## License

Apache 2.0; see `LICENSE`.
