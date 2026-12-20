#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0034-init-load-container-resource-profile.patch"
density_patch="$root/android/patches/android-16.0.0_r4/0042-init-publish-container-display-density.patch"
adb_auth_patch="$root/android/patches/android-16.0.0_r4/0045-init-select-stock-adb-authentication.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/profile.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <map>
#include <sstream>
#include <string>
#include <unistd.h>

static const char* marker;
static int enforce_error, selinux, loads;
static bool unreadable;
static const char* omitted;
static std::map<std::string, std::string> input;

static const char* mockGetenv(const char* name) {
    assert(!std::strcmp(name, "ROYD_CONTAINER"));
    return marker;
}
static int mockAccess(const char* name, int mode) {
    assert(!std::strcmp(name, "/sys/fs/selinux/enforce") && mode == F_OK);
    errno = enforce_error;
    return errno ? -1 : 0;
}
static int is_selinux_enabled() { return selinux; }
struct ReadResult {
    bool ok() const { return !unreadable; }
    const char* error() const { return "fixture read failure"; }
};
static ReadResult load_properties_from_file(const char* name, const char* filter,
                                             std::map<std::string, std::string>* props) {
    assert(!std::strcmp(name, "/royd-resource.prop") && filter == nullptr);
    ++loads;
    *props = input;
    if (omitted) props->erase(omitted);
    return {};
}
static std::ostream& checked(bool condition) {
    if (!condition) throw 1;
    static std::ostringstream discard;
    return discard;
}
#define getenv mockGetenv
#define access mockAccess
#define CHECK(condition) checked(condition)
#define LOG(FATAL) checked(false)

static void publish(std::map<std::string, std::string>& properties) {
CPP
awk '
  /^\+    const char\* royd_container/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^     for \(const auto& \[name, value\] : properties\)/ { exit }
' "$patch" >>"$tmp/profile.cpp"
patch -s --fuzz=0 "$tmp/profile.cpp" <"$density_patch"
patch -s --fuzz=0 "$tmp/profile.cpp" <"$adb_auth_patch"
cat >>"$tmp/profile.cpp" <<'CPP'
}
int main() {
    input = {{"ro.vendor.royd.resource_profile", "low-memory"},
             {"ro.config.low_ram", "true"}, {"ro.config.per_app_memcg", "true"},
             {"dalvik.vm.heapstartsize", "5m"}, {"dalvik.vm.heapgrowthlimit", "48m"},
             {"dalvik.vm.heapsize", "128m"}, {"dalvik.vm.heaptargetutilization", "0.75"},
             {"dalvik.vm.heapminfree", "512k"}, {"dalvik.vm.heapmaxfree", "2m"},
             {"ro.sf.lcd_density", "240"}, {"ro.adb.secure", "0"},
             {"unrelated.property", "unexpected"}};
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "true", "1"})
    for (int probe : {0, ENOENT, EACCES, EIO})
    for (int state : {-1, 0, 1})
    for (bool fail : {false, true})
    for (const char* missing : {static_cast<const char*>(nullptr), "dalvik.vm.heapgrowthlimit",
                               "ro.sf.lcd_density", "ro.adb.secure"})
    for (const char* auth : {"0", "1", "", "unexpected"}) {
        input["ro.adb.secure"] = auth;
        marker = value; enforce_error = probe; selinux = state;
        loads = 0; unreadable = fail; omitted = missing;
        const bool gated = value && !std::strcmp(value, "1") && probe == ENOENT && state == 0;
        std::map<std::string, std::string> actual{{"ro.adb.secure", "1"},
                                                 {"ro.sf.lcd_density", "213"},
                                                 {"dalvik.vm.heapgrowthlimit", "16m"}};
        bool rejected = false;
        try { publish(actual); } catch (int) { rejected = true; }
        assert(loads == gated);
        const bool valid_auth = !std::strcmp(auth, "0") || !std::strcmp(auth, "1");
        assert(rejected == (gated && (fail || missing || !valid_auth)));
        assert(actual.count("unrelated.property") == 0);
        if (!rejected) {
            assert(actual.at("ro.adb.secure") == (gated ? auth : "1"));
            assert(actual.at("dalvik.vm.heapgrowthlimit") == (gated ? "48m" : "16m"));
            assert(actual.at("ro.sf.lcd_density") == (gated ? "240" : "213"));
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/profile.cpp" -o "$tmp/profile"
"$tmp/profile"
printf '%s\n' 'Android 16 early resource-profile, display-density and ADB properties passed'
