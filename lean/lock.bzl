"""`lean_lock`: a lake package's lock, declared in the BUILD file beside its lakefile.

    load("@rules_lean4//lean:lock.bzl", "lean_lock")

    lean_lock(
        name = "lean_lock",
        lakefile = "lakefile.toml",
        src_root = "src",               # where module names start (lake's srcDir)
    )

and in MODULE.bazel, `lean.packages(lock = "//<pkg>:lean.lock.json")`. It makes:

- `<name>.update`: `bazel run` it to write the lock from the package's lake checkout (after
  `lake update` and `lake exe cache get` there). Its sources are `srcs`, or every `.lean`
  file below `src_root` but `exclude`'s, read from the workspace as lake reads them (so it
  runs when a new import is not in the lock yet, and gazelle's BUILD files below this one
  are no obstacle). It runs Bazel's own Lean, and lake from PATH (or `lake`), for Mathlib's
  cache tool.
- `<name>_test`, when `srcs` are given (files or filegroups, which a hermetic test needs):
  checks, with no lake and no network, that the lock has every module the sources import
  from outside the package and the toolchain, and that the lock, `lean-toolchain` and
  Bazel's Lean are one version.
"""

load("@rules_python//python:py_binary.bzl", "py_binary")
load("@rules_python//python:py_test.bzl", "py_test")
load(":toolchain.bzl", "TOOLCHAIN_TYPE")

_REPIN = Label("//lean/repin:repin.py")

def _lean_exe_impl(ctx):
    lean = ctx.toolchains[TOOLCHAIN_TYPE].lean
    return [DefaultInfo(
        files = depset([lean.lean]),
        runfiles = ctx.runfiles(files = [lean.lean], transitive_files = lean.files),
    )]

_lean_exe = rule(
    implementation = _lean_exe_impl,
    doc = "The resolved toolchain's `lean` and its libraries, as a file to pass to a tool.",
    toolchains = [TOOLCHAIN_TYPE],
)

def _join(*parts):
    return "/".join([p for p in parts if p and p != "."]) or "."

def lean_lock(
        name,
        lakefile,
        srcs = [],
        src_root = "",
        exclude = [],
        extra_modules = [],
        lock = "lean.lock.json",
        cache_url = None,
        lake = None,
        **kwargs):
    """A lake package's lock: `<name>.update` writes it, `<name>_test` checks it.

    Args:
        name: the targets' stem.
        lakefile: the package's lakefile (`lakefile.toml` or `lakefile.lean`): a file of
            this Bazel package, or a label (`//proofs:lakefile.toml`) in another of this
            repository. Its directory is the lake package: `lake-manifest.json`,
            `lean-toolchain` and `.lake/` are read beside it (`lean-toolchain` is a file of
            the lakefile's Bazel package).
        srcs: the package's own Lean sources (files or filegroups). Every other import is a
            lake dependency's or the toolchain's. Given, `<name>_test` checks the lock
            against them; not given, `.update` reads every `.lean` below `src_root`.
        src_root: the directory, relative to this Bazel package, that module names start
            from (lake's `srcDir`; gazelle's `lean_root`). The default is this package.
        exclude: without `srcs`, the files below `src_root` that are not modules: fnmatch
            patterns relative to it (`fixtures/*`). `.lake` is always skipped.
        extra_modules: dependency modules to lock though no source imports them: the lint
            aspect's linters (`Batteries.Tactic.Lint`).
        lock: the lock to write: a file of this Bazel package, or a label in another.
        cache_url: the cache's file URL prefix; Mathlib's (`mathlib4-master`) by default.
        lake: lake's path, for `.update`; `lake` from PATH by default.
        **kwargs: common attributes (`tags`, `visibility`, ...) for both targets.
    """
    pkg = native.package_name()
    lakefile = native.package_relative_label(lakefile)
    lock = native.package_relative_label(lock)
    for what, label in [("lakefile", lakefile), ("lock", lock)]:
        if label.repo_name:
            fail("lean_lock: the {} must be in this repository: {}".format(what, label))
    lake_dir = lakefile.name.rpartition("/")[0]
    lean = name + ".lean"
    _lean_exe(
        name = lean,
        tags = kwargs.get("tags"),
        target_compatible_with = kwargs.get("target_compatible_with"),
        visibility = ["//visibility:private"],
    )

    common = [
        "--package-dir=" + _join(lakefile.package, lake_dir),
        "--src-root=" + _join(pkg, src_root),
        "--lock=" + _join(lock.package, lock.name),
        "--lean=$(rootpath :{})".format(lean),
    ]
    if cache_url:
        common.append("--cache-url=" + cache_url)
    common += ["--extra=" + m for m in extra_modules]

    sources = ["$(rootpaths {})".format(s) for s in srcs]
    py_binary(
        name = name + ".update",
        srcs = [_REPIN],
        main = _REPIN,
        args = common + [
            "--update=//{}:{}.update".format(pkg, name),
        ] + (["--lake=" + lake] if lake else []) + ["--exclude=" + e for e in exclude] + sources,
        data = srcs + [":" + lean],
        **kwargs
    )
    if not srcs:
        return

    toolchain_file = lakefile.same_package_label(_join(lake_dir, "lean-toolchain"))
    py_test(
        name = name + "_test",
        srcs = [_REPIN],
        main = _REPIN,
        args = common + ["--check"] + sources,
        data = srcs + [lock, toolchain_file, ":" + lean],
        **kwargs
    )
