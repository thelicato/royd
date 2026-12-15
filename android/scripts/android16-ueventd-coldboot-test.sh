#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0017-ueventd-discover-container-apex-devices-without-host-replay.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

awk '
  /^\+static bool IsNumberedRoydDevice/ { copy = 1 }
  /^ int ueventd_main/ { exit }
  copy && /^\+/ { print substr($0, 2) }
' "$input" > "$tmp/coldboot.inc"
grep -Fq '+        return RunRoydUeventd(GetConfiguration());' "$input"
! grep -Eq '^\+.*(RegenerateUevents|FixupSysPermissions|FirmwareHandler|ModaliasHandler|O_WRONLY)' "$input"
"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror -I "$tmp" \
  "$root/android/tests/android16-ueventd-coldboot-test.cpp" -o "$tmp/coldboot"
"$tmp/coldboot"
if [ "${ROYD_TEST_READ_APEX_SYSFS:-0}" = 1 ]; then
  "$tmp/coldboot" --read-host-sysfs
fi
printf '%s\n' 'Android 16 APEX coldboot identity, read-only discovery and event scope contracts passed'
