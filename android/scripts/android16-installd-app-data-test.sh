#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
input="$root/android/patches/android-16.0.0_r4/0035-installd-preserve-existing-app-data-without-labels.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM

cat >"$tmp/installd.cpp" <<'CPP'
#include <cassert>
#include <cerrno>
#include <cstdlib>
#include <cstring>
#include <mutex>
#include <string>
#include <string_view>
#include <sys/wait.h>
#include <unistd.h>

static const char* container_marker;
static int label_error, enforce_error, selinux_status;
static int enforce_calls, selinux_calls, reports, failures;
static constexpr std::string_view app_path = "/data/data/com.android.launcher3";

static const char* mock_getenv(const char* name) {
    assert(std::string_view(name) == "ROYD_CONTAINER");
    return container_marker;
}

static int mock_access(const char* path, int mode) {
    assert(std::string_view(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++enforce_calls;
    errno = enforce_error;
    return enforce_error ? -1 : 0;
}

static int mock_lgetfilecon(const char* path, char** result) {
    assert(std::string_view(path) == app_path);
    if (label_error) {
        errno = label_error;
        return -1;
    }
    *result = strdup("app_data_file");
    assert(*result);
    return strlen(*result);
}

static int is_selinux_enabled() {
    ++selinux_calls;
    errno = EIO;
    return selinux_status;
}

struct Report {
    void operator<<(std::string_view message) {
        assert(message == "ROYD: existing app data has no kernel SELinux context");
        ++reports;
    }
};

struct ErrorLog {
    ErrorLog() {
        assert(errno == label_error);
        ++failures;
    }
    ErrorLog& operator<<(std::string_view) { return *this; }
};

#define getenv mock_getenv
#define access mock_access
#define lgetfilecon mock_lgetfilecon
#define LOG(level) Report()
#define PLOG(level) ErrorLog()
CPP
awk '
  /^\+static bool isAppDataContextUnavailable\(/ { capture = 1 }
  capture && /^[ +]/ { print substr($0, 2) }
  capture && /^ \}$/ { exit }
' "$input" >>"$tmp/installd.cpp"
cat >>"$tmp/installd.cpp" <<'CPP'
int main() {
    const std::string path(app_path);
    for (const char* marker : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1 "}) {
        for (const int probe : {0, ENOENT, ENOTDIR, EACCES, EIO}) {
            for (const int selinux : {-1, 0, 1}) {
                const pid_t child = fork();
                assert(child >= 0);
                if (child == 0) {
                    container_marker = marker;
                    enforce_error = probe;
                    selinux_status = selinux;
                    const bool marked = marker && std::string_view(marker) == "1";
                    const bool gated = marked && probe == ENOENT && selinux == 0;
                    for (int repeat = 0; repeat < 2; ++repeat) {
                        for (const int error : {0, ENODATA, ENOENT, ENOTSUP, EPERM, EIO}) {
                            label_error = error;
                            failures = 0;
                            bool unavailable = false;
                            assert(lgetfilecon(path, &unavailable) == (error ? "" : "app_data_file"));
                            assert(unavailable == (gated && error == ENODATA));
                            assert(failures == int(error && !unavailable));
                            assert(lgetfilecon(path) == (error ? "" : "app_data_file"));
                            assert(failures == int(error && !unavailable) + int(error != 0));
                        }
                    }
                    assert(enforce_calls == (marked ? 2 : 0));
                    assert(selinux_calls == (marked && probe == ENOENT ? 2 : 0));
                    assert(reports == (gated ? 1 : 0));
                    _exit(0);
                }
                int status;
                assert(waitpid(child, &status, 0) == child);
                assert(WIFEXITED(status) && WEXITSTATUS(status) == 0);
            }
        }
    }
}
CPP
"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -pthread "$tmp/installd.cpp" -o "$tmp/installd"
"$tmp/installd"

grep -Fq 'bool inProgress = getRestoreconInProgress(path);' "$input"
grep -Fq 'if (!inProgress) {' "$input"
grep -Fxq '+        before = lgetfilecon(path, &contextUnavailable);' "$input"
grep -Fxq '+        if (contextUnavailable) return 0;' "$input"
! grep -Eq '^[-+][^-+].*(selinux_android_restorecon_pkgdir|prepare_app_dir|prepare_app_cache_dir|chown_app_dir)' "$input"
printf '%s\n' 'Android 16 installd app-data label, preserved errors and bounded diagnostic passed'
