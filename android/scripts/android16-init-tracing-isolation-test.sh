#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
directory="$root/android/patches/android-16.0.0_r4"
initial="$directory/0001-init-preserve-host-kernel-controls.patch"
input="$directory/0012-init-leave-shared-tracing-and-lowmemory-controls-alone.patch"
metadata="$directory/0019-init-preserve-host-procfs-and-device-metadata.patch"
direct="$directory/0021-init-leave-shared-aslr-and-loop-setup-to-host.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/init.cpp" <<'CPP'
#include <algorithm>
#include <cassert>
#include <cerrno>
#include <cstring>
#include <iterator>
#include <sstream>
#include <string_view>
#include <unistd.h>

static const char* marker;
static int probeError, probes;
static std::ostringstream diagnostics;
static const char* testGetenv(const char* key) {
    assert(std::string_view(key) == "ROYD_CONTAINER");
    return marker;
}
static int testAccess(const char* path, int mode) {
    assert(std::string_view(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++probes;
    errno = probeError == 0 ? ENOENT : probeError;
    return probeError == 0 ? 0 : -1;
}
static bool StartsWith(std::string_view path, std::string_view prefix) {
    return path.substr(0, prefix.size()) == prefix;
}
#define getenv testGetenv
#define access testAccess
#define LOG(level) diagnostics
CPP
awk '
  /^\+static bool IsRoydContainerWithoutSelinux/ { copy = 1 }
  copy && !/^\+/ { exit }
  copy { print substr($0, 2) }
' "$input" >>"$tmp/init.cpp"
awk '
  /^\+static bool ShouldSkipRoydHostKernelControl/ { copy = 1 }
  copy && /^\+    };/ { exit }
  copy { print substr($0, 2) }
' "$initial" >>"$tmp/init.cpp"
sed -n 's/^+\(.*"\/sys\/module\/lowmemorykiller\/parameters\/.*\)/\1/p' "$input" >>"$tmp/init.cpp"
awk '/^\+ *"\/(proc|sys)\// { print substr($0, 2) }' "$metadata" >>"$tmp/init.cpp"
printf '    };\n' >>"$tmp/init.cpp"
awk '
  /^\+    if \(!IsHostTracingPath\(path\)/ { copy = 1 }
  copy && /^[+ ]/ { print substr($0, 2) }
  copy && /^ }/ { exit }
' "$input" >>"$tmp/init.cpp"
printf 'static bool stockMount(const std::string_view* args) {\n' >>"$tmp/init.cpp"
awk '
  /^\+    if \(args\[1\] == "pstore"/ { copy = 1 }
  copy && !/^\+/ { exit }
  copy { print substr($0, 2) }
' "$metadata" >>"$tmp/init.cpp"
awk '
  /^\+    if \(\(args\[1\] == "tracefs"/ { copy = 1 }
  copy && !/^\+/ { exit }
  copy { print substr($0, 2) }
' "$input" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
    return true;
}
int main() {
    const char* shared[] = {
        "/sys/kernel/debug", "/sys/kernel/debug/tracing", "/sys/kernel/debug/tracing/trace_clock",
        "/sys/kernel/tracing", "/sys/kernel/tracing/instances/bootreceiver",
        "/sys/kernel/tracing/instances/bootreceiver/events/error_report/error_report_end/enable",
        "/sys/module/lowmemorykiller/parameters/adj", "/sys/module/lowmemorykiller/parameters/minfree",
        "/proc/sys/kernel/modprobe", "/proc/pressure/memory", "/proc/cmdline",
        "/proc/allocinfo", "/proc/kmsg", "/sys/fs/pstore/console-ramoops",
        "/sys/block/zram0/writeback", "/sys/firmware/acpi/tables",
        "/sys/class/leds/vibrator/trigger",
    };
    const char* local[] = {
        "/sys/kernel/tracing_other", "/sys/kernel/debug/tracing_other/enable",
        "/sys/module/lowmemorykiller/parameters/other", "/proc/sys/net/ipv4/ping_group_range",
        "/proc/pressure/cpu", "/sys/fs/pstore-extra", "/sys/block/zram1/writeback",
    };
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        marker = value;
        const bool marked = marker && std::string_view(marker) == "1";
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            probeError = error;
            probes = 0;
            const bool gated = marked && error == ENOENT;
            for (const auto* path : local) assert(!ShouldSkipRoydHostKernelControl(path));
            assert(probes == 0);
            for (const auto* path : shared) {
                errno = EBUSY;
                assert(ShouldSkipRoydHostKernelControl(path) == gated && errno == EBUSY);
            }
            for (const std::string_view fs : {"tracefs", "debugfs", "tmpfs", "cgroup2", "binder"}) {
                const std::string_view args[] = {"mount", fs, "source", "/sys/kernel/tracing"};
                const bool tracing = fs == "tracefs" || fs == "debugfs";
                assert(stockMount(args) == !(gated && tracing));
            }
            const std::string_view pstore[] = {"mount", "pstore", "pstore", "/sys/fs/pstore"};
            const std::string_view other[] = {"mount", "pstore", "pstore", "/other"};
            assert(stockMount(pstore) == !gated);
            assert(stockMount(other));
            assert(probes == marked * 20);
        }
    }
}
CPP
grep -Fq '+    if (IsHostTracingPath(options->target) && IsRoydContainerWithoutSelinux()) {' "$input"
grep -Fq '+        if ((IsHostTracingPath(path) || path == "/sys/kernel/debug") &&' "$input"
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/init.cpp" -o "$tmp/init"
"$tmp/init"
# Verify that each direct guard precedes the stock action body.
awk '
  /^-[^-]/ { exit 1 }
  /^ Result<void> SetMmapRndBitsAction/ { action = "aslr"; next }
  /^ static void InitExtraDevices/ { action = "loop"; next }
  action != "" && /^\+    if \(IsRoydSelinuxUnavailable\(\)\) \{$/ { gate = 1 }
  gate && action == "aslr" && /^\+        return \{\};$/ { guarded = 1 }
  gate && action == "loop" && /^\+        return;$/ { guarded = 1 }
  action == "aslr" && /^ \/\/ values are arch-dependent/ && guarded { aslr++; action = gate = guarded = "" }
  action == "loop" && /^     if constexpr/ && guarded { loop++; action = gate = guarded = "" }
  END { if (aslr != 1 || loop != 1) exit 1 }
' "$direct"
printf '%s\n' 'Android 16 init tracing, pstore, ASLR, loop and shared metadata isolation contracts passed'
