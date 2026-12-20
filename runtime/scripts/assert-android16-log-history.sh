#!/bin/sh
set -eu

container=${1:-royd}
history=$(mktemp)
trap 'rm -f "$history"' EXIT HUP INT TERM
if ! docker logs "$container" >"$history" 2>&1; then
  printf 'error: could not read Android 16 runtime failure history in %s\n' "$container" >&2
  exit 1
fi

status=0
grep -E \
  -e 'Check failed: result == OK Kernel configs could not be fetched' \
  -e 'failed to fetch tether stats' \
  -e 'installd[[:space:]]*: Failed before getfilecon for /data/(data|user/[0-9]+|user_de/[0-9]+)/[^[:space:]]+: No data available' \
  -e '\*\*\* FATAL EXCEPTION IN SYSTEM PROCESS' \
  -e '(^|[[:space:]])libc[[:space:]]*: failed to (set dumpable|restore dumpable|restore traceable):' \
  -e '(^|[[:space:]])Watchdog[[:space:]]*: (WAITED_UNTIL_PRE_WATCHDOG|ROYD: pre-watchdog (blocked checkers:|checker timing:)|\*\*\* WATCHDOG KILLING SYSTEM PROCESS:)' \
  -e '(^|[[:space:]])DropBoxManagerService[[:space:]]*: add tag=system_server_(pre_)?watchdog([[:space:]]|$)' \
  -e 'am_crash[[:space:]]*: \[[^,]+,[^,]+,(system_server|com\.android\.(launcher3|systemui|settings)),' \
  -e '(^|[[:space:]])(am_anr[[:space:]]*:|WindowManager[[:space:]]*: ANR in |ActivityManager[[:space:]]*: ANR in |InputDispatcher[[:space:]]*: Window .* is unresponsive:)' \
  "$history" || status=$?
if [ "$status" -ne 1 ]; then
  printf 'error: Android 16 runtime failure history check failed in %s\n' "$container" >&2
  exit 1
fi
