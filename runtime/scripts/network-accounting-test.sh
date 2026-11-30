#!/bin/bash
set -euo pipefail
script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
root=$(CDPATH= cd -- "$script_dir/../.." && pwd)
image=${1:-${ROYD_IMAGE:-$($script_dir/default-image.sh standard x86_64)}}
output=${ROYD_ACCOUNTING_OUTPUT_DIR:-$root/.work/network-accounting-$(date -u +%Y%m%dT%H%M%SZ)-$$}
tcp_mode=${ROYD_ACCOUNTING_TCP:-0}
case "$tcp_mode" in 0|1) ;; *) exit 2 ;; esac
policy_mode=${ROYD_ACCOUNTING_POLICY:-0}
case "$policy_mode" in 0|1) ;; *) exit 2 ;; esac
packet_headers=${ROYD_ACCOUNTING_PACKET_HEADERS:-0}
case "$packet_headers" in 0|1) ;; *) exit 2 ;; esac
if [ "$packet_headers" = 1 ] && { [ "$policy_mode" != 1 ] || [ "$tcp_mode" != 0 ]; }; then exit 2; fi
policy_status=not-tested policy_restore_needed=0 fixture_input= fixture_status=not-tested
tcp_status=not-tested
headers_status=not-tested headers_ready=0 header_pid=
container=royd-accounting-$$
volume=$container-data
owned=0 volume_owned=0 pre=0 observer_pid= fixture_pid= host_pid= ns= bpf_root=
workload=not-tested runtime=not-tested detached=not-tested image_id=unknown system_before=
children=() inputs=()
case "${DOCKER_HOST:-unix:///var/run/docker.sock}" in unix://*) ;; *) exit 2 ;; esac
case "$(docker context inspect --format '{{.Endpoints.docker.Host}}')" in unix://*) ;; *) exit 2 ;; esac
case "$output" in ''|/|.|..) exit 2 ;; esac
for command in docker nsenter python3 cc go timeout; do command -v "$command" >/dev/null; done
if docker inspect "$container" >/dev/null 2>&1 || docker volume inspect "$volume" >/dev/null 2>&1; then exit 1; fi
mkdir -p "$(dirname -- "$output")"
mkdir "$output"
output=$(CDPATH= cd -- "$output" && pwd)
snapshot_identity() { docker inspect --format '{{.Id}} {{.State.StartedAt}} {{.State.Running}} {{.RestartCount}} {{.State.OOMKilled}}' "$container"; }
runtime_check() { ROYD_HAL_PROFILE=graphical ROYD_GRAPHICS_BACKEND=software ROYD_RESOURCE_PROFILE=low-memory "$script_dir/assert-runtime.sh" "$container"; }
inspect_accounting() { nsenter --net="/proc/$host_pid/ns/net" "$output/build/observe" inspect "$bpf_root" "$ns"; }
oci() { docker exec "$container" sh -c 'ip -o -4 addr show dev eth0; ip -4 route show table main; ip link show dev eth0; cat /etc/resolv.conf'; }
. "$script_dir/network-accounting-policy.sh"
finish() {
 status=$?
 trap - EXIT HUP INT TERM
 if [ "$policy_restore_needed" = 1 ]; then policy_restore >"$output/policy-failure-restore.log" 2>&1 || status=1; fi
 if [ -n "$header_pid" ]; then
  (set -C; : >"$output/packet-headers/stop") || status=1
  wait "$header_pid" || status=1
  if [ "$headers_ready" = 1 ] && python3 - "$output/packet-headers/result.json" "$ns" <<'PY'
import json,sys
result=json.load(open(sys.argv[1]))
assert result['status']=='pass' and result['namespace']==sys.argv[2]
assert result['frames']==result['packets'] and result['drops']==0 and not result['errors']
PY
  then headers_status=pass; else status=1; fi
  header_pid=
 fi
 for fd in "${inputs[@]}"; do exec {fd}>&-; done
 for child in "${children[@]}"; do wait "$child" || status=1; done
 if [ -n "$observer_pid" ]; then
  touch "$output/observer/stop"
  wait "$observer_pid" || status=1
  observer_pid=
  detached=fail
  if inspect_accounting >"$output/detached.json" 2>"$output/detach.log"; then
   if python3 - "$output/initial.json" "$output/detached.json" <<'PY'
import json,sys
before,after=[json.load(open(p)) for p in sys.argv[1:]]
for key in ('ifindex','map_id','production_links','query'): assert before[key]==after[key],key
PY
   then detached=pass; else status=1; fi
  else status=1; fi
 fi
 if [ -n "$fixture_input" ]; then exec {fixture_input}>&-; fi
 if [ -n "$fixture_pid" ]; then
  kill "$fixture_pid" 2>/dev/null || status=1
  fixture_exit=0
  wait "$fixture_pid" 2>"$output/fixture-stop.log" || fixture_exit=$?
  printf 'EXIT_STATUS=%s\n' "$fixture_exit" >"$output/fixture-stop.env"
  [ "$fixture_exit" = 143 ] || status=1
  fixture_status=fail
  if PYTHONDONTWRITEBYTECODE=1 python3 "$root/runtime/tests/network-accounting/assess.py" "$output" --fixture-socket >"$output/fixture-assessment.json" 2>"$output/fixture-assessment.log"; then fixture_status=pass; else status=1; fi
 fi
 if [ "$pre" = 1 ]; then
  runtime=fail
  if runtime_check >"$output/after-runtime.log" 2>&1; then runtime=pass; else status=1; fi
  snapshot_identity >"$output/identity-after.txt" || status=1
  cmp "$output/identity-before.txt" "$output/identity-after.txt" || status=1
  [ "$system_before" = "$(docker exec "$container" pidof system_server)" ] || status=1
  oci >"$output/oci-after.log" || status=1
  cmp "$output/oci-before.log" "$output/oci-after.log" || status=1
  docker exec "$container" timeout 10 tc qdisc show dev eth0 >"$output/qdisc-after.log" || status=1
  cmp "$output/qdisc-before.log" "$output/qdisc-after.log" || status=1
 fi
 if [ "$owned" = 1 ]; then "$script_dir/container-evidence.sh" "$container" "$output/container" >"$output/capture.log" 2>&1 || status=1; fi
 result=fail
 [ "$status" != 0 ] || result=pass
 printf 'ROYD_ACCOUNTING_EVIDENCE_FORMAT=4\nRESULT_STATUS=%s\nWORKLOAD_STATUS=%s\nTCP_ENABLED=%s\nTCP_STATUS=%s\nPOLICY_ENABLED=%s\nPOLICY_STATUS=%s\nPACKET_HEADERS_STATUS=%s\nFIXTURE_STATUS=%s\nRUNTIME_STATUS=%s\nDETACH_STATUS=%s\nIMAGE_ID=%s\nCOMMAND_EXIT_STATUS=%s\n' "$result" "$workload" "$tcp_mode" "$tcp_status" "$policy_mode" "$policy_status" "$headers_status" "$fixture_status" "$runtime" "$detached" "$image_id" "$status" >"$output/manifest.env"
 if [ "$headers_status" = fail ]; then
  printf '%s\n' 'Packet-header capture failed; retaining owned container and volume' >"$output/cleanup.log"
 else
  if [ "$owned" = 1 ]; then docker rm -f "$container" >"$output/cleanup.log"; fi
  if [ "$volume_owned" = 1 ]; then docker volume rm "$volume" >>"$output/cleanup.log"; fi
 fi
 exit "$status"
}
trap finish EXIT
trap 'exit 130' INT
trap 'exit 143' HUP TERM
image_id=$(docker image inspect --format '{{.Id}}' "$image")
[ "$(docker image inspect --format '{{index .Config.Labels "org.royd.android-version"}} {{index .Config.Labels "org.royd.arch"}} {{index .Config.Labels "org.royd.image-profile"}} {{index .Config.Labels "org.royd.hal-profile"}} {{index .Config.Labels "org.royd.graphics-backend"}}' "$image_id")" = '15 x86_64 standard graphical software' ]
"$script_dir/network-accounting-build.sh" "$output/build" >"$output/build.log" 2>&1
if [ "$policy_mode" = 1 ]; then
 accounting_tree=${ROYD_ANDROID_TEST_TREE:-$root/.work/android-src-15}
 ROYD_ANDROID_TEST_SYSTEM_MODULES=${ROYD_ANDROID_TEST_SYSTEM_MODULES:-$accounting_tree/out/soong/.intermediates/libcore/core-all-system-modules/android_common/system} ROYD_NETWORK_DNS_POLICY=1 "$script_dir/network-dns-build.sh" "$output/policy-build" >"$output/policy-build.log" 2>&1
