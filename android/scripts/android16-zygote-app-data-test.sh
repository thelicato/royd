#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0029-zygote-preserve-app-data-isolation-without-labels.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/zygote.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <functional>
#include <initializer_list>

using fail_fn_t = const std::function<void(const char*)>&;
static bool gated;
static int read_error, context_reads, gate_calls;
static char label[] = "u:object_r:system_userdir_file:s0";

bool IsRoydContainerWithoutSelinux() {
    ++gate_calls;
    return gated;
}

int getfilecon(const char* path, char** result) {
    assert(strcmp(path, "/data/user") == 0);
    ++context_reads;
    *result = read_error ? nullptr : label;
    errno = read_error;
    return read_error ? -1 : int(sizeof(label));
}

#define CREATE_ERROR(format, path, message) (message)
CPP
awk '
  /^\+static char\* readAppDataDirectoryContext\(/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/zygote.cpp"
cat >>"$tmp/zygote.cpp" <<'CPP'
int main() {
    for (bool container : {false, true}) {
        gated = container;
        for (int error : {0, ENODATA, ENOENT, EOPNOTSUPP, EPERM, EACCES, EIO}) {
            read_error = error;
            context_reads = gate_calls = 0;
            int failures = 0;
            const char* actual_context = readAppDataDirectoryContext("/data/user",
                [&](const char* diagnostic) {
                    ++failures;
                    assert(strcmp(diagnostic, strerror(error)) == 0 && errno == error);
                });
            assert(actual_context == (error ? nullptr : label));
            assert(failures == int(error != 0 && !(container && error == ENODATA)));
            assert(context_reads == 1 && gate_calls == int(error == ENODATA));
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/zygote.cpp" -o "$tmp/zygote"
"$tmp/zygote"

[ "$(grep -c '^+.*= readAppDataDirectoryContext(' "$input")" -eq 5 ]
[ "$(grep -c '^+  if (context == nullptr) return;' "$input")" -eq 2 ]
! grep -Eq '^-[^-].*(MountAppDataTmpFs|createAndMountAppData|PrepareDir|selinux_android_setcontext|setfilecon\()' "$input"
printf '%s\n' 'Android 16 Zygote label lookup, preserved mount isolation and stock error contracts passed'
