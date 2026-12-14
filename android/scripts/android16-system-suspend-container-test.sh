#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0003-suspend-keep-host-power-controls-isolated.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Run the patch's actual startup gate and descriptor selection with mocked I/O.
python3 - "$patch" "$root/android/tests/fixtures/android16/SystemSuspendStartup.cpp.in" "$tmp/startup.cpp" <<'PY'
from pathlib import Path
import sys

patch, fixture, output = map(Path, sys.argv[1:])
startup_patch = patch.read_text().split("diff --git ")[1]
postimage = "\n".join(line[1:] for line in startup_patch.splitlines()
                      if line.startswith((" ", "+")) and not line.startswith("+++ "))
start = postimage.index("static bool isRoydContainerWithoutSelinux()")
opens_end = postimage.index("    unique_fd kernelWakelockStatsFd", start)
fallback_start = postimage.index("    if (wakeupCountFd < 0 || stateFd < 0)", opens_end)
fallback_end = postimage.index("    SleepTimeConfig sleepTimeConfig", fallback_start)
body = postimage[start:opens_end] + postimage[fallback_start:fallback_end]
output.write_text(fixture.read_text().replace("@STARTUP@", body.replace(
    "int main() {", "bool initialiseSystemSuspend() {")))
PY

# Guard setup, framework registration, the actual forced-suspend entry point
# and both Android 16 userspace-abort writes.
grep -Fq '+      mDisableHostSuspend(disableHostSuspend),' "$patch"
grep -Fq '+      mUseSuspendCounter(useSuspendCounter || disableHostSuspend),' "$patch"
grep -Fq '+        disableHostSuspend);' "$patch"
grep -Fq '+    if (!mDisableHostSuspend && !WriteStringToFd(kZygoteKernelWakelock, mWakeUnlockFd)) {' "$patch"
awk '
  /^ bool SystemSuspend::forceSuspend\(\)/ { force = 1; next }
  force && /^\+    if \(mDisableHostSuspend\)/ { guarded = 1; next }
  guarded && /^\+        return false;$/ { found = 1; exit }
  END { if (!found) exit 1 }
' "$patch"
[ "$(grep -c '^+    if (!mDisableHostSuspend) {$' "$patch")" -eq 2 ]
if grep -Eq '^[-+].*(mSuspendCounter[+-]|mAutosuspendClientTokens|mAutosuspendEnabled|mStatsList|mWakeupList)' "$patch"; then
  printf '%s\n' 'The suspend guard must preserve wake-lock and autosuspend state' >&2
  exit 1
fi
grep -Fq '"/sys/power/wake_lock",' "$root/android/patches/android-16.0.0_r4/0001-init-preserve-host-kernel-controls.patch"

"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/startup.cpp" -o "$tmp/startup"
"$tmp/startup"
