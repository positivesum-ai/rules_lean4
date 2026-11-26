#!/usr/bin/env bash
# Deletes each lean_library whose source file is gone, as gazelle cannot (an Orion extension
# is shown a directory's sources, never its BUILD file's rules), and its place in the
# directory's proofs_test, or the test with the last of them. Run it before gazelle, which
# then drops the deps on it of the modules that no longer import it.
#
#   bazel run @rules_lean4//lean/prune
set -euo pipefail

buildozer="$PWD/$1"
# The BCR's buildozer is a launcher that finds its binary through the runfiles library, which
# `bazel run` gives no RUNFILES_DIR: it is the directory above this one (the main repository's).
export RUNFILES_DIR="${RUNFILES_DIR:-$(dirname "$PWD")}"
cd "${BUILD_WORKSPACE_DIRECTORY:?run it with bazel run}"
# The BCR's buildozer is a launcher that reads it (bazel run sets it).
export BUILD_WORKING_DIRECTORY="${BUILD_WORKING_DIRECTORY:-$PWD}"

# Buildozer's exit code 3 is "nothing changed"; anything else above 0 is an error.
edit() {
	"$buildozer" "$@" || [[ $? -eq 3 ]]
}

# The packages with Lean targets: BUILD files git tracks or would (so no other worktree's).
git ls-files --cached --others --exclude-standard -- 'BUILD' '*/BUILD' 'BUILD.bazel' '*/BUILD.bazel' |
	while read -r build; do
		grep -q 'lean_library(' "$build" || continue
		package=$(dirname "$build")
		[[ "$package" == . ]] && package=""
		# Read whole first, so a buildozer error stops prune rather than reading as targets.
		targets="$(edit 'print name src' "//$package:%lean_library")"
		[[ -n "$targets" ]] || continue
		# Files the package's rules generate (a genrule's outs): not gone, only not yet built.
		generated="$(edit 'print outs out' "//$package:*" 2>/dev/null || true)"
		while read -r name src; do
			case "$src" in
			*:* | //* | @* | "(missing)") continue ;; # a label, not a file of this package
			esac
			[[ -f "${package:-.}/$src" ]] && continue
			tr ' []' '\n\n\n' <<<"$generated" | grep -qxF -- "$src" && continue
			echo "prune: //$package:$name ($src is gone)"
			edit delete "//$package:$name" >/dev/null
			edit "remove deps :$name" "//$package:%lean_proof_test" >/dev/null
		done <<<"$targets"
		if ! grep -q 'lean_library(' "$build"; then
			edit delete "//$package:%lean_proof_test" >/dev/null
		fi
	done
