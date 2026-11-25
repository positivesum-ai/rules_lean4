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
before="$(grep -c 'lean_library(' "$work/Mods/BUILD")"
BUILD_WORKSPACE_DIRECTORY="$work" "$prune" "$buildozer"
after="$(grep -c 'lean_library(' "$work/Mods/BUILD")"
if grep -q '"Plain' "$work/Mods/BUILD" || grep -q ':Plain"' "$work/Mods/BUILD"; then
	echo "prune left Plain in Mods/BUILD:" >&2
	cat "$work/Mods/BUILD" >&2
	exit 1
fi
if [[ "$after" != "$((before - 1))" ]]; then
	echo "prune deleted $((before - after)) lean_library targets, not 1" >&2
	exit 1
fi
