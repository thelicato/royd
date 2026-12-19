.PHONY: android-vintf-contract-test android-sync-contract-test android-aosp-shell-test runtime-kernel-evidence runtime-kernel-evidence-test runtime-rootless-probe runtime-rootless-probe-test runtime-boot-diagnostics-test runtime-container-evidence-test runtime-assert-contract-test ci android-build-matrix android-build-matrix-test android-build-results-report android-matrix-report android-matrix-report-test check android-hal-profile-test android-hal-contract-test android-build-headless-x86_64 android-build-headless-arm64 android-package-headless-x86_64 android-package-headless-arm64 runtime-import-headless-x86_64 runtime-import-headless-arm64 runtime-smoke-test-headless android-graphics-contract-test runtime-graphics-report android-memory-compat-test android-versions android-version-test android-builder-family-test runtime-host-check runtime-security-contract-test runtime-security-sweep runtime-security-capability-sweep runtime-security-capability-sweep-test runtime-security-evidence-test runtime-smoke-test-experimental runtime-multi-test-experimental runtime-image-contract-test runtime-image-inspect-x86_64 runtime-image-inspect-arm64 cli-test cli-build android-profile-check android-profile-policy-test android-contract-test android-config-check-test android-config-check android-shell android-sync android-build-x86_64 android-build-arm64 android-build-minimal-x86_64 android-build-minimal-arm64 android-package-x86_64 android-package-arm64 android-package-minimal-x86_64 android-package-minimal-arm64 runtime-import-x86_64 runtime-import-arm64 runtime-import-minimal-x86_64 runtime-import-minimal-arm64 runtime-up runtime-down runtime-logs runtime-ps runtime-status runtime-adb-check runtime-adb-contract-test runtime-smoke-test runtime-multi-test runtime-reference-report memory-report memory-sweep memory-provenance-test image-profile-sweep runtime-qualification runtime-qualification-report runtime-qualification-contract-test runtime-binder-isolation-test runtime-qualification-matrix runtime-qualification-matrix-test android-graphics-backend-test android-build-host-gpu-x86_64 android-package-host-gpu-x86_64 runtime-import-host-gpu-x86_64 android-build-host-gpu-arm64 android-package-host-gpu-arm64 runtime-import-host-gpu-arm64 android-build-host-gpu-intel-x86_64 android-package-host-gpu-intel-x86_64 runtime-import-host-gpu-intel-x86_64 runtime-smoke-test-host-gpu runtime-smoke-test-host-gpu-intel runtime-gpu-contract-test android-display-contract-test runtime-entrypoint-contract-test runtime-reference-qualify runtime-reference-bundle-verify runtime-reference-qualify-test build-helper-test android15-build-readiness-test android-package-contract-test android15-vold-container-test android15-system-suspend-container-test android15-keystore2-container-test

.PHONY: android15-zygote-app-data-container-test
.PHONY: android15-zygote-system-server-container-test android16-zygote-system-server-container-test
.PHONY: android15-debug-kernel-config-container-test
.PHONY: android15-installd-app-data-container-test
.PHONY: android15-logd-scheduling-container-test
.PHONY: android15-netbpfload-container-test android16-netbpfload-container-test android16-netd-cgroup-container-test
.PHONY: android15-memfd-container-test android16-memfd-container-test android16-vold-user-storage-test
.PHONY: android15-netd-iptables-container-test android16-netd-iptables-container-test android16-clat-bpf-label-test
.PHONY: android16-aconfig-mount-test android16-zygote-app-data-test android16-installd-app-data-test
.PHONY: android15-clat-bpf-container-test
.PHONY: android15-network-stats-rcu-container-test
.PHONY: android15-init-stdio-container-test android16-init-stdio-container-test
.PHONY: android15-oci-network-route-test android16-oci-network-route-test
.PHONY: android15-cgroup-v2-container-test
.PHONY: android15-cgroup-delegation-container-test android16-cgroup-delegation-test android16-servicemanager-container-test
.PHONY: runtime-cgroup-delegation-test
.PHONY: android15-dropbox-boot-container-test
.PHONY: android15-tether-stats-container-test
.PHONY: android15-inet-diag-container-test
.PHONY: android15-preboot-service-wtf-container-test
.PHONY: android15-ethernet-feature-probe-container-test
.PHONY: android15-package-list-selinux-container-test
.PHONY: android15-cpu-monitor-container-test
.PHONY: android15-psi-monitor-container-test
.PHONY: android15-service-manager-blocking-test
.PHONY: android15-resource-profile-container-test
.PHONY: android15-artd-overlay-container-test
.PHONY: android15-metadata-fsverity-container-test
.PHONY: android15-legacy-cgroup-profile-container-test
.PHONY: android15-statsd-container-test
.PHONY: android15-memory-events-container-test android16-memory-isolation-test
.PHONY: android15-task-persister-container-test
.PHONY: android15-host-power-container-test android16-system-suspend-container-test
.PHONY: android15-init-host-controls-test android16-init-host-controls-test android16-init-sysrq-container-test
.PHONY: android16-init-tracing-isolation-test android16-init-service-labels-test android16-ueventd-coldboot-test android16-apex-block-devices-test
.PHONY: android15-framework-readiness-container-test
.PHONY: android15-settings-hardware-container-test
.PHONY: android15-settings-emergency-test android15-settings-search-container-test android15-settings-service-container-test android15-settings-hearing-aid-container-test
.PHONY: android15-settings-saved-bluetooth-container-test
.PHONY: android15-settings-printing-container-test
.PHONY: android15-gpu-memory-container-test
.PHONY: android15-wifi-mac-container-test
.PHONY: android15-gpu-work-container-test android16-gpu-tracing-isolation-test
.PHONY: android15-cpu-residency-container-test
.PHONY: android15-uid-cpu-cleanup-container-test android16-uid-cpu-cleanup-container-test
.PHONY: android15-display-identification-test
.PHONY: android15-composer-vsync-test
.PHONY: android15-binder-freezer-container-test android16-binder-freezer-container-test
.PHONY: android15-installer-frp-container-test
.PHONY: android15-oci-network-container-test
.PHONY: android15-host-clock-container-test android16-host-clock-container-test
.PHONY: android15-watchdog-container-test android16-watchdog-container-test
.PHONY: android15-anr-timer-container-test
.PHONY: android15-property-peer-context-container-test android16-property-peer-context-container-test
.PHONY: android15-tcp-diag-container-test
.PHONY: android15-networkmonitor-wifi-container-test
.PHONY: android15-netpolicy-wifi-container-test
.PHONY: android15-metered-deny-container-test
.PHONY: android15-mnt-tmpfs-container-test
.PHONY: android15-audio-activity-manager-container-test
.PHONY: android15-audio-sensor-privacy-container-test
.PHONY: android15-audio-sensor-privacy-locking-test
.PHONY: android15-fuse-isolation-container-test android16-fuse-isolation-container-test
.PHONY: android15-software-shader-cache-test
.PHONY: runtime-resource-profile-test
.PHONY: runtime-resource-profile-benchmark
.PHONY: runtime-resource-profile-benchmark-test
.PHONY: runtime-scrcpy-stability-test
.PHONY: runtime-scrcpy-stability-contract-test

