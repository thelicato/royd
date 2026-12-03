"""Independent packet, callback and stream assessment for framework-owned TCP quota."""
from collections import Counter

from assess_transport import (STREAM_BYTES, TCP_FIELDS, delta, endpoint, payload_hash,
                              source, stream_coverage, tcp_cost, totals)

MAXIMUM = (1 << 63) - 1


def need(value, reason):
    if not value:
        raise ValueError(reason)


def assess(case):
    before, held, blocked, restored, after = (case[k] for k in
        ('before', 'held', 'blocked', 'restored', 'after'))
    limit = case['limit']
    need(limit == 50000, 'unexpected finite TCP allowance')
    for snap in (held, blocked, restored, after):
        for role in ('pre', 'post'):
            source(before[role], snap[role])
    for snap in (before, held, blocked, restored, after):
        for key in ('map_id', 'drops_map_id'):
            need(snap['post']['quota'][key] == before['post']['quota'][key],
                 'TCP quota source changed')
        need(snap['post']['quota_admitted']['map_id'] ==
             before['post']['quota_admitted']['map_id'], 'TCP admitted source changed')
    for a, b in zip((before, held, blocked, restored),
                    (held, blocked, restored, after)):
        for role in ('pre', 'post'):
            delta(a[role]['tcp'], b[role]['tcp'])
    initial = before['post']['quota']
    need(initial['present'] and initial['limit'] == initial['remaining'] == limit
         and initial['invalid'] == initial['contention'] == 0, 'finite TCP policy')
    for snap in (held, blocked):
        q = snap['post']['quota']
        need(q['present'] and q['limit'] == q['remaining'] == 1
             and q['generation'] > initial['generation']
             and q['invalid'] == q['contention'] == 0,
             'framework one-byte denial did not hold')
    need(held['post']['quota']['generation'] <= blocked['post']['quota']['generation'],
         'one-byte policy generation regressed')
    for snap in (restored, after):
        q = snap['post']['quota']
        need(q['present'] and q['limit'] == MAXIMUM
             and q['generation'] > blocked['post']['quota']['generation']
             and q['invalid'] == q['contention'] == 0,
             'framework MAX restoration')
    need(restored['post']['quota']['generation'] == after['post']['quota']['generation']
         and after['post']['quota']['remaining'] <= restored['post']['quota']['remaining'],
         'unrecorded restoration reset')
    removal = case['removal']
    need(removal['operation'] == 'remove' and removal['uid'] == 0
         and removal['pid'] > 1 and removal['policies'] == [],
         'framework policy removal receipt')
    need(0 < case['restored_boottime_ns'] - case['opened_boottime_ns'] <= 5_000_000_000,
         'TCP restoration exceeded bounded orchestration window')
    old = case['callback_before']
    need(old['sampled_ns'] > 0 and len(old['callbacks']) <= 32,
         'prior hard-limit callback bound')
    previous = old
    for stage in ('callback_after', 'callback_blocked', 'callback_final'):
        current = case[stage]
        need(previous['sampled_ns'] <= current['sampled_ns']
             and len(previous['callbacks']) <= len(current['callbacks']) <= 64
             and current['callbacks'][:len(previous['callbacks'])] == previous['callbacks'],
             'hard-limit callback ledger changed')
        prior_time = 0
        for index, event in enumerate(current['callbacks'], 1):
            need(event['nonce'] == case['nonce']
                 and event['name'] in ('eth0', 'globalAlert')
                 and event['interface'] == 'eth0'
                 and event['caller_uid'] == event['caller_pid'] == 0
                 and event['sequence'] == index
                 and prior_time <= event['time_ns'] <= current['sampled_ns']
                 and event['time_ns'] > 0,
                 'hard-limit callback identity')
            prior_time = event['time_ns']
            if index > len(old['callbacks']):
                need(case['opened_boottime_ns'] <= event['time_ns'],
                     'transport callback preceded TCP start')
        previous = current
    new_events = case['callback_final']['callbacks'][len(old['callbacks']):]
    need(any(event['name'] == 'eth0' for event in
             case['callback_after']['callbacks'][len(old['callbacks']):]),
         'missing real TCP hard-limit callback')
    held_pre = delta(held['pre']['tcp'], blocked['pre']['tcp'])
    held_post = delta(held['post']['tcp'], blocked['post']['tcp'])
    need(sum(map(len, held_pre)) > 0 and not any(held_post),
         'no observed TCP denial while one-byte policy held')
    pre_rows = delta(before['pre']['tcp'], after['pre']['tcp'])
    post_rows = delta(before['post']['tcp'], after['post']['tcp'])
    pre, post = totals(pre_rows), totals(post_rows)
    denied_gso = 0
    key = lambda r: tuple((k, r[k]) for k in sorted(TCP_FIELDS - {'cpu'}))
    for incoming, outgoing in zip(pre_rows, post_rows):
        seen, admitted = Counter(map(key, incoming)), Counter(map(key, outgoing))
        need(all(seen[k] >= n for k, n in admitted.items()),
             'post-hook TCP record lacks a pre-hook counterpart')
        rejected = seen - admitted
        for row in incoming:
            name = key(row)
            if rejected[name] and tcp_cost(row)['gso']:
                denied_gso += 1
                rejected[name] -= 1
    need(denied_gso > 0, 'no real rejected TCP GSO aggregate')
    need(all(x['gso_skbs'] > 0 for x in post),
         'missing admitted TCP segmentation in a direction')
    need(len(post[1]['cpus']) >= 2, 'no multi-CPU admitted egress')
    finite_rows = delta(before['pre']['tcp'], blocked['pre']['tcp'])
    finite_cpus = sorted({row['cpu'] for row in finite_rows[1]})
    need(len(finite_cpus) >= 2, 'no multi-CPU egress under finite policy')
    accounting = [b - a for a, b in zip(before['pre']['counters'],
                                        after['pre']['counters'])]
    need(accounting == [pre[0]['packets'], pre[0]['ip_bytes'],
                        pre[1]['packets'], pre[1]['ip_bytes']],
         'TCP accounting differs from independent packet metadata')
    a, b = before['post']['quota_admitted'], after['post']['quota_admitted']
    admitted = b['bytes'] - a['bytes']
    need(admitted == sum(x['ip_bytes'] for x in post),
         'TCP admitted bytes differ from independent post hook')
    new_use = MAXIMUM - after['post']['quota']['remaining']
    old_use = admitted - new_use
    need(0 <= old_use <= limit, 'old finite generation exceeded allowance')
    workers = case['workers']
    receipts = case['server_receipts']
    need(len(workers) == len(receipts) == 2 and {w['uid'] for w in workers} == {0, 1000},
         'distinct TCP workers and receipts')
    need(len({w['ready']['pid'] for w in workers}) == 2
         and len({w['pinned_cpu'] for w in workers}) == 2
         and max(w['start_ns'] for w in workers) < min(w['end_ns'] for w in workers),
         'TCP workers did not overlap on distinct CPUs')
    server = endpoint(case['fixture']['tcp_address'])
    flows = {}
    for w in workers:
        ready = w['ready']
        need(ready['event'] == 'ready' and ready['uid'] == ready['gid'] == w['uid']
             and ready['pid'] > 1 and ready['cgroup'].strip() == '0::/royd/init'
             and w['actual_cpu_list'] == str(w['pinned_cpu']),
             'TCP worker identity')
        if w['uid'] == 1000:
            need(int(ready['cap_eff'], 16) == 0, 'system UID worker retained capabilities')
        need(w['event'] == 'tcp-complete' and w['phase'] == 7
             and w['payload_bytes'] == STREAM_BYTES and endpoint(w['remote']) == server,
             'TCP completion receipt')
        matches = [r for r in receipts if r['uid'] == w['uid']]
        need(len(matches) == 1 and matches[0]['peer'] == w['local']
             and matches[0]['phase'] == 7 and matches[0]['payload_bytes'] == STREAM_BYTES,
             'server receipt identity')
        for field, reply in (('upload_sha256', 0), ('download_sha256', 1)):
            need(w[field] == matches[0][field] ==
                 payload_hash(case['fixture']['nonce'], w['uid'], reply),
                 'TCP payload integrity')
        local = endpoint(w['local'])
        need(local not in flows and any(
             (r['source'], r['source_port']) == local and
             (r['destination'], r['destination_port']) == server
             for r in finite_rows[1]), 'worker did not compete under finite policy')
        flows[local] = [[], []]
    for direction, records in enumerate(post_rows):
        for row in records:
            local = ((row['destination'], row['destination_port']) if direction == 0
                     else (row['source'], row['source_port']))
            remote = ((row['source'], row['source_port']) if direction == 0
                      else (row['destination'], row['destination_port']))
            need(local in flows and remote == server, 'foreign TCP flow')
            flows[local][direction].append(row)
    for directions in flows.values():
        for records in directions:
            stream_coverage(records)
    return dict(status='pass', scope='framework-owned-finite-tcp-quota-recovery',
                pre=pre, post=post, denied_gso=denied_gso,
                finite_egress_cpus=finite_cpus, old_generation_admitted=old_use,
                hard_callbacks=sum(event['name'] == 'eth0' for event in new_events),
                global_callbacks=sum(event['name'] == 'globalAlert' for event in new_events))
