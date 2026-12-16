# Runtime security

royd currently has two runtime security modes. `privileged` is the development baseline. `experimental` exists to measure and reduce the runtime privilege surface, but it is not yet a supported minimum.

## Android key storage

Android 15 installs AOSP's `android.hardware.security.keymint-service` as the container baseline. It is AOSP's explicitly insecure reference implementation: KeyMint and its trusted-application logic run together as ordinary vendor userspace, not inside a trusted execution environment. It satisfies Keystore2's mandatory default KeyMint service dependency, but it does not provide hardware-backed key protection. Do not use this baseline to claim resistance against a compromised container or host.

The Android 16 configuration uses AOSP's `android.hardware.security.keymint-service.nonsecure`. It supplies the default KeyMint service and its own VINTF fragments. It runs the reference trusted application in the HAL process and provides no hardware-backed key protection. Its vendor patch level comes from the pinned AOSP release used to build both the system and vendor partitions.

## Privileged mode

On Android 15, debuggerd handles a host's root-only core-dump policy without changing host sysctls. Under `ROYD_CONTAINER=1` with `/sys/fs/selinux/enforce` absent through `ENOENT`, a saved process dumpability of 2 becomes 0 after diagnostic capture. [Linux reports mode 2 but cannot restore it through `PR_SET_DUMPABLE`](https://man7.org/linux/man-pages/man2/PR_SET_DUMPABLE.2const.html); leaving the process non-dumpable avoids a diagnostic-induced exit and removes temporary ptrace access. Modes 0/1, other errors, ptracer restoration and fatal-signal handling retain stock behaviour. The bounded diagnostic marker is emitted only when this path runs.

Use the baseline directly with:

```sh
docker run --privileged ... royd:dev
```

Docker privileged mode grants all Linux capabilities, broad host-device access, and relaxes the normal container security profiles. It is intentionally retained until the independent Android build and boot path is proven on reference hosts.

Android 15 init skips writes and ownership or mode changes to the shared kernel paths listed in its [host-control patch](../android/patches/android-15.0.0_r36/0098-init-preserve-host-kernel-controls.patch) when `ROYD_CONTAINER=1` and probing `/sys/fs/selinux/enforce` returns `ENOENT`. The list includes SysRq, module autoloading, perf, VM tunables and power controls. Other paths and probe outcomes follow the existing init handling, including namespace-local networking and cgroup setup.

The [Android 16 host-control patch](../android/patches/android-16.0.0_r4/0001-init-preserve-host-kernel-controls.patch) uses the same gate and also guards `dirty_writeback_centisecs`, which stock Android 16 init writes during its background writeback tuning action. The patch covers the three init operations. Android 16 still requires build and host qualification.

Under the same gate, Android 16's [network BPF loader](../android/patches/android-16.0.0_r4/0002-netbpfload-respect-shared-kernel-bpf-state.patch) leaves the host's unprivileged BPF and JIT sysctls alone. It accepts successful lookups of existing kernel-wide BPF IDs and continues through its own program loading and pinning. Lookup failures still fail startup when the kernel returns an error other than the normal end of enumeration.

Android 16's [SystemSuspend service](../android/patches/android-16.0.0_r4/0003-suspend-keep-host-power-controls-isolated.patch) uses a blocking socket pair and in-process wake locks under that gate. It keeps wake-lock accounting and Binder tokens and reports forced suspend as unavailable. Read-only suspend statistics retain the platform behaviour.

The [Android 16 init SysRq guard](../android/patches/android-16.0.0_r4/0004-init-keep-direct-sysrq-off-the-shared-host.patch) also covers direct accesses from boot and reboot monitors, shutdown and fatal-signal handling. Init records the container marker before installing signal handlers and checks the SELinux enforcement path at each SysRq request.

Android 16's [framework watchdog](../android/patches/android-16.0.0_r4/0005-framework-keep-watchdog-diagnostics-container-local.patch) skips SysRq requests for diagnostics and crash-loop recovery under the same gate. Process dumps, DropBox reporting, deadlines and process termination retain the platform behaviour. The pre-watchdog report records each blocked checker's start, sampled uptime and deadline.

Android 16's [framework clock setters](../android/patches/android-16.0.0_r4/0006-framework-keep-container-host-clock-read-only.patch) leave the host wall clock and real-time clock read-only under that gate. AlarmManager reports that a clock change was declined. Permission checks, clock reads, time zones and independent confidence updates retain the platform behaviour.

Android 16's [volume daemon](../android/patches/android-16.0.0_r4/0007-vold-scope-container-fuse-aborts.patch) restricts FUSE aborts to connections visible in its mount namespace under the same gate. It pins the control directory and rechecks visibility before writing to it so a recycled connection number cannot redirect the write. The existing virtiofs exclusion still applies.