runtime-boot-diagnostics-test:
	./runtime/scripts/boot-diagnostics-contract-test.sh

runtime-container-evidence-test:
	./runtime/scripts/container-evidence-test.sh

.PHONY: runtime-display-capture-contract-test
runtime-display-capture-contract-test:
	./runtime/scripts/android15-display-capture-contract-test.sh

.PHONY: runtime-measure-tool runtime-measure-contract-test
runtime-measure-tool:
	mkdir -p .work/tools
	go build -o .work/tools/runtime-measure ./runtime/tests/runtime-measure/measure.go

runtime-measure-contract-test:
	go test ./runtime/tests/runtime-measure/measure.go ./runtime/tests/runtime-measure/measure_test.go

.PHONY: runtime-app-lifecycle-contract-test
runtime-app-lifecycle-contract-test:
	./runtime/scripts/app-lifecycle-contract-test.sh

.PHONY: runtime-restart-test runtime-restart-contract-test
runtime-restart-test:
	./runtime/scripts/restart-test.sh

runtime-restart-contract-test:
	./runtime/scripts/restart-contract-test.sh

.PHONY: runtime-framework-restart-test runtime-framework-restart-contract-test
runtime-framework-restart-test:
	ROYD_RESTART_MODE=framework ./runtime/scripts/restart-test.sh

runtime-framework-restart-contract-test:
	./runtime/scripts/framework-restart-contract-test.sh

.PHONY: runtime-network-http-test runtime-network-http-contract-test
runtime-network-http-test:
	./runtime/scripts/network-http-test.sh

runtime-network-http-contract-test:
	./runtime/scripts/network-http-contract-test.sh

.PHONY: runtime-network-accounting-test runtime-network-accounting-tcp-test runtime-network-accounting-policy-test runtime-network-accounting-contract-test
runtime-network-accounting-policy-test:
	ROYD_ACCOUNTING_POLICY=1 ./runtime/scripts/network-accounting-test.sh

runtime-network-accounting-tcp-test:
	ROYD_ACCOUNTING_TCP=1 ./runtime/scripts/network-accounting-test.sh

runtime-network-accounting-test:
	./runtime/scripts/network-accounting-test.sh

runtime-network-accounting-contract-test:
	./runtime/scripts/network-accounting-contract-test.sh

.PHONY: runtime-network-quota-test runtime-network-quota-diagnostic-test runtime-network-quota-contract-test runtime-network-interface-alert-test runtime-network-interface-alert-contract-test runtime-network-interface-alert-isolated-test runtime-network-quota-isolated-test
runtime-network-interface-alert-isolated-test:
	ROYD_QUOTA_NETWORK_MODE=isolated ROYD_QUOTA_PACKET_HEADERS=1 ./runtime/scripts/network-interface-alert-test.sh

.PHONY: runtime-network-quota-transport-test
runtime-network-quota-transport-test:
	./runtime/scripts/network-quota-transport-test.sh

.PHONY: runtime-network-service-restart-test runtime-network-service-restart-contract-test
runtime-network-service-restart-test:
	./runtime/scripts/network-service-restart-test.sh

runtime-network-service-restart-contract-test:
	./runtime/scripts/network-service-restart-contract-test.sh

.PHONY: runtime-network-interface-alert-restart-test
runtime-network-interface-alert-restart-test:
	./runtime/scripts/network-interface-alert-restart-test.sh

