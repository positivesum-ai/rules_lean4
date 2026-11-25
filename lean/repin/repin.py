"""Write a Lean package's lock: the prebuilt modules of its dependencies that it reaches.

The lock lists every module of the lake dependencies (Mathlib, Batteries, Aesop, ...) that
the package's own modules import, directly or not, with what Bazel needs to fetch it from
Mathlib's cache without running lake: its cache file (one `.ltar` per module, named by
Mathlib's cache hash), that file's sha256, its lake package, and its direct imports, with
the kinds of a module-system file's (`private`, those without `public`; `meta`; `all`).
`@rules_lean4//lean:extensions.bzl` reads it.

It is run through a `lean_lock` target (`@rules_lean4//lean:lock.bzl`), declared beside the
lakefile, which gives it every path: `bazel run //<pkg>:<name>.update`. It reads a lake
checkout of the dependencies (`lake update` makes one) and asks Mathlib's cache tool for
each module's file: `lake exe cache lookup`, which needs the files in the local cache, so
run `lake exe cache get` in the package first. Rerun it after changing the lakefile's
requires, `lake update`, or a new import of a dependency module the lock does not have yet.

With `--check` (the `<name>_test` target) it runs no lake and writes nothing: it checks that
every module the sources import from outside the package and the toolchain is in the lock,
and that the lock, `lean-toolchain` and Bazel's Lean are one version.
"""

import argparse
import fnmatch
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

CACHE_URL = "https://cache.mathlib.org/mathlib4-master/f/"
LOOKUP = re.compile(r"^(?P<module>[^\s:]+): (?P<path>\S+\.ltar)$")


HEADER_WORDS = ("module", "prelude", "public", "meta", "private", "import", "all")
MODIFIERS = ("public", "meta", "private")


def header_tokens(text):
    """The tokens of a Lean file's header, lazily, comments dropped (block comments nest).

    Whitespace, newlines included, only separates tokens, as Lean's lexer has it, so an
    import may span lines. A doc comment (`/--`, `/-!`) begins a command: the header ends
    there. `«...»` (an escaped name component) is part of its token, spaces and all.
    """
    i, n = 0, len(text)
    while i < n:
        if text[i].isspace():
            i += 1
        elif text.startswith("--", i):
            end = text.find("\n", i)
            i = n if end < 0 else end
        elif text.startswith("/-", i):
            if text[i + 2 : i + 3] in ("-", "!"):
                return
            depth, i = 1, i + 2
            while i < n and depth:
                if text.startswith("/-", i):
                    depth, i = depth + 1, i + 2
                elif text.startswith("-/", i):
                    depth, i = depth - 1, i + 2
                else:
                    i += 1
        else:
            j = i
            while j < n and not (text[j].isspace() or text.startswith("--", j) or text.startswith("/-", j)):
                if text[j] == "«":
                    end = text.find("»", j)
                    j = n if end < 0 else end + 1
                else:
                    j += 1
            yield text[i:j]
            i = j


IDENT = re.compile(r"[^\W\d][\w'!?]*")


def name_parts(name):
    """A module name's components, `«...»` unescaped: `«A B».C` -> ["A B", "C"]."""
    return [p[1:-1] if p.startswith("«") and p.endswith("»") else p for p in re.findall(r"«[^»]*»|[^.]+", name)]


def module_name(token):
    """A module name as Lean writes it: `«...»` kept only where a component needs it."""
    return ".".join(p if IDENT.fullmatch(p) else f"«{p}»" for p in name_parts(token))


def header(path):
    """A Lean file's header: whether it is a module-system file (`module`), and its imports.

    The header is `module`? `prelude`? then imports, each `public`? `meta`? `import`
    `all`? and one module name, as Lean parses it; the first other token ends it. Each
    import is (module, kinds), its kinds a set of `private` (in a module-system file, one
    without `public`), `meta` and `all`.
    """
    tokens = header_tokens(path.read_text(encoding="utf-8"))
    is_module, imports = False, []
    token = next(tokens, None)
    while token in ("module", "prelude"):
        is_module = is_module or token == "module"
        token = next(tokens, None)
    while token is not None:
        modifiers = set()
        while token in MODIFIERS:
            modifiers.add(token)
            token = next(tokens, None)
        if token != "import":
            break
        token = next(tokens, None)
        kinds = {"meta"} & modifiers
        if is_module and "public" not in modifiers:
            kinds.add("private")
        if token == "all":
            kinds.add("all")
            token = next(tokens, None)
        if token is None or token in HEADER_WORDS:
            break
        imports.append((module_name(token), frozenset(kinds)))
        token = next(tokens, None)
    return is_module, imports


