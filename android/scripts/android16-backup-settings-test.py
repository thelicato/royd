#!/usr/bin/env python3
"""Check Settings backup capability gates and the noninteractive fallback."""
from pathlib import Path
import os
import subprocess
import sys
import tempfile
from xml.etree import ElementTree

ROOT = Path(__file__).resolve().parents[2]
PATCH = ROOT / 'android/patches/android-16.0.0_r4/0047-settings-handle-unavailable-backup.patch'
SETTINGS = 'packages/apps/Settings'
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / 'android/tests/fixtures/android15'))
from SettingsSearchPatchFixture import method, sources


def methods(files):
    prefix = f'{SETTINGS}/src/com/android/settings/backup/'
    utils = files[prefix + 'PrivacySettingsUtils.java']
    privacy = files[prefix + 'PrivacySettings.java']
    activity = files[prefix + 'UserBackupSettingsActivity.java']
    start = activity.index('        super.onCreate(savedInstanceState);')
    end = activity.index('        BackupSettingsHelper backupHelper', start)
    return [method(utils, 'isRoydBackupUnavailable'), method(privacy, 'getPreferenceScreenResId'),
            method(privacy, 'updatePrivacySettingsConfigData'), method(privacy, 'isPageSearchEnabled'),
            method(activity, 'getNonIndexableKeys'), activity[start:end]]


changed = sources(PATCH, after=True)
guard, screen, update, search, excluded, launch = methods(changed)
applied = os.environ.get('ROYD_ANDROID16_SETTINGS_SOURCE')
if applied:
    assert methods({path: (Path(applied) / path).read_text() for path in changed}) == methods(changed)

fallback = ElementTree.fromstring(changed[f'{SETTINGS}/res/xml/royd_backup_unavailable.xml'])
(row,) = fallback
android = '{http://schemas.android.com/apk/res/android}'
assert fallback.tag == 'PreferenceScreen' and row.tag == 'Preference'
assert row.attrib == {f'{android}key': 'royd_backup_unavailable',
                      f'{android}title': '@string/backup_inactive_title',
                      f'{android}enabled': 'false', f'{android}selectable': 'false'}
assert not list(row)

jdk = os.environ.get('ROYD_TEST_JAVA_HOME')
if not jdk:
    print('Java execution skipped. Set ROYD_TEST_JAVA_HOME for the Android 16 backup settings contracts.')
    sys.exit(0)