fi
docker volume create "$volume" >"$output/volume.log"
volume_owned=1
security_args=$("$script_dir/security-args.sh" privileged)
container_args=$("$script_dir/container-args.sh")
profile_args=$(ROYD_RESOURCE_PROFILE=low-memory "$script_dir/profile.sh" default)
# Splitting is limited to trusted repository-generated arguments.
# shellcheck disable=SC2086
docker create $security_args $container_args --name "$container" --network bridge \
 --label org.royd.test=network-accounting --label "org.royd.test.owner=$container" -v "$volume:/data" "$image_id" $profile_args >"$output/create.log"
owned=1
docker start "$container" >>"$output/create.log"
ROYD_BOOT_WAIT_MARKER='ROYD: using delegated cgroup v2 subtree' "$script_dir/wait-for-boot.sh" "$container" 180 >"$output/boot.log" 2>&1
"$script_dir/wait-for-health.sh" "$container" 240 >"$output/health.log" 2>&1
"$script_dir/assert-security.sh" "$container" privileged >"$output/security.log" 2>&1
runtime_check >"$output/before-runtime.log" 2>&1
pre=1
system_before=$(docker exec "$container" pidof system_server)
snapshot_identity >"$output/identity-before.txt"
oci >"$output/oci-before.log"
docker exec "$container" timeout 10 tc qdisc show dev eth0 >"$output/qdisc-before.log"
host_pid=$(docker inspect --format '{{.State.Pid}}' "$container")
case "$host_pid" in ''|0|*[!0-9]*) exit 1 ;; esac
[ "$(docker inspect --format '{{index .Config.Labels "org.royd.test"}} {{index .Config.Labels "org.royd.test.owner"}} {{.HostConfig.NetworkMode}}' "$container")" = "network-accounting $container bridge" ]
ns=$(readlink "/proc/$host_pid/ns/net")
[ "$ns" != "$(readlink /proc/self/ns/net)" ]
[ "$ns" = "$(docker exec "$container" readlink /proc/self/ns/net)" ]
printf 'HOST_PID=%s\nNETNS=%s\n' "$host_pid" "$ns" >"$output/namespace.env"
bpf_root=/proc/$host_pid/root/sys/fs/bpf/netd_shared
inspect_accounting >"$output/initial.json"
docker exec "$container" test ! -e /data/local/tmp/royd-accounting-probe
docker cp "$output/build/traffic" "$container:/data/local/tmp/royd-accounting-probe"
gateway=$(docker inspect --format '{{(index .NetworkSettings.Networks "bridge").Gateway}}' "$container")
tcp_options=()
[ "$tcp_mode" = 0 ] || tcp_options=(-tcp)
if [ "$policy_mode" = 1 ]; then
 tcp_options+=(-policy)
 mkfifo "$output/fixture.input"
 "$output/build/traffic" -mode server -listen "$gateway:0" "${tcp_options[@]}" <"$output/fixture.input" >"$output/fixture.log" 2>&1 &
 fixture_pid=$!
 exec {fixture_input}>"$output/fixture.input"
