"""Framework-owned finite TCP quota, callback, GSO and CPU-sharing witness."""
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT/'runtime/tests/network-quota'))
from assess import need
from run import Trial, MAXIMUM, main
from transport import TransportTrial
from policy_limit import PolicyLimitTrial
from policy_usage import PolicyUsageTrial
from assess_policy_transport import assess


class PolicyTransportTrial(TransportTrial, PolicyLimitTrial):
    result_name = 'Framework TCP quota transport'
    extra_required = PolicyLimitTrial.extra_required + (
        'TCP_STATUS', 'TRANSPORT_HEADERS_STATUS', 'TRANSPORT_CLEANUP_STATUS')

    def before_owned_cleanup(self):
        TransportTrial.before_owned_cleanup(self)
        PolicyUsageTrial.before_owned_cleanup(self)

    def workload(self):
        # Retain the complete framework-owned ordinary-UID hard-limit matrix.
        PolicyLimitTrial.workload(self)
        self.manifest['WORKLOAD_STATUS'] = 'fail'
        self.manifest['TCP_STATUS'] = 'fail'
        self.refresh_enabled = False
        old_limit = self.policy_limit
        removed = self.policy('transport-remove-prior-policy', 'remove', old_limit)
        need(removed['policies'] == [], 'prior framework policy removal')
        self.wait(lambda: self.snapshot('transport-prior-max-' +
                  str(self.snapshot_sequence))['post']['quota']['limit'] == MAXIMUM,
                  10, 'prior policy MAX restoration')
        self.policy_touched = False
        fixture = self.prepare_tcp()
        workers = self.start_tcp_workers(fixture)
        baseline = self.policy('transport-baseline-poll', 'poll')
        need(baseline['policies'] == [] and baseline['recorded_bytes'] > 0,
             'transport baseline policy and recorded usage')
        self.policy_limit = baseline['recorded_bytes'] + 50000
        self.policy_touched = True
        installed = self.policy('transport-install-policy', 'set', self.policy_limit)
        need(len(installed['policies']) == 1 and
             installed['policies'][0]['limit'] == self.policy_limit,
             'transport framework policy installation')
        samples = []
        def finite_ready():
            snap = self.tcp_request('transport-finite-' + str(len(samples)))
            samples.append(snap)
            q = snap['post']['quota']
            return q['present'] and q['limit'] == q['remaining'] == 50000
        try:
            self.wait(finite_ready, 10, 'framework-owned 50000-byte TCP allowance')
        finally:
            self.save('transport-install-samples.json', samples)
        self.capture_policy('transport-installed-netpolicy.xml')
        before = self.tcp_request('transport-before')
        callback_before = self.channels[0].request('callbacks')
        self.save('transport-callback-before.json', callback_before)
        opened_boottime_ns = time.clock_gettime_ns(time.CLOCK_BOOTTIME)
        self.transport_opened_realtime_ns = time.time_ns()
        self.save('transport-start-boundary.json', dict(
            boottime_ns=opened_boottime_ns,
            realtime_ns=self.transport_opened_realtime_ns))
        for row in workers:
            row['process'].stdin.write(b'start\n')
            row['process'].stdin.flush()
        convergence = []
        def one_byte_ready():
            snap = self.tcp_request('transport-feedback-' + str(len(convergence)))
            callbacks = self.channels[0].request('callbacks')
            convergence.append(dict(packets=snap, callbacks=callbacks))
            q = snap['post']['quota']
            return q['present'] and q['limit'] == q['remaining'] == 1 \
                and len(callbacks['callbacks']) > len(callback_before['callbacks'])
        try:
            self.wait(one_byte_ready, 5, 'hard-limit callback and conservative one-byte allowance')
        finally:
            self.save('transport-feedback-samples.json', convergence)
        held = convergence[-1]['packets']
        callback_after = convergence[-1]['callbacks']
        time.sleep(.75)
        blocked = self.tcp_request('transport-blocked')
        callback_blocked = self.channels[0].request('callbacks')
        self.save('transport-callback-blocked.json', callback_blocked)
        removal = self.policy('transport-remove-policy', 'remove', self.policy_limit)
        need(removal['policies'] == [], 'owned transport policy removal')
        restored_samples = []
        def max_ready():
            snap = self.tcp_request('transport-max-' + str(len(restored_samples)))
            restored_samples.append(snap)
            q = snap['post']['quota']
            return q['present'] and q['limit'] == MAXIMUM
        try:
            self.wait(max_ready, 5, 'framework MAX restoration after TCP denial')
        finally:
            self.save('transport-restoration-samples.json', restored_samples)
        restored_boottime_ns = time.clock_gettime_ns(time.CLOCK_BOOTTIME)
        need(0 < restored_boottime_ns - opened_boottime_ns <= 5_000_000_000,
             'TCP policy restoration exceeded bounded orchestration window')
        self.policy_touched = False
        self.manifest['POLICY_RESTORE_STATUS'] = 'pass'
        self.capture_policy('transport-restored-netpolicy.xml')
        restored = restored_samples[-1]
        completed = []
        for row in workers:
            need(row['process'].wait(timeout=12) == 0, 'TCP transfer failed after restoration')
            row['log'].close()
            values = [json.loads(line) for line in row['path'].read_text().splitlines()
                      if line.startswith('{')]
            need(len(values) == 2 and values[-1]['event'] == 'tcp-complete',
                 'TCP completion record')
            completed.append(dict(values[-1], ready=row['ready'],
                                  pinned_cpu=row['pinned_cpu'],
                                  actual_cpu_list=row['actual_cpu_list'],
                                  command=row['command']))
        self.wait(lambda: sum(x.get('event') == 'tcp-complete' for x in self.tcp_lines) == 2,
                  3, 'TCP server completion receipts')
        time.sleep(.25)
        after = self.tcp_request('transport-after')
        callback_final = self.channels[0].request('callbacks')
        self.save('transport-callback-final.json', callback_final)
        case = dict(limit=50000, nonce=self.nonce, fixture=fixture,
                    workers=completed,
                    server_receipts=[x for x in self.tcp_lines if x.get('event') == 'tcp-complete'],
                    before=before, held=held, blocked=blocked, restored=restored,
                    after=after, callback_before=callback_before,
                    callback_after=callback_after, callback_blocked=callback_blocked,
                    callback_final=callback_final, removal=removal,
                    opened_boottime_ns=opened_boottime_ns,
                    restored_boottime_ns=restored_boottime_ns)
        self.save('framework-transport-case.json', case)
        self.save('framework-transport-assessment.json', assess(case))
        self.transport_case = case
        self.manifest['TCP_STATUS'] = 'pass'
        self.stop_tcp()
        self.save('transport-window.json', dict(
            opened_realtime_ns=self.transport_opened_realtime_ns,
            closed_realtime_ns=time.time_ns()))
        self.manifest['WORKLOAD_STATUS'] = 'pass'

    def replay_packets(self):
        result = PolicyLimitTrial.replay_packets(self)
        result['tcp'] = assess(json.loads((self.out/'framework-transport-case.json').read_text()))
        return result

    def stop_headers(self):
        Trial.stop_headers(self)
        need(self.transport_case is not None, 'transport case not completed')
        window = json.loads((self.out/'transport-window.json').read_text())
        allowed = set()
        for worker in self.transport_case['workers']:
            local, remote = worker['local'], worker['remote']
            a, ap = local.rsplit(':', 1)
            b, bp = remote.rsplit(':', 1)
            allowed.add((6, a, int(ap), b, int(bp)))
            allowed.add((6, b, int(bp), a, int(ap)))
        count = 0
        for line in (self.header_directory/'headers.jsonl').open():
            row = json.loads(line)
            if not window['opened_realtime_ns'] <= row['kernel_realtime_ns'] \
                    <= window['closed_realtime_ns']:
                continue
            if row.get('family') not in (4, 6):
                continue
            need(row['family'] == 4 and not row['fragmented'],
                 'non-IPv4/fragment traffic during transport window')
            key = (row['protocol'], row['source'], row.get('source_port'),
                   row['destination'], row.get('destination_port'))
            need(key in allowed, 'unrelated IP in transport header window')
            count += 1
        need(count > 0, 'transport header window empty')
        self.save('transport-header-assessment.json', dict(
            status='pass', packets=count, allowed_tuples=sorted(allowed), window=window))
        self.manifest['TRANSPORT_HEADERS_STATUS'] = 'pass'


if __name__ == '__main__':
    sys.exit(main(PolicyTransportTrial))
