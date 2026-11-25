"""Write a Lean package's lock: the prebuilt modules of its dependencies that it reaches.

The lock (`lean.lock.json` beside the lakefile) lists every module of the lake dependencies
(Mathlib, Batteries, Aesop, ...) that the package's own modules import, directly or not,
with what Bazel needs to fetch it from Mathlib's cache without running lake: its cache file
(one `.ltar` per module, named by Mathlib's cache hash), that file's sha256, its lake
package, and its direct imports, with the kinds of a module-system file's (`private`, those
without `public`; `meta`; `all`). `@rules_lean4//lean:extensions.bzl` reads it.

It reads a lake checkout of the dependencies (`lake update` makes one) and asks Mathlib's
cache tool for each module's file: `lake exe cache lookup`, which needs the files in the
local cache, so run `lake exe cache get` in the package first.
Rerun it after changing the lakefile's requires, `lake update`, or a new import of a
dependency module the lock does not have yet:

    bazel run @rules_lean4//lean/repin -- <dir>     # the lake package's directory
"""

import argparse
import hashlib
import json
import os
import re
import subprocess
import sys
from pathlib import Path

CACHE_URL = "https://cache.mathlib.org/mathlib4-master/f/"
LOOKUP = re.compile(r"^(?P<module>[^\s:]+): (?P<path>\S+\.ltar)$")


MARKS = re.compile(r"/-|-/|--|\n")


def header_lines(text):
    """The lines of a Lean file with comments removed (block comments nest), lazily."""
    depth, line, pos = 0, [], 0
    while mark := MARKS.search(text, pos):
        if depth == 0:
            line.append(text[pos : mark.start()])
        pos = mark.end()
        token = mark.group()
        if token == "/-":
            depth += 1
        elif token == "-/" and depth:
            depth -= 1
        elif token == "--" and depth == 0:
            # A line comment runs to the end of the line, whatever it holds.
            end = text.find("\n", pos)
            pos = len(text) if end < 0 else end
        elif token == "\n" and depth == 0:
            yield "".join(line)
            line = []
    if depth == 0:
        line.append(text[pos:])
    yield "".join(line)


def header(path):
    """A Lean file's header: whether it is a module-system file (`module`), and its imports.

    Each import is (module, kinds), its kinds a set of `private` (in a module-system file,
    one without `public`), `meta` and `all`.
    """
    is_module, imports = False, []
    for line in header_lines(path.read_text(encoding="utf-8")):
        words = line.split()
        if not words or words == ["prelude"]:
            continue
        if words == ["module"]:
            is_module = True
            continue
        modifiers = set()
        while words and words[0] in ("public", "meta", "private"):
            modifiers.add(words[0])
            words = words[1:]
        if not words or words[0] != "import":
            break
        kinds = {"meta"} & modifiers
        if is_module and "public" not in modifiers:
            kinds.add("private")
        if "all" in words[1:]:
            kinds.add("all")
        imports += [(m, frozenset(kinds)) for m in words[1:] if m != "all"]
    return is_module, imports


def header_imports(path):
    """The modules a Lean file imports: the `import` lines of its header."""
    return [m for m, _ in header(path)[1]]


def module_file(root, module):
    return root.joinpath(*module.split(".")).with_suffix(".lean")


def main():
    parser = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    parser.add_argument(
        "package", help="the lake package's directory, from the workspace root"
    )
    args = parser.parse_args()
    workspace = Path(os.environ.get("BUILD_WORKSPACE_DIRECTORY", "."))
    pkg = (workspace / args.package).resolve()

    manifest = json.loads((pkg / "lake-manifest.json").read_text())
    toolchain = (pkg / "lean-toolchain").read_text().strip()
    libdir = Path(
        subprocess.run(
            ["lean", "--print-libdir"],
            cwd=pkg,
            check=True,
            capture_output=True,
            text=True,
        ).stdout.strip()
    )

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

    # The package's own modules (not .lake) and the dependency modules they reach.
    own = {
        ".".join(f.relative_to(pkg).with_suffix("").parts)
        for f in pkg.rglob("*.lean")
        if ".lake" not in f.parts and f.name != "lakefile.lean"
    }
    found = {}  # module -> (package, imports with their kinds)
    stack = [
        i for m in own for i in header_imports(module_file(pkg, m)) if i not in own
    ]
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
        ["lake", "exe", "cache", "lookup", *sorted(deps)],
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

    lock = pkg / "lean.lock.json"
    # One module a line, so a change reads as a diff of modules.
    lines = [
        "{",
        f'  "lean": {json.dumps(toolchain.split(":v")[-1])},',
        f'  "url": {json.dumps(CACHE_URL)},',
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
