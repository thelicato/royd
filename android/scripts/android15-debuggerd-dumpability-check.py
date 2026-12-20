#!/usr/bin/env python3
"""Exercise debuggerd's gated restoration using the applied C++ implementation."""
import argparse
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PATCHES = {
    '15': 'android-15.0.0_r36/0096-debuggerd-restore-secure-container-dumpability.patch',
    '16': 'android-16.0.0_r4/0046-debuggerd-restore-secure-container-dumpability.patch',
}
RELATIVE = Path('system/core/debuggerd/handler/debuggerd_handler.cpp')
MARKER = 'ROYD: disabling inherited root-only dumpability after diagnostics'


def function(source, signature):
    start = source.index(signature)
    opening = source.index('{', start)
    depth = 1
    for end in range(opening + 1, len(source)):
        depth += (source[end] == '{') - (source[end] == '}')
        if depth == 0:
            return source[start:end + 1]
    raise AssertionError(signature)


HARNESS = r'''
#include <cassert>
#include <cerrno>
#include <climits>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <initializer_list>
#include <stdexcept>
#include <sys/prctl.h>
#include <unistd.h>
static const char* marker;
static int probe_error, probes, set_error, wanted, sets, warnings;
static const char* mockGetenv(const char* name) {
  assert(!strcmp(name, "ROYD_CONTAINER")); return marker;
}
static int mockAccess(const char* path, int mode) {
  assert(!strcmp(path, "/sys/fs/selinux/enforce") && mode == F_OK);
  probes++; errno = probe_error; return probe_error ? -1 : 0;
}
static int mockPrctl(int option, int value) {
  assert(option == PR_SET_DUMPABLE && value == wanted); sets++;
  if (set_error || (value != 0 && value != 1)) {
    errno = set_error ? set_error : EINVAL; return -1;
  }
  return 0;
}
static void fatal_errno(const char* text) {
  assert(!strcmp(text, "failed to restore dumpable"));
  throw std::runtime_error(text);
}
static void mockLog(int priority, const char* tag, const char* text) {
  assert(priority == 4 && !strcmp(tag, "libc") && !strcmp(text, "MARKER")); warnings++;
}
#define getenv mockGetenv
#define access mockAccess
#define prctl mockPrctl
#define async_safe_format_log mockLog
#define ANDROID_LOG_INFO 4
HELPER
static void restore(int orig_dumpable) {
RESTORE
}
int main() {
  int successful_fallbacks = 0, cases = 0;
  for (int original : {-1, 0, 1, 2, 3, INT_MAX}) {
    for (const char* value : {static_cast<const char*>(nullptr), "", "0", "01", "true", "1 ", "1"}) {
      for (int error : {0, ENOENT, EACCES, EIO, ENOTDIR}) {
        // Failures precede the successful case, including the first fallback.
        for (int setter_error : {EPERM, EINVAL, ENOSYS, 0}) {
          marker = value; probe_error = error; set_error = setter_error;
          bool exact_marker = value && !strcmp(value, "1");
          bool gated = original == 2 && exact_marker && error == ENOENT;
          probes = sets = 0; wanted = gated ? 0 : original;
          errno = EBUSY;
          assert(royd_disable_secure_dumpability(original) == gated);
          assert(errno == EBUSY);
          assert(probes == (original == 2 && exact_marker ? 1 : 0));
          probes = 0;
          bool failed = false;
          try { restore(original); } catch (const std::runtime_error&) { failed = true; }
          bool should_fail = setter_error || (wanted != 0 && wanted != 1);
          assert(failed == should_fail && sets == 1);
          assert(probes == (original == 2 && exact_marker ? 1 : 0));
          if (failed) assert(errno == (setter_error ? setter_error : EINVAL));
          else assert(errno == EBUSY);
          if (gated && !failed) successful_fallbacks++;
          assert(warnings == (successful_fallbacks ? 1 : 0));
          cases++;
        }
      }
    }
  }
  // A second real on-demand invocation still restores, without another marker.
  marker = "1"; probe_error = ENOENT; set_error = 0; wanted = 0; sets = 0;
  restore(2); assert(sets == 1 && warnings == 1);
  printf("debuggerd dumpability: %d gate/error cases passed\n", cases);
}
'''