.PHONY: runtime-network-policy-continuity-test
runtime-network-policy-continuity-test:
	./runtime/scripts/network-policy-continuity-test.sh

.PHONY: runtime-network-policy-concurrent-test
runtime-network-policy-concurrent-test:
	./runtime/scripts/network-policy-concurrent-test.sh

.PHONY: runtime-network-policy-limit-test
runtime-network-policy-limit-test:
	./runtime/scripts/network-policy-limit-test.sh

.PHONY: runtime-network-policy-transport-test
runtime-network-policy-transport-test:
	./runtime/scripts/network-policy-transport-test.sh

.PHONY: runtime-network-policy-restart-test
runtime-network-policy-restart-test:
	./runtime/scripts/network-policy-restart-test.sh

.PHONY: runtime-network-policy-usage-test runtime-network-policy-usage-contract-test
runtime-network-policy-usage-test:
	./runtime/scripts/network-policy-usage-test.sh

runtime-network-policy-usage-contract-test:
	./runtime/scripts/network-policy-usage-contract-test.sh

runtime-network-quota-isolated-test:
	ROYD_QUOTA_NETWORK_MODE=isolated ROYD_QUOTA_PACKET_HEADERS=1 ./runtime/scripts/network-quota-test.sh

.PHONY: runtime-network-tcp-lifecycle-test
runtime-network-tcp-lifecycle-test:
	./runtime/scripts/network-tcp-lifecycle-test.sh

runtime-network-interface-alert-test:
	./runtime/scripts/network-interface-alert-test.sh

runtime-network-interface-alert-contract-test: runtime-network-quota-contract-test

runtime-network-quota-test:
	./runtime/scripts/network-quota-test.sh

runtime-network-quota-diagnostic-test:
	ROYD_QUOTA_PACKET_HEADERS=1 ./runtime/scripts/network-quota-test.sh

runtime-network-quota-contract-test:
	./runtime/scripts/network-quota-contract-test.sh

.PHONY: runtime-network-alert-test runtime-network-alert-contract-test
runtime-network-alert-test:
	./runtime/scripts/network-alert-test.sh

runtime-network-alert-contract-test:
	./runtime/scripts/network-alert-contract-test.sh

.PHONY: runtime-network-dns-test runtime-network-dns-contract-test
.PHONY: runtime-network-history-test runtime-network-history-contract-test runtime-network-history-restart-test
runtime-network-history-restart-test:
	./runtime/scripts/network-history-restart-test.sh

runtime-network-history-test:
	./runtime/scripts/network-history-test.sh

runtime-network-history-contract-test:
	./runtime/scripts/network-history-contract-test.sh
.PHONY: runtime-network-recovery-test
runtime-network-recovery-test:
	ROYD_NETWORK_DNS_RECOVERY=1 ./runtime/scripts/network-dns-test.sh

.PHONY: runtime-network-policy-test
runtime-network-policy-test:
	ROYD_NETWORK_DNS_POLICY=1 ./runtime/scripts/network-dns-test.sh

.PHONY: runtime-network-datasaver-activation-test
runtime-network-datasaver-activation-test:
	ROYD_NETWORK_DNS_DATASAVER=1 ./runtime/scripts/network-dns-test.sh

.PHONY: runtime-network-metered-test
runtime-network-metered-test:
	ROYD_NETWORK_DNS_METERED=1 ./runtime/scripts/network-dns-test.sh

.PHONY: runtime-network-datasaver-test
runtime-network-datasaver-test:
	ROYD_NETWORK_DNS_SAVER_POLICY=1 ./runtime/scripts/network-dns-test.sh

runtime-network-dns-test:
	./runtime/scripts/network-dns-test.sh

runtime-network-dns-contract-test:
	./runtime/scripts/network-dns-contract-test.sh

.PHONY: runtime-network-tls-test runtime-network-tls-contract-test
.PHONY: runtime-network-webview-tls-test runtime-network-webview-soak-test
runtime-network-webview-soak-test:
	ROYD_NETWORK_TLS_WEBVIEW=1 ROYD_NETWORK_TLS_ROUNDS=$${ROYD_NETWORK_TLS_ROUNDS:-20} ROYD_NETWORK_TLS_INTERVAL=$${ROYD_NETWORK_TLS_INTERVAL:-30} ./runtime/scripts/network-tls-test.sh

runtime-network-webview-tls-test:
	ROYD_NETWORK_TLS_WEBVIEW=1 ./runtime/scripts/network-tls-test.sh

runtime-network-tls-test:
	./runtime/scripts/network-tls-test.sh

runtime-network-tls-contract-test:
	./runtime/scripts/network-tls-contract-test.sh

.PHONY: runtime-wait-for-boot-contract-test
runtime-wait-for-boot-contract-test:
	./runtime/scripts/wait-for-boot-contract-test.sh

.PHONY: runtime-wait-for-health-contract-test
runtime-wait-for-health-contract-test:
	./runtime/scripts/wait-for-health-contract-test.sh

runtime-assert-contract-test:
	./runtime/scripts/assert-runtime-contract-test.sh

runtime-kernel-evidence:
	./runtime/scripts/kernel-evidence.sh

