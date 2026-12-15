#include <cassert>
#include <charconv>
#include <climits>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <dirent.h>
#include <fstream>
#include <initializer_list>
#include <map>
#include <memory>
#include <sstream>
#include <string>
#include <string_view>
#include <sys/stat.h>
#include <sys/sysmacros.h>
#include <vector>

struct Uevent {
    std::string action, subsystem, path, device_name;
    int major, minor;
};
enum class ListenerAction { kContinue };
struct UeventdConfiguration { int uevent_socket_rcvbuf_size = 100; int dev_permissions = 0; };
static constexpr const char* kColdBootDoneProp = "ro.cold_boot_done";
static std::ostringstream diagnostics;
static std::map<std::string, std::string> registry;
static std::map<std::string, struct stat> nodes;
static std::vector<Uevent> handled, live_events;
static std::vector<std::string> block_entries;
static dirent block_entry;
static size_t block_position;
static bool published, property_ok, real_metadata;

struct DeviceHandler {
    DeviceHandler(int, std::initializer_list<int>, std::initializer_list<int>,
                  std::initializer_list<int>, std::initializer_list<int>, const char*, bool) {}
    void HandleUevent(const Uevent& event) {
        handled.push_back(event);
        const auto name = event.path.substr(event.path.rfind('/') + 1);
        const bool block = event.subsystem == "block";
        const auto entry = (block ? "/dev/block/" : "/dev/") + name;
        if (event.action == "remove") {
            nodes.erase(entry);
            return;
        }
        struct stat info{};
        info.st_mode = block ? S_IFBLK : S_IFCHR;
        info.st_rdev = makedev(event.major, event.minor);
        nodes.try_emplace(entry, info);
    }
};
struct UeventListener {
    explicit UeventListener(int size) { assert(size == 100); }
    template <class Callback> void Poll(Callback callback) {
        assert(published);
        for (const auto& event : live_events) assert(callback(event) == ListenerAction::kContinue);
    }
};
static DIR* openBlock(const char* path) {
    assert(std::string_view(path) == "/sys/class/block");
    block_position = 0;
    return reinterpret_cast<DIR*>(&block_entry);
}
static dirent* readBlock(DIR* dir) {
    assert(dir == reinterpret_cast<DIR*>(&block_entry));
    if (block_position == block_entries.size()) return nullptr;
    std::snprintf(block_entry.d_name, sizeof(block_entry.d_name), "%s",
                  block_entries[block_position++].c_str());
    return &block_entry;
}
static int closeBlock(DIR* dir) { assert(dir == reinterpret_cast<DIR*>(&block_entry)); return 0; }
static int statNode(const char* path, struct stat* info) {
    if (!nodes.contains(path)) { errno = ENOENT; return -1; }
    *info = nodes.at(path);
    return 0;
}
namespace android::base {
bool ReadFileToString(const std::string& path, std::string* out) {
    if (real_metadata) {
        std::ifstream stream(path);
        if (!stream) return false;
        *out = std::string(std::istreambuf_iterator<char>(stream), {});
        return true;
    }
    if (!registry.contains(path)) { errno = ENOENT; return false; }
    *out = registry.at(path);
    return true;
}
std::string Trim(std::string text) {
    const auto first = text.find_first_not_of(" \t\r\n");
    return first == std::string::npos ? "" : text.substr(first, text.find_last_not_of(" \t\r\n") - first + 1);
}
std::vector<std::string> Split(const std::string& text, const char* delimiter) {
    assert(std::string_view(delimiter) == ":");
    std::vector<std::string> parts;
    size_t start = 0;
    for (size_t end; (end = text.find(':', start)) != std::string::npos; start = end + 1) {
        parts.push_back(text.substr(start, end - start));
    }
    parts.push_back(text.substr(start));
    return parts;
}
bool ParseInt(const std::string& text, int* value, int minimum) {
    const char* end = text.data() + text.size();
    const auto parsed = std::from_chars(text.data(), end, *value);
    return parsed.ec == std::errc{} && parsed.ptr == end && *value >= minimum;
}
bool SetProperty(const char* key, const char* value) {
    assert(std::string_view(key) == kColdBootDoneProp && std::string_view(value) == "true");
    if (property_ok) published = true;
    return property_ok;
}
bool GetBoolProperty(const char* key, bool fallback) {
    assert(std::string_view(key) == kColdBootDoneProp && !fallback);
    return published;
}
}
#define opendir openBlock
#define readdir readBlock
#define closedir closeBlock
#define lstat statNode
#define LOG(level) diagnostics
#define PLOG(level) diagnostics
#include "coldboot.inc"

static void reset() {
    registry = {{"/sys/class/misc/loop-control/dev", "10:237\n"},
                {"/sys/class/misc/device-mapper/dev", "10:236\n"},
                {"/sys/class/block/loop0/dev", "7:0\n"},
                {"/sys/class/block/loop1/dev", "7:1\n"},
                {"/sys/class/block/dm-2/dev", "253:2\n"}};
    nodes.clear();
    handled.clear();
    block_entries = {"sda", "sda1", "loop0", "loop", "loop0p1", "dm-0"};
    live_events.clear();
    published = false;
    property_ok = true;
}

int main(int argc, char**) {
    if (argc > 1) {
        real_metadata = true;
        int device_major, device_minor;
        for (const auto* name : {"loop-control", "device-mapper"}) {
            const auto path = std::string("/sys/class/misc/") + name + "/dev";
            if (!ReadRoydDeviceNumber(path, &device_major, &device_minor)) return EXIT_FAILURE;
            std::printf("%s %d:%d\n", name, device_major, device_minor);
        }
        return EXIT_SUCCESS;
    }

    reset();
    live_events = {
        {"add", "block", "/devices/virtual/block/loop1", "", 7, 1},
        {"add", "block", "/devices/virtual/block/sda", "", 8, 0},
        {"add", "block", "/devices/virtual/block/loop1p1", "", 7, 3},
        {"add", "block", "/devices/virtual/block/loop1/anything", "", 7, 1},
        {"add", "block", "/devices/virtual/block/loop1", "", 7, 8},
        {"add", "usb", "/devices/virtual/block/loop1", "", 7, 1},
        {"change", "block", "/devices/virtual/block/dm-2", "", 253, 2},
        {"remove", "block", "/devices/virtual/block/dm-2", "", 253, 2},
    };
    assert(RunRoydUeventd({}) == EXIT_FAILURE);  // The fake listener returns.
    assert(published && handled.size() == 6 && nodes.size() == 4);
    assert(nodes.contains("/dev/loop-control") && nodes.contains("/dev/device-mapper"));
    assert(nodes.contains("/dev/block/loop0") && nodes.contains("/dev/block/loop1"));
    assert(handled[4].action == "add" && handled[4].device_name == "dm-2");

    for (const std::string value : {"", "10", "0:236", "-1:2", "10:236:0", "10:236x"}) {
        reset(); registry["/sys/class/misc/device-mapper/dev"] = value;
        assert(RunRoydUeventd({}) == EXIT_FAILURE && !published);
    }
    reset(); registry.erase("/sys/class/misc/loop-control/dev");
    assert(RunRoydUeventd({}) == EXIT_FAILURE && !published);
    reset(); nodes["/dev/device-mapper"].st_mode = S_IFREG;
    assert(RunRoydUeventd({}) == EXIT_FAILURE && !published);
    reset(); property_ok = false;
    assert(RunRoydUeventd({}) == EXIT_FAILURE && !published);
}
