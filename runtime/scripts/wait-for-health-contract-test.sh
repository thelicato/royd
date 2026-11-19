#!/bin/sh
set -eu
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PYTHONDONTWRITEBYTECODE=1 python3 "$script_dir/../tests/health-wait/test.py" \
  "${1:-$script_dir/wait-for-health.sh}"
