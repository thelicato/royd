import copy
import sys
import unittest
from pathlib import Path
from types import SimpleNamespace

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT/'runtime/tests/network-quota'))
from transport_test import case as interrupted_case
from assess_policy_transport import assess
from policy_transport import PolicyTransportTrial

MAXIMUM = (1 << 63) - 1


def case():
    value = interrupted_case()
    for name in ('held', 'blocked'):
        value[name]['post']['quota'].update(limit=1, remaining=1, generation=2)
    for name in ('restored', 'after'):
        value[name]['post']['quota']['generation'] = 3
    value['nonce'] = value['fixture']['nonce']
    value['callback_before'] = dict(callbacks=[], sampled_ns=100)
    value['callback_after'] = dict(callbacks=[dict(
        nonce=value['nonce'], name='eth0', interface='eth0', caller_uid=0,
        caller_pid=0, sequence=1, time_ns=150)], sampled_ns=200)
    value['callback_blocked'] = copy.deepcopy(value['callback_after'])
    value['callback_blocked']['sampled_ns'] = 250
    value['callback_final'] = copy.deepcopy(value['callback_blocked'])
    value['callback_final']['sampled_ns'] = 300
    value['removal'] = dict(operation='remove', uid=0, pid=50, policies=[])
    value['restored_boottime_ns'] = 5_000_000_001
    return value


class FrameworkTransportAssessment(unittest.TestCase):
    def test_cleanup_requires_both_transport_and_policy_restoration(self):
        value = SimpleNamespace(transport_cleanup_ok=True, policy_touched=True,
                                manifest={'POLICY_RESTORE_STATUS': 'fail'})
        with self.assertRaises(ValueError):
            PolicyTransportTrial.before_owned_cleanup(value)
        value.manifest['POLICY_RESTORE_STATUS'] = 'pass'
        PolicyTransportTrial.before_owned_cleanup(value)
        value.transport_cleanup_ok = False
        with self.assertRaises(ValueError):
            PolicyTransportTrial.before_owned_cleanup(value)

    def test_denial_callback_and_full_recovery(self):
        result = assess(case())
        self.assertEqual(result['status'], 'pass')
        self.assertEqual(result['denied_gso'], 1)
        self.assertEqual(result['finite_egress_cpus'], [0, 1])

    def test_repeated_one_byte_feedback_preserves_denial(self):
        value = case()
        event = copy.deepcopy(value['callback_after']['callbacks'][0])
        event.update(sequence=2, time_ns=230)
        value['callback_blocked']['callbacks'].append(event)
        value['callback_final']['callbacks'].append(event)
        value['blocked']['post']['quota']['generation'] = 3
        for stage in ('restored', 'after'):
            value[stage]['post']['quota']['generation'] = 4
        self.assertEqual(assess(value)['status'], 'pass')

    def test_named_global_alert_coexists_with_hard_limit(self):
        value = case()
        event = copy.deepcopy(value['callback_after']['callbacks'][0])
        event.update(name='globalAlert', sequence=2, time_ns=180)
        for stage in ('callback_after', 'callback_blocked', 'callback_final'):
            value[stage]['callbacks'].append(event)
        result = assess(value)
        self.assertEqual(result['hard_callbacks'], 1)
        self.assertEqual(result['global_callbacks'], 1)

    def test_failures_cannot_be_relabelled(self):
        mutations = {
            'no_callback': lambda c: c['callback_after']['callbacks'].clear(),
            'global_without_hard_limit': lambda c: c['callback_after']['callbacks'][0].update(
                name='globalAlert'),
            'foreign_callback': lambda c: c['callback_after']['callbacks'][0].update(interface='wlan0'),
            'lost_callback': lambda c: c['callback_blocked']['callbacks'].clear(),
            'full_regrant': lambda c: c['blocked']['post']['quota'].update(limit=MAXIMUM,
                                                                           remaining=MAXIMUM),
            'leaked_packet': lambda c: c['blocked']['post']['tcp'][1].append(
                copy.deepcopy(c['after']['post']['tcp'][1][2])),
            'wrong_payload': lambda c: c['workers'][0].update(upload_sha256='0'*64),
            'wrong_admitted_bytes': lambda c: c['after']['post']['quota_admitted'].update(bytes=1),
            'single_cpu': lambda c: [row.update(cpu=0) for row in
                                     c['blocked']['pre']['tcp'][1]],
            'late_restoration': lambda c: c.update(restored_boottime_ns=5_000_000_002),
        }
        for name, mutate in mutations.items():
            with self.subTest(name=name):
                value = case()
                mutate(value)
                with self.assertRaises(ValueError):
                    assess(value)


if __name__ == '__main__':
    unittest.main()
