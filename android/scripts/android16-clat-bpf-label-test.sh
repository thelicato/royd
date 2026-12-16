#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0027-connectivity-handle-unavailable-clat-bpf-labels.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/clat.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <linux/magic.h>
#include <sys/vfs.h>
#include <unistd.h>

static const char* marker;
static int enforce_error, filesystem_error, filesystem_reads;
static long filesystem_type;
static constexpr char pin[] = "/sys/fs/bpf/net_shared/prog_clatd_schedcls_egress4_clat_rawip";

static const char* mock_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}

static int mock_access(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    errno = enforce_error;
    return errno ? -1 : 0;
}

static int mock_statfs(const char* path, struct statfs* details) {
    assert(strcmp(path, pin) == 0);
    ++filesystem_reads;
    errno = filesystem_error;
    details->f_type = filesystem_type;
    return errno ? -1 : 0;
}

#define getenv mock_getenv
#define access mock_access
#define statfs(path, details) mock_statfs(path, details)
CPP
awk '
  /^\+static bool isUnavailableClatBpfLabel\(/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/clat.cpp"
cat >>"$tmp/clat.cpp" <<'CPP'
int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "})
    for (const int enforcement : {0, ENOENT, EACCES, ENOTDIR, EIO})
    for (const int stat_error : {0, ENOENT, EACCES})
    for (const long magic : {long(BPF_FS_MAGIC), long(TMPFS_MAGIC)})
    for (const int label_error : {0, EOPNOTSUPP, ENODATA, ENOENT, EACCES, EPERM, EIO}) {
        marker = value;
        enforce_error = enforcement;
        filesystem_error = stat_error;
        filesystem_type = magic;
        filesystem_reads = 0;
        const bool probe = value && strcmp(value, "1") == 0 && enforcement == ENOENT &&
                label_error == EOPNOTSUPP;
        assert(isUnavailableClatBpfLabel(pin, label_error) ==
               (probe && stat_error == 0 && magic == BPF_FS_MAGIC));
        assert(filesystem_reads == int(probe));
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/clat.cpp" -o "$tmp/clat"
"$tmp/clat"

grep -Fq 'if (v < 0 && isUnavailableClatBpfLabel(path, labelError)) {' "$input"
grep -Fq 'strncmp(ctxt, b, sizeof(b))' "$input"
! grep -Eq '^-[^-].*(lstat\(|st_mode|st_uid|st_gid|retrieveProgram|mapRetrieve|if \(fatal\) abort)' "$input"
printf '%s\n' 'Android 16 CLAT BPF xattr gate and preserved validation contracts passed'
