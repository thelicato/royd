#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patches="$root/android/patches/android-16.0.0_r4"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

cat >"$tmp/init.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstring>
#include <fcntl.h>
#include <unistd.h>

static const char* marker;
static int probe_error, selinux, redirects, closes, fd, fatal_setup, messages;
static char** expected_argv;
static const char* test_getenv(const char* key) {
    assert(strcmp(key, "ROYD_CONTAINER") == 0);
    return marker;
}
static int test_access(const char* path, int mode) {
    assert(strcmp(path, "/sys/fs/selinux/enforce") == 0 && mode == F_OK);
    errno = probe_error;
    return probe_error ? -1 : 0;
}
static int is_selinux_enabled() { return selinux; }
static int test_open(const char* path, int flags) {
    assert(strcmp(path, "/dev/null") == 0 && flags == O_RDWR);
    if (fd < 0) errno = EMFILE;
    return fd;
}
static void test_dup2(int source, int destination) {
    assert(source == fd && destination >= 0 && destination <= STDERR_FILENO);
    assert((redirects & (1 << destination)) == 0);
    redirects |= 1 << destination;
}
static void test_close(int closed) { assert(closed == fd); ++closes; }
static void InitAborter() {}
static void SetFatalRebootTarget() { ++fatal_setup; }
using Logger = void (*)();
static Logger chosen;
namespace android::base {
static void KernelLogger() {}
static void StderrLogger() {}
static void InitLogging(char** argv, Logger logger, void (*aborter)()) {
    assert(argv == expected_argv && aborter == InitAborter && chosen == nullptr);
    chosen = logger;
    errno = EIO;
}
}
struct Log {
    void operator<<(const char* message) {
        assert(chosen == android::base::StderrLogger);
        assert(strcmp(message, "ROYD: routing init diagnostics to container stderr") == 0);
        ++messages;
    }
};
struct Fatal {
    void operator<<(const char* message) {
        assert(strcmp(message, "Couldn't open /dev/null") == 0);
        assert(errno == EMFILE);
        throw EMFILE;
    }
};
#define getenv test_getenv
#define access test_access
#define open test_open
#define dup2 test_dup2
#define close test_close
#define LOG(level) Log{}
#define PLOG(level) Fatal{}
CPP
awk '
  /^\+bool IsRoydSelinuxUnavailable\(\) \{/ { copy = 1 }
  copy && /^\+/ { print substr($0, 2) }
  copy && /^\+}/ { exit }
' "$patches/0014-init-start-services-without-unavailable-selinux-labels.patch" >>"$tmp/init.cpp"
awk '
  /^ void SetStdioToDevNull\(/ { copy = 1 }
  copy && /^[ +]/ { print substr($0, 2) }
  copy && /^$/ { print "" }
' "$patches/0020-init-preserve-container-logging.patch" >>"$tmp/init.cpp"
cat >>"$tmp/init.cpp" <<'CPP'
int main() {
    static char name[] = "init";
    static char* argv[] = {name, nullptr};
    expected_argv = argv;
    const char* markers[] = {nullptr, "", "0", "01", "1", "1 "};
    const int errors[] = {0, ENOENT, EACCES, ENOTDIR, EIO};
    const int selinux_states[] = {-1, 0, 1};
    for (const char* value : markers) {
        marker = value;
        for (int error : errors) {
            probe_error = error;
            for (int state : selinux_states) {
                selinux = state;
                const bool gated = value && strcmp(value, "1") == 0 &&
                                   error == ENOENT && state == 0;
                Logger expected = gated ? android::base::StderrLogger : android::base::KernelLogger;
                redirects = closes = fatal_setup = messages = 0;
                chosen = nullptr;
                fd = 9;
                SetStdioToDevNull(argv);
                assert(redirects == (gated ? 1 : 7) && closes == 1 && chosen == nullptr);
                InitKernelLogging(argv);
                assert(fatal_setup == 1 && chosen == expected && messages == int(gated));

                redirects = closes = 0;
                chosen = nullptr;
                fd = -1;
                try {
                    SetStdioToDevNull(argv);
                    assert(false);
                } catch (int error_code) {
                    assert(error_code == EMFILE && chosen == expected);
                    assert(redirects == 0 && closes == 0);
                }
            }
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror "$tmp/init.cpp" -o "$tmp/init"
"$tmp/init"
printf '%s\n' 'Android 16 init OCI streams, diagnostic routing and fatal open contracts passed'