runtime-kernel-evidence-test:
	./runtime/scripts/kernel-evidence-test.sh

runtime-rootless-probe:
	./runtime/scripts/rootless-probe.sh

runtime-rootless-probe-test:
	./runtime/scripts/rootless-probe-test.sh


ci:
	./scripts/ci.sh

build-helper-test:
	./scripts/build-helper-test.sh


android-sync-contract-test:
	./android/scripts/sync-contract-test.sh

android-aosp-shell-test:
	./android/scripts/aosp-shell-test.sh

android-build-matrix:
	./android/scripts/build-matrix.sh

android-build-matrix-test:
	./android/scripts/build-matrix-test.sh

android-package-contract-test:
	./android/scripts/package-contract-test.sh

android-build-results-report:
	./android/scripts/build-results-report.sh

android-matrix-report:
	./android/scripts/matrix-report.sh

android-matrix-report-test:
	./android/scripts/matrix-report-test.sh

check:
	./scripts/check-repo.sh
	./scripts/check-runtime.sh

android-versions:
	@printf '%s\n' \
	  '8.0 android-8.0.0_r36  legacy-configured' \
	  '8.1 android-8.1.0_r81  legacy-configured' \
	  '9   android-9.0.0_r61  legacy-configured' \
	  '10  android-10.0.0_r47 legacy-configured' \
	  '11  android-11.0.0_r48 configured' \
	  '12  android-12.0.0_r34 configured' \
	  '13  android-13.0.0_r75 configured' \
	  '14  android-14.0.0_r14 configured' \
	  '15  android-15.0.0_r36 baseline' \
	  '16  android-16.0.0_r4  configured' \
	  '17  android-17.0.0_r1  configured'

android-version-test:
	./android/scripts/version-test.sh

android-builder-family-test:
	./android/scripts/builder-family-test.sh

android-memory-compat-test:
	./android/scripts/memory-compat-test.sh

android-graphics-contract-test:
	./android/scripts/graphics-contract-test.sh

android-graphics-backend-test:
	./android/scripts/graphics-backend-test.sh

runtime-gpu-contract-test:
	./runtime/scripts/gpu-contract-test.sh

android-build-host-gpu-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./android/scripts/builder.sh android/scripts/build.sh x86_64 standard

android-package-host-gpu-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./android/scripts/builder.sh android/scripts/package.sh x86_64 standard

runtime-import-host-gpu-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./runtime/scripts/import.sh x86_64 standard

android-build-host-gpu-arm64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./android/scripts/builder.sh android/scripts/build.sh arm64 standard

android-package-host-gpu-arm64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./android/scripts/builder.sh android/scripts/package.sh arm64 standard

runtime-import-host-gpu-arm64:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ./runtime/scripts/import.sh arm64 standard

android-build-host-gpu-intel-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-intel ./android/scripts/builder.sh android/scripts/build.sh x86_64 standard

android-package-host-gpu-intel-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-intel ./android/scripts/builder.sh android/scripts/package.sh x86_64 standard

runtime-import-host-gpu-intel-x86_64:
	ROYD_GRAPHICS_BACKEND=host-gpu-intel ./runtime/scripts/import.sh x86_64 standard

runtime-smoke-test-host-gpu:
	ROYD_GRAPHICS_BACKEND=host-gpu-generic ROYD_IMAGE=$$(ROYD_GRAPHICS_BACKEND=host-gpu-generic ./runtime/scripts/default-image.sh standard x86_64) ./runtime/scripts/smoke-test.sh

runtime-smoke-test-host-gpu-intel:
	ROYD_GRAPHICS_BACKEND=host-gpu-intel ROYD_IMAGE=$$(ROYD_GRAPHICS_BACKEND=host-gpu-intel ./runtime/scripts/default-image.sh standard x86_64) ./runtime/scripts/smoke-test.sh

android-hal-profile-test:
	./android/scripts/hal-profile-test.sh

android-hal-contract-test:
	./android/scripts/hal-contract-test.sh

android-sync-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/sync.sh

android-config-check-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/config-check.sh

android-build-x86_64-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/build.sh x86_64 standard

android-build-arm64-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/build.sh arm64 standard

android-package-x86_64-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/package.sh x86_64 standard

android-package-arm64-%:
	ROYD_ANDROID_VERSION=$* ./android/scripts/builder.sh android/scripts/package.sh arm64 standard

runtime-import-x86_64-%:
	ROYD_ANDROID_VERSION=$* ./runtime/scripts/import.sh x86_64 standard

runtime-import-arm64-%:
	ROYD_ANDROID_VERSION=$* ./runtime/scripts/import.sh arm64 standard

runtime-host-check:
	./runtime/scripts/host-check.sh

.PHONY: runtime-host-check-test
runtime-host-check-test:
	./runtime/scripts/host-check-test.sh


runtime-qualification:
	./runtime/scripts/qualification.sh

runtime-qualification-matrix:
	./runtime/scripts/qualification-matrix.sh

runtime-qualification-matrix-test:
	./runtime/scripts/qualification-matrix-test.sh

runtime-qualification-report:
	./runtime/scripts/qualification-report.sh

runtime-qualification-contract-test:
	./runtime/scripts/qualification-contract-test.sh

runtime-binder-isolation-test:
	./runtime/scripts/binder-isolation-test.sh

