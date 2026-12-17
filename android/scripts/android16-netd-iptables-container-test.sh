#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0026-netd-handle-absent-legacy-filter-providers.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/netd.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <initializer_list>
#include <linux/magic.h>
#include <sys/vfs.h>
#include <unistd.h>

static const char* marker;
static int enforce_error, selinux, sysfs_error, ipv4_error, ipv6_error;
static long sysfs_type;
static unsigned module_reads;

static const char* mock_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}

static int mock_access(const char* path, int mode) {
    assert(mode == F_OK);
    if (strcmp(path, "/sys/fs/selinux/enforce") == 0) {
        errno = enforce_error;
    } else {
        ++module_reads;
        if (strcmp(path, "/sys/module/iptable_filter") == 0) {
            errno = ipv4_error;
        } else {
            assert(strcmp(path, "/sys/module/ip6table_filter") == 0);
            errno = ipv6_error;
        }
    }
    return errno ? -1 : 0;
}

static int mock_statfs(const char* path, struct statfs* details) {
    assert(strcmp(path, "/sys/module") == 0);
    errno = sysfs_error;
    details->f_type = sysfs_type;
    return errno ? -1 : 0;
}

static int is_selinux_enabled() {
    return selinux;
}

#define getenv mock_getenv
#define access mock_access
#define statfs(path, details) mock_statfs(path, details)
CPP
awk '
  /^\+bool RoydLegacyFilterProvidersAbsent\(\) \{/ { capture = 1 }
  capture { print substr($0, 2) }
  capture && /^\+\}$/ { exit }
' "$input" >>"$tmp/netd.cpp"
cat >>"$tmp/netd.cpp" <<'CPP'
int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "})
    for (const int enforcement : {0, ENOENT, EACCES, ENOTDIR, EIO})
    for (const int enabled : {-1, 0, 1})
    for (const int filesystem_error : {0, ENOENT, EACCES})
    for (const long filesystem_type : {long(SYSFS_MAGIC), long(TMPFS_MAGIC)})
    for (const int v4 : {0, ENOENT, EACCES, EIO})
    for (const int v6 : {0, ENOENT, EACCES, EIO}) {
        marker = value;
        enforce_error = enforcement;
        selinux = enabled;
        sysfs_error = filesystem_error;
        sysfs_type = filesystem_type;
        ipv4_error = v4;
        ipv6_error = v6;
        module_reads = 0;
        const bool probe_providers = value && strcmp(value, "1") == 0 &&
                enforcement == ENOENT && enabled == 0 && filesystem_error == 0 &&
                filesystem_type == SYSFS_MAGIC;
        const bool both_absent = probe_providers && v4 == ENOENT && v6 == ENOENT;
        assert(RoydLegacyFilterProvidersAbsent() == both_absent);
        assert(module_reads == (probe_providers ? (v4 == ENOENT ? 2 : 1) : 0));
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/netd.cpp" -o "$tmp/netd"
"$tmp/netd"

grep -Fq '    initIptablesRules();' "$input"
grep -Fq '} else if (int ret = bandwidthCtrl.enableBandwidthControl()) {' "$input"
grep -Fq '        exit(1);' "$input"
grep -Fq 'RouteController::Init(NetworkController::LOCAL_NET_ID)' "$input"
! grep -Eq '^-[^-].*(exit\(|RouteController::Init|XfrmController::Init|initIptablesRules)' "$input"
printf '%s\n' 'Android 16 netd legacy filter provider gate and fatal stock failure contracts passed'

tether_patch="$root/android/patches/android-16.0.0_r4/0033-netd-skip-unused-legacy-tether-counters.patch"
cat >"$tmp/tether.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <initializer_list>
#include <string>
#include <vector>

enum IptablesTarget { V4, V6 };
static constexpr char GET_TETHER_STATS_COMMAND[] = "tether stats";
static bool providersAbsent;
static unsigned providerProbes, restores, parses;
static int queryError[2], parseError[2];

static bool RoydLegacyFilterProvidersAbsent() {
    ++providerProbes;
    return providersAbsent;
}

template <typename T> struct StatusOr {
    StatusOr(T result) : data(result), error(0) {}
    StatusOr(int status) : error(status) {}
    T data;
    int error;
};

static int statusFromErrno(int error, const std::string&) { return error; }
template <typename... Args>
static std::string StringPrintf(const char*, Args...) { return {}; }

class TetherController {
  public:
    using TetherStatsList = std::vector<int>;
    StatusOr<TetherStatsList> getTetherStats();
    std::vector<int> mFwdIfaces, mForwardingRequests, mInterfaces, mDnsForwarders;
    int mDaemonPid = 0, mDnsNetId = 0;

  private:
    int iptablesRestoreFunction(IptablesTarget target, const char* command, std::string* output) {
        assert(command == GET_TETHER_STATS_COMMAND);
        assert(target == restores++);
        *output = std::to_string(target);
        return queryError[target];
    }
    int addForwardChainStats(TetherStatsList& stats, const std::string& data, std::string&) {
        const unsigned target = std::stoul(data);
        assert(target == parses++);
        stats.push_back(target);
        return parseError[target];
    }
};
CPP
awk '
  /^ StatusOr<TetherController::TetherStatsList> TetherController::getTetherStats\(\)/ { capture = 1 }
  capture && !/^-/ { print substr($0, 2) }
  capture && /^ }/ { exit }
' "$tether_patch" >>"$tmp/tether.cpp"
cat >>"$tmp/tether.cpp" <<'CPP'
int main() {
    for (unsigned state = 0; state < 64; ++state)
    for (const bool absent : {false, true})
    for (const int failure : {-1, 0, 1, 2, 3}) {
        TetherController controller;
        if (state & 1) controller.mFwdIfaces.push_back(1);
        if (state & 2) controller.mForwardingRequests.push_back(1);
        if (state & 4) controller.mInterfaces.push_back(1);
        if (state & 8) controller.mDaemonPid = 1;
        if (state & 16) controller.mDnsNetId = 1;
        if (state & 32) controller.mDnsForwarders.push_back(1);
        providersAbsent = absent;
        providerProbes = restores = parses = 0;
        queryError[0] = failure == 0 ? -EPERM : 0;
        queryError[1] = failure == 1 ? -EPERM : 0;
        parseError[0] = failure == 2 ? -EINVAL : 0;
        parseError[1] = failure == 3 ? -EINVAL : 0;

        const auto result = controller.getTetherStats();
        assert(providerProbes == (state == 0));
        if (state == 0 && absent) {
            assert(result.error == 0 && result.data.empty() && restores == 0 && parses == 0);
        } else {
            assert(restores == (failure == 0 || failure == 2 ? 1 : 2));
            assert(parses == (failure == 0 ? 0 : failure == 1 || failure == 2 ? 1 : 2));
            const int error = failure < 0 ? 0 : failure < 2 ? EPERM : EINVAL;
            assert(result.error == error);
            if (error == 0) assert(result.data.size() == 2);
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/tether.cpp" -o "$tmp/tether"
"$tmp/tether"
printf '%s\n' 'Android 16 idle tether counters, active requests and stock errors passed'
