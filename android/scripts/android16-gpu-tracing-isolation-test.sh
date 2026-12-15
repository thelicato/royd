#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0011-gpuservice-keep-host-global-tracing-off.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

! grep -Eq '^[+-].*(mGpuStats|dumpGameDriverInfo|PermissionCache|join\(|stop\()' "$input"
cat >"$tmp/gpu.cpp" <<'CPP'
#include <atomic>
#include <cassert>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <string>
#include <thread>
#include <unistd.h>

static int probes;
static std::atomic<int> skipLogs;
static int testAccess(const char* path, int mode) {
    assert(std::string(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++probes;
    const int error = std::atoi(std::getenv("MOCK_SELINUX_ERRNO"));
    errno = error == 0 ? ENOENT : error;
    return error == 0 ? 0 : -1;
}
static void logSkip(const char* message) {
    assert(std::string(message).find("ROYD: not starting host-global GPU ") == 0);
    ++skipLogs;
}
#define access testAccess
#define ALOGI logSkip
CPP
awk '
  /^\+bool skipHostGpuTracing/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^\+}/ { exit }
' "$input" >>"$tmp/gpu.cpp"
cat >>"$tmp/gpu.cpp" <<'CPP'
struct Collector {
    int initialisations = 0;
    void initialize() { ++initialisations; }
    void dump(int, std::string* result) { result->append("stock"); }
};
struct Tracer {
    int initialisations = 0;
    void initialize(std::shared_ptr<Collector> mem) {
        assert(mem->initialisations == 1);
        ++initialisations;
    }
};
struct Service {
    std::shared_ptr<Collector> mGpuMem = std::make_shared<Collector>();
    std::unique_ptr<Collector> mGpuWork = std::make_unique<Collector>();
    std::unique_ptr<Collector> mGpuStats = std::make_unique<Collector>();
    std::unique_ptr<Tracer> mGpuMemTracer = std::make_unique<Tracer>();
    std::unique_ptr<std::thread> mGpuMemAsyncInitThread, mGpuWorkAsyncInitThread;
    void start() {
CPP
awk '
  /^     mGpuMemAsyncInitThread =/ { copy = 1 }
  copy && /^ };/ { exit }
  copy && /^[+ ]/ { print substr($0, 2) }
' "$input" >>"$tmp/gpu.cpp"
cat >>"$tmp/gpu.cpp" <<'CPP'
    }
    std::string dump(bool dumpAll, bool dumpMem, bool dumpStats, bool dumpWork) {
        int args = 0;
        std::string result;
CPP
awk '
  /^         if \(dumpAll \|\| dumpMem\)/ { copy = 1 }
  copy && /^     }/ { exit }
  copy && /^[+ ]/ { print substr($0, 2) }
' "$input" >>"$tmp/gpu.cpp"
cat >>"$tmp/gpu.cpp" <<'CPP'
        return result;
    }
};
int main() {
    const char* container = std::getenv("ROYD_CONTAINER");
    const bool marked = container && std::string(container) == "1";
    const bool skip = marked && std::atoi(std::getenv("MOCK_SELINUX_ERRNO")) == ENOENT;
    Service service;
    service.start();
    assert(service.mGpuMemAsyncInitThread->joinable() && service.mGpuWorkAsyncInitThread->joinable());
    service.mGpuMemAsyncInitThread->join();
    service.mGpuWorkAsyncInitThread->join();
    assert(service.mGpuMem->initialisations == !skip);
    assert(service.mGpuMemTracer->initialisations == !skip);
    assert(service.mGpuWork->initialisations == !skip);
    assert(skipLogs == 2 * skip && probes == marked);
    const std::string memory = skip ? "GPU memory tracing unavailable: host-global accounting\n"
                                    : "stock\n";
    const std::string work = skip ? "GPU work tracing unavailable: host-global accounting\n"
                                  : "stock\n";
    assert(service.dump(false, true, false, false) == memory);
    assert(service.dump(false, false, false, true) == work);
    assert(service.dump(false, false, true, false) == "stock\n");
    assert(service.dump(true, false, false, false) == memory + "stock\n" + work);
    assert(skipLogs == 2 * skip && probes == marked);
}
CPP
"${CXX:-c++}" -std=c++17 -pthread -Wall -Wextra -Werror "$tmp/gpu.cpp" -o "$tmp/gpu"
for marker in '' 0 true 01 1; do
  for error in 0 2 5 13 20; do
    ROYD_CONTAINER="$marker" MOCK_SELINUX_ERRNO="$error" "$tmp/gpu"
  done
done
env -u ROYD_CONTAINER MOCK_SELINUX_ERRNO=2 "$tmp/gpu"
printf '%s\n' 'Android 16 GPU memory/work tracing and independent statistics contracts passed'
