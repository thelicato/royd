#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0024-libcutils-use-sealed-memfd-without-ashmem-ioctls.patch"
descriptor_patch="$root/android/patches/android-16.0.0_r4/0039-libcutils-recognise-sealed-memfd-without-fd-path.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat > "$tmp/memfd.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <linux/memfd.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef MFD_NOEXEC_SEAL
#define MFD_NOEXEC_SEAL 0x0008U
#endif

static const char* marker;
static int stat_error;
static int reports;
static const char* test_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}
static int test_stat(const char* path, struct stat*) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0);
    if (!stat_error) return 0;
    errno = stat_error;
    return -1;
}

#define ALOGI(...) (++reports)
#define stat(...) test_stat(__VA_ARGS__)
#define getenv test_getenv
CPP
awk '
  /^\+static bool is_royd_container_without_selinux/ { copy = 1 }
  copy && !/^\+/ { exit }
  copy { print substr($0, 2) }
' "$input" >> "$tmp/memfd.cpp"
printf 'static bool accepts_ioctl_result(int ashmem_size, int buf_size) {\n' >> "$tmp/memfd.cpp"
awk '
  /^\+    if \(ashmem_size == -1/ { copy = 1 }
  copy && !/^\+/ { exit }
  copy { print substr($0, 2) }
' "$input" >> "$tmp/memfd.cpp"
cat >> "$tmp/memfd.cpp" <<'CPP'
    return ashmem_size == buf_size;
}

int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        for (const int error : {0, ENOENT, EACCES, ENOTDIR, EIO}) {
            const pid_t child = fork();
            assert(child >= 0);
            if (child == 0) {
                marker = value;
                stat_error = error;
                const bool gated = value && strcmp(value, "1") == 0 && error == ENOENT;
                errno = EBUSY;
                assert(memfd_creation_flags() == (MFD_CLOEXEC |
                       (gated ? MFD_NOEXEC_SEAL : MFD_ALLOW_SEALING)));
                assert(errno == EBUSY);
                assert(accepts_ioctl_result(4096, 4096) && reports == 0);
                assert(!accepts_ioctl_result(4095, 4096));
                for (const int ioctl_error : {ENOTTY, EINVAL, EPERM, EIO}) {
                    errno = ioctl_error;
                    assert(accepts_ioctl_result(-1, 4096) == (gated && ioctl_error == ENOTTY));
                    assert(errno == ioctl_error);
                }
                assert(reports == int(gated));
                _exit(0);
            }
            int status;
            assert(waitpid(child, &status, 0) == child);
            assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/memfd.cpp" -o "$tmp/memfd"
"$tmp/memfd"

cat > "$tmp/memfd-descriptor.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <fcntl.h>
#include <string>
#include <sys/stat.h>

#ifndef F_SEAL_EXEC
#define F_SEAL_EXEC 0x0020
#endif

static bool gated;
static int link_error, seals, stat_error;
static mode_t mode = S_IFREG | 0600;
static nlink_t links;
static int seal_calls, stat_calls, diagnostics;
static std::string destination = "/memfd:test (deleted)";
static bool is_royd_container_without_selinux() { return gated; }

namespace android::base {
static std::string StringPrintf(const char*, int fd) {
    return "/proc/self/fd/" + std::to_string(fd);
}
static bool Readlink(const std::string& path, std::string* result) {
    assert(path == "/proc/self/fd/6");
    if (link_error) {
        errno = link_error;
        return false;
    }
    *result = destination;
    return true;
}
}

static int test_seals(int fd, int command) {
    assert(fd == 6 && command == F_GET_SEALS);
    ++seal_calls;
    errno = EINVAL;
    return seals;
}
static int test_fstat(int fd, struct stat* st) {
    assert(fd == 6);
    ++stat_calls;
    errno = EIO;
    st->st_mode = mode;
    st->st_nlink = links;
    return stat_error;
}
#define fcntl test_seals
#define fstat test_fstat
#define ALOGE(...) (++diagnostics)
CPP
awk '
  /^ static bool is_memfd_fd\(/ { copy = 1 }
  copy && /^[+ ]/ { print substr($0, 2) }
  copy && /^ }$/ { exit }
' "$descriptor_patch" >> "$tmp/memfd-descriptor.cpp"
cat >> "$tmp/memfd-descriptor.cpp" <<'CPP'
int main() {
    constexpr int required = F_SEAL_EXEC | F_SEAL_GROW | F_SEAL_SHRINK;
    seals = required;
    assert(is_memfd_fd(6));
    destination = "/data/local/tmp/ordinary-file";
    assert(!is_memfd_fd(6));
    assert(seal_calls == 0 && stat_calls == 0 && diagnostics == 0);

    link_error = EPERM;
    assert(!is_memfd_fd(6) && errno == EPERM);
    assert(seal_calls == 0 && stat_calls == 0 && diagnostics == 1);

    gated = true;
    for (int error : {EACCES, ENOENT, EBADF, EIO}) {
        link_error = error;
        assert(!is_memfd_fd(6) && errno == error);
    }
    assert(seal_calls == 0 && stat_calls == 0 && diagnostics == 5);

    link_error = EPERM;
    assert(is_memfd_fd(6));
    assert(seal_calls == 1 && stat_calls == 1 && diagnostics == 5);
    for (int value : {-1, 0, required & ~F_SEAL_EXEC, required & ~F_SEAL_GROW,
                      required & ~F_SEAL_SHRINK}) {
        seals = value;
        assert(!is_memfd_fd(6) && errno == EPERM);
    }
    assert(seal_calls == 6 && stat_calls == 1 && diagnostics == 10);

    seals = required | F_SEAL_WRITE;
    assert(is_memfd_fd(6));
    for (mode_t value : {S_IFIFO, S_IFCHR, S_IFREG | S_IXUSR,
                         S_IFREG | S_IXGRP, S_IFREG | S_IXOTH}) {
        mode = value;
        assert(!is_memfd_fd(6) && errno == EPERM);
    }
    mode = S_IFREG | 0600;
    links = 1;
    assert(!is_memfd_fd(6) && errno == EPERM);
    links = 0;
    stat_error = -1;
    assert(!is_memfd_fd(6) && errno == EPERM);
}
CPP
"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror "$tmp/memfd-descriptor.cpp" -o "$tmp/memfd-descriptor"
"$tmp/memfd-descriptor"

# Both creation paths use the tested flags and the stock sizing and seals remain intact.
[ "$(grep -c '^+.*syscall(__NR_memfd_create, .*memfd_creation_flags())' "$input")" -eq 2 ]
! grep -Eq '^-[^-].*(F_ADD_SEALS|F_GET_SEALS|ftruncate|GetBoolProperty)' "$input"

mkdir -p "$tmp/tree/build"
ROYD_ANDROID_VERSION=16 "$root/android/scripts/install-royd.sh" "$tmp/tree" standard >/dev/null
awk '
  /^on / { post_fs = $0 == "on post-fs-data"; next }
  post_fs && $0 == "    setprop sys.use_memfd true" { found++ }
  END { exit found == 1 ? 0 : 1 }
' "$tmp/tree/vendor/royd/init.royd.rc"
printf '%s\n' 'Android 16 sealed memfd gate, descriptor validation, ioctl fallback and vendor init contracts passed'
