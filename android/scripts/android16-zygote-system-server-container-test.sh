#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0023-zygote-handle-unavailable-system-server-context.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/zygote.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <unistd.h>

static const char* marker;
static int probe_error, enabled, set_error, attempts, failures, markers;

static const char* test_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}
static int test_access(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    errno = probe_error;
    return probe_error ? -1 : 0;
}
static int is_selinux_enabled() { return enabled; }
static int selinux_android_setcon(const char* label) {
    assert(strcmp(label, "u:r:system_server:s0") == 0);
    ++attempts;
    return set_error;
}
static void fail_fn(const char*) { ++failures; }

#define getenv test_getenv
#define access test_access
#define ALOGI(message) (++markers)
#define CREATE_ERROR(format, label) format
CPP
awk '
  /^\+static bool IsRoydContainerWithoutSelinux/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^\+}/ { exit }
' "$input" >>"$tmp/zygote.cpp"
printf 'static void finish_system_server_fork() {\n' >>"$tmp/zygote.cpp"
awk '
  /^         static const char\* kSystemServerLabel/ { copy = 1 }
  copy && /^     }/ { exit }
  copy && /^[ +]/ { print substr($0, 2) }
' "$input" >>"$tmp/zygote.cpp"
cat >>"$tmp/zygote.cpp" <<'CPP'
}
int main() {
    const char* values[] = {nullptr, "", "0", "01", "1", "1 "};
    for (const char* value : values) {
        marker = value;
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            probe_error = error;
            for (const int state : {-1, 0, 1}) {
                enabled = state;
                const bool gated = value && strcmp(value, "1") == 0 &&
                                   error == ENOENT && state == 0;
                for (const int outcome : {0, -1}) {
                    set_error = outcome;
                    attempts = failures = markers = 0;
                    errno = EBUSY;
                    finish_system_server_fork();
                    assert(attempts == int(!gated));
                    assert(failures == int(!gated && outcome != 0));
                    assert(markers == int(gated) && errno == EBUSY);
                }
            }
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/zygote.cpp" -o "$tmp/zygote"
"$tmp/zygote"
! grep -Eq '^[+-].*selinux_android_setcontext' "$input"
printf '%s\n' 'Android 16 Zygote system_server context gate and stock failure contracts passed'