runtime-graphics-report:
	./runtime/scripts/graphics-report.sh

runtime-security-contract-test:
	./runtime/scripts/security-contract-test.sh

runtime-security-sweep:
	./runtime/scripts/security-sweep.sh

runtime-security-capability-sweep:
	./runtime/scripts/security-capability-sweep.sh

runtime-security-capability-sweep-test:
	./runtime/scripts/security-capability-sweep-test.sh

runtime-security-evidence-test:
	./runtime/scripts/security-evidence-test.sh

runtime-smoke-test-experimental:
	ROYD_SECURITY_MODE=experimental ./runtime/scripts/smoke-test.sh

runtime-multi-test-experimental:
	ROYD_SECURITY_MODE=experimental ./runtime/scripts/multi-instance-test.sh

runtime-image-contract-test:
	./runtime/scripts/image-contract-test.sh

runtime-resource-profile-test:
	./runtime/scripts/resource-profile-test.sh

runtime-resource-profile-benchmark:
	./runtime/scripts/resource-profile-benchmark.sh

runtime-resource-profile-benchmark-test:
	./runtime/scripts/resource-profile-benchmark-test.sh

runtime-scrcpy-stability-test:
	./runtime/scripts/scrcpy-stability-test.sh

runtime-scrcpy-stability-contract-test:
	./runtime/scripts/scrcpy-stability-contract-test.sh

runtime-entrypoint-contract-test:
	./runtime/scripts/entrypoint-contract-test.sh

runtime-image-inspect-x86_64:
	./runtime/scripts/image-inspect.sh x86_64 standard

runtime-image-inspect-arm64:
	./runtime/scripts/image-inspect.sh arm64 standard

cli-test:
	cd cli && go test ./...

cli-build:
	mkdir -p bin
	cd cli && go build -o ../bin/royd ./cmd/royd

android-profile-check:
	./android/scripts/profile-test.sh

android-profile-policy-test:
	./android/scripts/profile-policy-test.sh

android-contract-test:
	./android/scripts/contract-test.sh

android-vintf-contract-test:
	./android/scripts/vintf-contract-test.sh

android15-build-readiness-test:
	./android/scripts/android15-build-readiness-test.sh

android15-vold-container-test:
	./android/scripts/android15-vold-container-test.sh

android15-system-suspend-container-test:
	./android/scripts/android15-system-suspend-container-test.sh

android16-system-suspend-container-test:
	./android/scripts/android16-system-suspend-container-test.sh

android15-keystore2-container-test:
	./android/scripts/android15-keystore2-container-test.sh

.PHONY: android16-keystore2-container-test
android16-keystore2-container-test:
	python3 ./android/scripts/android16-keystore2-container-test.py

.PHONY: android16-debug-kernel-config-container-test
android16-debug-kernel-config-container-test:
	python3 ./android/scripts/android16-debug-kernel-config-container-test.py

.PHONY: android16-resource-profile-container-test
android16-resource-profile-container-test:
	./android/scripts/android16-resource-profile-container-test.sh

android15-zygote-app-data-container-test:
	./android/scripts/android15-zygote-app-data-container-test.sh

android15-zygote-system-server-container-test:
	./android/scripts/android15-zygote-system-server-container-test.sh

android16-zygote-system-server-container-test:
	./android/scripts/android16-zygote-system-server-container-test.sh

android15-debug-kernel-config-container-test:
	./android/scripts/android15-debug-kernel-config-container-test.sh

android15-installd-app-data-container-test:
	./android/scripts/android15-installd-app-data-container-test.sh

android15-logd-scheduling-container-test:
	./android/scripts/android15-logd-scheduling-container-test.sh

android15-netbpfload-container-test:
	./android/scripts/android15-netbpfload-container-test.sh

android16-netbpfload-container-test:
	./android/scripts/android16-netbpfload-container-test.sh

android16-netd-cgroup-container-test:
	./android/scripts/android16-netd-cgroup-container-test.sh

android15-memfd-container-test:
	./android/scripts/android15-memfd-container-test.sh

android16-memfd-container-test:
	./android/scripts/android16-memfd-container-test.sh

android16-vold-user-storage-test:
	./android/scripts/android16-vold-user-storage-test.sh

android16-netd-iptables-container-test:
	./android/scripts/android16-netd-iptables-container-test.sh

android16-clat-bpf-label-test:
	./android/scripts/android16-clat-bpf-label-test.sh

android16-aconfig-mount-test:
	./android/scripts/android16-aconfig-mount-test.sh

android16-zygote-app-data-test:
	./android/scripts/android16-zygote-app-data-test.sh

android16-installd-app-data-test:
	./android/scripts/android16-installd-app-data-test.sh

.PHONY: android15-mediaextractor-memfd-container-test
android15-mediaextractor-memfd-container-test:
	./android/scripts/android15-mediaextractor-memfd-container-test.sh

.PHONY: runtime-mediaextractor-test runtime-mediaextractor-contract-test
runtime-mediaextractor-test:
	./runtime/scripts/mediaextractor-test.sh

runtime-mediaextractor-contract-test:
	./runtime/scripts/mediaextractor-contract-test.sh

android15-netd-iptables-container-test:
	./android/scripts/android15-netd-iptables-container-test.sh

android15-clat-bpf-container-test:
	./android/scripts/android15-clat-bpf-container-test.sh

