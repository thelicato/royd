#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0018-apexd-restrict-container-shared-block-device-operations.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

awk '
  /^\+\+\+ .*\/apexd_royd\.h$/ { copy = 1; next }
  copy && /^\+/ { print substr($0, 2) }
' "$input" > "$tmp/apexd_royd.h"

cat > "$tmp/test.cpp" <<'CPP'
#include <cassert>
#include <cstring>
#include <initializer_list>
#include <errno.h>
#include <stdlib.h>
#include <sys/stat.h>

static int probe_error;
static int probe_calls;

extern "C" int __wrap_stat(const char* path, struct stat*) {
  assert(strcmp(path, "/sys/fs/selinux/enforce") == 0);
  ++probe_calls;
  if (probe_error == 0) {
    return 0;
  }
  errno = probe_error;
  return -1;
}

#include "apexd_royd.h"

int main() {
  using android::apex::IsRoydSharedKernel;
  unsetenv("ROYD_CONTAINER");
  assert(!IsRoydSharedKernel());
  setenv("ROYD_CONTAINER", "10", 1);
  assert(!IsRoydSharedKernel());
  assert(probe_calls == 0);

  setenv("ROYD_CONTAINER", "1", 1);
  for (const int error : {0, EACCES, ENOTDIR, EIO, ENOENT}) {
    probe_error = error;
    errno = EBUSY;
    assert(IsRoydSharedKernel() == (error == ENOENT));
    assert(errno == EBUSY);
  }
  assert(probe_calls == 5);
}
CPP

"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror \
  -I "$tmp" "$tmp/test.cpp" -Wl,--wrap=stat -o "$tmp/test"
"$tmp/test"

python3 - "$input" <<'PY'
from pathlib import Path
import sys

patch = Path(sys.argv[1]).read_text()

def ordered(*lines):
    offset = 0
    for line in lines:
        offset = patch.index(line, offset) + len(line)

ordered("bool IsMountBeforeDataEnabled()", "return !IsRoydSharedKernel()",
        "bool CanMountBeforeDataOnNextBoot()", "if (IsRoydSharedKernel())",
        "return false;")
ordered("void PrepareResources(", "if (IsRoydSharedKernel())", "return;",
        "PreAllocateLoopDevices")
ordered("void DeleteUnusedVerityDevices()", "if (IsRoydSharedKernel())",
        "return;", "DeviceMapper::Instance()")
ordered("Result<DmDevice> CreateDmDevice(", "if (IsRoydSharedKernel())",
        "return Error()", 'ATRACE_NAME("CreateDmDevice")')
ordered("Result<void> DeleteDmDevice(", "if (IsRoydSharedKernel())",
        "return Error()", "DeviceMapper::Instance()")
for name in ("UnmapImage", "UnmapImageIfExists"):
    ordered(f"Result<void> ApexImageManager::{name}(", "if (IsRoydSharedKernel())",
            "return Error()", "DeviceMapper::Instance()")
ordered('ATRACE_NAME("CreateAndConfigureLoopDevice")',
        "const bool shared_kernel = IsRoydSharedKernel();",
        "if (shared_kernel)", "loop_id = kFreeLoopId;",
        "if (shared_kernel)", "return loop_device;", "ConfigureScheduler")
PY
printf '%s\n' 'Android 16 APEX container gate and shared block-device contracts passed'
