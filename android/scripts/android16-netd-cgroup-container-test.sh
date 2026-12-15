#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0022-connectivity-use-private-container-bpf-cgroup.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/bpf.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <string>
#include <unistd.h>

static const char* marker;
static int probe_error, probes;
static const char* domain, *membership;
static bool read_domain, read_membership;
static const char* test_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}
static int test_access(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    ++probes;
    errno = probe_error;
    return probe_error ? -1 : 0;
}
namespace base {
static bool ReadFileToString(const char* path, std::string* out) {
    if (strcmp(path, "/sys/fs/cgroup/cgroup.type") == 0) {
        if (!read_domain) return false;
        *out = domain;
        return true;
    }
    assert(strcmp(path, "/proc/1/cgroup") == 0);
    if (!read_membership) return false;
    *out = membership;
    return true;
}
}
struct Status {
    const char* error;
    explicit Status(const char* message) : error(message) {}
};
namespace netdutils::status {
static const Status ok(nullptr);
}
#define getenv test_getenv
#define access test_access
CPP
awk '
  /^\+static bool isRoydContainerWithoutSelinux/ { copy = 1 }
  /^ static Status initPrograms/ { exit }
  copy && /^\+/ { print substr($0, 2) }
' "$input" >>"$tmp/bpf.cpp"
cat >>"$tmp/bpf.cpp" <<'CPP'
int main() {
    const char* markers[] = {nullptr, "", "0", "01", "1", "1 "};
    for (const char* value : markers) {
        marker = value;
        const bool marked = value && strcmp(value, "1") == 0;
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            probe_error = error;
            errno = EBUSY;
            probes = 0;
            assert(isRoydContainerWithoutSelinux() == (marked && error == ENOENT));
            assert(errno == EBUSY && probes == int(marked));
        }
    }

    const char* paths[] = {"/sys/fs/cgroup", "/sys/fs/cgroup/royd", "/sys/fs/cgroup/royd/",
                           "/sys/fs/cgroup/royd-other", "/dev/cg2_bpf"};
    const char* domain_types[] = {"domain\n", "threaded\n", "domain invalid\n"};
    const char* groups[] = {"0::/royd/init\n", "0::/\n", "0::/system.slice/royd/init\n"};
    for (const char* path : paths) {
        for (const char* type : domain_types) {
            domain = type;
            for (const char* group : groups) {
                membership = group;
                for (bool root_readable : {false, true}) {
                    read_domain = root_readable;
                    for (bool init_readable : {false, true}) {
                        read_membership = init_readable;
                        const bool private_domain =
                                root_readable && init_readable &&
                                strcmp(path, "/sys/fs/cgroup/royd") == 0 &&
                                strcmp(type, "domain\n") == 0 &&
                                strcmp(group, "0::/royd/init\n") == 0;
                        assert((checkRoydBpfCgroup(path).error == nullptr) == private_domain);
                    }
                }
            }
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/bpf.cpp" -o "$tmp/bpf"
"$tmp/bpf"

# Keep the gate before device access and preserve every stock attachment and query.
awk '
  /^\+        RETURN_IF_NOT_OK\(checkRoydBpfCgroup\(cg2_path\)\);$/ { checked = 1 }
  /^\+    unique_fd cg_fd\(open\(cg2_path, open_flags \| \(royd \? O_NOFOLLOW : 0\)\)\);$/ {
    if (!checked) exit 1
    opened = 1
  }
  /^-[^-].*(attachProgramToCgroup|queryProgram|checkProgramAccessible)/ { exit 1 }
  END { if (!checked || !opened) exit 1 }
' "$input"
printf '%s\n' 'Android 16 netd BPF target, private cgroup and SELinux gate contracts passed'