android15-network-stats-rcu-container-test:
	./android/scripts/android15-network-stats-rcu-container-test.sh

.PHONY: android15-packet-rcu-container-test android16-packet-rcu-container-test
android15-packet-rcu-container-test:
	./android/scripts/android-packet-rcu-container-test.sh 15

android16-packet-rcu-container-test:
	./android/scripts/android-packet-rcu-container-test.sh 16

android15-init-stdio-container-test:
	./android/scripts/android15-init-stdio-container-test.sh

android16-init-stdio-container-test:
	./android/scripts/android16-init-stdio-container-test.sh

android15-cgroup-v2-container-test:
	./android/scripts/android15-cgroup-v2-container-test.sh

android15-cgroup-delegation-container-test:
	./android/scripts/android15-cgroup-delegation-container-test.sh

android16-cgroup-delegation-test:
	./android/scripts/android16-cgroup-delegation-test.sh

android16-servicemanager-container-test:
	./android/scripts/android16-servicemanager-container-test.sh

runtime-cgroup-delegation-test:
	./runtime/scripts/cgroup-delegation-test.sh

android15-dropbox-boot-container-test:
	./android/scripts/android15-dropbox-boot-container-test.sh

android15-tether-stats-container-test:
	./android/scripts/android15-tether-stats-container-test.sh

android15-inet-diag-container-test:
	./android/scripts/android15-inet-diag-container-test.sh

.PHONY: android16-inet-diag-container-test
android16-inet-diag-container-test:
	./android/scripts/android16-inet-diag-container-test.sh

.PHONY: android16-tethering-idle-container-test
android16-tethering-idle-container-test:
	./android/scripts/android16-tethering-idle-container-test.sh

android15-preboot-service-wtf-container-test:
	./android/scripts/android15-preboot-service-wtf-container-test.sh

android15-ethernet-feature-probe-container-test:
	./android/scripts/android15-ethernet-feature-probe-container-test.sh

android15-package-list-selinux-container-test:
	./android/scripts/android15-package-list-selinux-container-test.sh

android15-cpu-monitor-container-test:
	./android/scripts/android15-cpu-monitor-container-test.sh

android15-psi-monitor-container-test:
	./android/scripts/android15-psi-monitor-container-test.sh

android15-service-manager-blocking-test:
	./android/scripts/android15-service-manager-blocking-test.sh

android15-resource-profile-container-test:
	./android/scripts/android15-resource-profile-container-test.sh

android15-artd-overlay-container-test:
	./android/scripts/android15-artd-overlay-container-test.sh

android15-metadata-fsverity-container-test:
	./android/scripts/android15-metadata-fsverity-container-test.sh

android15-legacy-cgroup-profile-container-test:
	./android/scripts/android15-legacy-cgroup-profile-container-test.sh

android15-statsd-container-test:
	./android/scripts/android15-statsd-container-test.sh

android15-memory-events-container-test:
	./android/scripts/android15-memory-events-container-test.sh

android16-memory-isolation-test:
	./android/scripts/android16-memory-isolation-test.sh

android15-task-persister-container-test:
	./android/scripts/android15-task-persister-container-test.sh

android15-host-power-container-test:
	./android/scripts/android15-host-power-container-test.sh

android15-init-host-controls-test:
	./android/scripts/init-host-controls-test.sh 15

android16-init-host-controls-test:
	./android/scripts/init-host-controls-test.sh 16

android16-init-sysrq-container-test:
	./android/scripts/android16-init-sysrq-container-test.sh

android16-init-tracing-isolation-test:
	./android/scripts/android16-init-tracing-isolation-test.sh

android16-init-service-labels-test:
	./android/scripts/android16-init-service-labels-test.sh

android16-ueventd-coldboot-test:
	./android/scripts/android16-ueventd-coldboot-test.sh

android16-apex-block-devices-test:
	./android/scripts/android16-apex-block-devices-test.sh

android15-framework-readiness-container-test:
	./android/scripts/android15-framework-readiness-container-test.sh

android15-settings-hardware-container-test:
	./android/scripts/android15-settings-hardware-container-test.sh

android15-settings-emergency-test:
	./android/scripts/android15-settings-emergency-test.sh

android15-settings-search-container-test:
	./android/scripts/android15-settings-search-container-test.sh

android15-settings-service-container-test:
	./android/scripts/android15-settings-service-container-test.sh

android15-settings-hearing-aid-container-test:
	./android/scripts/android15-settings-hearing-aid-container-test.sh

android15-settings-saved-bluetooth-container-test:
	./android/scripts/android15-settings-saved-bluetooth-container-test.sh

android15-settings-printing-container-test:
	./android/scripts/android15-settings-printing-container-test.sh

.PHONY: android15-telecom-preopt-test
android15-telecom-preopt-test:
	python3 ./android/scripts/android15-telecom-preopt-check.py --self-test

.PHONY: android15-avatarpicker-test
android15-avatarpicker-test:
	python3 ./android/scripts/android15-avatarpicker-check.py --self-test

.PHONY: android15-sdk-library-context-test
android15-sdk-library-context-test:
	python3 ./android/scripts/android15-sdk-library-context-check.py --self-test