def self_test(version, applied=None):
    patch_path = ROOT / "android/patches" / PATCHES[version]
    sys.dont_write_bytecode = True
    spec = importlib.util.spec_from_file_location('patch_context', ROOT / 'android/tests/fixtures/android15/SettingsSearchPatchFixture.py')
    fixture = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(fixture)
    before = fixture.sources(patch_path, prefixes=('system/core/debuggerd/',))
    with tempfile.TemporaryDirectory() as directory:
        tmp = Path(directory)
        for relative, text in before.items():
            path = tmp / relative
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_text(text)
        subprocess.run(['patch', '--batch', '--fuzz=0', '-p1', '-i', str(patch_path)], cwd=tmp,
                       check=True, stdout=subprocess.DEVNULL)
        source = (tmp / RELATIVE).read_text()
        helper = function(source, 'static bool royd_disable_secure_dumpability(')
        start = source.index('  // Mode 2 cannot be set through prctl.')
        end = source.index('\n  // Restore PR_SET_PTRACER', start)
        restore = source[start:end]
        if applied:
            real = (applied / RELATIVE).read_text()
            assert function(real, 'static bool royd_disable_secure_dumpability(') == helper
            assert real[real.index('  // Mode 2 cannot be set through prctl.'):real.index('\n  // Restore PR_SET_PTRACER', real.index('  // Mode 2 cannot be set through prctl.'))] == restore
        harness = HARNESS.replace('MARKER', MARKER).replace('HELPER', helper).replace('RESTORE', restore)
        # Mutations must break either strict gating or conservative restoration.
        mutations = [
            ('production', harness, True),
            ('restore-two', harness.replace('royd_secure_dumpable ? 0 : orig_dumpable', 'orig_dumpable'), False),
            ('leave-ptrace-enabled', harness.replace('royd_secure_dumpable ? 0 : orig_dumpable', 'royd_secure_dumpable ? 1 : orig_dumpable'), False),
            ('accept-any-probe-failure', harness.replace(' && errno == ENOENT', ''), False),
            ('accept-any-marker', harness.replace('strcmp(container, "1") == 0', 'container[0] != 0'), False),
        ]
        for name, text, passing in mutations:
            path = tmp / (name + '.cpp')
            path.write_text(text)
            binary = tmp / name
            subprocess.run([os.environ.get('CXX', 'c++'), '-std=c++17', '-Wall', '-Wextra', '-Werror', str(path), '-o', str(binary)], check=True)
            result = subprocess.run([str(binary)], capture_output=True, text=True)
            assert (result.returncode == 0) == passing, (name, result.stdout, result.stderr)
            if passing:
                print(result.stdout, end='')
        bins = tmp / 'bin'
        bins.mkdir()
        docker = bins / 'docker'
        docker.write_text("#!/usr/bin/env python3\nimport os,sys\nif sys.argv[1:]==['exec','owned','pidof','audioserver']:print('199')\nelif sys.argv[1:]==['logs','owned']:print(os.environ['DUMPABILITY_HISTORY'])\nelse:raise SystemExit(97)\n")
        docker.chmod(0o755)
        assertion = ROOT / 'runtime/scripts' / f'assert-android{version}-log-history.sh'
        args = [str(assertion), 'owned']
        if version == '15':
            args += ['software', 'graphical']
        for history, expected in [('', 0), (MARKER, 0),
                ('libc: failed to restore dumpable: Invalid argument', 1),
                ('libc: failed to set dumpable: Operation not permitted', 1),
                ('libc: failed to restore traceable: Operation not permitted', 1),
                ('unrelated service: dumpable state unavailable', 0)]:
            env = dict(os.environ, PATH=str(bins) + os.pathsep + os.environ['PATH'], DUMPABILITY_HISTORY=history)
            result = subprocess.run(args, env=env, capture_output=True)
            assert result.returncode == expected, result.stdout + result.stderr
            if expected:
                if version == '15':
                    assert b'debuggerd could not restore diagnostic access' in result.stderr
                else:
                    assert b'Android 16 runtime failure history check failed' in result.stderr
                    assert history.encode() in result.stdout
    print(f'Android {version} debuggerd dumpability contracts passed')


if __name__ == '__main__':
    import resource
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--self-test', action='store_true', required=True)
    parser.add_argument('--android', choices=PATCHES, default='15')
    parser.add_argument('applied', type=Path, nargs='?')
    options = parser.parse_args()
    self_test(options.android, options.applied)
