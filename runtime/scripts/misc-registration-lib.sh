#!/bin/sh

# Read registration metadata only. Opening a stale misc device can trigger module
# autoloading; neither device nodes nor installed module files prove registration.
apex_misc_registration() (
  driver=$1
  sys_misc=$2
  proc_misc=$3
  case "$driver" in
    loop-control|device-mapper) ;;
    *) printf 'unsupported APEX control: %s\n' "$driver" >&2; return 1 ;;
  esac
  sys_device="$sys_misc/$driver/dev"
  device=$(cat "$sys_device") || {
    printf 'cannot verify registration from %s; make the kernel driver available first\n' "$sys_device" >&2
    return 1
  }
  case "$device" in
    10:*) minor=${device#10:} ;;
    *) printf 'invalid misc device identity in %s: %s\n' "$sys_device" "$device" >&2; return 1 ;;
  esac
  case "$minor" in
    ''|*[!0-9]*|0[0-9]*) printf 'invalid misc minor in %s\n' "$sys_device" >&2; return 1 ;;
  esac
  registrations=$(cat "$proc_misc") || {
    printf 'cannot read complete kernel registrations from %s\n' "$proc_misc" >&2
    return 1
  }
  if ! printf '%s\n' "$registrations" | awk -v driver="$driver" -v minor="$minor" '
    $2 == driver {
      names++
      if (NF == 2 && $1 ~ /^(0|[1-9][0-9]*)$/ && $1 == minor) matches++
    }
    $1 == minor { minors++ }
    END { exit !(names == 1 && minors == 1 && matches == 1) }
  '; then
    printf 'no unique matching %s registration for %s in %s\n' "$driver" "$device" "$proc_misc" >&2
    return 1
  fi
  printf '%s\n' "$device"
)