.PHONY: android15-debuggerd-dumpability-test
android15-debuggerd-dumpability-test:
	python3 ./android/scripts/android15-debuggerd-dumpability-check.py --self-test

.PHONY: android15-surface-barrier-test
android15-surface-barrier-test:
	PYTHONDONTWRITEBYTECODE=1 python3 ./android/scripts/android15-surface-barrier-check.py --self-test

.PHONY: android15-swiftshader-workers-test
android15-swiftshader-workers-test:
	./android/scripts/android15-swiftshader-workers-test.sh

android15-gpu-memory-container-test:
	./android/scripts/android15-gpu-memory-container-test.sh

android15-wifi-mac-container-test:
	./android/scripts/android15-wifi-mac-container-test.sh

android15-gpu-work-container-test:
	./android/scripts/android15-gpu-work-container-test.sh

android16-gpu-tracing-isolation-test:
	./android/scripts/android16-gpu-tracing-isolation-test.sh

android15-cpu-residency-container-test:
	./android/scripts/android15-cpu-residency-container-test.sh

android15-uid-cpu-cleanup-container-test:
	./android/scripts/android15-uid-cpu-cleanup-container-test.sh

android16-uid-cpu-cleanup-container-test:
	./android/scripts/uid-cpu-cleanup-container-test.sh 16

android15-display-identification-test:
	./android/scripts/android15-display-identification-test.sh

android15-composer-vsync-test:
	./android/scripts/android15-composer-vsync-test.sh

android15-binder-freezer-container-test:
	./android/scripts/android15-binder-freezer-container-test.sh

android16-binder-freezer-container-test:
	./android/scripts/binder-freezer-container-test.sh 16

android15-installer-frp-container-test:
	./android/scripts/android15-installer-frp-container-test.sh

android15-oci-network-container-test:
	./android/scripts/android15-oci-network-container-test.sh

android15-host-clock-container-test:
	./android/scripts/android15-host-clock-container-test.sh

android16-host-clock-container-test:
	./android/scripts/host-clock-container-test.sh 16

android15-watchdog-container-test:
	./android/scripts/android15-watchdog-container-test.sh

android16-watchdog-container-test:
	./android/scripts/android16-watchdog-container-test.sh

android15-anr-timer-container-test:
	./android/scripts/android15-anr-timer-container-test.sh

android15-property-peer-context-container-test:
	./android/scripts/android15-property-peer-context-container-test.sh

android16-property-peer-context-container-test:
	./android/scripts/android16-property-peer-context-container-test.sh

android15-tcp-diag-container-test:
	./android/scripts/android15-tcp-diag-container-test.sh

android15-networkmonitor-wifi-container-test:
	./android/scripts/android15-networkmonitor-wifi-container-test.sh

android15-netpolicy-wifi-container-test:
	./android/scripts/android15-netpolicy-wifi-container-test.sh

.PHONY: android15-network-policy-oci-stats-test
android15-network-policy-oci-stats-test:
	./android/scripts/android15-network-policy-oci-stats-test.sh

android15-metered-deny-container-test:
	./android/scripts/android15-metered-deny-container-test.sh

.PHONY: android15-global-alert-container-test
android15-global-alert-container-test:
	./android/scripts/android15-global-alert-container-test.sh

.PHONY: android15-atomic-quota-container-test
android15-atomic-quota-container-test:
	./android/scripts/android15-atomic-quota-container-test.sh

.PHONY: android15-quota-readiness-container-test
android15-quota-readiness-container-test:
	./android/scripts/android15-quota-readiness-container-test.sh

.PHONY: android15-quota-events-container-test
android15-quota-events-container-test:
	./android/scripts/android15-quota-events-container-test.sh

.PHONY: android15-interface-alert-container-test
android15-interface-alert-container-test:
	./android/scripts/android15-interface-alert-container-test.sh

.PHONY: android15-interface-quota-container-test android15-interface-quota-kernel-test
android15-interface-quota-container-test:
	./android/scripts/android15-interface-quota-container-test.sh

android15-interface-quota-kernel-test:
	ROYD_QUOTA_KERNEL_TEST=1 ./android/scripts/android15-interface-quota-container-test.sh

.PHONY: android15-interface-accounting-container-test
android15-interface-accounting-container-test:
	./android/scripts/android15-interface-accounting-container-test.sh

.PHONY: android15-data-saver-container-test
android15-data-saver-container-test:
	./android/scripts/android15-data-saver-container-test.sh

.PHONY: android16-oci-network-container-test
android16-oci-network-container-test:
	./android/scripts/android15-oci-network-container-test.sh
	./android/scripts/android15-metered-deny-container-test.sh 16
	./android/scripts/android15-data-saver-container-test.sh 16

.PHONY: android15-tethering-idle-container-test
android15-tethering-idle-container-test:
	./android/scripts/android15-tethering-idle-container-test.sh

.PHONY: android15-storage-capacity-container-test runtime-storage-test runtime-storage-contract-test
android15-storage-capacity-container-test:
	./android/scripts/android15-storage-capacity-container-test.sh

.PHONY: android16-storage-capacity-container-test
android16-storage-capacity-container-test:
	./android/scripts/android15-storage-capacity-container-test.sh 16

runtime-storage-test:
	./runtime/scripts/storage-test.sh

runtime-storage-contract-test:
	./runtime/scripts/storage-contract-test.sh

