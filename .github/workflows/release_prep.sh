#!/usr/bin/env bash
# Called by bazel-contrib's release_ruleset with the tag: writes the release archive and
# prints the release notes on stdout.
set -o errexit -o nounset -o pipefail

TAG=$1
VERSION=${TAG#v}
PREFIX="rules_lean4-${VERSION}"
ARCHIVE="rules_lean4-${TAG}.tar.gz"

git archive --format=tar --prefix="${PREFIX}/" "${TAG}" | gzip >"${ARCHIVE}"
SHA=$(shasum -a 256 "${ARCHIVE}" | awk '{print $1}')

cat <<NOTES
## Using rules_lean4 ${VERSION}

In \`MODULE.bazel\`:

\`\`\`starlark
bazel_dep(name = "rules_lean4", version = "${VERSION}")

lean = use_extension("@rules_lean4//lean:extensions.bzl", "lean")
lean.toolchain(version = "4.36.0")
lean.packages(lock = "//proofs:lean.lock.json")
use_repo(lean, "mathlib")
\`\`\`

The archive's sha256 is \`${SHA}\`.
NOTES
