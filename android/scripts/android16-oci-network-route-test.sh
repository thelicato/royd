#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
install="$root/android/scripts/install-royd.sh"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir "$tmp/build"

init="$tmp/vendor/royd/init.royd.rc"
trigger='on property:sys.boot_completed=1 && property:ro.build.version.sdk=36'
command='    exec -- /system/bin/ip -4 rule add pref 31999 lookup main'

for attempt in 1 2; do
  ROYD_ANDROID_VERSION=16 "$install" "$tmp" standard >/dev/null
  awk -v trigger="$trigger" -v command="$command" '
    $0 == trigger { triggers++; getline; if ($0 == command) actions++ }
    END { exit !(triggers == 1 && actions == 1) }
  ' "$init"
  [ "$(grep -Fxc "$command" "$init")" -eq 1 ]
done

for version in 15 17; do
  ROYD_ANDROID_VERSION="$version" "$install" "$tmp" standard >/dev/null
  if grep -Fxq "$trigger" "$init" || grep -Fxq "$command" "$init"; then
    printf 'error: Android %s installed the Android 16 OCI reply rule\n' "$version" >&2
    exit 1
  fi
done

printf '%s\n' 'Android 16 version-scoped IPv4 reply routing contract passed'
