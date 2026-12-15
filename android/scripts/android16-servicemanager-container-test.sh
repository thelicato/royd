#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0015-servicemanager-handle-unavailable-binder-labels.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/context.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <memory>
#include <unistd.h>

static const char* marker;
static int probe_error, selinux, probes, queries;
static bool request_sid;
static unsigned int flags;
static const char* mockGetenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}
static int mockAccess(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    ++probes;
    errno = probe_error == 0 ? ENOENT : probe_error;
    return probe_error == 0 ? 0 : -1;
}
static int is_selinux_enabled() { ++queries; return selinux; }
#define getenv mockGetenv
#define access mockAccess
using __u32 = unsigned int;
constexpr unsigned int FLAT_BINDER_FLAG_TXN_SECURITY_CTX = 4096;
struct Access {
    bool usesSelinux() const { return !mSkipSelinux; }
    bool mSkipSelinux;
};
struct ProcessState {
    bool becomeContextManager();
    bool becomeContextManager(bool requestSecurityContext);
};
CPP
awk '/^\+static bool IsRoydSelinuxUnavailable/ { copy = 1 }
     copy && /^\+/ { print substr($0, 2) }
     copy && /^\+}/ { exit }' "$input" >>"$tmp/context.cpp"
awk '/^ bool ProcessState::becomeContextManager\(\)/ { copy = 1 }
     copy && /std::unique_lock/ { next }
     copy && /^     flat_binder_object/ { print "    struct { unsigned int flags; } obj {"; next }
     copy && /^[+ ]/ { print substr($0, 2) }
     copy && /^     };/ { exit }' "$input" >>"$tmp/context.cpp"
cat >>"$tmp/context.cpp" <<'CPP'
    flags = obj.flags;
    return true;
}
int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        marker = value;
        const bool marked = marker && !strcmp(marker, "1");
        for (const int error : {0, ENOENT, EACCES, EPERM, EIO, ENOTDIR}) {
            probe_error = error;
            for (const int status : {-1, 0, 1}) {
                selinux = status;
                probes = queries = 0;
                const bool missing = marked && error == ENOENT;
                const bool gate = missing && status == 0;
                Access access{IsRoydSelinuxUnavailable()};
                assert(access.mSkipSelinux == gate && probes == marked && queries == missing);
                ProcessState ps;
                assert(ps.becomeContextManager() && flags == FLAT_BINDER_FLAG_TXN_SECURITY_CTX);
                request_sid = access.usesSelinux();
                assert(ps.becomeContextManager(request_sid));
                assert(request_sid == !gate && flags == (gate ? 0 : FLAT_BINDER_FLAG_TXN_SECURITY_CTX));
            }
        }
    }
}
CPP
grep -Fq '+    mSkipSelinux = IsRoydSelinuxUnavailable();' "$input"
grep -Fq '.uid = ipc->getCallingUid(),' "$input"
grep -Fq '+    manager->setRequestingSid(requestSecurityContext);' "$input"
grep -Fq '+    if (!ps->becomeContextManager(requestSecurityContext)) {' "$input"
! grep -Eq '^diff --git.*ServiceManager\.(cpp|h)' "$input"
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/context.cpp" -o "$tmp/context"
"$tmp/context"
printf '%s\n' 'Android 16 service-manager label gate and Binder context-manager ABI contracts passed'
