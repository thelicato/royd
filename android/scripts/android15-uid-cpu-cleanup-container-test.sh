#!/bin/sh
set -eu
exec "$(dirname -- "$0")/uid-cpu-cleanup-container-test.sh" 15
