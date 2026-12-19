#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0041-init-restore-container-mnt-tmpfs.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/init.cpp" <<'CPP'
#include <cassert>
#include <cstdlib>
#include <cstring>
#include <fcntl.h>
#include <initializer_list>
#include <sys/mount.h>
#include <sys/stat.h>

static bool gated, first_stage, bad_mount;
static unsigned missing_probe, probes, mounts, reports;
static unsigned root_mask, staging_mask, staging_mode, staging_mount;
static constexpr unsigned fields = STATX_MNT_ID | STATX_TYPE;
static constexpr char kEnvFirstStageStartedAt[] = "INIT_STARTED_AT";
enum Level { INFO, FATAL };
struct Log {
    Level level;
    void operator<<(const char*) {
        if (level == FATAL) throw level;
        ++reports;
    }
};

static bool IsRoydSelinuxUnavailable() { return gated; }
static const char* mock_getenv(const char* name) {
    assert(strcmp(name, kEnvFirstStageStartedAt) == 0);
    return first_stage ? "" : nullptr;
}
static int mock_statx(int fd, const char* path, int flags, unsigned requested, struct statx* st) {
    assert(fd == AT_FDCWD && flags == AT_SYMLINK_NOFOLLOW && requested == fields);
    if (++probes == missing_probe) return -1;
    if (strcmp(path, "/") == 0) {
        st->stx_mask = root_mask;
        st->stx_mnt_id = 42;
    } else {
        assert(strcmp(path, "/mnt") == 0);
        st->stx_mask = staging_mask;
        st->stx_mode = staging_mode;
        st->stx_mnt_id = staging_mount;
    }
    return 0;
}
static int mock_mount(const char* source, const char* destination, const char* filesystem,
                      unsigned long flags, const char* options) {
    ++mounts;
    assert(strcmp(source, "tmpfs") == 0 && strcmp(destination, "/mnt") == 0);
    assert(strcmp(filesystem, "tmpfs") == 0 && strcmp(options, "mode=0755,uid=0,gid=1000") == 0);
    assert(flags == (MS_NOEXEC | MS_NOSUID | MS_NODEV));
    return bad_mount ? -1 : 0;
}

#define getenv mock_getenv
#define statx(fd, path, flags, requested, st) mock_statx(fd, path, flags, requested, st)
#define mount mock_mount
#define LOG(level) Log{level}
#define PLOG(level) Log{level}
CPP
awk '
  /^\+static void MountRoydContainerMnt\(/ { extract = 1 }
  extract { print substr($0, 2) }
  extract && /^\+}$/ { exit }
' "$patch" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
int main() {
    for (bool enabled : {false, true})
    for (bool started : {false, true})
    for (unsigned probe_failure : {0u, 1u, 2u})
    for (unsigned root_fields : {fields, unsigned(STATX_TYPE)})
    for (unsigned staging_fields : {fields, unsigned(STATX_MNT_ID)})
    for (unsigned mode : {unsigned(S_IFDIR), unsigned(S_IFLNK)})
    for (unsigned mount_id : {42u, 43u})
    for (bool mount_failure : {false, true}) {
        gated = enabled;
        first_stage = started;
        missing_probe = probe_failure;
        root_mask = root_fields;
        staging_mask = staging_fields;
        staging_mode = mode;
        staging_mount = mount_id;
        bad_mount = mount_failure;
        probes = mounts = reports = 0;
        bool fatal = false;
        try {
            MountRoydContainerMnt();
        } catch (Level level) {
            assert(level == FATAL);
            fatal = true;
        }
        bool active = enabled && !started;
        bool valid = !probe_failure && root_fields == fields && staging_fields == fields &&
                     mode == S_IFDIR;
        bool needs_mount = active && valid && mount_id == 42;
        assert(probes == (active ? (probe_failure == 1 ? 1u : 2u) : 0u));
        assert(mounts == unsigned(needs_mount));
        assert(reports == unsigned(needs_mount && !mount_failure));
        assert(fatal == (active && (!valid || (needs_mount && mount_failure))));
    }
}
CPP
"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror "$tmp/init.cpp" -o "$tmp/init"
"$tmp/init"

awk '
  /^\+    MountRoydContainerMnt\(\);/ { calls++; call = NR }
  / Init should not crash because of a dependence on any other process/ { start = NR }
  END { exit !(calls == 1 && start > call) }
' "$patch"
printf '%s\n' 'Android 16 staging tmpfs gate, mount identity, flags and failure contracts passed'
