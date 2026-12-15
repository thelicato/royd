#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0010-memory-keep-container-pressure-handling-local.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/memory.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <unistd.h>

static int selinuxProbes, legacyProbes, listeners, errors, fallbacks;
static const char* const INKERNEL_MINFREE_PATH = "/sys/module/lowmemorykiller/parameters/minfree";
static int testAccess(const char* path, int mode) {
    if (std::string(path) == INKERNEL_MINFREE_PATH) {
        assert(mode == W_OK);
        ++legacyProbes;
        return std::atoi(std::getenv("MOCK_LEGACY_ACCESS"));
    }
    assert(std::string(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++selinuxProbes;
    const int error = std::atoi(std::getenv("MOCK_SELINUX_ERRNO"));
    errno = error == 0 ? ENOENT : error;
    return error == 0 ? 0 : -1;
}

enum class MemEventClient { AMS };
struct MemEventListener {
    explicit MemEventListener(MemEventClient client) {
        assert(client == MemEventClient::AMS);
        ++listeners;
    }
    bool ok() const { return true; }
};
using jboolean = bool;
using jclass = void*;
struct JNIEnv {};
static void jniThrowRuntimeException(JNIEnv*, const char* message) {
    assert(std::string(message) == "Host-global OOM tracing is unavailable in royd containers");
    ++errors;
}

#define access testAccess
CPP
awk '
  /^\+static std::unique_ptr<MemEventListener> createMemEventListener/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  /^\+static jboolean android_server_am_OomConnection_isHostOomTracingDisabled/ { status = 1 }
  status && /^\+}/ { exit }
' "$input" >>"$tmp/memory.cpp"
printf 'static void* waitOom(JNIEnv* env) {\n' >>"$tmp/memory.cpp"
awk '
  /^\+    if \(!sMemEventListener\)/ { copy = 1 }
  copy && /^[+ ]/ { print substr($0, 2) }
  copy && /^     if \(!memevent_listener.ok\(\)\)/ { exit }
' "$input" >>"$tmp/memory.cpp"
cat >>"$tmp/memory.cpp" <<'CPP'
        std::abort();
    }
    return &memevent_listener;
}
static void logFallback(const char* text) {
    assert(std::string(text) == "ROYD: using vmstat fallback without host-global memory-event tracing");
    ++fallbacks;
}
#define ALOGI logFallback
CPP
awk '
  /^\+static bool isRoydContainerWithoutSelinux/ { copy = 1 }
  copy && /^[+ ]/ { print substr($0, 2) }
  copy && /^\+    }/ { exit }
' "$input" >>"$tmp/memory.cpp"
cat >>"$tmp/memory.cpp" <<'CPP'
    return true;  // Placeholder for the stock listener and event registration.
}
static bool legacyModuleAvailable() {
    bool has_inkernel_module;
CPP
awk '/^\+    has_inkernel_module =/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^     use_inkernel_interface/ { exit }
' "$input" >>"$tmp/memory.cpp"
cat >>"$tmp/memory.cpp" <<'CPP'
    return has_inkernel_module;
}
int main() {
    const char* container = std::getenv("ROYD_CONTAINER");
    const bool marked = container && std::string(container) == "1";
    const bool skip = marked && std::atoi(std::getenv("MOCK_SELINUX_ERRNO")) == ENOENT;
    const bool legacy = std::atoi(std::getenv("MOCK_LEGACY_ACCESS")) == 0;
    assert(selinuxProbes == marked && listeners == !skip);
    assert(android_server_am_OomConnection_isHostOomTracingDisabled(nullptr, nullptr) == skip);
    assert((waitOom(nullptr) == nullptr) == skip && errors == skip && listeners == !skip);
    assert(init_memevent_listener_monitoring() == !skip && fallbacks == skip);
    assert(legacyModuleAvailable() == (legacy && !skip));
    assert(legacyProbes == !skip && selinuxProbes == 3 * marked);
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/memory.cpp" -o "$tmp/memory"
for marker in '' 0 true 01 1; do
  for error in 0 2 5 13 20; do
    for legacy in 0 -1; do
      ROYD_CONTAINER="$marker" MOCK_SELINUX_ERRNO="$error" MOCK_LEGACY_ACCESS="$legacy" "$tmp/memory"
    done
  done
done
env -u ROYD_CONTAINER MOCK_SELINUX_ERRNO=2 MOCK_LEGACY_ACCESS=0 "$tmp/memory"

# Check that the Java thread observes the actual native policy before starting.
sed -n '/^diff --git.*OomConnection.java/,/^diff --git.*OomConnection.cpp/p' "$input" |
  sed -n '/^[+ ].*if (isHostOomTracingDisabled()) {/,/^ .*mOomConnectionThread.start();/p' |
  cut -c2- >"$tmp/start"
test "$(tail -1 "$tmp/start")" = '        mOomConnectionThread.start();'
grep -Fq '{"isHostOomTracingDisabled", "()Z",' "$input"
if [ -n "${ROYD_TEST_JAVA_HOME:-}" ]; then
  cat >"$tmp/OomGate.java" <<'JAVA'
class OomGate {
    static final String TAG = "OomConnection";
    static boolean disabled;
    static int starts, logs;
    static boolean isHostOomTracingDisabled() { return disabled; }
    static class Slog {
        static void i(String tag, String message) {
            if (!TAG.equals(tag) || !message.contains("host-global OOM")) throw new AssertionError();
            logs++;
        }
    }
    static class Listener { void start() { starts++; } }
    final Listener mOomConnectionThread = new Listener();
    OomGate() {
JAVA
  cat "$tmp/start" >>"$tmp/OomGate.java"
  cat >>"$tmp/OomGate.java" <<'JAVA'
    }
    public static void main(String[] args) {
        disabled = true;
        new OomGate();
        if (starts != 0 || logs != 1) throw new AssertionError();
        disabled = false;
        new OomGate();
        if (starts != 1 || logs != 1) throw new AssertionError();
    }
}
JAVA
  "$ROYD_TEST_JAVA_HOME/bin/javac" -d "$tmp" "$tmp/OomGate.java"
  "$ROYD_TEST_JAVA_HOME/bin/java" -cp "$tmp" OomGate
fi
printf '%s\n' 'Android 16 OOM, reclaim and legacy low-memory-killer isolation contracts passed'
