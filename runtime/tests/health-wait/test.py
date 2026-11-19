"""Check health failure evidence without changing acceptance or polling policy."""
from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile
import unittest

RUNNER = Path(sys.argv.pop(1)).resolve()


class HealthWaitTests(unittest.TestCase):
    def run_case(self, mode, timeout=None):
        with tempfile.TemporaryDirectory() as directory:
            base = Path(directory)
            bins = base / 'bin'
            bins.mkdir()
            (base / 'calls').touch()
            (base / 'polls').write_text('0')
            (base / 'clock').write_text('0')
            fixture = {
                'Healthcheck': {'Test': ['CMD', '/vendor/bin/royd-health'],
                                'Interval': 10000000000, 'Timeout': 5000000000,
                                'StartPeriod': 45000000000, 'Retries': 6},
                'State': {'Running': mode != 'stopped', 'Health': {
                    'Status': 'unhealthy', 'FailingStreak': 6, 'Log': [
                        {'Start': '2026-11-19T13:32:50.595902338Z',
                         'End': '2026-11-19T13:32:52.087622084Z',
                         'ExitCode': 1, 'Output': ''},
                        {'Start': '2026-11-19T13:33:02.087622084Z',
                         'End': '2026-11-19T13:33:03.000000000Z',
                         'ExitCode': 1, 'Output': 'line one\n"line two"\n'}]}}}
            if mode == 'none':
                fixture['Healthcheck'] = None
                del fixture['State']['Health']
            if mode == 'recovered-snapshot':
                fixture['State']['Health']['Status'] = 'healthy'
                fixture['State']['Health']['FailingStreak'] = 0
            (base / 'snapshot').write_text(json.dumps(fixture) + '\n')
            docker = '''#!/usr/bin/env python3
from pathlib import Path
import os,sys,json
b=Path(os.environ['HEALTH_TEST_STATE']);mode=os.environ['HEALTH_TEST_MODE']
with (b/'calls').open('a') as f:f.write(json.dumps(sys.argv[1:])+'\\n')
if sys.argv[1]=='logs':print('retained startup diagnostics');raise SystemExit(0)
assert sys.argv[1]=='inspect' and sys.argv[2]=='-f' and sys.argv[4]=='owned-test'
fmt=sys.argv[3]
if fmt=='{{.State.Running}}':print('false' if mode=='stopped' else 'true')
elif fmt.startswith('{{if .State.Health}}'):
 n=int((b/'polls').read_text())+1;(b/'polls').write_text(str(n))
 if mode=='health-read-failure':print('healthy');raise SystemExit(1)
 print({'healthy':'healthy','starting-healthy':'starting' if n==1 else 'healthy',
        'timeout':'starting','none':'none','unexpected':'invalid',
        'recovered':'unhealthy' if n==1 else 'healthy'}.get(mode,'unhealthy'))
elif fmt=='{"Healthcheck":{{json (index .Config "Healthcheck")}},"State":{{json .State}}}':
 if mode=='capture-failure':print('{"Healthcheck":');raise SystemExit(1)
 print((b/'snapshot').read_text(),end='')
else:raise SystemExit(97)
'''
            (bins / 'docker').write_text(docker)
            (bins / 'date').write_text('''#!/usr/bin/env python3
from pathlib import Path
import os
b=Path(os.environ['HEALTH_TEST_STATE']);n=int((b/'clock').read_text());print(n)
(b/'clock').write_text(str(n+(240 if os.environ['HEALTH_TEST_MODE']=='timeout' else 1)))
''')
            (bins / 'sleep').write_text('''#!/usr/bin/env python3
from pathlib import Path
import os,sys,json
with (Path(os.environ['HEALTH_TEST_STATE'])/'calls').open('a') as f:
 f.write(json.dumps(['sleep',*sys.argv[1:]])+'\\n')
''')
            for p in bins.iterdir():
                p.chmod(0o755)
            env = dict(os.environ, PATH=str(bins) + os.pathsep + os.environ['PATH'],
                       HEALTH_TEST_STATE=str(base), HEALTH_TEST_MODE=mode)
            args = ['sh', str(RUNNER), 'owned-test']
            if timeout is not None:
                args.append(timeout)
            result = subprocess.run(args, env=env, capture_output=True, text=True,
                                    timeout=15)
            calls = [json.loads(v) for v in (base / 'calls').read_text().splitlines()]
            return result, calls, fixture, int((base / 'polls').read_text())

    def test_healthy_has_no_failure_snapshot(self):
        for timeout in [None, '0']:
            result, calls, _, polls = self.run_case('healthy', timeout)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(result.stderr, '')
            self.assertEqual(polls, 1)
            self.assertEqual(len(calls), 2)

    def test_polling_and_default_deadline(self):
        result, calls, _, polls = self.run_case('starting-healthy')
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Waiting up to 240 seconds', result.stdout)
        self.assertEqual(polls, 2)
        self.assertEqual([v for v in calls if v[0] == 'sleep'], [['sleep', '2']])

    def test_terminal_failures_retain_the_complete_snapshot(self):
        for mode in ['unhealthy', 'stopped', 'none', 'unexpected', 'timeout',
                     'recovered', 'recovered-snapshot', 'health-read-failure']:
            with self.subTest(mode=mode):
                result, calls, fixture, polls = self.run_case(mode)
                self.assertEqual(result.returncode, 1, result.stderr)
                snapshots = [v for v in result.stderr.splitlines()
                             if v.startswith('{"Healthcheck":')]
                self.assertEqual(len(snapshots), 1, result.stderr)
                self.assertEqual(json.loads(snapshots[0]), fixture)
                self.assertEqual(sum(v[0] == 'inspect' and v[2].startswith('{"Healthcheck":')
                                     for v in calls), 1)
                self.assertLessEqual(polls, 1)
                self.assertFalse(any(v[0] == 'sleep' for v in calls))
                if mode == 'stopped':
                    self.assertIn('retained startup diagnostics', result.stderr)
                if mode == 'timeout':
                    self.assertIn('did not pass within 240 seconds', result.stderr)

    def test_capture_failure_still_rejects_and_reports_incompleteness(self):
        result, _, _, _ = self.run_case('capture-failure')
        self.assertEqual(result.returncode, 1)
        self.assertIn('{"Healthcheck":', result.stderr)
        self.assertIn('could not capture complete Docker health diagnostics', result.stderr)

    def test_invalid_timeout_does_not_inspect(self):
        result, calls, _, _ = self.run_case('healthy', 'invalid')
        self.assertEqual(result.returncode, 2)
        self.assertEqual(calls, [])


unittest.main()