def header_imports(path):
    """The modules a Lean file imports: its header's."""
    return [m for m, _ in header(path)[1]]


def module_file(root, module):
    return root.joinpath(*name_parts(module)).with_suffix(".lean")


def version_of(toolchain_file):
    """`leanprover/lean4:v4.36.0` -> `4.36.0`."""
    return toolchain_file.read_text().strip().split(":v")[-1]


def walk(src_root, exclude):
    """The Lean files below `src_root`, but `.lake`'s and `exclude`'s (fnmatch patterns over
    paths relative to `src_root`, `*` crossing `/`: `fixtures/*`)."""
    for f in sorted(src_root.rglob("*.lean")):
        rel = f.relative_to(src_root)
        if ".lake" in rel.parts or any(fnmatch.fnmatch(rel.as_posix(), g) for g in exclude):
            continue
        yield f


def own_modules(srcs, src_root):
    """The package's own modules, by name, from their sources below `src_root`."""
    own = {}
    for f in srcs:
        if f.name == "lakefile.lean":
            continue
        try:
            rel = f.relative_to(src_root)
        except ValueError:
            sys.exit(f"{f} is not below the src_root {src_root}")
        own[".".join(rel.with_suffix("").parts)] = f
    return own


def lean_info(lean):
    """Bazel's Lean: its library directory (Init, Std, Lean, Lake) and its version."""

    def run(*args):
        return subprocess.run(
            [lean, *args], check=True, capture_output=True, text=True
        ).stdout.strip()

    version = re.search(r"version (\d+\.\d+\.\d+(?:-rc\d+)?)", run("--version"))
    if not version:
        sys.exit(f"{lean} --version: no version")
    return Path(run("--print-libdir")), version[1]


