#!/usr/bin/env python3
"""Exercise Android 16 Wi-Fi Settings availability and preserved stock paths."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile
from textwrap import dedent
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[2]
PATCHES = ROOT / 'android/patches/android-16.0.0_r4'
WIFI = 'packages/apps/Settings/src/com/android/settings/wifi/'
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'android/tests/fixtures/android15'))
from SettingsSearchPatchFixture import method, sources


changed = sources(PATCHES / '0048-settings-handle-unavailable-wifi-configuration.patch', after=True)
original = sources(PATCHES / '0043-settings-skip-unavailable-hotspot-search.patch', after=True)
utils = WIFI + 'WifiUtils.java'
configure = WIFI + 'ConfigureWifiSettings.java'
tether = WIFI + 'tether/WifiTetherSettings.java'
kotlin = WIFI + 'ConfigureWifiScreen.kt'
xml = 'packages/apps/Settings/res/xml/royd_wifi_configuration_unavailable.xml'

guard = dedent(method(changed[utils], 'isRoydWifiUnavailable'))
old_guard = dedent(method(original[tether], 'isRoydWifiUnavailable'))
assert guard == old_guard.replace('private static', 'public static')
assert changed[tether].count('WifiUtils.isRoydWifiUnavailable(context)') == 3
assert '!WifiUtils.isRoydWifiUnavailable(context) &&' in changed[kotlin]

methods = ('onAttach', 'getPreferenceScreenResId', 'createPreferenceControllers',
           'isPageSearchEnabled', 'getPreferenceControllers')
selected = [method(changed[configure], name) for name in methods]
applied = os.environ.get('ROYD_ANDROID16_SETTINGS_SOURCE')
if applied:
    applied = Path(applied)
    actual = (applied / configure).read_text()
    assert [method(actual, name) for name in methods] == selected
    assert dedent(method((applied / utils).read_text(), 'isRoydWifiUnavailable')) == guard
    assert '!WifiUtils.isRoydWifiUnavailable(context) &&' in (applied / kotlin).read_text()

assert 'if (isGuestUser(getContext()) || WifiUtils.isRoydWifiUnavailable(getContext())) return;' in changed[configure]
(root,) = ElementTree.fromstring(changed[xml])
ns = '{http://schemas.android.com/apk/res/android}'
assert root.tag == 'Preference' and not list(root)
assert root.attrib == {ns + 'key': 'royd_wifi_configuration_unavailable',
                       ns + 'title': '@string/device_info_not_available',
                       ns + 'enabled': 'false', ns + 'selectable': 'false'}

jdk = os.environ.get('ROYD_TEST_JAVA_HOME')
if not jdk:
    print('Set ROYD_TEST_JAVA_HOME to run the executable Android 16 Wi-Fi Settings contract.')
    sys.exit(0)

java = '''
import java.util.ArrayList;
import java.util.List;

class WifiConfigurationTest {
    static String marker;
    static boolean selinux, wifi, guest, catalyst, config, failFactory;
    static int probe, wifiQueries, fragmentBindings, assemblies;
    static class System { static String getenv(String key) { check(key.equals("ROYD_CONTAINER")); return marker; } }
    static class SELinux { static boolean isSELinuxEnabled() { return selinux; } }
    static class OsConstants { static final int ENOENT = 2; }
    static class ErrnoException extends Exception {
        final int errno;
        ErrnoException(int value) { errno = value; }
    }
    static class Os {
        static void stat(String path) throws ErrnoException {
            check(path.equals("/sys/fs/selinux/enforce"));
            if (probe != 0) throw new ErrnoException(probe);
        }
    }
    static class PackageManager {
        static final String FEATURE_WIFI = "wifi";
        boolean hasSystemFeature(String name) { check(name.equals(FEATURE_WIFI)); return wifi; }
    }
    static class Context {
        PackageManager getPackageManager() { return new PackageManager(); }
        Context getResources() { return this; }
        boolean getBoolean(int id) { check(id == 3); return config; }
    }
    static class R {
        static class xml { static final int wifi_configure_settings = 1, royd_wifi_configuration_unavailable = 2; }
        static class bool { static final int config_show_wifi_settings = 3; }
    }
    static class WifiUtils { /* guard */ }
    static class WifiManager {}
    static class AbstractPreferenceController {}
    static class WifiP2pPreferenceController extends AbstractPreferenceController {
        WifiP2pPreferenceController(Context context, Object lifecycle, WifiManager manager) {}
    }
    static class WifiWakeupPreferenceController { void setFragment(Page page) { fragmentBindings++; } }
    static class Base {
        void onAttach(Context context) {}
        public List<AbstractPreferenceController> getPreferenceControllers(Context context) {
            assemblies++;
            if (failFactory) throw new IllegalStateException("stock controller failure");
            return List.of(new AbstractPreferenceController());
        }
    }
    static class Page extends Base {
        final Context context = new Context();
        WifiWakeupPreferenceController mWifiWakeupPreferenceController;
        Context getContext() { return context; }
        WifiWakeupPreferenceController use(Class<?> controller) { return new WifiWakeupPreferenceController(); }
        Object getSettingsLifecycle() { return this; }
        WifiManager getSystemService(Class<WifiManager> service) { wifiQueries++; return new WifiManager(); }
        boolean isCatalystEnabled() { return catalyst; }
        boolean isGuestUser(Context context) { return guest; }
        /* methods */
    }
    static void check(boolean value) { if (!value) throw new AssertionError(); }
    public static void main(String[] args) {
        Page page = new Page();
        check(!WifiUtils.isRoydWifiUnavailable(null));
        int cases = 0;
        for (String value : new String[]{null, "", "0", "true", "1"})
        for (int error : new int[]{0, 2, 5, 13, 20})
        for (int bits = 0; bits < 64; bits++) {
            marker = value; probe = error;
            selinux = (bits & 1) != 0; wifi = (bits & 2) != 0; guest = (bits & 4) != 0;
            catalyst = (bits & 8) != 0; config = (bits & 16) != 0; failFactory = (bits & 32) != 0;
            boolean unavailable = "1".equals(marker) && !selinux && probe == 2 && !wifi;
            wifiQueries = fragmentBindings = assemblies = 0;
            check(page.getPreferenceScreenResId() == (unavailable ? 2 : 1));
            page.onAttach(page.context);
            check(fragmentBindings == (!unavailable && !guest && !catalyst ? 1 : 0));
            var direct = page.createPreferenceControllers(page.context);
            check((direct == null) == (unavailable || guest));
            check(wifiQueries == (unavailable || guest ? 0 : 1));
            check(page.isPageSearchEnabled(page.context) == (!unavailable && !guest && config));
            try {
                check(page.getPreferenceControllers(page.context).size() == (unavailable ? 0 : 1));
                check(unavailable || !failFactory);
            } catch (IllegalStateException e) {
                check(!unavailable && failFactory && e.getMessage().equals("stock controller failure"));
            }
            check(assemblies == (unavailable ? 0 : 1));
            cases++;
        }
        java.lang.System.out.println("Wi-Fi configuration search, direct entry and stock paths passed " + cases + " cases");
    }
}
'''
java = java.replace('/* guard */', guard).replace('/* methods */',
    '\n'.join(item.replace('@Override\n', '') for item in selected))
with tempfile.TemporaryDirectory() as output:
    test = Path(output) / 'WifiConfigurationTest.java'
    test.write_text(java)
    subprocess.run([f'{jdk}/bin/javac', '-d', output, str(test)], check=True)
    subprocess.run([f'{jdk}/bin/java', '-cp', output, 'WifiConfigurationTest'], check=True)
