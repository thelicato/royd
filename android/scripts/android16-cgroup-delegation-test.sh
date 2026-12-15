#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0016-libprocessgroup-delegate-container-memory-subtree.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/delegation.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <chrono>
#include <cstdlib>
#include <cstring>
#include <sstream>
#include <string>
#include <string_view>
#include <vector>
#include <unistd.h>

static int probe_error, busy, error, sleeps;
static std::chrono::milliseconds elapsed;
static bool move_ok, owns_ok;
static std::string membership, type;
static std::ostringstream logs;
static std::vector<std::string> ops;
constexpr int AID_SYSTEM = 1000;
const char* mockGetenv(const char* key) { assert(!strcmp(key, "ROYD_CONTAINER")); return getenv(key); }
int mockAccess(const char* path, int mode) {
    assert(!strcmp(path, "/sys/fs/selinux/enforce") && mode == F_OK);
    errno = probe_error;
    return probe_error == 0 ? 0 : -1;
}
struct FakeClock { static auto now() { return elapsed; } };
static void fakeSleep(std::chrono::milliseconds delay) { elapsed += delay; ++sleeps; }
static bool Mkdir(const std::string& path, int, const std::string&, const std::string&) {
    ops.push_back("mkdir " + path);
    return true;
}
static int mockChown(const char* path, int uid, int gid) {
    assert(uid == AID_SYSTEM && gid == AID_SYSTEM);
    ops.push_back(std::string("chown ") + path);
    return owns_ok ? 0 : -1;
}
struct Controller { const char* path() const { return "/sys/fs/cgroup/royd"; } };
struct CgroupDescriptor { const Controller* controller() const { return &value; } Controller value; };
namespace android::base {
bool ReadFileToString(const std::string& path, std::string* out) {
    if (path == "/sys/fs/cgroup/cgroup.type") {
        *out = type;
        return !type.empty();
    }
    assert(path == "/proc/self/cgroup");
    *out = membership;
    return true;
}
bool WriteStringToFile(const std::string& value, const std::string& path) {
    ops.push_back(value + " " + path);
    if (value == "0") return move_ok;
    assert(value == "+memory");
    if (busy != 0) {
        if (busy > 0) --busy;
        errno = EBUSY;
        return false;
    }
    errno = error;
    return error == 0;
}
}
#define LOG(level) logs
#define PLOG(level) logs
#define access mockAccess
#define getenv mockGetenv
#define lchown mockChown
CPP
awk '/^\+inline constexpr std::string_view kRoydCgroupRoot/ { copy = 1 }
     copy && /^\+/ { print substr($0, 2) }
     copy && /^\+}/ { exit }' "$input" >>"$tmp/delegation.cpp"
awk '/^\+static bool EnableRoydMemory/ { copy = 1 }
     copy && /^\+#endif/ { exit }
     copy && /^\+/ { print substr($0, 2) }' "$input" |
  sed 's/std::chrono::steady_clock/FakeClock/g; s/std::this_thread::sleep_for/fakeSleep/g' >>"$tmp/delegation.cpp"
cat >>"$tmp/delegation.cpp" <<'CPP'
static void reset() {
    ops.clear();
    logs.str("");
    type = "domain\n";
    membership = "0::/\n";
    elapsed = std::chrono::milliseconds(0);
    error = busy = sleeps = 0;
    move_ok = owns_ok = true;
}
int main() {
    for (const char* marker : {"", "0", "01", "1", "true"}) {
        assert(setenv("ROYD_CONTAINER", marker, 1) == 0);
        for (const int failure : {0, ENOENT, EACCES, ENOTDIR, EIO}) {
            probe_error = failure;
            assert(IsRoydContainerCgroup(kRoydCgroupRoot) ==
                    (std::string(marker) == "1" && failure == ENOENT));
            assert(!IsRoydContainerCgroup("/sys/fs/cgroup"));
        }
    }
    const CgroupDescriptor descriptor;
    for (const std::string root_membership : {"0::/\n", "0::/royd/init\n"}) {
        reset(); membership = root_membership;
        assert(SetupRoydCgroup(descriptor));
        assert((ops == std::vector<std::string>{
            "mkdir /sys/fs/cgroup/royd",
            "mkdir /sys/fs/cgroup/royd/init",
            "0 /sys/fs/cgroup/royd/init/cgroup.procs",
            "+memory /sys/fs/cgroup/cgroup.subtree_control",
            "+memory /sys/fs/cgroup/royd/cgroup.subtree_control",
            "chown /sys/fs/cgroup/royd",
            "chown /sys/fs/cgroup/royd/cgroup.procs",
            "chown /sys/fs/cgroup/royd/cgroup.threads",
            "chown /sys/fs/cgroup/royd/cgroup.subtree_control"}));
    }
    reset(); type.clear(); assert(!SetupRoydCgroup(descriptor) && ops.empty());
    reset(); type = "threaded\n"; assert(!SetupRoydCgroup(descriptor) && ops.empty());
    reset(); membership = "0::/foreign\n"; assert(!SetupRoydCgroup(descriptor) && ops.empty());
    reset(); move_ok = false; assert(!SetupRoydCgroup(descriptor) && ops.size() == 3);
    reset(); owns_ok = false; assert(!SetupRoydCgroup(descriptor) && ops.size() == 6);
    reset(); busy = 2; assert(SetupRoydCgroup(descriptor) && sleeps == 2);
    reset(); error = EPERM; assert(!SetupRoydCgroup(descriptor) && sleeps == 0 && ops.size() == 4);
    reset(); busy = -1; assert(!SetupRoydCgroup(descriptor) && sleeps == 200);
    assert(elapsed == std::chrono::seconds(10) && ops.size() == 203);
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/delegation.cpp" -o "$tmp/delegation"
"$tmp/delegation"
mkdir "$tmp/build"
ROYD_ANDROID_VERSION=16 ROYD_GRAPHICS_ARCH=x86_64 "$root/android/scripts/install-royd.sh" "$tmp" standard >/dev/null
cmp "$root/android/versions/cgroups-16.json" "$tmp/vendor/royd/cgroups.json"
grep -Fq 'vendor/royd/cgroups.json:$(TARGET_COPY_OUT_VENDOR)/etc/cgroups.json' "$tmp/vendor/royd/version.mk"
printf '%s\n' 'Android 16 private cgroup delegation, retry and product configuration contracts passed'
