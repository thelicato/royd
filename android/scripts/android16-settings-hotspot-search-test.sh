#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0043-settings-skip-unavailable-hotspot-search.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

PYTHONDONTWRITEBYTECODE=1 python3 - "$root" "$patch" "$tmp" "${ROYD_ANDROID16_SETTINGS_SOURCE:-}" <<'PY'
from pathlib import Path
import re
import sys
from textwrap import dedent

root, patch, output = map(Path, sys.argv[1:4])
sys.path.insert(0, str(root / 'android/tests/fixtures/android15'))
from SettingsSearchPatchFixture import method, sources

stock = sources(patch)
changed = sources(patch, after=True)
path, = changed
base_methods = ('getNonIndexableKeys', 'isPageSearchEnabled', 'createPreferenceControllers')
patched_methods = (*base_methods, 'getPreferenceControllers', 'isRoydWifiUnavailable')

def extract(source, methods):
    source = source.split('static class SearchIndexProvider', 1)[-1]
    return '\n'.join(method(source, name) for name in methods)

before = extract(stock[path], base_methods)
after = extract(changed[path], patched_methods)
if sys.argv[4]:
    applied = Path(sys.argv[4])
    tether = (applied / path).read_text()
    the_methods = tuple(name for name in patched_methods if name != 'isRoydWifiUnavailable')
    expected = extract(changed[path], the_methods).replace(
        'isRoydWifiUnavailable(context)', 'WifiUtils.isRoydWifiUnavailable(context)')
    assert extract(tether, the_methods) == expected
    utils = (applied / 'packages/apps/Settings/src/com/android/settings/wifi/WifiUtils.java').read_text()
    old_guard = method(changed[path], 'isRoydWifiUnavailable').replace('private static', 'public static')
    assert dedent(method(utils, 'isRoydWifiUnavailable')) == dedent(old_guard)

keys = '\n'.join(f'    static final String {name} = "{name}";'
                 for name in sorted(set(re.findall(r'\bKEY_[A-Z_]+\b', before))))
fixture = '''
import java.util.ArrayList;
import java.util.List;

class HotspotSearchTest {
    static String marker;
    static boolean selinux, wifi, failSpeed;
    static int probeError, speedQueries, userQueries, assemblies;
    static final int ENOENT = 2, EIO = 5, EACCES = 13;

    static void check(boolean expected) {
        if (!expected) throw new AssertionError();
    }

    static class System {
        static String getenv(String name) {
            check(name.equals("ROYD_CONTAINER"));
            return marker;
        }
    }
    static class SELinux { static boolean isSELinuxEnabled() { return selinux; } }
    static class OsConstants { static final int ENOENT = HotspotSearchTest.ENOENT; }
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
    static class Context {
        PackageManager getPackageManager() { return new PackageManager(); }
        UserManager getSystemService(Class<UserManager> service) {
            userQueries++;
            return new UserManager();
        }
    }
    static class PackageManager {
        static final String FEATURE_WIFI = "android.hardware.wifi";
        boolean hasSystemFeature(String feature) {
            check(feature.equals(FEATURE_WIFI));
            return wifi;
        }
    }
    static class UserManager { boolean isAdminUser() { return true; } }
    static class WifiUtils { static boolean canShowWifiHotspot(Context context) { return true; } }
    static class WifiRestriction {
        boolean isTetherAvailable(Context context) { return true; }
        boolean isHotspotAvailable(Context context) { return true; }
    }
    static class AbstractPreferenceController {}
    static List<AbstractPreferenceController> buildPreferenceControllers(Context c, Object listener) {
        assemblies++;
        return new ArrayList<>();
    }
    static class Base {
        final WifiRestriction mWifiRestriction = new WifiRestriction();
        final boolean mIsInstantHotspotEnabled = false;
        protected boolean isPageSearchEnabled(Context context) { return true; }
        public List<AbstractPreferenceController> createPreferenceControllers(Context context) {
            return new ArrayList<>();
        }
        public List<AbstractPreferenceController> getPreferenceControllers(Context context) {
            var controllers = createPreferenceControllers(context);
            controllers.add(new AbstractPreferenceController());
            return controllers;
        }
        public List<String> getNonIndexableKeys(Context context) {
            boolean available = isPageSearchEnabled(context);
            getPreferenceControllers(context);
            return new ArrayList<>(List.of("inherited", available ? "enabled" : "all-xml-keys"));
        }
        boolean isSpeedFeatureAvailable() {
            speedQueries++;
            if (failSpeed) throw new IllegalStateException("stock speed failure");
            return false;
        }
    }
'''
fixture += keys + '\n    static class Stock extends Base {\n' + before + '\n    }\n'
fixture += '    static class Patched extends Base {\n' + after + '\n    }\n'
fixture += '''
    record Result(boolean page, int controllers, List<String> keys, int speed,
                  int users, int assemblies, boolean failed) {}

    static Result observe(Base provider) {
        var context = new Context();
        speedQueries = userQueries = assemblies = 0;
        boolean page = provider.isPageSearchEnabled(context);
        int controllers = provider.getPreferenceControllers(context).size();
        boolean failed = false;
        List<String> keys = List.of();
        try {
            keys = provider.getNonIndexableKeys(context);
        } catch (IllegalStateException e) {
            check(e.getMessage().equals("stock speed failure"));
            failed = true;
        }
        return new Result(page, controllers, keys, speedQueries, userQueries, assemblies, failed);
    }

    public static void main(String[] args) {
        for (String value : new String[]{null, "", "0", "true", "1"})
        for (boolean enabled : new boolean[]{false, true})
        for (int error : new int[]{0, ENOENT, EACCES, EIO})
        for (boolean feature : new boolean[]{false, true})
        for (boolean failure : new boolean[]{false, true}) {
            marker = value;
            selinux = enabled;
            wifi = feature;
            probeError = error;
            failSpeed = failure;
            var actual = observe(new Patched());
            if ("1".equals(value) && !enabled && error == ENOENT && !feature) {
                var expected = new Result(false, 0,
                        List.of("inherited", "all-xml-keys", KEY_WIFI_TETHER_SCREEN),
                        0, 0, 0, false);
                check(actual.equals(expected));
            } else {
                check(actual.equals(observe(new Stock())));
            }
        }
    }
}
'''
(output / 'HotspotSearchTest.java').write_text(fixture)
PY

if [ -z "${ROYD_TEST_JAVA_HOME:-}" ]; then
  printf '%s\n' 'Android 16 hotspot source extracted. Set ROYD_TEST_JAVA_HOME to run the Java contract.'
  exit 0
fi
"$ROYD_TEST_JAVA_HOME/bin/javac" -d "$tmp" "$tmp/HotspotSearchTest.java"
"$ROYD_TEST_JAVA_HOME/bin/java" -cp "$tmp" HotspotSearchTest
printf '%s\n' 'Android 16 hotspot search gate, inherited exclusions and stock failures passed'
