"""Exercise read-only kernel registration checks and the production preflight."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import tempfile
import unittest

ROOT = Path(sys.argv.pop(1))
LIBRARY = ROOT / 'runtime/scripts/misc-registration-lib.sh'


class RegistrationTests(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.base = Path(self.tmp.name)
        self.sys = self.base / 'sys'
        self.proc = self.base / 'misc'
        self.proc.write_text('236 device-mapper\n237 loop-control\n')
        for driver, minor in [('loop-control', 237), ('device-mapper', 236)]:
            p = self.sys / driver / 'dev'
            p.parent.mkdir(parents=True)
            p.write_text(f'10:{minor}\n')

    def probe(self, driver='loop-control', fail_path=''):
        # Failed reads can emit a valid-looking prefix. The production function
        # must still reject their non-zero status.
        code = '''
fail_path=$5
cat() {
  if [ "$1" = "$fail_path" ]; then command cat "$1"; return 1; fi
  command cat "$@"
}
. "$1"
apex_misc_registration "$2" "$3" "$4"
'''
        return subprocess.run(['sh', '-eu', '-c', code, 'probe', str(LIBRARY),
                               driver, str(self.sys), str(self.proc), str(fail_path)],
                              capture_output=True, text=True)

    def test_registered_controls(self):
        for name, expected in [('loop-control', '10:237\n'), ('device-mapper', '10:236\n')]:
            with self.subTest(name=name):
                result = self.probe(name)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(result.stdout, expected)

    def test_registered_identity_not_fixed_minor(self):
        (self.sys / 'loop-control/dev').write_text('10:300\n')
        self.proc.write_text('300 loop-control\n236 device-mapper\n')
        self.assertEqual(self.probe().stdout, '10:300\n')
        self.assertEqual(self.probe().returncode, 0)

    def test_sysfs_and_proc_must_both_match(self):
        for text in ['', '236 device-mapper\n', '238 loop-control\n',
                     '237 loop-control-old\n', '237 loop-control extra\n',
                     '237e0 loop-control\n', '0237 loop-control\n',
                     '237 loop-control\n237 other\n',
                     '237 loop-control\n238 loop-control\n']:
            with self.subTest(table=text):
                self.proc.write_text(text)
                self.assertNotEqual(self.probe().returncode, 0)

    def test_node_metadata_without_sysfs_is_insufficient(self):
        (self.sys / 'loop-control/dev').unlink()
        result = self.probe()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('cannot verify registration', result.stderr)

    def test_missing_proc(self):
        self.proc.unlink()
        self.assertNotEqual(self.probe().returncode, 0)

    def test_malformed_device_identity(self):
        for value in ['', '7:237', '10:', '10:0237', '10:-1', '10:237:0', '10:237\nbad']:
            with self.subTest(identity=value):
                (self.sys / 'loop-control/dev').write_text(value)
                self.assertNotEqual(self.probe().returncode, 0)

    def test_partial_failed_reads(self):
        for path in [self.sys / 'loop-control/dev', self.proc]:
            with self.subTest(path=path):
                result = self.probe(fail_path=path)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(result.stdout, '')

    def test_unknown_control(self):
        self.assertNotEqual(self.probe('../loop-control').returncode, 0)

    def test_production_host_check(self):
        # Copy the production scripts unchanged. Only external readers/daemon
        # access use fixtures; there is no production path-override switch.
        repo = self.base / 'repo'
        scripts = repo / 'runtime/scripts'
        scripts.mkdir(parents=True)
        (repo / 'android').mkdir()
        for name in ['host-check.sh', 'misc-registration-lib.sh']:
            shutil.copy2(ROOT / 'runtime/scripts' / name, scripts / name)
        shutil.copy2(ROOT / 'android/baseline.env', repo / 'android/baseline.env')
        bins = self.base / 'bin'
        bins.mkdir()
        real_cat, real_awk = shutil.which('cat'), shutil.which('awk')

        def executable(name, text):
            path = bins / name
            path.write_text(text)
            path.chmod(0o755)

        executable('docker', '#!/bin/sh\n[ "$*" = info ]\n')
        executable('cat', f'''#!/usr/bin/env python3
import os,sys
from pathlib import Path
p=sys.argv[1]
if p=='/proc/misc':p={str(self.proc)!r}
elif p.startswith('/sys/class/misc/'):p=str(Path({str(self.sys)!r})/p.removeprefix('/sys/class/misc/'))
os.execv({real_cat!r},[{real_cat!r},p])
''')
        executable('awk', f'''#!/usr/bin/env python3
import os,sys
if sys.argv[-1]=='/proc/filesystems':raise SystemExit(0)
os.execv({real_awk!r},[{real_awk!r},*sys.argv[1:]])
''')
        forbidden = self.base / 'forbidden'
        for name in ['modprobe', 'losetup', 'dmsetup', 'mknod', 'mount']:
            executable(name, f'#!/bin/sh\nprintf invoked >"{forbidden}"\nexit 99\n')
        env = dict(os.environ, PATH=str(bins) + os.pathsep + os.environ['PATH'],
                   ROYD_ANDROID_VERSION='15', ROYD_SECURITY_MODE='privileged',
                   ROYD_GRAPHICS_BACKEND='software')

        def run():
            return subprocess.run([str(scripts / 'host-check.sh')], env=env,
                                  capture_output=True, text=True)

        passed = run()
        self.assertEqual(passed.returncode, 0, passed.stdout + passed.stderr)
        self.assertIn('loop-control kernel registration: 10:237', passed.stdout)
        self.assertIn('device-mapper kernel registration: 10:236', passed.stdout)
        (self.sys / 'loop-control/dev').unlink()
        failed = run()
        self.assertNotEqual(failed.returncode, 0)
        self.assertIn('loop-control registration unavailable', failed.stdout)
        self.assertIn('device-mapper kernel registration: 10:236', failed.stdout)
        # The new checks apply only to the active Android 15 baseline.
        env['ROYD_ANDROID_VERSION'] = '14'
        self.assertEqual(run().returncode, 0)
        self.assertFalse(forbidden.exists())


unittest.main()