android15-mnt-tmpfs-container-test:
	./android/scripts/android15-mnt-tmpfs-container-test.sh

.PHONY: android16-mnt-tmpfs-container-test
android16-mnt-tmpfs-container-test:
	./android/scripts/android16-mnt-tmpfs-container-test.sh

android15-audio-activity-manager-container-test:
	./android/scripts/android15-audio-activity-manager-container-test.sh

android15-audio-sensor-privacy-container-test:
	./android/scripts/android15-audio-sensor-privacy-container-test.sh

android15-audio-sensor-privacy-locking-test:
	./android/scripts/android15-audio-sensor-privacy-locking-test.sh

android15-fuse-isolation-container-test:
	./android/scripts/android15-fuse-isolation-container-test.sh

android16-fuse-isolation-container-test:
	./android/scripts/android16-fuse-isolation-container-test.sh

android15-software-shader-cache-test:
	./android/scripts/android15-software-shader-cache-test.sh

android15-oci-network-route-test:
	./android/scripts/android15-oci-network-route-test.sh

android16-oci-network-route-test:
	./android/scripts/android16-oci-network-route-test.sh

android-display-contract-test:
	./android/scripts/display-contract-test.sh

android-config-check-test:
	./android/scripts/config-check-test.sh

android-config-check:
	./android/scripts/builder.sh android/scripts/config-check.sh

android-shell:
	./android/scripts/builder.sh

android-sync:
	./android/scripts/builder.sh android/scripts/sync.sh

android-build-x86_64:
	./android/scripts/builder.sh android/scripts/build.sh x86_64 standard

android-build-arm64:
	./android/scripts/builder.sh android/scripts/build.sh arm64 standard

android-build-minimal-x86_64:
	./android/scripts/builder.sh android/scripts/build.sh x86_64 minimal

android-build-minimal-arm64:
	./android/scripts/builder.sh android/scripts/build.sh arm64 minimal

android-package-x86_64:
	./android/scripts/builder.sh android/scripts/package.sh x86_64 standard

android-package-arm64:
	./android/scripts/builder.sh android/scripts/package.sh arm64 standard

android-package-minimal-x86_64:
	./android/scripts/builder.sh android/scripts/package.sh x86_64 minimal

android-package-minimal-arm64:
	./android/scripts/builder.sh android/scripts/package.sh arm64 minimal

runtime-import-x86_64:
	./runtime/scripts/import.sh x86_64 standard

runtime-import-arm64:
	./runtime/scripts/import.sh arm64 standard

runtime-import-minimal-x86_64:
	./runtime/scripts/import.sh x86_64 minimal

runtime-import-minimal-arm64:
	./runtime/scripts/import.sh arm64 minimal

android-build-headless-x86_64:
	ROYD_HAL_PROFILE=headless ./android/scripts/builder.sh android/scripts/build.sh x86_64 standard

android-build-headless-arm64:
	ROYD_HAL_PROFILE=headless ./android/scripts/builder.sh android/scripts/build.sh arm64 standard

android-package-headless-x86_64:
	ROYD_HAL_PROFILE=headless ./android/scripts/builder.sh android/scripts/package.sh x86_64 standard

android-package-headless-arm64:
	ROYD_HAL_PROFILE=headless ./android/scripts/builder.sh android/scripts/package.sh arm64 standard

runtime-import-headless-x86_64:
	ROYD_HAL_PROFILE=headless ./runtime/scripts/import.sh x86_64 standard

runtime-import-headless-arm64:
	ROYD_HAL_PROFILE=headless ./runtime/scripts/import.sh arm64 standard

runtime-smoke-test-headless:
	ROYD_HAL_PROFILE=headless ROYD_IMAGE=$$(ROYD_HAL_PROFILE=headless ./runtime/scripts/default-image.sh standard x86_64) ./runtime/scripts/smoke-test.sh

runtime-up:
	./runtime/scripts/compose.sh up -d

runtime-down:
	./runtime/scripts/compose.sh down

runtime-logs:
	./runtime/scripts/compose.sh logs -f android

runtime-ps:
	./runtime/scripts/compose.sh ps

runtime-smoke-test:
	./runtime/scripts/smoke-test.sh

runtime-multi-test:
	./runtime/scripts/multi-instance-test.sh

runtime-reference-report:
	./runtime/scripts/reference-report.sh

runtime-reference-qualify:
	./runtime/scripts/reference-host-qualify.sh

runtime-reference-bundle-verify:
	./runtime/scripts/reference-bundle-verify.sh $(BUNDLE)

runtime-reference-qualify-test:
	./runtime/scripts/reference-host-qualify-test.sh

memory-report:
	./runtime/scripts/memory-report.sh

memory-sweep:
	./runtime/scripts/memory-sweep.sh

memory-provenance-test:
	./runtime/scripts/memory-provenance-test.sh

image-profile-sweep:
	./runtime/scripts/image-profile-sweep.sh

runtime-status:
	./runtime/scripts/status.sh

runtime-adb-check:
	./runtime/scripts/adb-check.sh

runtime-adb-contract-test:
	./runtime/scripts/adb-contract-test.sh

.PHONY: android15-vulkan-present-test
android15-vulkan-present-test:
	./android/scripts/android15-vulkan-present-test.sh
