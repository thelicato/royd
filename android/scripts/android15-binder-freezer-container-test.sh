#!/bin/sh
set -eu
exec "$(dirname -- "$0")/binder-freezer-container-test.sh" 15
