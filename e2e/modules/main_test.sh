#!/usr/bin/env bash
# The module-system executable runs and prints `top`.
set -euo pipefail
diff -u <(echo "top = 3") <("$1")
