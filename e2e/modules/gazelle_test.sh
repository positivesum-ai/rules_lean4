#!/usr/bin/env bash
# gazelle, with rules_lean4's Orion extension, leaves this module's BUILD files as they are:
# the extension generates what is committed. Run on a copy, in diff mode.
set -euo pipefail
gazelle="$PWD/$1"
axl="$PWD/$2"
work="${TEST_TMPDIR:?}/workspace"
mkdir -p "$work"
cp -RL . "$work"
chmod -R u+w "$work"
export ORION_EXTENSIONS_DIR
ORION_EXTENSIONS_DIR="$(dirname "$axl")"
diff="$(cd "$work" && ENABLE_LANGUAGES=starlark "$gazelle" -repo_root="$work" -mode=diff 2>&1)" || true
if [[ -n "$diff" ]]; then
	echo "gazelle would change the BUILD files:" >&2
	echo "$diff" >&2
	exit 1
fi
