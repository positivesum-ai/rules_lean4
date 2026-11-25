#!/usr/bin/env bash
# The executable runs, succeeds, and prints `twice 21`.
set -euo pipefail
out="$("$1")"
diff -u <(echo "twice 21 = 42") <(echo "$out")
