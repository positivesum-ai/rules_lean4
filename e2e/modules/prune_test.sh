#!/usr/bin/env bash
# prune deletes the target of a file that is gone, and its place in the proofs_test, and
# nothing else. Run on a copy (a git repository, as prune lists packages with git).
set -euo pipefail
prune="$PWD/$1"
buildozer="$2"
work="${TEST_TMPDIR:?}/workspace"
mkdir -p "$work"
cp -RL . "$work"
chmod -R u+w "$work"
git -C "$work" init -q
rm "$work/Mods/Plain.lean"
# A library whose source a genrule writes is not gone: prune keeps it.
mkdir -p "$work/gen"
cat >"$work/gen/BUILD" <<'BUILD'
load("@rules_lean4//lean:defs.bzl", "lean_library", "lean_proof_test")

genrule(
    name = "make",
    outs = ["Gen.lean"],
    cmd = "echo 'def gen := 1' >$@",
)

lean_library(
    name = "Gen",
    src = "Gen.lean",
    module = "Gen",
)

lean_proof_test(
    name = "proofs_test",
    deps = [":Gen"],
)
BUILD
before="$(grep -c 'lean_library(' "$work/Mods/BUILD")"
# As `bazel run` runs it: no runfiles variables (a test's are set; bazel run's are not).
env -u RUNFILES_DIR -u RUNFILES_MANIFEST_FILE -u TEST_SRCDIR \
	BUILD_WORKSPACE_DIRECTORY="$work" "$prune" "$buildozer"
after="$(grep -c 'lean_library(' "$work/Mods/BUILD")"
if grep -q '"Plain' "$work/Mods/BUILD" || grep -q ':Plain"' "$work/Mods/BUILD"; then
	echo "prune left Plain in Mods/BUILD:" >&2
	cat "$work/Mods/BUILD" >&2
	exit 1
fi
if ! grep -q 'name = "Gen"' "$work/gen/BUILD"; then
	echo "prune deleted //gen:Gen, whose source a genrule writes" >&2
	exit 1
fi
if [[ "$after" != "$((before - 1))" ]]; then
	echo "prune deleted $((before - after)) lean_library targets, not 1" >&2
	exit 1
fi
