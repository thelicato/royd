#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
PYTHONDONTWRITEBYTECODE=1 python3 "$root/android/tests/property-peer-context-container-test.py" "$root" "$tmp" 16
