#!/usr/bin/env python3
"""Exercise the Android 16 VMAP stack check and accounting decisions."""

import os
from pathlib import Path
import re
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
patch = root / (
    "android/patches/android-16.0.0_r4/"
    "0032-debug-handle-unavailable-kernel-stack-config.patch"
)
diff = patch.read_text()
added = [line[1:] for line in diff.splitlines()
         if line.startswith("+") and not line.startswith("+++")]
assert added.count("        if (Debug.shouldAccountKernelStackSeparately()) {") == 2
assert "    public static native boolean shouldAccountKernelStackSeparately();" in added
native = diff.split("+++ b/frameworks/base/core/jni/android_os_Debug.cpp\n", 1)[1]
right_side = "\n".join(line[1:] if line else "" for line in native.splitlines()
                       if not line.startswith(("-", "@@")))
functions = re.search(
    r"enum class VmapStackState .*?"
    r"static jboolean android_os_Debug_shouldAccountKernelStackSeparately\(.*?\n\}",
    right_side, re.S,
).group()
fixture = r'''
#include <cassert>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <map>
#include <sstream>
#include <string>

using status_t = int;
using JNIEnv = void;
using jobject = void*;
using jboolean = bool;
constexpr int OK = 0;
static const char* marker;
static int load_result, selinux_error, config_error, selinux_state, loads, notices;
static std::string vmap;
struct MockStat {};
static int statProbe(const char* path, MockStat*) {
    if (!std::strcmp(path, "/sys/fs/selinux/enforce")) {
        errno = selinux_error;
    } else {
        assert(!std::strcmp(path, "/proc/config.gz"));
        errno = config_error;
    }
    return errno ? -1 : 0;
}
static const char* markerProbe(const char* name) {
    assert(!std::strcmp(name, "ROYD_CONTAINER"));
    return marker;
}
static int is_selinux_enabled() { return selinux_state; }
static std::ostream& checked(bool condition) {
    if (!condition) throw 1;
    static std::ostringstream discarded;
    return discarded;
}
namespace android::kernelconfigs {
status_t LoadKernelConfigs(std::map<std::string, std::string>* configs) {
    ++loads;
    if (vmap != "absent") configs->emplace("CONFIG_VMAP_STACK", vmap);
    return load_result;
}
}
#define CHECK(condition) checked(condition)
#define ALOGW(...) (++notices)
#define stat MockStat
#define getenv markerProbe
'''
fixture += functions.replace("stat(", "statProbe(") + "\n"
fixture += r'''
int main(int argc, char** argv) {
    assert(argc == 8);
    marker = std::strcmp(argv[1], "absent") ? argv[1] : nullptr;
    load_result = std::stoi(argv[2]);
    config_error = std::stoi(argv[3]);
    selinux_error = std::stoi(argv[4]);
    selinux_state = std::stoi(argv[5]);
    vmap = argv[6];
    const std::string expected = argv[7];
    try {
        bool separate = android_os_Debug_shouldAccountKernelStackSeparately(nullptr, nullptr);
        bool enabled = android_os_Debug_isVmapStack(nullptr, nullptr);
        assert(expected != "fatal");
        assert(separate == (expected == "unset"));
        assert(enabled == (expected == "set"));
        assert(notices == (expected == "unavailable"));
        assert(loads == 1);
    } catch (int) {
        assert(expected == "fatal");
        assert(notices == 0 && loads == 1);
    }
}
'''
with tempfile.TemporaryDirectory() as tmp:
    source, binary = Path(tmp) / "vmap.cpp", Path(tmp) / "vmap"
    source.write_text(fixture)
    subprocess.run([os.environ.get("CXX", "c++"), "-std=c++17", "-Wall", "-Wextra",
                    "-Werror", str(source), "-o", str(binary)], check=True)
    for marker in ("absent", "0", "true", "1"):
        for result in (0, -2, -13, -5):
            for config_error in (0, 2, 13):
                for selinux_error in (0, 2, 13):
                    for selinux in (-1, 0, 1):
                        for vmap in ("absent", "y", "n"):
                            if result == 0:
                                expected = "set" if vmap == "y" else "unset"
                            elif (marker, result, config_error, selinux_error, selinux) == (
                                    "1", -2, 2, 2, 0):
                                expected = "unavailable"
                            else:
                                expected = "fatal"
                            args = (marker, result, config_error, selinux_error, selinux, vmap,
                                    expected)
                            subprocess.run([str(binary), *map(str, args)], check=True)

print("Android 16 VMAP stack gate, unknown accounting and stock error controls passed")
