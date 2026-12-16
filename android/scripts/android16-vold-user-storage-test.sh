#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0025-vold-prepare-user-storage-without-kernel-selinux.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/vold.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <initializer_list>
#include <mutex>
#include <string_view>
#include <sys/wait.h>
#include <unistd.h>

static const char* container_marker;
static int enforce_error, selinux_status, enforce_calls, selinux_calls, reports;

static const char* mock_getenv(const char* name) {
    assert(std::string_view(name) == "ROYD_CONTAINER");
    return container_marker;
}

static int mock_access(const char* path, int mode) {
    assert(std::string_view(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++enforce_calls;
    errno = enforce_error;
    return enforce_error ? -1 : 0;
}

static int is_selinux_enabled() {
    ++selinux_calls;
    errno = EIO;
    return selinux_status;
}

struct TestLog {
    void operator<<(std::string_view message) {
        assert(message == "ROYD: preparing user storage without an unavailable kernel SELinux context");
        ++reports;
        errno = EIO;
    }
};

#define getenv mock_getenv
#define access mock_access
#define LOG(level) TestLog()
CPP
awk '
  /^\+bool CanPrepareDirWithoutSelinuxContext\(\) \{/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/vold.cpp"
cat >>"$tmp/vold.cpp" <<'CPP'
#undef getenv
#undef access
#undef LOG

int main() {
    for (const char* marker : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        for (const int probe : {0, ENOENT, ENOTDIR, EACCES, EIO}) {
            for (const int selinux : {-1, 0, 1}) {
                const pid_t child = fork();
                assert(child >= 0);
                if (child == 0) {
                    container_marker = marker;
                    enforce_error = probe;
                    selinux_status = selinux;
                    const bool marked = marker && std::string_view(marker) == "1";
                    const bool gated = marked && probe == ENOENT && selinux == 0;
                    for (int repeat = 0; repeat < 2; ++repeat) {
                        for (const int error : {EINVAL, EACCES, EPERM, ENOENT, EIO}) {
                            errno = error;
                            assert(CanPrepareDirWithoutSelinuxContext() == (gated && error == EINVAL));
                            assert(errno == error);
                        }
                    }
                    assert(enforce_calls == (marked ? 2 : 0));
                    assert(selinux_calls == (marked && probe == ENOENT ? 2 : 0));
                    assert(reports == (gated ? 1 : 0));
                    _exit(0);
                }
                int status;
                assert(waitpid(child, &status, 0) == child);
                assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
            }
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -pthread "$tmp/vold.cpp" -o "$tmp/vold"
"$tmp/vold"

grep -Fq 'setfscreatecon(secontext.get()) != 0 && !CanPrepareDirWithoutSelinuxContext()' "$input"
grep -Fq 'if (!android::vold::CanPrepareDirWithoutSelinuxContext()) {' "$input"
grep -Fxq '+            secontext.reset();' "$input"
! grep -Eq '^-[^-].*(fs_prepare_dir|selabel_lookup|selinux_android_context_with_level|lgetfilecon|lsetfilecon|SetAttrs)' "$input"
printf '%s\n' 'Android 16 vold user-storage gate, preserved errors and bounded diagnostic passed'
