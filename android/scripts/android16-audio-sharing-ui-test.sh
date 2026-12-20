#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
patch="$root/android/patches/android-16.0.0_r4/0044-settingslib-skip-unavailable-le-audio-sharing-ui.patch"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

PYTHONDONTWRITEBYTECODE=1 python3 - "$root" "$patch" "$tmp" "${ROYD_ANDROID16_SETTINGS_SOURCE:-}" <<'PY'
from pathlib import Path
import sys

root, patch, output = map(Path, sys.argv[1:4])
sys.path.insert(0, str(root / 'android/tests/fixtures/android15'))
from SettingsSearchPatchFixture import method, sources

prefixes = ('frameworks/base/packages/SettingsLib/',)
stock = sources(patch, prefixes=prefixes)
changed = sources(patch, after=True, prefixes=prefixes)
path, = changed
name = 'isAudioSharingUIAvailable'
before = method(stock[path], name)
after = method(changed[path], name)
guard = method(changed[path], 'isRoydBluetoothUnavailable')
if sys.argv[4]:
    applied = (Path(sys.argv[4]) / path).read_text()
    assert method(applied, name) == after
    assert method(applied, 'isRoydBluetoothUnavailable') == guard

header = '''
class AudioSharingUiTest {
    static String marker;
    static boolean selinux, sharing, developer, invalidAdapter;
    static int probeError, features, previewQueries, capabilityQueries;
    static final int ENOENT = 2, EACCES = 13, EIO = 5;

    @interface Nullable {}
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
    static class OsConstants { static final int ENOENT = AudioSharingUiTest.ENOENT; }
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
    static class PackageManager {
        static final String FEATURE_BLUETOOTH = "android.hardware.bluetooth";
        static final String FEATURE_BLUETOOTH_LE = "android.hardware.bluetooth_le";
        boolean hasSystemFeature(String feature) {
            if (feature.equals(FEATURE_BLUETOOTH)) return (features & 1) != 0;
            check(feature.equals(FEATURE_BLUETOOTH_LE));
            return (features & 2) != 0;
        }
    }
    static class Context {
        PackageManager getPackageManager() { return new PackageManager(); }
        Object getContentResolver() { return this; }
    }
    static class Flags {
        static boolean enableLeAudioSharing() { return sharing; }
        static boolean audioSharingDeveloperOption() { return developer; }
    }
    static boolean getAudioSharingPreviewValue(Object resolver) {
        check(resolver instanceof Context);
        previewQueries++;
        return true;
    }
    static boolean isAudioSharingSupported() {
        capabilityQueries++;
        if (invalidAdapter) throw new NullPointerException("stock missing adapter");
        return true;
    }
'''
methods = before.replace(name, 'stockAvailable', 1) + '\n' + guard + '\n' + after
tests = '''
    record Query(boolean available, boolean failed, int preview, int capability) {}

    static Query observe(boolean stock, Context context) {
        previewQueries = capabilityQueries = 0;
        try {
            boolean available = stock ? stockAvailable(context) : isAudioSharingUIAvailable(context);
            return new Query(available, false, previewQueries, capabilityQueries);
        } catch (NullPointerException e) {
            check(e.getMessage().equals("stock missing adapter"));
            return new Query(false, true, previewQueries, capabilityQueries);
        }
    }

    public static void main(String[] args) {
        for (String value : new String[]{null, "", "0", "true", "1"})
        for (boolean enabled : new boolean[]{false, true})
        for (int error : new int[]{0, ENOENT, EACCES, EIO})
        for (int advertised = 0; advertised < 4; advertised++)
        for (Context context : new Context[]{null, new Context()})
        for (boolean featureFlag : new boolean[]{false, true})
        for (boolean previewFlag : new boolean[]{false, true})
        for (boolean adapterFailure : new boolean[]{false, true}) {
            marker = value;
            selinux = enabled;
            probeError = error;
            features = advertised;
            sharing = featureFlag;
            developer = previewFlag;
            invalidAdapter = adapterFailure;
            var actual = observe(false, context);
            if (context != null && "1".equals(value) && !enabled && error == ENOENT
                    && advertised == 0) {
                check(actual.equals(new Query(false, false, 0, 0)));
            } else {
                check(actual.equals(observe(true, context)));
            }
        }
    }
}
'''
(output / 'AudioSharingUiTest.java').write_text(header + methods + tests)
PY

if [ -z "${ROYD_TEST_JAVA_HOME:-}" ]; then
  printf '%s\n' 'Android 16 Audio Sharing source extracted. Set ROYD_TEST_JAVA_HOME to run the Java contract.'
  exit 0
fi
"$ROYD_TEST_JAVA_HOME/bin/javac" -d "$tmp" "$tmp/AudioSharingUiTest.java"
"$ROYD_TEST_JAVA_HOME/bin/java" -cp "$tmp" AudioSharingUiTest
printf '%s\n' 'Android 16 Audio Sharing availability and stock adapter behaviour passed'
