#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0028-init-keep-aconfig-storage-writable.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/init.cpp" <<'CPP'
#include <cassert>
#include <cstring>
#include <fcntl.h>
#include <linux/mount.h>
#include <sys/stat.h>
#include <sys/syscall.h>

struct TestError {
    TestError& operator<<(const char*) { return *this; }
};

TestError Error() { return {}; }
TestError ErrnoError() { return {}; }

template <typename T> struct Result {
    bool ok = true;
    Result() = default;
    Result(TestError) : ok(false) {}
};

struct BuiltinArguments {};

static bool gated;
static int stat_error, bind_error, attrs_error;
static unsigned path_mask, path_mode, path_mnt_id;
static unsigned probes, binds, attributes, rollbacks, logs;
static constexpr char storage[] = "/metadata/aconfig";
static constexpr unsigned mount_fields = STATX_MNT_ID | STATX_TYPE;

struct Log {
    void operator<<(const char*) { ++logs; }
};

static bool IsRoydSelinuxUnavailable() { return gated; }

static int mock_statx(int fd, const char* path, int flags, unsigned fields, struct statx* details) {
    ++probes;
    assert(fd == AT_FDCWD && flags == AT_SYMLINK_NOFOLLOW && fields == mount_fields);
    if (strcmp(path, "/") == 0) {
        details->stx_mask = mount_fields;
        details->stx_mnt_id = 42;
        return 0;
    }
    assert(strcmp(path, storage) == 0);
    details->stx_mask = path_mask;
    details->stx_mode = path_mode;
    details->stx_mnt_id = path_mnt_id;
    return stat_error;
}

static int mock_mount(const char* from, const char* to, const char* fs,
                      unsigned long flags, const void* data) {
    ++binds;
    assert(strcmp(from, storage) == 0 && strcmp(to, storage) == 0);
    assert(!fs && flags == MS_BIND && !data);
    return bind_error;
}

static long mock_syscall(long nr, int fd, const char* path, int flags,
                         const struct mount_attr* attrs, size_t size) {
    ++attributes;
    assert(nr == __NR_mount_setattr && fd == AT_FDCWD && strcmp(path, storage) == 0 && flags == 0);
    assert(size == sizeof(*attrs) && attrs->attr_clr == 0 && attrs->propagation == 0);
    assert(attrs->attr_set == (MOUNT_ATTR_NOSUID | MOUNT_ATTR_NODEV | MOUNT_ATTR_NOEXEC));
    return attrs_error;
}

static int mock_umount(const char* path) {
    assert(strcmp(path, storage) == 0);
    ++rollbacks;
    return 0;
}

#define statx(fd, path, flags, fields, details) mock_statx(fd, path, flags, fields, details)
#define mount mock_mount
#define syscall mock_syscall
#define umount mock_umount
#define LOG(level) Log()
#define PLOG(level) Log()
CPP
awk '
  /^\+static Result<void> PrepareRoydAconfigMount\(/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
int main() {
    assert(PrepareRoydAconfigMount({}).ok && probes == 0);
    gated = true;
    path_mask = mount_fields;
    path_mode = S_IFDIR;
    path_mnt_id = 42;
    stat_error = -1;
    assert(!PrepareRoydAconfigMount({}).ok && binds == 0);
    stat_error = 0;
    path_mask = STATX_TYPE;
    assert(!PrepareRoydAconfigMount({}).ok && binds == 0);
    path_mask = mount_fields;
    path_mode = S_IFLNK;
    assert(!PrepareRoydAconfigMount({}).ok && binds == 0);
    path_mode = S_IFDIR;
    path_mnt_id = 43;
    assert(PrepareRoydAconfigMount({}).ok && binds == 0);
    path_mnt_id = 42;
    bind_error = -1;
    assert(!PrepareRoydAconfigMount({}).ok && binds == 1 && attributes == 0 && rollbacks == 0);
    bind_error = 0;
    attrs_error = -1;
    assert(!PrepareRoydAconfigMount({}).ok && attributes == 1 && rollbacks == 1 && logs == 0);
    attrs_error = 0;
    assert(PrepareRoydAconfigMount({}).ok && binds == 3 && attributes == 2 && logs == 1);
}
CPP
"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror "$tmp/init.cpp" -o "$tmp/init"
"$tmp/init"
awk '
  /am.QueueEventTrigger\("early-init"\);/ {
    getline
    ready = /QueueBuiltinAction\(PrepareRoydAconfigMount/
  }
  END { exit !ready }
' "$input"
printf '%s\n' 'Android 16 aconfig mount ownership, flag and rollback contracts passed'
