#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
cd "$root"

run() {
  printf '\n==> %s\n' "$*"
  "$@"
}

run ./scripts/check-repo.sh
run ./scripts/check-repo-test.sh
run ./scripts/check-runtime.sh
run ./scripts/build-helper-test.sh
run ./android/scripts/version-test.sh
run ./android/scripts/builder-family-test.sh
run ./android/scripts/sync-contract-test.sh
run ./android/scripts/aosp-shell-test.sh
run ./android/scripts/profile-test.sh
run ./android/scripts/profile-policy-test.sh
run ./android/scripts/hal-profile-test.sh
run ./android/scripts/contract-test.sh
run ./android/scripts/vintf-contract-test.sh
run ./android/scripts/android15-build-readiness-test.sh
run ./android/scripts/android15-container-init-test.sh
run ./android/scripts/android15-property-peer-context-container-test.sh
run ./android/scripts/android16-property-peer-context-container-test.sh
run ./android/scripts/android15-servicemanager-container-test.sh
run ./android/scripts/android16-servicemanager-container-test.sh
run ./android/scripts/android15-binder-security-context-test.sh
run ./android/scripts/android15-vold-container-test.sh
run ./android/scripts/android15-system-suspend-container-test.sh
run ./android/scripts/android16-system-suspend-container-test.sh
run ./android/scripts/android15-keystore2-container-test.sh
run python3 ./android/scripts/android16-keystore2-container-test.py
run ./android/scripts/android15-zygote-app-data-container-test.sh
run ./android/scripts/android16-zygote-app-data-test.sh
run ./android/scripts/android15-zygote-system-server-container-test.sh
run ./android/scripts/android16-zygote-system-server-container-test.sh
run ./android/scripts/android15-debug-kernel-config-container-test.sh
run python3 ./android/scripts/android16-debug-kernel-config-container-test.py
run ./android/scripts/android15-installd-app-data-container-test.sh
run ./android/scripts/android16-installd-app-data-test.sh
run ./android/scripts/android15-logd-scheduling-container-test.sh
run ./android/scripts/android15-netbpfload-container-test.sh
run ./android/scripts/android16-netbpfload-container-test.sh
run ./android/scripts/android16-netd-cgroup-container-test.sh
run ./android/scripts/android15-memfd-container-test.sh
run ./android/scripts/android16-memfd-container-test.sh
run ./android/scripts/android16-vold-user-storage-test.sh
run ./android/scripts/android15-mediaextractor-memfd-container-test.sh
run ./android/scripts/android15-netd-iptables-container-test.sh
run ./android/scripts/android16-netd-iptables-container-test.sh
run ./android/scripts/android16-clat-bpf-label-test.sh
run ./android/scripts/android16-aconfig-mount-test.sh
run ./android/scripts/android15-interface-accounting-container-test.sh
run ./android/scripts/android15-global-alert-container-test.sh
run ./android/scripts/android15-interface-quota-container-test.sh
run ./android/scripts/android15-interface-alert-container-test.sh
run ./android/scripts/android15-quota-events-container-test.sh
run ./android/scripts/android15-atomic-quota-container-test.sh
run ./android/scripts/android15-quota-readiness-container-test.sh
run ./android/scripts/android15-network-policy-oci-stats-test.sh
run ./android/scripts/android15-clat-bpf-container-test.sh
run ./android/scripts/android15-network-stats-rcu-container-test.sh
run ./android/scripts/android-packet-rcu-container-test.sh 15
run ./android/scripts/android-packet-rcu-container-test.sh 16
run ./android/scripts/android15-init-stdio-container-test.sh
run ./android/scripts/android16-init-stdio-container-test.sh
run ./android/scripts/android15-oci-network-route-test.sh
run ./android/scripts/android16-oci-network-route-test.sh
run ./android/scripts/android15-cgroup-v2-container-test.sh
run ./android/scripts/android15-cgroup-delegation-container-test.sh
run ./android/scripts/android16-cgroup-delegation-test.sh
run ./android/scripts/android16-resource-profile-container-test.sh
run ./android/scripts/android15-dropbox-boot-container-test.sh
run ./android/scripts/android15-tether-stats-container-test.sh
run ./android/scripts/android15-inet-diag-container-test.sh
run ./android/scripts/android16-inet-diag-container-test.sh
run ./android/scripts/android15-preboot-service-wtf-container-test.sh
run ./android/scripts/android15-ethernet-feature-probe-container-test.sh
run ./android/scripts/android15-package-list-selinux-container-test.sh
run ./android/scripts/android15-cpu-monitor-container-test.sh
run ./android/scripts/android15-psi-monitor-container-test.sh
run ./android/scripts/android15-service-manager-blocking-test.sh
run ./android/scripts/android15-resource-profile-container-test.sh
run ./android/scripts/android15-artd-overlay-container-test.sh
run ./android/scripts/android15-metadata-fsverity-container-test.sh
run ./android/scripts/android15-legacy-cgroup-profile-container-test.sh
run ./android/scripts/android15-statsd-container-test.sh
run ./android/scripts/android15-memory-events-container-test.sh
run ./android/scripts/android16-memory-isolation-test.sh
run ./android/scripts/android15-task-persister-container-test.sh
run ./android/scripts/android15-host-power-container-test.sh
run ./android/scripts/init-host-controls-test.sh 15
run ./android/scripts/init-host-controls-test.sh 16
run ./android/scripts/android16-init-sysrq-container-test.sh
run ./android/scripts/android16-init-tracing-isolation-test.sh
run ./android/scripts/android16-init-service-labels-test.sh
run ./android/scripts/android16-ueventd-coldboot-test.sh
run ./android/scripts/android16-apex-block-devices-test.sh
run ./android/scripts/android15-framework-readiness-container-test.sh
run ./android/scripts/android15-settings-hardware-container-test.sh
run ./android/scripts/android15-settings-emergency-test.sh
run ./android/scripts/android15-settings-search-container-test.sh
run ./android/scripts/android15-settings-service-container-test.sh
run ./android/scripts/android16-settings-hotspot-search-test.sh
run ./android/scripts/android16-audio-sharing-ui-test.sh
run python3 ./android/scripts/android16-backup-settings-test.py
run python3 ./android/scripts/android16-wifi-configuration-test.py
run ./android/scripts/android15-settings-hearing-aid-container-test.sh
run ./android/scripts/android15-settings-saved-bluetooth-container-test.sh
run ./android/scripts/android15-settings-printing-container-test.sh
run python3 ./android/scripts/android15-telecom-preopt-check.py --self-test
run python3 ./android/scripts/android15-avatarpicker-check.py --self-test
run python3 ./android/scripts/android15-sdk-library-context-check.py --self-test
run python3 ./android/scripts/android15-debuggerd-dumpability-check.py --self-test
run python3 ./android/scripts/android15-debuggerd-dumpability-check.py --self-test --android 16
run env PYTHONDONTWRITEBYTECODE=1 python3 ./android/scripts/android15-surface-barrier-check.py --self-test
run ./android/scripts/android15-swiftshader-workers-test.sh
run ./android/scripts/android15-vulkan-present-test.sh
run ./android/scripts/android15-networkmonitor-wifi-container-test.sh
run ./android/scripts/android15-netpolicy-wifi-container-test.sh
run ./android/scripts/android15-metered-deny-container-test.sh
run ./android/scripts/android15-data-saver-container-test.sh
run ./android/scripts/android15-metered-deny-container-test.sh 16
run ./android/scripts/android15-data-saver-container-test.sh 16
run ./android/scripts/android15-tethering-idle-container-test.sh
run ./android/scripts/android16-tethering-idle-container-test.sh
run ./android/scripts/android15-storage-capacity-container-test.sh
run ./android/scripts/android15-storage-capacity-container-test.sh 16
run ./android/scripts/android15-gpu-memory-container-test.sh
run ./android/scripts/android15-wifi-mac-container-test.sh
run ./android/scripts/android15-gpu-work-container-test.sh
run ./android/scripts/android16-gpu-tracing-isolation-test.sh
run ./android/scripts/android15-cpu-residency-container-test.sh
run ./android/scripts/android15-uid-cpu-cleanup-container-test.sh
run ./android/scripts/uid-cpu-cleanup-container-test.sh 16
run ./android/scripts/android15-display-identification-test.sh
run ./android/scripts/android15-composer-vsync-test.sh
run ./android/scripts/android15-binder-freezer-container-test.sh
run ./android/scripts/binder-freezer-container-test.sh 16
run ./android/scripts/android15-installer-frp-container-test.sh
run ./android/scripts/android15-oci-network-container-test.sh
run ./android/scripts/android15-host-clock-container-test.sh
run ./android/scripts/host-clock-container-test.sh 16
run ./android/scripts/android15-watchdog-container-test.sh
run ./android/scripts/android16-watchdog-container-test.sh
run ./android/scripts/android15-anr-timer-container-test.sh
run ./android/scripts/android15-tcp-diag-container-test.sh
run ./android/scripts/android15-mnt-tmpfs-container-test.sh
run ./android/scripts/android16-mnt-tmpfs-container-test.sh
run ./android/scripts/android15-audio-activity-manager-container-test.sh
run ./android/scripts/android15-audio-sensor-privacy-container-test.sh
run ./android/scripts/android15-audio-sensor-privacy-locking-test.sh
run ./android/scripts/android15-fuse-isolation-container-test.sh
run ./android/scripts/android16-fuse-isolation-container-test.sh
run ./android/scripts/android15-software-shader-cache-test.sh
run ./android/scripts/display-contract-test.sh
run ./android/scripts/config-check-test.sh
run ./android/scripts/memory-compat-test.sh
run ./android/scripts/graphics-contract-test.sh
run ./android/scripts/graphics-backend-test.sh
run ./android/scripts/hal-contract-test.sh
run ./android/scripts/matrix-report-test.sh
run ./android/scripts/build-matrix-test.sh
run ./android/scripts/package-contract-test.sh
run ./runtime/scripts/image-contract-test.sh
run ./runtime/scripts/resource-profile-test.sh
run ./runtime/scripts/resource-profile-benchmark-test.sh
run go test ./runtime/tests/runtime-measure/measure.go ./runtime/tests/runtime-measure/measure_test.go
run ./runtime/scripts/scrcpy-stability-contract-test.sh
run ./runtime/scripts/memory-provenance-test.sh
run ./runtime/scripts/entrypoint-contract-test.sh
run ./runtime/scripts/boot-diagnostics-contract-test.sh
run ./runtime/scripts/container-evidence-test.sh
run ./runtime/scripts/kernel-evidence-test.sh
run ./runtime/scripts/host-check-test.sh
run ./runtime/scripts/rootless-probe-test.sh
run ./runtime/scripts/gpu-contract-test.sh
run ./runtime/scripts/android15-display-capture-contract-test.sh
run ./runtime/scripts/assert-runtime-contract-test.sh
run ./runtime/scripts/app-lifecycle-contract-test.sh
run ./runtime/scripts/restart-contract-test.sh
run ./runtime/scripts/network-service-restart-contract-test.sh
run ./runtime/scripts/network-policy-usage-contract-test.sh
run ./runtime/scripts/network-http-contract-test.sh
run ./runtime/scripts/network-dns-contract-test.sh
run ./runtime/scripts/network-history-contract-test.sh
run ./runtime/scripts/network-accounting-contract-test.sh
run ./runtime/scripts/network-alert-contract-test.sh
run ./runtime/scripts/network-quota-contract-test.sh
run ./runtime/scripts/storage-contract-test.sh
run ./runtime/scripts/mediaextractor-contract-test.sh
run ./runtime/scripts/network-tls-contract-test.sh
run ./runtime/scripts/wait-for-boot-contract-test.sh
run ./runtime/scripts/wait-for-health-contract-test.sh
run ./runtime/scripts/security-contract-test.sh
run ./runtime/scripts/security-capability-sweep-test.sh
run ./runtime/scripts/security-evidence-test.sh
run ./runtime/scripts/adb-contract-test.sh
run ./runtime/scripts/binder-contract-test.sh
run ./runtime/scripts/qualification-contract-test.sh
run ./runtime/scripts/qualification-matrix-test.sh
run ./runtime/scripts/reference-host-qualify-test.sh
run sh -c 'cd cli && go test ./...'

printf '\n%s\n' 'royd lightweight CI passed'