else
 "$output/build/traffic" -mode server -listen "$gateway:0" "${tcp_options[@]}" >"$output/fixture.log" 2>&1 &
 fixture_pid=$!
fi
for attempt in $(seq 1 100); do grep -q '"event":"ready"' "$output/fixture.log" && break; kill -0 "$fixture_pid"; sleep 0.05; done
readarray -t fixture < <(python3 - "$output/fixture.log" <<'PY'
import json,sys
r=json.loads(open(sys.argv[1]).readline());assert r['event']=='ready'
print(r['address']);print(r['nonce']);print(r['address'].rsplit(':',1)[1]);print(r['tcp_address'])
PY
)
[ "${#fixture[@]}" = 4 ]
observer_options=()
if [ "$tcp_mode" = 1 ]; then observer_options=("${fixture[3]##*:}"); fi
mkdir "$output/observer"
nsenter --net="/proc/$host_pid/ns/net" "$output/build/observe" observe "$bpf_root" "$ns" "$output/build/observe.bpf.o" "$output/observer" "${fixture[2]}" "${observer_options[@]}" >"$output/observer.log" 2>&1 &
observer_pid=$!
wait_file() {
 for attempt in $(seq 1 100); do [ -f "$1" ] && return 0; kill -0 "$observer_pid"; sleep 0.05; done
 printf 'error: observer did not publish %s\n' "$1" >&2
 return 1
}
wait_file "$output/observer/ready.json"
observe_snapshot() {
 (set -C; printf '%s\n' "$1" >"$output/observer/request.tmp")
 ln "$output/observer/request.tmp" "$output/observer/request"
 rm "$output/observer/request.tmp"
 wait_file "$output/observer/$1.json"
}
workload=fail
phases=(1 2 3 4 5)
if [ "$tcp_mode" = 1 ]; then phases+=(6 7); tcp_status=fail; fi
for phase in "${phases[@]}"; do
 mkdir "$output/phase-$phase"
 children=() inputs=()
 uids=(1000); options=(); count=64; address=${fixture[0]}
 case "$phase" in
  1) uids=(0); options=(-raw) ;;
  3) options=(-segmented); count=256 ;;
  4) uids=(0 1000); options=(-segmented); count=256 ;;
  5) options=(-loopback) ;;
  6) options=(-tcp); address=${fixture[3]} ;;
  7) uids=(0 1000); options=(-tcp); address=${fixture[3]} ;;
 esac
 for uid in "${uids[@]}"; do
  pipe=$output/phase-$phase/input-$uid
  mkfifo "$pipe"
  timeout 25 docker exec -i --user "$uid:$uid" "$container" /data/local/tmp/royd-accounting-probe \
   -address "$address" -nonce "${fixture[1]}" -phase "$phase" -uid "$uid" -count "$count" "${options[@]}" <"$pipe" >"$output/phase-$phase/worker-$uid.log" 2>&1 &
  children+=("$!")
  exec {input_fd}>"$pipe"
  inputs+=("$input_fd")
 done
 for uid in "${uids[@]}"; do
  for attempt in $(seq 1 100); do grep -q '"event":"ready"' "$output/phase-$phase/worker-$uid.log" && break; sleep 0.05; done
  grep -q '"event":"ready"' "$output/phase-$phase/worker-$uid.log"
 done
 observe_snapshot "p$phase-before"
 for fd in "${inputs[@]}"; do printf 'start\n' >&"$fd"; exec {fd}>&-; done
 inputs=()
 for child in "${children[@]}"; do wait "$child"; done
 children=()
 observe_snapshot "p$phase-after"
