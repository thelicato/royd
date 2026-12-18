#!/bin/sh
set -eu
root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0038-tethering-skip-idle-absent-container-hardware.patch"

awk '
  /boolean skipIdleHardware = shouldSkipRoydIdleHardwareStop/ { gate = NR }
  /mRequestTracker.removeAllPendingRequests/ { pending = NR }
  /mRequestTracker.removeAllServingRequests/ { serving = NR }
  /^\+.*enableTetheringInternal\(false/ { hardware = NR }
  /mEntitlementMgr.stopProvisioningIfNeeded/ { entitlement = NR }
  END { exit !(gate && gate < pending && pending < serving && serving < hardware && hardware < entitlement) }
' "$patch"
grep -Fq 'if (!enable && isRoydUnadvertisedEthernet())' "$patch"
grep -Fq '+            stopEthernetTethering();' "$patch"
grep -Fq '&& mContext.getSystemService(Context.ETHERNET_SERVICE) != null;' "$patch"

if [ -z "${ROYD_TEST_JAVA_HOME:-}" ]; then
  printf '%s\n' 'Java execution skipped: set ROYD_TEST_JAVA_HOME for the tethering contract'
  exit 0
fi
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
cat >"$tmp/TetheringIdleTest.java" <<'JAVA'
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

class TetheringIdleTest {
    static final int TETHERING_WIFI = 0, TETHERING_USB = 1, TETHERING_NCM = 4;
    static String marker;
    static int probeError, features;
    boolean mRndisEnabled, mNcmEnabled;
    final RequestTracker mRequestTracker = new RequestTracker();
    final States mTetherStates = new States();

    static class System {
        static String getenv(String key) {
            check(key.equals("ROYD_CONTAINER"));
            return marker;
        }
    }
    static class android { static class system {
        static class OsConstants { static final int ENOENT = 2; }
        static class ErrnoException extends Exception {
            final int errno;
            ErrnoException(int errno) { this.errno = errno; }
        }
        static class Os {
            static void stat(String path) throws ErrnoException {
                check(path.equals("/sys/fs/selinux/enforce"));
                if (probeError != 0) throw new ErrnoException(probeError);
            }
        }
    } }
    static class PackageManager {
        static final int FEATURE_WIFI = 1, FEATURE_USB_HOST = 2, FEATURE_USB_ACCESSORY = 4,
                FEATURE_ETHERNET = 8;
    }
    boolean hasSystemFeature(int feature) { return (features & feature) != 0; }
    record TetheringRequest(int type) { int getTetheringType() { return type; } }
    record IpServer(int type) { int interfaceType() { return type; } }
    static class TetherState {
        final IpServer ipServer;
        TetherState(int type) { ipServer = new IpServer(type); }
    }
    static class States extends ArrayList<TetherState> {
        TetherState valueAt(int i) { return get(i); }
    }
    static class RequestTracker {
        final List<TetheringRequest> pending = new ArrayList<>();
        final Map<IpServer, TetheringRequest> mServingRequests = new HashMap<>();
        TetheringRequest getNextPendingRequest(int type) {
            for (TetheringRequest request : pending) {
                if (request.type() == type) return request;
            }
            return null;
        }
JAVA
awk '/^\+    boolean hasPendingOrServingRequest\(/ { copy = 1 }
     copy { print substr($0, 2) }
     copy && /^\+    }$/ { exit }' "$patch" >>"$tmp/TetheringIdleTest.java"
printf '%s\n' '    }' >>"$tmp/TetheringIdleTest.java"
awk '/^\+    private (boolean shouldSkipRoydIdleHardwareStop|boolean isRoydUnadvertisedEthernet|static boolean isRoydContainerWithoutSelinux)\(/ { copy = 1 }
     copy { print substr($0, 2) }
     copy && /^[+ ]    }$/ { copy = 0 }' "$patch" >>"$tmp/TetheringIdleTest.java"
cat >>"$tmp/TetheringIdleTest.java" <<'JAVA'
    static void check(boolean valid) { if (!valid) throw new AssertionError(); }

    static void request(TetheringIdleTest test, int type, int state) {
        if (state == 1) test.mRequestTracker.pending.add(new TetheringRequest(type));
        if (state == 2) test.mRequestTracker.mServingRequests.put(
                new IpServer(type), new TetheringRequest(type));
    }

    public static void main(String[] args) {
        int cases = 0;
        for (String value : new String[] {null, "", "0", "01", "1"}) {
            marker = value;
            for (int errno : new int[] {0, 2, 5, 13}) {
                probeError = errno;
                final boolean gated = "1".equals(marker) && errno == 2;
                for (features = 0; features < 16; features++) {
                    for (int type : new int[] {0, 1, 2, 4, 5}) {
                        for (int state = 0; state < 3; state++) {
                            for (int ncm = 0; ncm < 3; ncm++) {
                                for (int flags = 0; flags < 4; flags++) {
                                    for (int iface : new int[] {-1, 0, 1, 2, 4, 5}) {
                                        TetheringIdleTest test = new TetheringIdleTest();
                                        request(test, type, state);
                                        request(test, TETHERING_NCM, ncm);
                                        test.mRndisEnabled = (flags & 1) != 0;
                                        test.mNcmEnabled = (flags & 2) != 0;
                                        if (iface >= 0) test.mTetherStates.add(new TetherState(iface));
                                        boolean wifi = type == 0 && (features & 1) == 0 && iface != 0;
                                        boolean usb = type == 1 && (features & 6) == 0 && flags == 0
                                                && ncm == 0 && iface != 1 && iface != 4;
                                        check(test.shouldSkipRoydIdleHardwareStop(type)
                                                == (gated && state == 0 && (wifi || usb)));
                                        check(test.isRoydUnadvertisedEthernet()
                                                == (gated && (features & 10) == 0));
                                        cases++;
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        java.lang.System.out.println("Android 16 tethering gate, request and interface controls passed: " + cases);
    }
}
JAVA
"$ROYD_TEST_JAVA_HOME/bin/javac" -d "$tmp" "$tmp/TetheringIdleTest.java"
"$ROYD_TEST_JAVA_HOME/bin/java" -cp "$tmp" TetheringIdleTest