Android 16 [disables Binder freezing](../android/patches/android-16.0.0_r4/0008-framework-isolate-binder-freezer-operations.patch) under the same gate. Cached-app freezing is unavailable, and direct framework freeze and status requests are rejected before reaching the driver. Package process removal retains private UID-cgroup freezing and synchronous termination.

Android 16 [keeps UID CPU-stat cleanup local](../android/patches/android-16.0.0_r4/0009-framework-keep-container-uid-cpu-cleanup-local.patch) under the same gate. The framework retires its own history and preserves independent BPF accounting while leaving the host's legacy UID counters alone.

Android 16's [memory-pressure handling](../android/patches/android-16.0.0_r4/0010-memory-keep-container-pressure-handling-local.patch) skips host-global OOM and reclaim event collection under the same gate. The low-memory daemon uses its existing vmstat fallback and independent PSI monitoring. It leaves the host's legacy kernel low-memory-killer controls alone.

Android 16's [GPU service](../android/patches/android-16.0.0_r4/0011-gpuservice-keep-host-global-tracing-off.patch) reports host-global GPU memory and work tracing as unavailable under the same gate. Rendering, driver reporting and other GPU statistics retain the platform behaviour.

Android 16 [init skips tracefs and debugfs mounts](../android/patches/android-16.0.0_r4/0012-init-leave-shared-tracing-and-lowmemory-controls-alone.patch) under the same gate. It also leaves tracing controls and the legacy low-memory-killer controls alone when applying boot-time writes, ownership and mode changes.

Android 16 [init inherits host ASLR policy and skips numbered loop preallocation](../android/patches/android-16.0.0_r4/0021-init-leave-shared-aslr-and-loop-setup-to-host.patch) under the container gate when libselinux reports disabled. APEX activation acquires free loop devices on demand.

Android 16's [property service](../android/patches/android-16.0.0_r4/0013-init-handle-unavailable-property-peer-context.patch) uses an empty peer context when the host returns `ENOPROTOOPT` for the label lookup, the container gate applies, and libselinux reports disabled. Socket peer credentials, property permissions, type checks and persistence retain the platform behaviour.

Android 16 [init starts services without SELinux labels](../android/patches/android-16.0.0_r4/0014-init-start-services-without-unavailable-selinux-labels.patch) under the same container gate when libselinux reports disabled. This covers service and socket labels and the vendor init subcontext. The usual UID, GID, mode and capability handling still applies.

Android 16's [Binder service managers](../android/patches/android-16.0.0_r4/0015-servicemanager-handle-unavailable-binder-labels.patch) use an empty SID and omit requests for kernel SELinux labels under that same gate. Binder caller UID and PID, isolated-app rules, service registration checks and declaration requirements still apply.

## Experimental exact-capability mode

The experimental profile is repository-owned and versioned. The current profile ID is:

```text
experimental-v2-exact-caps
```

The runtime first applies:

```text
--cap-drop=ALL
```

It then adds an explicit capability inventory from `runtime/security/experimental.env`. This is important because Docker normally keeps a default set of capabilities even when `--privileged` is absent. The current inventory starts with Docker's documented default kept set and then adds the five royd-specific elevated candidates that were present in the earlier experiment.

The rationale and reduction status for every capability are tracked in `runtime/security/experimental.capabilities`. The five royd-specific candidates are:

| Capability | Candidate rationale |
| --- | --- |
| `SYS_ADMIN` | Mount the private binderfs instance and perform Android mount operations. |
| `NET_ADMIN` | Allow Android networking services to configure container network state. |
| `SYS_NICE` | Allow Android scheduling and priority adjustments. |
| `SYS_RESOURCE` | Allow privileged resource-limit changes where Android requires them. |
| `SYS_PTRACE` | Preserve userdebug cross-process diagnostics while testing whether they can be removed. |

The complete list is deliberately larger than the long-term target. Making it explicit and deterministic is the prerequisite for proving which entries can be removed.

Run it with:

```sh
make runtime-smoke-test-experimental
make runtime-multi-test-experimental
```

Or use Compose:

```sh
ROYD_SECURITY_MODE=experimental make runtime-up
```

The optional CLI uses the same exact list:

```sh
royd run --security experimental
```

## Profile identity

Every security profile has a stable ID and a SHA-256 derived from its repository policy files:

```sh
runtime/scripts/security-profile.sh experimental id
runtime/scripts/security-profile.sh experimental digest
```

Runtime qualification records both values. A profile-policy change invalidates a previously passing resumable qualification result, so old security evidence cannot silently survive a capability change.

## Runtime evidence

`runtime/scripts/security-evidence.sh` records both the configured OCI security state and the kernel-visible state of Android PID 1. Evidence includes:

