#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
repo_root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
# shellcheck disable=SC1091
. "$repo_root/android/baseline.env"
# shellcheck disable=SC1091
. "$script_dir/misc-registration-lib.sh"
android_version=${ROYD_ANDROID_VERSION:-$ROYD_DEFAULT_ANDROID_VERSION}

errors=0
warnings=0
security_mode=${ROYD_SECURITY_MODE:-privileged}
graphics_backend=${ROYD_GRAPHICS_BACKEND:-software}

ok() {
  printf 'ok      %s\n' "$*"
}

warn() {
  warnings=$((warnings + 1))
  printf 'warning %s\n' "$*"
}

fail() {
  errors=$((errors + 1))
  printf 'error   %s\n' "$*"
}

case "$security_mode" in
  privileged) ok "runtime security mode: privileged development baseline" ;;
  experimental) warn "runtime security mode: experimental reduced capability set" ;;
  *) fail "unknown runtime security mode: $security_mode" ;;
esac

if [ "$(uname -s)" = Linux ]; then
  ok "Linux host kernel: $(uname -r)"
else
  fail "royd requires a Linux host kernel"
fi

if command -v docker >/dev/null 2>&1; then
  ok "Docker command found"
  if docker info >/dev/null 2>&1; then
    ok "Docker daemon reachable"
  else
    fail "Docker daemon is not reachable"
  fi
else
  fail "Docker command not found"
fi

if awk '$NF == "binder" { found=1 } END { exit !found }' /proc/filesystems 2>/dev/null; then
  ok "binderfs advertised by kernel"
else
  fail "binderfs is not advertised by the host kernel"
fi

if [ "$android_version" = 15 ]; then
  for driver in loop-control device-mapper; do
    if registration=$(apex_misc_registration "$driver" /sys/class/misc /proc/misc 2>&1); then
      ok "Android 15 APEX $driver kernel registration: $registration"
    else
      fail "Android 15 APEX $driver registration unavailable: $registration"
    fi
  done
fi

if [ -f /sys/fs/cgroup/cgroup.controllers ]; then
  ok "cgroup v2 detected"
else
  warn "cgroup v2 not detected"
fi

if [ -r /proc/pressure/memory ]; then
  ok "memory PSI available"
else
  warn "memory PSI unavailable"
fi

render_node=
for node in /dev/dri/renderD*; do
  if [ -e "$node" ]; then
    render_node=$node
    break
  fi
done

case "$graphics_backend" in
  software)
    if [ -n "$render_node" ]; then
      ok "DRM render node $render_node available but not required by software graphics"
    else
      ok "no DRM render node required for software graphics"
    fi
    ;;
  host-gpu-*)
    if [ -n "$render_node" ]; then
      ok "DRM render node $render_node available for $graphics_backend"
    else
      fail "$graphics_backend requires at least one /dev/dri/renderD* node"
    fi
    ;;
  *) fail "unknown graphics backend: $graphics_backend" ;;
esac

printf '\nSummary: %s error(s), %s warning(s)\n' "$errors" "$warnings"
[ "$errors" -eq 0 ]
