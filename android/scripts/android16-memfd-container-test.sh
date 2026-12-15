#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0024-libcutils-use-sealed-memfd-without-ashmem-ioctls.patch"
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
printf '%s\n' 'Android 16 sealed memfd gate, ioctl fallback and vendor init contracts passed'
