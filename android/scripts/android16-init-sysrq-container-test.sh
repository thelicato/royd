#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0004-init-keep-direct-sysrq-off-the-shared-host.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

python3 - "$patch" <<'PY'
from pathlib import Path
import re
import sys

sections = {}
for part in Path(sys.argv[1]).read_text().split("diff --git ")[1:]:
    name = part.splitlines()[0].split()[0].rsplit("/", 1)[-1]
    assert name not in sections
    sections[name] = part
for name, count in (("init.cpp", 1), ("reboot.cpp", 8), ("reboot_utils.cpp", 1)):
    section = sections[name]
    removed = re.findall(r"^-[ \t]+(?:android::base::)?WriteStringToFile\((.*), PROC_SYSRQ\);$",
                         section, re.M)
    redirected = re.findall(r"^\+[ \t]+WriteInitSysrq\((.*)\);$", section, re.M)
    assert len(removed) == count and redirected == removed, name
for name in ("main.cpp", "first_stage_main.cpp"):
    assert re.search(r"^ int main\(int argc, char\*\* argv\) \{\n"
                     r"\+    (?:android::init::)?InitSysrqPolicy\(\);$", sections[name], re.M), name
assert 'android::base::WriteStringToFile(command, "/proc/sysrq-trigger");' in sections["reboot_utils.cpp"]
PY

cat >"$tmp/sysrq.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <csignal>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <unistd.h>

static int access_result, access_error, writes;
static volatile std::sig_atomic_t probes;
static const char* const request = "mock SysRq request";

static int mockAccess(const char* path, int mode) {
    assert(!strcmp(path, "/sys/fs/selinux/enforce") && mode == F_OK);
    ++probes;
    errno = access_error;
    return access_result;
}

namespace android::base {
void WriteStringToFile(const char* command, const char* path) {
    assert(command == request && !strcmp(path, "/proc/sysrq-trigger"));
    assert(errno == EBUSY);
    ++writes;
}
}

#define access mockAccess
CPP
awk '
  /^\+static volatile .*royd_container = 0;/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && !/^\+/ { exit }
' "$patch" >>"$tmp/sysrq.cpp"
cat >>"$tmp/sysrq.cpp" <<'CPP'

static void handleSignal(int) {
    WriteInitSysrq(request);
}

int main() {
    for (const char* marker : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1x"}) {
        if (marker) assert(setenv("ROYD_CONTAINER", marker, 1) == 0);
        else assert(unsetenv("ROYD_CONTAINER") == 0);
        InitSysrqPolicy();
        const bool container = marker && !strcmp(marker, "1");
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            writes = 0;
            probes = 0;
            access_result = error == 0 ? 0 : -1;
            access_error = error == 0 ? ENOENT : error;
            errno = EBUSY;
            WriteInitSysrq(request);
            assert(errno == EBUSY && probes == container);
            assert(writes == !(container && error == ENOENT));
        }
    }

    assert(setenv("ROYD_CONTAINER", "1", 1) == 0);
    InitSysrqPolicy();
    assert(unsetenv("ROYD_CONTAINER") == 0);
    assert(std::signal(SIGUSR1, handleSignal) != SIG_ERR);
    writes = 0;
    probes = 0;
    access_result = -1;
    access_error = ENOENT;
    errno = EBUSY;
    assert(std::raise(SIGUSR1) == 0);
    assert(probes == 1 && writes == 0 && errno == EBUSY);
}
CPP

"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/sysrq.cpp" -o "$tmp/sysrq"
"$tmp/sysrq"
printf '%s\n' 'Android 16 init SysRq guard passed its gate, signal and call-site checks'
