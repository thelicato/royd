#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
version=${1:-15}
case "$version" in
  15)
    patch=$root/android/patches/android-15.0.0_r36/0067-connectivity-use-container-packet-rcu-barrier.patch
    source_tree=${ROYD_ANDROID15_RCU_SOURCE:-}
    ;;
  16)
    patch=$root/android/patches/android-16.0.0_r4/0030-connectivity-use-container-packet-rcu-barrier.patch
    source_tree=${ROYD_ANDROID16_RCU_SOURCE:-}
    ;;
  *) printf 'Unsupported packet RCU test version %s\n' "$version" >&2; exit 2 ;;
esac
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
header=packages/modules/Connectivity/staticlibs/native/bpfmapjni/RoydNetworkStatsRcu.h
awk -v target="+++ b/$header" '
  /^diff --git / {copy=0}
  $0 == target {copy=1; next}
  copy && /^\+[^+]/ {print substr($0,2)}
  copy && $0 == "+" {print ""}
' "$patch" >"$tmp/RoydNetworkStatsRcu.h"
if [ "$version" = 15 ]; then
  mkdir -p "$tmp/src/$(dirname -- "$header")"
  cp "$tmp/RoydNetworkStatsRcu.h" "$tmp/src/$header"
  patch -s --fuzz=0 -p1 -d "$tmp/src" <"$root/android/patches/android-15.0.0_r36/0068-connectivity-keep-rcu-helper-stl-free.patch"
  cp "$tmp/src/$header" "$tmp/RoydNetworkStatsRcu.h"
fi
test -s "$tmp/RoydNetworkStatsRcu.h"
cat >"$tmp/no-stl.cpp" <<'CPP'
static void testLog(const char*) { }
#include "RoydNetworkStatsRcu.h"
int probe(const char*& operation) { return royd::synchronizeNetworkStatsRcu(operation); }
CPP
${CXX:-c++} -std=c++17 -nostdinc++ -fno-exceptions -fno-rtti -Wall -Wextra -Werror \
  -I"$tmp" -I"$root/android/tests/rcu-stubs" -c "$tmp/no-stl.cpp" -o "$tmp/no-stl.o"
printf '%s\n' 'Actual RCU helper compiled without C++ standard-library headers'
${CXX:-c++} -std=c++17 -O2 -Wall -Wextra -Werror -pthread \
  -I"$tmp" -I"$root/android/tests/rcu-stubs" "$root/android/tests/rcu-packet-native.cpp" -o "$tmp/native"
"$tmp/native"
if [ -n "$source_tree" ]; then
  cmp "$tmp/RoydNetworkStatsRcu.h" "$source_tree/$header"
  if [ "$version" = 16 ]; then
    grep -Fq 'return royd::synchronizeNetworkStatsRcu(operation);' \
      "$source_tree/$(dirname -- "$header")/com_android_net_module_util_Bpf.cpp"
  fi
  if [ -n "${ROYD_TEST_JAVA_HOME:-}" ]; then
    python3 "$root/android/tests/rcu-java-contract.py" "$source_tree" "$tmp" "$ROYD_TEST_JAVA_HOME"
  fi
fi
if [ "$version" = 15 ]; then
  # Append-only replacement must remove the frozen-selector success path.
  grep -Fq -- '-    private static volatile boolean sRoydKernelRcuUnavailable = false;' "$patch"
  grep -Fq -- '-            if (sRoydKernelRcuUnavailable) return;' "$patch"
fi
! grep -Eq '^[-+].*(sConfigurationMap\.updateEntry|final int err = mDeps.synchronizeKernelRCU|maybeThrow\(err, "synchronizeKernelRCU failed")' "$patch"
printf 'Android %s packet-socket RCU contract passed\n' "$version"
