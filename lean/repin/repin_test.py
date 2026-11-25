"""repin's pure parts: header parsing, the walk below src_root, module naming, the check."""

import json
import tempfile
import unittest
from pathlib import Path
from types import SimpleNamespace

import repin


def write(root, rel, text=""):
    f = root / rel
    f.parent.mkdir(parents=True, exist_ok=True)
    f.write_text(text)
    return f


class Header(unittest.TestCase):
    def test_imports_and_kinds(self):
        with tempfile.TemporaryDirectory() as d:
            f = write(
                Path(d),
                "A.lean",
                "/- a /- nested -/ comment -/\n"
                "module\n"
                "public import B -- trailing\n"
                "import C\n"
                "meta import D\n"
                "public import all E\n"
                "def x := 1\n"
                "import NotAnImport\n",
            )
            is_module, imports = repin.header(f)
            self.assertTrue(is_module)
            self.assertEqual(
                dict(imports),
                {
                    "B": frozenset(),
                    "C": frozenset({"private"}),
                    "D": frozenset({"meta", "private"}),
                    "E": frozenset({"all"}),
                },
            )

    def test_plain_file(self):
        with tempfile.TemporaryDirectory() as d:
            f = write(Path(d), "A.lean", "import Mathlib.Order.Lattice\nimport B.C\n")
            self.assertEqual(repin.header_imports(f), ["Mathlib.Order.Lattice", "B.C"])
            self.assertFalse(repin.header(f)[0])


class HeaderAsLeanParsesIt(unittest.TestCase):
    """The header cases Lean's own parser (4.36) decides, which line-based parsing got wrong."""

    def imports(self, text):
        with tempfile.TemporaryDirectory() as d:
            return repin.header_imports(write(Path(d), "A.lean", text))

    def test_block_comment_closed_by_dashes(self):
        self.assertEqual(self.imports("/- a note --/\nimport A\n"), ["A"])
        self.assertEqual(self.imports("/- /- nested --/ -/ import A"), ["A"])

    def test_import_across_lines(self):
        self.assertEqual(self.imports("import\n  A\npublic\nimport B"), ["A", "B"])
        self.assertEqual(self.imports("import A /- c\n-/ import B"), ["A", "B"])

    def test_doc_comment_ends_the_header(self):
        self.assertEqual(self.imports("import A\n/-! Module doc. -/\nimport B"), ["A"])
        self.assertEqual(self.imports("/-- doc -/\nimport A"), [])

    def test_one_module_an_import(self):
        self.assertEqual(self.imports("import A B\nimport C"), ["A"])

    def test_escaped_names(self):
        self.assertEqual(self.imports("import «A B».C\nimport «D».E"), ["«A B».C", "D.E"])
        self.assertEqual(repin.module_file(Path("/r"), "«A B».C"), Path("/r/A B/C.lean"))

    def test_prelude_and_module(self):
        with tempfile.TemporaryDirectory() as d:
            f = write(Path(d), "A.lean", "module\nprelude\nimport Init.Prelude\n")
            self.assertEqual(repin.header(f), (True, [("Init.Prelude", frozenset({"private"}))]))


class Walk(unittest.TestCase):
    def test_walk_skips_lake_and_exclude(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            for rel in ["A.lean", "A/B.lean", ".lake/packages/x/X.lean", "fixtures/F.lean", "fixtures/deep/G.lean"]:
                write(root, rel)
            found = sorted(f.relative_to(root).as_posix() for f in repin.walk(root, ["fixtures/*"]))
            self.assertEqual(found, ["A.lean", "A/B.lean"])

    def test_own_modules_named_below_src_root(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            srcs = [write(root, "src/Foo.lean"), write(root, "src/Foo/Bar.lean"), write(root, "src/lakefile.lean")]
            self.assertEqual(sorted(repin.own_modules(srcs, root / "src")), ["Foo", "Foo.Bar"])

    def test_own_modules_outside_src_root_fails(self):
        with tempfile.TemporaryDirectory() as d:
            root = Path(d)
            with self.assertRaises(SystemExit):
                repin.own_modules([write(root, "Scratch.lean")], root / "src")


class Check(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        root = Path(self.dir.name)
        self.libdir = root / "lib"
        write(self.libdir, "Lean/Elab.olean")
        write(root, "pkg/lean-toolchain", "leanprover/lean4:v4.36.0\n")
        self.lock = root / "pkg/lean.lock.json"
        self.lock.write_text(
            json.dumps({"lean": "4.36.0", "update": "//pkg:lean_lock.update", "modules": {"Mathlib.X": {}}})
        )
        self.args = SimpleNamespace(lock=str(self.lock), package_dir=str(root / "pkg"), extra=[])
        self.own = {
            "Foo": write(root, "pkg/src/Foo.lean", "import Mathlib.X\nimport Lean.Elab\nimport Foo.Bar\n"),
            "Foo.Bar": write(root, "pkg/src/Foo/Bar.lean"),
        }

    def tearDown(self):
        self.dir.cleanup()

    def test_covered(self):
        repin.check(self.args, self.own, self.libdir, "4.36.0")

    def test_missing_import_names_the_update(self):
        write(Path(self.dir.name), "pkg/src/Foo/Bar.lean", "import Mathlib.Y\n")
        with self.assertRaises(SystemExit) as e:
            repin.check(self.args, self.own, self.libdir, "4.36.0")
        self.assertIn("Mathlib.Y", str(e.exception))
        self.assertIn("bazel run //pkg:lean_lock.update", str(e.exception))

    def test_missing_extra(self):
        self.args.extra = ["Batteries.Tactic.Lint"]
        with self.assertRaises(SystemExit) as e:
            repin.check(self.args, self.own, self.libdir, "4.36.0")
        self.assertIn("Batteries.Tactic.Lint", str(e.exception))

    def test_versions_differ(self):
        with self.assertRaises(SystemExit) as e:
            repin.check(self.args, self.own, self.libdir, "4.37.0")
        self.assertIn("Lean versions differ", str(e.exception))


if __name__ == "__main__":
    unittest.main()
