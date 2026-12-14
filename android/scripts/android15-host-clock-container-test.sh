#!/bin/sh
set -eu
exec "$(dirname -- "$0")/host-clock-container-test.sh" 15
