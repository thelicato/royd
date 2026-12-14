#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0007-vold-scope-container-fuse-aborts.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Compile the patch's complete gate, namespace reader and abort decisions. All
# writes go to a recorder and control-directory operations use a temporary tree.
awk '
  /^\+static bool ScopeRoydFuseAborts/ { copy = 1 }
  copy && /^@@ / {
    print "        // Android user space doesn\047t manage it."
    print "        if (android::base::ReadFileToString(fsPath, &fs, false) &&"
    print "            android::base::Trim(fs) == \"virtiofs\") {"
    print "            LOG(INFO) << \"Ignore virtiofs connection entry \" << itEntry.path().string();"
  }
  copy && /^[+ ]/ { print substr($0, 2) }
  copy && !NF { print "" }
' "$patch" > "$tmp/fuse-abort.inc"
sed -i 's|"/sys/fs/fuse/connections"|"connections"|' "$tmp/fuse-abort.inc"
cat >> "$tmp/fuse-abort.inc" <<'CPP'
            LOG(WARNING) << "Failed to write to " << abortPath;
        }
    }
    if (ec) {
        LOG(WARNING) << "Failed to iterate through " << kFuseConnections << ": " << ec.message();
        return -ec.value();
    }
    return 0;
}
CPP

"${CXX:-c++}" -std=c++17 -Wall -Wextra -Werror -I "$tmp" \
  "$root/android/tests/android16-fuse-isolation-test.cpp" -o "$tmp/fuse-isolation"
(cd "$tmp" && ./fuse-isolation)
printf '%s\n' 'Android 16 vold FUSE abort gate, mount visibility and directory pinning passed'
