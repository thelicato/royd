#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
version=${1:?usage: init-host-controls-test.sh 15 or 16}
case "$version" in
  15) patch=android-15.0.0_r36/0098-init-preserve-host-kernel-controls.patch ;;
  16) patch=android-16.0.0_r4/0001-init-preserve-host-kernel-controls.patch ;;
  *) printf 'Unsupported init host-control contract: Android %s\n' "$version" >&2; exit 2 ;;
esac
patch="$root/android/patches/$patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# The exceptions must run ahead of the stock operations, without replacing them.
awk '
  /^-[^-]/ { exit 1 }
  /^\+    if \(ShouldSkipRoydHostKernelControl\(/ {
    if (pending) exit 1
    pending = $0
    next
  }
  /^\+        return \{\};$/ || /^\+    }$/ { next }
  pending != "" {
    if (pending ~ /args\[1\]/ && /WriteFile\(args\[1\], args\[2\]\)/) writes++
    else if (pending ~ /\(path\)/ && /lchown\(path.c_str\(\), \*uid, \*gid\)/) owners++
    else if (pending ~ /args\[2\]/ && /fchmodat\(AT_FDCWD, args\[2\].c_str\(\), mode, AT_SYMLINK_NOFOLLOW\)/) modes++
    else exit 1
    pending = ""
  }
  END { if (pending || writes != 1 || owners != 1 || modes != 1) exit 1 }
' "$patch"

cat >"$tmp/host-controls.cpp" <<'CPP'
#include <algorithm>
#include <cassert>
#include <cerrno>
#include <cstring>
#include <iterator>
#include <string_view>
#include <unistd.h>

static const char* marker;
static int access_result;
static int access_error;
static int probes;

static const char* mock_getenv(const char* name) {
    assert(strcmp(name, "ROYD_CONTAINER") == 0);
    return marker;
}

static int mock_access(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0);
    assert(mode == F_OK);
    ++probes;
    if (access_result == -1) errno = access_error;
    return access_result;
}

#define getenv mock_getenv
#define access mock_access
CPP
awk '
  /^\+static bool ShouldSkipRoydHostKernelControl/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^\+}/ { exit }
' "$patch" >>"$tmp/host-controls.cpp"
cat >>"$tmp/host-controls.cpp" <<'CPP'

int main() {
    const char* host_paths[] = {
            "/proc/sys/kernel/modprobe",
            "/proc/sys/kernel/sysrq",
            "/proc/sys/kernel/perf_event_paranoid",
            "/proc/sys/kernel/perf_event_max_sample_rate",
            "/proc/sys/kernel/perf_cpu_time_max_percent",
            "/proc/sys/kernel/perf_event_mlock_kb",
            "/proc/sys/vm/mmap_min_addr",
            "/proc/sys/vm/drop_caches",
            "/proc/sysrq-trigger",
            "/sys/module/dm_verity/parameters/prefetch_cluster",
            "/sys/kernel/mm/lru_gen/enabled",
            "/sys/power/state",
            "/sys/power/autosleep",
            "/sys/power/sync_on_suspend",
#if ROYD_TEST_ANDROID_VERSION == 16
            "/proc/sys/vm/dirty_writeback_centisecs",
#endif
    };
    const char* ordinary_paths[] = {
            "/proc/sys/kernel/hostname",
            "/proc/sys/kernel/pid_max",
            "/proc/sys/kernel/modprobe_extra",
            "/proc/sys/net/ipv4/ping_group_range",
            "/proc/sys/net/ipv4/conf/all/accept_redirects",
            "/sys/fs/cgroup/royd/cgroup.procs",
            "/sys/power/state/extra",
            "/data/sysrq-trigger",
    };
    const char* invalid_markers[] = {nullptr, "", "0", "true", "01", "1 "};
    for (const char* value : invalid_markers) {
        marker = value;
        access_result = -1;
        access_error = ENOENT;
        for (const char* path : host_paths) assert(!ShouldSkipRoydHostKernelControl(path));
        assert(probes == 0);
    }

    marker = "1";
    for (const char* path : ordinary_paths) assert(!ShouldSkipRoydHostKernelControl(path));
    assert(probes == 0);
    for (const char* path : host_paths) {
        access_result = 0;
        errno = ENOENT;
        assert(!ShouldSkipRoydHostKernelControl(path));
        assert(errno == ENOENT);
        access_result = -1;
        for (int error : {ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            access_error = error;
            errno = EBUSY;
            assert(ShouldSkipRoydHostKernelControl(path) == (error == ENOENT));
            assert(errno == EBUSY);
        }
    }
}
CPP
c++ -std=c++17 -Wall -Wextra -Werror -DROYD_TEST_ANDROID_VERSION="$version" \
  "$tmp/host-controls.cpp" -o "$tmp/host-controls"
"$tmp/host-controls"
printf 'Android %s init host kernel control contract passed\n' "$version"
