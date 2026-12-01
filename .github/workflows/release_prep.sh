#!/usr/bin/env bash
# Called by bazel-contrib's release_ruleset with the tag: writes the release archive and
# prints the release notes on stdout.
set -o errexit -o nounset -o pipefail

TAG=$1
VERSION=${TAG#v}
PREFIX="rules_lean4-${VERSION}"
ARCHIVE="rules_lean4-${TAG}.tar.gz"
# The BCR entry's MODULE.bazel is the tag's: its version must be the tag's.
MODULE_VERSION=$(git show "${TAG}:MODULE.bazel" | sed -n 's/^    version = "\(.*\)",$/\1/p')
if [ "${MODULE_VERSION}" != "${VERSION}" ]; then
	echo "MODULE.bazel's version is ${MODULE_VERSION}, the tag ${TAG}: bump it and tag again." >&2
	exit 1
fi
# The Lean release the notes suggest: the rules' default.
LEAN=$(sed -n 's/^DEFAULT_VERSION = "\(.*\)"$/\1/p' lean/versions.bzl)

git archive --format=tar --prefix="${PREFIX}/" "${TAG}" | gzip >"${ARCHIVE}"
SHA=$(shasum -a 256 "${ARCHIVE}" | awk '{print $1}')

cat <<NOTES
## Using rules_lean4 ${VERSION}

In \`MODULE.bazel\`:

\`\`\`starlark
bazel_dep(name = "positivesum_rules_lean4", version = "${VERSION}", repo_name = "rules_lean4")

lean = use_extension("@rules_lean4//lean:extensions.bzl", "lean")
lean.toolchain(version = "${LEAN}")
lean.packages(lock = "//proofs:lean.lock.json")
use_repo(lean, "mathlib")
\`\`\`

The archive's sha256 is \`${SHA}\`.
NOTES
