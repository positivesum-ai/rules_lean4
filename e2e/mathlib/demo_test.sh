#!/usr/bin/env bash
# The executable runs: `twice 21`.
set -euo pipefail
diff -u <(echo "twice 21 = 42") <("$1")
