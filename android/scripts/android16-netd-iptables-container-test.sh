#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0026-netd-handle-absent-legacy-filter-providers.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/netd.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <linux/magic.h>
#include <sys/vfs.h>
#include <unistd.h>

static const char* marker;
static int enforce_error, selinux, sysfs_error, ipv4_error, ipv6_error;
static long sysfs_type;
static unsigned module_reads;

static const char* mock_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}

static int mock_access(const char* path, int mode) {
    assert(mode == F_OK);
    if (strcmp(path, "/sys/fs/selinux/enforce") == 0) {
        errno = enforce_error;
    } else {
        ++module_reads;
        if (strcmp(path, "/sys/module/iptable_filter") == 0) {
            errno = ipv4_error;
        } else {
            assert(strcmp(path, "/sys/module/ip6table_filter") == 0);
            errno = ipv6_error;
        }
    }
    return errno ? -1 : 0;
}

static int mock_statfs(const char* path, struct statfs* details) {
    assert(strcmp(path, "/sys/module") == 0);
    errno = sysfs_error;
    details->f_type = sysfs_type;
    return errno ? -1 : 0;
}

static int is_selinux_enabled() {
    return selinux;
}

#define getenv mock_getenv
#define access mock_access
#define statfs(path, details) mock_statfs(path, details)
CPP
awk '
  /^\+bool RoydLegacyFilterProvidersAbsent\(\) \{/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/netd.cpp"
cat >>"$tmp/netd.cpp" <<'CPP'
int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "})
    for (const int enforcement : {0, ENOENT, EACCES, ENOTDIR, EIO})
    for (const int enabled : {-1, 0, 1})
    for (const int filesystem_error : {0, ENOENT, EACCES})
    for (const long filesystem_type : {long(SYSFS_MAGIC), long(TMPFS_MAGIC)})
    for (const int v4 : {0, ENOENT, EACCES, EIO})
    for (const int v6 : {0, ENOENT, EACCES, EIO}) {
        marker = value;
        enforce_error = enforcement;
        selinux = enabled;
        sysfs_error = filesystem_error;
        sysfs_type = filesystem_type;
        ipv4_error = v4;
        ipv6_error = v6;
        module_reads = 0;
        const bool probe_providers = value && strcmp(value, "1") == 0 &&
                enforcement == ENOENT && enabled == 0 && filesystem_error == 0 &&
                filesystem_type == SYSFS_MAGIC;
        const bool both_absent = probe_providers && v4 == ENOENT && v6 == ENOENT;
        assert(RoydLegacyFilterProvidersAbsent() == both_absent);
        assert(module_reads == (probe_providers ? (v4 == ENOENT ? 2 : 1) : 0));
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/netd.cpp" -o "$tmp/netd"
"$tmp/netd"

grep -Fq '    initIptablesRules();' "$input"
grep -Fq '} else if (int ret = bandwidthCtrl.enableBandwidthControl()) {' "$input"
grep -Fq '        exit(1);' "$input"
grep -Fq 'RouteController::Init(NetworkController::LOCAL_NET_ID)' "$input"
! grep -Eq '^-[^-].*(exit\(|RouteController::Init|XfrmController::Init|initIptablesRules)' "$input"
printf '%s\n' 'Android 16 netd legacy filter provider gate and fatal stock failure contracts passed'
