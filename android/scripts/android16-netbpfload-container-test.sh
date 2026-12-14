#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0002-netbpfload-respect-shared-kernel-bpf-state.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

test "$(grep -c '^diff --git ' "$patch")" -eq 1
grep -Fq '+++ b/packages/modules/Connectivity/bpf/loader/NetBpfLoad.cpp' "$patch"
awk '/^@@ / { hunk = 1; next } hunk && /^[ +]/ { print substr($0, 2) }' "$patch" >"$tmp/postimage"

cat >"$tmp/loader.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string_view>
#include <unistd.h>

static const char* marker;
static int access_result, access_error, probes;
static int failed_write, writes, directories, errors, warnings, notices;
static bool supported_kernel;
struct IdResult {
    uint32_t id;
    int error;
};
static IdResult program, map;
static int program_queries, map_queries;

static const char* mockGetenv(const char* name) {
    assert(strcmp(name, "ROYD_CONTAINER") == 0);
    return marker;
}

static int mockAccess(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    ++probes;
    errno = access_error;
    return access_result;
}

static bool writeFile(const char* path, const char* value) {
    const std::string_view requested(path);
    constexpr std::string_view unprivileged = "/proc/sys/kernel/unprivileged_bpf_disabled";
    assert(requested == unprivileged || requested == "/proc/sys/net/core/bpf_jit_enable" ||
           requested == "/proc/sys/net/core/bpf_jit_kallsyms");
    assert(value == (requested == unprivileged ? std::string_view("0\n") : "1\n"));
    return ++writes != failed_write;
}

static bool isAtLeastKernelVersion(int major, int minor) {
    assert(major == 5 && minor == 13);
    return supported_kernel;
}

static bool createDir(const char* path) {
    assert(std::string_view(path).starts_with("/sys/fs/bpf/"));
    ++directories;
    return true;
}

static uint32_t bpfGetNextProgId(uint32_t start) {
    assert(start == 0 && errno == 0);
    ++program_queries;
    errno = program.error;
    return program.id;
}

static uint32_t bpfGetNextMapId(uint32_t start) {
    assert(start == 0 && errno == 0);
    ++map_queries;
    errno = map.error;
    return map.id;
}

#define getenv mockGetenv
#define access mockAccess
#define ALOGE(...) (++errors)
#define ALOGW(...) (++warnings)
#define ALOGI(...) (++notices)
CPP
sed -n '/^static bool isRoydContainerWithoutSelinux()/,/^static int doLoad(/p' "$tmp/postimage" |
  sed '$d' >>"$tmp/loader.cpp"
printf '\nstatic int run(bool runningAsRoot, bool isAtLeastU, bool isAtLeastT) {\n' >>"$tmp/loader.cpp"
sed -n '/^    const bool containerWithoutSelinux = /,/^    } else if (isAtLeastKernelVersion(4, 14))/p' "$tmp/postimage" |
  sed '$d' >>"$tmp/loader.cpp"
cat >>"$tmp/loader.cpp" <<'CPP'
    }
    return 0;
}

static void reset() {
    probes = writes = directories = errors = warnings = notices = 0;
    program_queries = map_queries = failed_write = 0;
    supported_kernel = true;
    program = map = {0, ENOENT};
    access_result = -1;
    access_error = ENOENT;
}

int main() {
    constexpr const char* markers[] = {nullptr, "", "0", "01", "1", "1x"};
    constexpr int access_errors[] = {0, ENOENT, EACCES, ENOTDIR, EIO};
    constexpr IdResult ids[] = {
        {0, ENOENT}, {42, 0}, {0, EPERM}, {0, EINVAL}, {0, EIO}, {0, 0}, {42, ENOENT},
    };
    int cases = 0;
    for (const char* value : markers) {
        const bool explicit_container = value != nullptr && strcmp(value, "1") == 0;
        marker = value;
        for (const int error : access_errors) {
            const bool gated = explicit_container && error == ENOENT;
            for (const IdResult prog : ids) {
                for (const IdResult next_map : ids) {
                    reset();
                    access_result = error == 0 ? 0 : -1;
                    access_error = error == 0 ? ENOENT : error;
                    program = prog;
                    map = next_map;
                    const auto valid = [gated](IdResult entry) {
                        return (entry.id == 0 && entry.error == ENOENT) ||
                               (gated && entry.id != 0 && entry.error == 0);
                    };
                    const int expected = !valid(prog) ? 32 : !valid(next_map) ? 33 : 0;
                    assert(run(true, true, true) == expected);
                    assert(probes == explicit_container && writes == (gated ? 0 : 3));
                    assert(directories == 6 && warnings == gated);
                    assert(errors == (expected != 0));
                    assert(program_queries == 1 && map_queries == (expected != 32));
                    assert(notices == (gated && !expected && (prog.id || next_map.id)));
                    ++cases;
                }
            }
        }
    }

    marker = nullptr;
    for (const bool modern_kernel : {false, true}) {
        for (int failure = 1; failure <= 3; ++failure) {
            reset();
            supported_kernel = modern_kernel;
            failed_write = failure;
            const bool fatal = failure != 1 || modern_kernel;
            assert(run(true, true, true) == (fatal ? 22 + failure : 0));
            assert(writes == (fatal ? failure : 3));
            assert(program_queries == !fatal);
            ++cases;
        }
    }
    reset();
    assert(run(false, true, true) == 0);
    assert(writes == 2 && !program_queries && !map_queries);
    printf("Android 16 NetBpfLoad passed %d mocked gate and failure cases\n", cases + 1);
}
CPP

"${CXX:-c++}" -std=c++20 -Wall -Wextra -Werror "$tmp/loader.cpp" -o "$tmp/loader"
"$tmp/loader"