- Docker privileged mode
- configured capability additions and drops
- Docker security options
- active AppArmor profile when reported by Docker
- PID 1 inheritable, permitted, effective, bounding, and ambient capability masks
- PID 1 `NoNewPrivs`
- PID 1 seccomp mode and filter count

Linux exposes the capability, no-new-privileges, and seccomp values through `/proc/<pid>/status`. Runtime qualification captures this after boot readiness, when Android's userspace is mounted, rather than racing early init or recording the entrypoint. Successful evidence capture remains a separate required stage; a read failure still fails qualification.

## Capability reduction sweep

Once an image boots under the exact experimental baseline, run:

```sh
ROYD_SECURITY_CAPABILITY_SWEEP_OUTPUT=security-capabilities.md \
make runtime-security-capability-sweep
```

The sweep removes one capability at a time and reruns the same single-instance and two-instance validation. A passing removal is reported only as a candidate for further qualification. It is not proof that the capability is unnecessary across Android versions, architectures, graphics backends, workloads, or hosts.

The broader privileged-versus-experimental comparison remains available with:

```sh
ROYD_SECURITY_SWEEP_OUTPUT=security-sweep.md make runtime-security-sweep
```

## Seccomp and LSM policy

Android 15's property service accepts an unavailable peer security context only when `getpeercon()` returns `ENOPROTOOPT`, `ROYD_CONTAINER=1`, `/sys/fs/selinux/enforce` is absent through `ENOENT` and libselinux reports disabled. It passes an empty context through the existing permission path, without fabricating a label. Mandatory socket peer credentials (`SO_PEERCRED`), socket access modes, property names/types, control checks, read-only properties and persistence remain unchanged. This does not provide SELinux MAC enforcement on a host without SELinux. Successful context lookups and every other lookup/probe error retain stock behaviour. The on-demand diagnostic is emitted once per property-service process and is not required on hosts that supply peer contexts.

Under `ROYD_CONTAINER=1`, when `/sys/fs/selinux/enforce` is absent with `ENOENT`, Android 15's native ANR timer skips freezing its own reporting process. Freezing that process would also stop the notification and unfreeze paths. Timer expiry, scheduler extensions, other-process freezing and ANR reporting retain stock behaviour. An attempted self-freeze emits a bounded diagnostic and fails runtime qualification; the guard does not make an expired timeout acceptable. Positive self-freeze validation uses mocks, not a forced timeout on a shared host.

The experimental profile does not currently force seccomp unconfined, AppArmor unconfined, SELinux label changes, or `no-new-privileges`. Those controls are intentionally measured rather than changed speculatively.

Android 15 has repository-owned container adaptations for hosts where the kernel reports SELinux disabled. They activate only when both `ROYD_CONTAINER=1` and `is_selinux_enabled() <= 0`; normal SELinux-enabled Android keeps its upstream init and servicemanager policy paths. The servicemanager adaptation allows service-manager operations without SELinux policy lookups only in that explicitly gated SELinux-disabled container case.
In that same gated case, Android 15 servicemanager also disables Binder sender-SID requests and registers the Binder context manager without `FLAT_BINDER_FLAG_TXN_SECURITY_CTX`. The existing zero-argument libbinder context-manager API keeps the upstream security-context request as its default, so normal Android behaviour is unchanged.

Docker's default seccomp profile adjusts some syscall permissions according to the selected capabilities. AppArmor is separate: on AppArmor-enabled Docker hosts, the default `docker-default` profile can deny mount operations even when `SYS_ADMIN` is present. Because royd mounts binderfs inside the container, qualification must record the actual LSM and seccomp state and any required exception before the reduced mode can become a supported default.

## Reduction process

Privilege reduction should proceed from evidence:

1. Establish a known-good privileged boot on a reference host.
2. Boot the same image under the exact experimental profile.
3. Capture runtime qualification and security evidence.
4. Run the one-capability-at-a-time sweep.
5. Remove only candidates that pass the relevant Android versions, architectures, profiles, and workloads.
6. Record any seccomp, LSM, device, cgroup, or system-path exception that remains necessary.
7. Promote a reduced profile only after the documented qualification matrix passes.

Do not work around missing privileges by installing host modules, changing host security policy silently, or introducing a mandatory host helper.

## Rootless security boundary

Rootless engine execution is not a third royd security mode. It adds a user namespace around the existing runtime model, so capability names accepted by an engine do not imply the same authority as rootful capability grants. The Linux binderfs design permits user-namespace mounts, which makes a rootless private-Binder path plausible, but real Android boot evidence is still required. Keep rootless qualification and capability reduction evidence separate. See [`rootless.md`](rootless.md).