done
PYTHONDONTWRITEBYTECODE=1 python3 "$root/runtime/tests/network-accounting/assess.py" "$output" >"$output/assessment.jsonl" 2>"$output/assessment.log"
workload=pass
if [ "$tcp_mode" = 1 ]; then
 PYTHONDONTWRITEBYTECODE=1 python3 "$root/runtime/tests/network-accounting/assess_tcp.py" "$output" >"$output/tcp-assessment.jsonl" 2>"$output/tcp-assessment.log"
 tcp_status=pass
fi
if [ "$policy_mode" = 1 ]; then
 policy_status=fail
 if [ "$packet_headers" = 1 ]; then
  headers_status=fail
  mkdir "$output/packet-headers"
  ifindex=$(python3 - "$output/initial.json" <<'PY'
import json,sys
value=json.load(open(sys.argv[1]))['ifindex']
assert type(value) is int and value > 1
print(value)
PY
)
  nsenter --net="/proc/$host_pid/ns/net" python3 -B "$root/runtime/tests/network-quota/packet_headers.py" \
   "$output/packet-headers" "$ns" "$ifindex" "$$" >"$output/packet-headers.log" 2>&1 &
  header_pid=$!
  for attempt in $(seq 1 100); do
   [ ! -f "$output/packet-headers/ready.json" ] || break
   kill -0 "$header_pid" || break
   sleep 0.05
  done
  python3 - "$output/packet-headers/ready.json" "$ns" "$ifindex" "$header_pid" <<'PY'
import json,os,sys
value=json.load(open(sys.argv[1]))
assert value['namespace']==sys.argv[2] and value['ifindex']==int(sys.argv[3])
assert value['pid']==int(sys.argv[4]) and value['metadata_format']==3
assert value['requested_receive_buffer_bytes']==0
assert os.readlink('/proc/'+sys.argv[4]+'/ns/net')==sys.argv[2]
PY
  headers_ready=1
 fi
 policy_workload
 policy_status=pass
fi