def check(args, own, libdir, lean_version):
    """The lock covers the package's imports, and every version agrees."""
    lock = json.loads(Path(args.lock).read_text())
    toolchain = version_of(Path(args.package_dir) / "lean-toolchain")
    errors = []
    if not (lock["lean"] == toolchain == lean_version):
        errors.append(
            f"Lean versions differ: the lock {lock['lean']}, lean-toolchain {toolchain}, Bazel's {lean_version}"
        )
    for m, f in sorted(own.items()) + [("", None)]:
        for i in header_imports(f) if f else args.extra:
            if i in own or i in lock["modules"]:
                continue
            if module_file(libdir, i).with_suffix(".olean").exists():
                continue
            errors.append(f"{f or 'extra_modules'}: {i} is not in the lock")
    if errors:
        update = lock.get("update", "the lock's update target")
        sys.exit("\n".join(errors) + f"\nRun `bazel run {update}`.")
    print(f"{args.lock}: covers the {len(own)} modules of {args.package_dir}")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument("--package-dir", required=True, help="the lake package's directory (its lakefile's)")
    parser.add_argument("--src-root", required=True, help="the directory module names start from (lake's srcDir)")
    parser.add_argument("--lock", required=True, help="the lock to write")
    parser.add_argument("--lean", required=True, help="Bazel's lean")
    parser.add_argument("--lake", default="lake", help="lake, for Mathlib's cache tool (default: from PATH)")
    parser.add_argument("--cache-url", default=CACHE_URL, help="the cache's file URL prefix")
    parser.add_argument("--update", default="", help="the label that updates the lock, recorded in it")
    parser.add_argument("--check", action="store_true", help="check the lock covers the sources; write nothing")
    parser.add_argument(
        "--extra", action="append", default=[], help="a dependency module to lock that no source imports (a linter's)"
    )
    parser.add_argument("--exclude", action="append", default=[], help="with no srcs, a glob below src-root to skip")
    parser.add_argument("srcs", nargs="*", help="the package's own sources (default: every .lean below src-root)")
    args = parser.parse_args()

    # Paths are the workspace's: resolve Bazel's lean (a runfile) first, then move there.
    lean = os.path.realpath(args.lean)
    if not args.check:
        os.chdir(os.environ.get("BUILD_WORKSPACE_DIRECTORY", "."))
    libdir, lean_version = lean_info(lean)
    src_root = Path(args.src_root)
    srcs = [Path(f) for f in args.srcs if f.endswith(".lean")] or list(walk(src_root, args.exclude))
    if not srcs:
        sys.exit(f"no Lean sources below {src_root}")
    own = own_modules(srcs, src_root)
    if args.check:
        return check(args, own, libdir, lean_version)

    pkg = Path(args.package_dir).resolve()
    manifest = json.loads((pkg / "lake-manifest.json").read_text())
    toolchain = version_of(pkg / "lean-toolchain")
    if toolchain != lean_version:
        sys.exit(f"{pkg}/lean-toolchain is Lean {toolchain}, Bazel's is {lean_version}: make them one")

    # Each dependency's checkout, at the manifest's rev.
    packages = {}
    for p in manifest["packages"]:
        src = pkg / manifest["packagesDir"] / p["name"]
        head = subprocess.run(
            ["git", "-C", src, "rev-parse", "HEAD"],
            check=True,
            capture_output=True,
            text=True,
        )
        if head.stdout.strip() != p["rev"]:
            sys.exit(
                f"{src} is at {head.stdout.strip()}, the manifest says {p['rev']}: run `lake update` there"
            )
        packages[p["name"]] = src

    def locate(module):
        """The package and source of a dependency module, or None for the toolchain's own."""
        for name, src in packages.items():
            f = module_file(src, module)
            if f.exists():
                return name, f
        if module_file(libdir, module).with_suffix(".olean").exists():
            return None
        sys.exit(f"{module}: in no package of the manifest and not in the toolchain")

    # The dependency modules the package's own reach.
    found = {}  # module -> (package, imports with their kinds)
    stack = [i for f in own.values() for i in header_imports(f) if i not in own] + args.extra
    while stack:
        m = stack.pop()
        if m in found:
            continue
        where = locate(m)
        if where is None:
            found[m] = None
            continue
        imports = header(where[1])[1]
        found[m] = (where[0], imports)
        stack += [i for i, _ in imports]
    deps = {m: v for m, v in found.items() if v is not None}

    # Each module's cache file, from Mathlib's own cache tool (its hashing is its own).
    lookup = subprocess.run(
        [args.lake, "exe", "cache", "lookup", *sorted(deps)],
        cwd=pkg,
        capture_output=True,
        text=True,
        check=False,
    )
    files = {}
    for line in lookup.stdout.splitlines():
        if match := LOOKUP.match(line):
            files[match["module"]] = Path(match["path"])
    missing = sorted(set(deps) - set(files))
    if lookup.returncode != 0 or missing:
        sys.exit(
            f"`lake exe cache lookup` failed ({lookup.returncode}) or gave no file for {len(missing)} modules"
            f" ({', '.join(missing[:5])}...); run `lake exe cache get` in {pkg} first.\n{lookup.stderr}"
        )

    modules = {}
    for m, (package, imports) in sorted(deps.items()):
        ltar = files[m]
        if not ltar.exists():
            sys.exit(
                f"{ltar} ({m}) is not in the local cache: run `lake exe cache get` in {pkg}"
            )
        modules[m] = {
            "package": package,
            "hash": ltar.stem,
            "sha256": hashlib.sha256(ltar.read_bytes()).hexdigest(),
            "imports": sorted({i for i, _ in imports if i in deps}),
        }
        # The kinds of its imports, where any: e.g. "private": [...], those without `public`.
        for kind in ("private", "meta", "all"):
            if of := sorted({i for i, k in imports if i in deps and kind in k}):
                modules[m][kind] = of

    lock = Path(args.lock)
    # One module a line, so a change reads as a diff of modules.
    lines = [
        "{",
        f'  "lean": {json.dumps(toolchain)},',
        f'  "url": {json.dumps(args.cache_url)},',
    ]
    if args.update:
        lines.append(f'  "update": {json.dumps(args.update)},')
    lines += [
        '  "packages": {'
        + ", ".join(
            f"{json.dumps(p['name'])}: {json.dumps(p['rev'])}"
            for p in manifest["packages"]
            if any(e["package"] == p["name"] for e in modules.values())
        )
        + "},",
        '  "modules": {',
        ",\n".join(
            f"    {json.dumps(m)}: {json.dumps(e, sort_keys=True)}"
            for m, e in modules.items()
        ),
        "  }",
        "}",
    ]
    lock.write_text("\n".join(lines) + "\n")
    print(
        f"{lock}: {len(modules)} modules of {len({e['package'] for e in modules.values()})} packages"
    )


if __name__ == "__main__":
    main()
