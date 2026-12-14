#include <algorithm>
#include <cassert>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <filesystem>
#include <fcntl.h>
#include <fstream>
#include <sstream>
#include <string>
#include <unordered_set>
#include <vector>
#include <unistd.h>

namespace fs = std::filesystem;
using status_t = int;
struct unique_fd {
    int fd = -1;
    ~unique_fd() { if (ok()) close(fd); }
    void reset(int value) { fd = value; }
    bool ok() const { return fd >= 0; }
    int get() const { return fd; }
};

static int probe_error;
static int probes;
static size_t mountinfo_read;
static bool recycle_directory;
static std::vector<std::string> observations;
static std::unordered_set<std::string> aborts;
static std::ostringstream diagnostics;

static int mockAccess(const char* path, int mode) {
    assert(std::string(path) == "/sys/fs/selinux/enforce" && mode == F_OK);
    ++probes;
    errno = probe_error == 0 ? ENOENT : probe_error;
    return probe_error == 0 ? 0 : -1;
}

namespace android::base {
bool ReadFileToString(const std::string& path, std::string* text, bool = false) {
    if (path == "/proc/self/mountinfo") {
        if (recycle_directory && mountinfo_read == 1) {
            fs::rename("connections/11", "retired");
            fs::create_directory("connections/11");
        }
        if (mountinfo_read >= observations.size()) return false;
        *text = observations[mountinfo_read++];
        return true;
    }
    std::ifstream input(path);
    return static_cast<bool>(std::getline(input, *text));
}
std::vector<std::string> Split(const std::string& text, const char* delimiter) {
    std::istringstream input(text);
    std::vector<std::string> fields;
    for (std::string field; std::getline(input, field, *delimiter);) fields.push_back(field);
    return fields;
}
bool StartsWith(const std::string& value, const char* prefix) { return value.rfind(prefix, 0) == 0; }
std::string Trim(const std::string& text) { return text; }
std::string StringPrintf(const char* format, int fd) {
    char path[80];
    std::snprintf(path, sizeof(path), format, fd);
    return path;
}
}  // namespace android::base
using android::base::ReadFileToString;
using android::base::StartsWith;
using android::base::StringPrintf;

bool writeStringToFile(const std::string& value, const std::string& path) {
    assert(value == "1" && fs::path(path).filename() == "abort");
    aborts.insert(fs::canonical(fs::path(path).parent_path()).filename());
    return true;
}

#define access mockAccess
#define LOG(level) diagnostics
#define PLOG(level) diagnostics
#include "fuse-abort.inc"

int main() {
    fs::create_directory("connections");
    for (const char* id : {"11", "12", "13", "14", "15"}) {
        fs::create_directory(fs::path("connections") / id);
    }
    std::ofstream("connections/13/filesystem") << "virtiofs\n";

    const std::string local = "1 0 0:11 / /mnt/user rw - fuse /dev/fuse rw\n";
    const std::string snapshot = local +
            "2 0 0:12 / /mnt/app rw shared:1 - fuse.subtype /dev/fuse rw\n"
            "3 0 0:13 / /mnt/virtiofs rw - fuse virtiofs rw\n"
            "4 0 1:14 / /wrong/major rw - fuse /dev/fuse rw\n"
            "5 0 0:15 / /wrong/type rw - tmpfs tmpfs rw\n"
            "6 0 0:14 / /invalid rw - fuse\n";
    const std::unordered_set<std::string> all_stock = {"11", "12", "14", "15"};
    const std::unordered_set<std::string> local_only = {"11", "12"};
    for (const char* marker : {static_cast<const char*>(nullptr), "", "0", "01", "1", "1x"}) {
        if (marker) assert(setenv("ROYD_CONTAINER", marker, 1) == 0);
        else assert(unsetenv("ROYD_CONTAINER") == 0);
        for (const int error : {0, ENOENT, EACCES, EPERM, ENOTDIR, EIO}) {
            aborts.clear();
            mountinfo_read = 0;
            probes = 0;
            probe_error = error;
            observations = {snapshot, snapshot, snapshot, snapshot};
            const bool container = marker && std::string(marker) == "1";
            const bool scoped = container && error == ENOENT;
            assert(AbortFuseConnections() == 0);
            assert(probes == container && mountinfo_read == (scoped ? 4 : 0));
            assert(aborts == (scoped ? local_only : all_stock));
        }
    }

    assert(setenv("ROYD_CONTAINER", "1", 1) == 0);
    probe_error = ENOENT;
    for (const auto& observed : std::vector<std::vector<std::string>>{{}, {local}, {local, ""}}) {
        aborts.clear();
        mountinfo_read = 0;
        observations = observed;
        assert(AbortFuseConnections() == 0 && aborts.empty());
    }

    recycle_directory = true;
    mountinfo_read = 0;
    observations = {local, local};
    assert(AbortFuseConnections() == 0);
    assert(aborts == std::unordered_set<std::string>{"retired"});
}
