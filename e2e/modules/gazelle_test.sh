#!/usr/bin/env bash
# gazelle, with rules_lean4's Orion extension, writes this module's Lean targets as they are
# committed: it leaves the BUILD files as they are; it writes every Lean target again once
# they are all deleted, deps across directories included; and it gives a new directory a
# BUILD file. Each runs on a copy.
set -euo pipefail
gazelle="$PWD/$1"
axl="$PWD/$2"
buildozer="$PWD/$3"
export ORION_EXTENSIONS_DIR ENABLE_LANGUAGES=starlark
ORION_EXTENSIONS_DIR="$(dirname "$axl")"

copy() {
	local work="${TEST_TMPDIR:?}/$1"
	mkdir -p "$work"
	cp -RL . "$work"
	chmod -R u+w "$work"
	echo "$work"
}

# The committed BUILD files are gazelle's.
work="$(copy unchanged)"
diff="$(cd "$work" && "$gazelle" -repo_root="$work" -mode=diff 2>&1)" || true
if [[ -n "$diff" ]]; then
	echo "gazelle would change the BUILD files:" >&2
	echo "$diff" >&2
	exit 1
fi

# With every Lean target deleted, gazelle writes them all back: each directory's from its own
# files, and the deps on other directories' from the index.
work="$(copy regenerated)"
(
	cd "$work"
	# The BCR's buildozer is a launcher that reads these (bazel run sets them).
	export BUILD_WORKSPACE_DIRECTORY="$work" BUILD_WORKING_DIRECTORY="$work"
	"$buildozer" delete //Mods/...:%lean_library //Mods/...:%lean_proof_test >/dev/null
	"$gazelle" -repo_root="$work"
)
if ! diff -r Mods "$work/Mods" >&2; then
	echo "gazelle did not write back the Lean targets it deleted (above: committed, copy)" >&2
	exit 1
fi

# A new directory, with no BUILD file, gets one, named as `build_file_name` says.
work="$(copy new)"
mkdir -p "$work/Mods/Fresh"
cat >"$work/Mods/Fresh/Gen.lean" <<'LEAN'
import Mods.New.Sub.Deep

def gen : Nat := deep
LEAN
(cd "$work" && "$gazelle" -repo_root="$work")
expected="$(
	cat <<'BUILD'
load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

lean_library(
    name = "Gen",
    src = "Gen.lean",
    module = "Mods.Fresh.Gen",
    visibility = ["//visibility:public"],
    deps = ["//Mods/New/Sub:Deep"],
)

lean_proof_test(
    name = "proofs_test",
    deps = [":Gen"],
)
BUILD
)"
if [[ ! -f "$work/Mods/Fresh/BUILD" ]]; then
	echo "gazelle wrote no Mods/Fresh/BUILD; the directory has:" >&2
	ls "$work/Mods/Fresh" >&2
	exit 1
fi
if ! diff <(echo "$expected") "$work/Mods/Fresh/BUILD" >&2; then
	echo "gazelle wrote Mods/Fresh/BUILD otherwise (above: expected, written)" >&2
	exit 1
fi
