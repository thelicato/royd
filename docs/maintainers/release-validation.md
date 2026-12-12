# Release validation

Validate each Android release, architecture, image and HAL profile, graphics backend, resource profile and security mode within its declared host scope. Record the exact tuple and its feature limits. Use the [support policy](../support-policy.md) when reporting the result.

## Candidate build and provenance

1. Run repository CI and validate the resolved AOSP configuration. Clean-build the candidate using the pinned AOSP manifest and repository-owned patches. Preserve previous symbols needed by retained diagnostics before replacing build outputs.
2. Package and inspect the OCI artefact. Verify the archive checksum before import and record the immutable Docker image ID, source revision, AOSP lock, patch set and image/security policy digests.
3. Pin that image ID for every live check and preserve the generated evidence, including failures. A later change to an image input reopens the gates it affects. Evidence from an earlier image covers only the scope it exercised.

## Runtime gates

| Area | Required evidence for the corresponding feature or mode |
| --- | --- |
| Lifecycle and isolation | Plain Docker and Compose, Android init as PID 1, health/logs, private Binder with two companion instances, default and required-auth ADB acceptance and rejection, and the declared security profile. Capture logs, inspect output and available ANR/DropBox reports before removing test resources. |
| Applications and streaming | Ordinary Launcher, Settings/search, DocumentsUI, WebView, storage and media; timed scrcpy Settings/scroll/Home with full pre/post checks, a complete decode and visual samples. Retain any rendering or responsiveness failures. |
| Ordinary application networking | Native and WebView DNS/HTTPS, both matching-IP certificate denial controls, OCI ownership, UID policy and metered/Data Saver enforcement and restoration, and IPv4 link withdrawal/recovery. Run the DNS/TLS checks on the default bridge and with Docker embedded DNS. |
| Accounting and quotas | Ordinary UID/API accounting and permission denial, denied-packet boundaries, native UDP/TCP/segmentation and exact flushed history after Docker and framework restarts. For advertised quotas and alerts require exact fit/exhaustion, replacement/removal/cancellation, callbacks, shared CPU budgets, concurrent alerts, restoration and netd/framework ownership and reconnection. |
| Persistence and resources | Persistent data across the declared restart paths, stable identity, combined app/network/restart workload and two simultaneous instances. Separate anonymous growth from file cache and record limits, workload and sample intervals. |
| Host ownership | Reviewed kernel/Binder/BPF/cgroup/PSI and security evidence, private resources, and appropriate host-control snapshots and traces. Use the same observer context before and after the workload. |

Use [runtime qualification](runtime-qualification.md), [workload validation](validation.md), [network quotas](network-quotas.md) and [reference host reports](reference-hosts.md) for commands and evidence formats. Review the selected gates and candidate provenance before describing a tuple as supported. A host compatibility report must state which gates ran on that host.

## Android 15 reference scope

The reference tuple is Android 15 x86_64, standard graphical, software rendering, low-memory mode, privileged rootful Docker and one OCI-owned IPv4 `eth0`. A comparable phone AVD sets the feature ceiling. Optional peripherals may be absent, and the CLI is optional.

Reject every candidate ANR, input timeout and pre-watchdog, including failures followed by recovery. Preserve Android timeout policy, credential durability, security checks, exact packet/noise limits and restoration requirements. See [known limitations](../known-limitations.md) for earlier failures whose exact causes remain undetermined. Retain complete evidence and investigate any new failure before accepting the affected scope.