stub = '''
import java.util.ArrayList;
import java.util.List;

class BackupTest {
    static String marker;
    static boolean selinux, feature, admin, manufacturer, transport, active, stopped;
    static int probeError, backupCalls, screenUpdates, redirects, finishes, stockLaunches;
    static final int ENOENT = 2, EACCES = 13, EIO = 5;
    static final String BACKUP_SEARCH_INDEX_KEY = "Backup";
    @SuppressWarnings("serial")
    static class ErrnoException extends Exception {
        final int errno;
        ErrnoException(int errno) { this.errno = errno; }
    }
    static class System {
        static String getenv(String name) { check(name.equals("ROYD_CONTAINER")); return marker; }
    }
    static class OsConstants { static final int ENOENT = BackupTest.ENOENT; }
    static class Os {
        static void stat(String path) throws ErrnoException {
            check(path.equals("/sys/fs/selinux/enforce"));
            if (probeError != 0) throw new ErrnoException(probeError);
        }
    }
    static class SELinux { static boolean isSELinuxEnabled() { return selinux; } }
    static class PackageManager {
        static final String FEATURE_BACKUP = "android.software.backup";
        boolean hasSystemFeature(String name) { check(name.equals(FEATURE_BACKUP)); return feature; }
    }
    static class Context {
        PackageManager getPackageManager() { return new PackageManager(); }
    }
    static class R {
        static class xml { static final int privacy_settings = 10, royd_backup_unavailable = 11; }
    }
    static class PrivacySettingsUtils {
        static boolean isAdminUser(Context context) { return admin; }
        static void updatePrivacyBuffer(Context context, PrivacySettingsConfigData data) {
            screenUpdates++;
        }
        /* GUARD */
    }
    static class PrivacySettingsConfigData {
        static PrivacySettingsConfigData getInstance() { return new PrivacySettingsConfigData(); }
    }
    static class BackupSettingsHelper {
        BackupSettingsHelper(Context context) { backupCalls++; }
        boolean isBackupProvidedByManufacturer() { return manufacturer; }
        boolean isIntentProvidedByTransport() { return transport; }
        boolean isBackupServiceActive() { return active; }
    }
    static class Parent extends Context {
        public List<String> getNonIndexableKeys(Context context) {
            return new ArrayList<>(List.of("inherited"));
        }
        void onCreate(Object state) {}
    }
    static class PrivacySettingsActivity {}
    static class Intent {
        Intent(Context context, Class<?> destination) { check(destination == PrivacySettingsActivity.class); }
    }
    static class Screen extends Parent {
        Context getContext() { return this; }
        /* SCREEN */
        /* UPDATE */
        /* SEARCH */
        /* EXCLUDED */
        boolean isFinishing() { return stopped; }
        void startActivityForResult(Intent intent, int request) { check(request == 1); redirects++; }
        void finish() { finishes++; }
        void onCreate(Object savedInstanceState) {
            /* LAUNCH */
            stockLaunches++;
        }
    }
    static void check(boolean condition) { if (!condition) throw new AssertionError(); }
    public static void main(String[] args) {
        Screen screen = new Screen();
        check(!PrivacySettingsUtils.isRoydBackupUnavailable(null));
        int cases = 0;
        for (String m : new String[]{null, "", "0", "true", "1"})
        for (boolean enforcing : new boolean[]{true, false})
        for (int probe : new int[]{0, ENOENT, EACCES, EIO})
        for (int state = 0; state < 64; state++) {
            marker = m; selinux = enforcing; probeError = probe;
            feature = (state & 1) != 0; admin = (state & 2) != 0;
            manufacturer = (state & 4) != 0; transport = (state & 8) != 0;
            active = (state & 16) != 0; stopped = (state & 32) != 0;
            boolean unavailable = "1".equals(m) && !enforcing && probe == ENOENT && !feature;
            check(PrivacySettingsUtils.isRoydBackupUnavailable(screen) == unavailable);
            check(screen.getPreferenceScreenResId() == (unavailable ? 11 : 10));
            backupCalls = screenUpdates = redirects = finishes = stockLaunches = 0;
            screen.updatePrivacySettingsConfigData(screen);
            check(screenUpdates == (!unavailable && admin ? 1 : 0));
            check(screen.isPageSearchEnabled(screen) == (!unavailable && !manufacturer && !transport));
            check(screen.getNonIndexableKeys(screen).equals(unavailable || !active
                    ? List.of("inherited", "Backup") : List.of("inherited")));
            screen.onCreate(null);
            check(backupCalls == (unavailable ? 0 : 2));
            check(redirects == (unavailable && !stopped ? 1 : 0));
            check(finishes == redirects);
            check(stockLaunches == (!unavailable && !stopped ? 1 : 0));
            cases++;
        }
        java.lang.System.out.println("Backup search, direct entry and stock behaviour passed " + cases + " cases");
    }
}
'''
for token, implementation in zip(('GUARD', 'SCREEN', 'UPDATE', 'SEARCH', 'EXCLUDED', 'LAUNCH'),
                                 (guard, screen, update, search, excluded, launch)):
    stub = stub.replace(f"/* {token} */", implementation)
with tempfile.TemporaryDirectory() as path:
    target = Path(path) / 'BackupTest.java'
    target.write_text(stub)
    subprocess.run([f'{jdk}/bin/javac', '-d', path, str(target)], check=True)
    subprocess.run([f'{jdk}/bin/java', '-cp', path, 'BackupTest'], check=True)
