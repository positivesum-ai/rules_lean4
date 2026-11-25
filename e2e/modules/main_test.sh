#!/usr/bin/env bash
# The module-system executable runs, succeeds, and prints `top`.
set -euo pipefail
out="$("$1")"
diff -u <(echo "top = 3") <(echo "$out")
