#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0014-init-start-services-without-unavailable-selinux-labels.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/init.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <string>
#include <unistd.h>

static const char* marker;
static int accessError, enabled, probes, statusQueries, sockets, labels, resets;
static bool labelFails;
static const char* testGetenv(const char* key) {
    assert(std::string(key) == "ROYD_CONTAINER");
    return marker;
}
static int testAccess(const char* path, int mode) {
    assert(std::string(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++probes;
    errno = accessError == 0 ? ENOENT : accessError;
    return accessError == 0 ? 0 : -1;
}
static int is_selinux_enabled() {
    ++statusQueries;
    errno = EIO;
    return enabled;
}
static int setsockcreatecon(const char* context) {
    if (!context) { ++resets; return 0; }
    assert(std::string(context) == "socket context");
    ++labels;
    return labelFails ? -1 : 0;
}
#define getenv testGetenv
#define access testAccess
CPP
awk '
  /^\+bool IsRoydSelinuxUnavailable\(\) \{/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^\+}/ { exit }
' "$input" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
static bool createSocket(const std::string& socketcon) {
CPP
sed -n 's/^+\(    const bool label_socket =.*\)/\1/p; s/^+\(    if (label_socket) {\)/\1/p' "$input" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
        if (setsockcreatecon(socketcon.c_str()) == -1) return false;
    }
    ++sockets;
CPP
sed -n 's/^+\(    if (label_socket) setsockcreatecon(nullptr);\)/\1/p' "$input" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
    return true;
}
int main() {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        marker = value;
        const bool marked = marker && std::string(marker) == "1";
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            accessError = error;
            for (const int status : {-1, 0, 1}) {
                enabled = status;
                probes = statusQueries = 0;
                const bool gated = marked && error == ENOENT && status == 0;
                errno = EBUSY;
                assert(IsRoydSelinuxUnavailable() == gated && errno == EBUSY);
                assert(probes == marked && statusQueries == (marked && error == ENOENT));
                for (const auto* label : {"", "socket context"}) {
                    for (const bool fault : {false, true}) {
                        labelFails = fault;
                        sockets = labels = resets = 0;
                        const bool shouldLabel = !gated && *label != '\0';
                        const bool success = !shouldLabel || !fault;
                        assert(createSocket(label) == success);
                        assert(sockets == success && labels == shouldLabel);
                        assert(resets == (shouldLabel && success));
                    }
                }
            }
        }
    }
}
CPP
grep -Fq '+    if (!seclabel_.empty() && !IsRoydSelinuxUnavailable()) {' "$input"
test "$(grep -Fc '+    if (IsRoydSelinuxUnavailable()) {' "$input")" -eq 2
grep -Fq 'auto result = ComputeContextFromExecutable(args_[0]);' "$input" ||
  grep -Fq '+    } else if (!seclabel_.empty()) {' "$input"
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/init.cpp" -o "$tmp/init"
"$tmp/init"
printf '%s\n' 'Android 16 init service label gate and stock socket label contracts passed'
