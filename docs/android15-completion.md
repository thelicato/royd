# Android 15 completion checklist

This checklist defines acceptance of the first Android 15 baseline. It is a maintainer checklist, not a statement that every configured profile or Android release is supported. See [support policy](support-policy.md) and [known limitations](known-limitations.md).

## Baseline

The candidate is Android 15 x86_64, standard graphical, software rendering, low-memory resource profile and privileged rootful Docker, with one OCI-owned IPv4 `eth0`. Docker and Compose must work without the optional CLI. A comparable phone AVD is the feature ceiling; omitted optional peripherals do not by themselves block completion.

Exact causal attribution of earlier WebView/Launcher focus ANRs and startup pre-watchdogs is accepted as a historical uncertainty. Those failures remain recorded and are not described as fixed. This acceptance does not waive any final-candidate runtime, ANR, input-timeout, pre-watchdog, security, packet/noise or restoration check. A failure on the candidate requires diagnosis and affected requalification.

## Candidate provenance

Freeze one source revision, image digest and archive checksum after resolved configuration, CI, clean compilation, packaging, import and source/artefact provenance checks pass. Preserve the matching pinned manifest, owned patch set, symbols and generated evidence. Pin the image digest for every acceptance gate; a later image-input change reopens affected acceptance.

The local Android 15 x86_64 standard graphical software candidate passed a clean build from pinned AOSP and owned patches, resolved configuration checks, package/import and image identity checks, repository CI, scoped runtime/network/resource gates and a verified reference-host bundle. Its source revision, patch fingerprint, manifest lock, archive checksum, image ID and prior symbols are retained with the build evidence. Earlier responsiveness failures and their attribution limits remain documented in [known limitations](known-limitations.md).

## Execution

Complete each outcome with an atomic Conventional Commit. Preserve failed evidence and unrelated state. Use the existing Git identity; do not amend, push or publish. Repository ZIPs and task delivery patches are waived. Required local baseline builds, packaging and import are authorised. Continue independent work until acceptance is complete or an external prerequisite is missing.

The final clean build and acceptance must refer to the same source, image and configuration. Preserve needed old symbols before replacing outputs. A later build-input fix reopens affected candidate-specific checks. Reuse unchanged evidence only within its original scope. Do not invent a source change for a passing gate, rerun for quieter logs or overwrite failed results.

## Acceptance requirements

The IDs are stable checklist references. A documented limitation is distinct from a proven fix or a passed final-candidate gate.

| ID | Requirement | Evidence/state |
| --- | --- | --- |
| T00 | Define baseline, exclusions, dependencies and acceptance policy. | Defined here. |
| T01 | Attribute sampled blank transitions and hand-off waits using app/render/consumer/layer evidence; retain coverage limits. | Scoped local attribution complete: an opaque Settings splash covers advancing app buffers; captured waits have BufferQueue backpressure/release progress. General visual quality remains unqualified. |
| T02 | Assess earlier WebView/Launcher focus ANRs without inventing a common cause. | Historical cause unestablished and accepted as a documented limitation. Final candidate must pass unchanged focus/lifecycle and full responsiveness checks. |
| T03 | Assess earlier startup pre-watchdogs without attributing a whole interval to a late stack sample. | Historical cause unestablished and accepted as a documented limitation. Checker timing diagnostics exist. Final single/multi-instance startup must pass; Watchdog policy and credential durability remain unchanged. |
| T04 | Clean Android outputs, pinned AOSP/owned inputs, resolved configuration, successful CI, package/import and verified source/artefact/archive/image provenance. Freeze the candidate. | Complete for the local candidate. Clean compilation, resolved configuration, CI, archive checksum and imported immutable image identity passed; source and patch provenance is retained. |
| T05 | Full runtime/security/Binder isolation; ordinary Launcher, Settings/search, DocumentsUI, WebView, storage and media; Docker/Compose, PID1/logs/health and default/required-auth ADB acceptance/rejection. | Complete for the local candidate. Full runtime/security/Binder, app/search, storage/media, Docker/Compose and both ADB modes passed with retained same-image evidence. Historical responsiveness causes remain documented limitations. |
| T06 | Native/WebView IPv4 DNS/HTTPS and both certificate-denial controls in both DNS modes; ordinary/control-UID denial, metered/Data Saver and link withdrawal/recovery, with restoration. | Complete for the local candidate on bridge and embedded DNS. Ordinary-app HTTPS/WebView and certificate denial, two-UID policy, background metered and Data Saver packet enforcement, link recovery and restoration passed with full runtime and OCI checks. |
| T07 | Ordinary-UID/API accounting, denied-packet boundaries, native UDP/TCP/segmentation and explicitly flushed recorded history across Docker/framework restarts. Exact identities/buckets and permission denial. | Complete for the local candidate. Strict native UDP/TCP and ordinary denied-packet accounting passed; explicitly flushed UID histories, exact buckets and other-UID denial survived Docker and framework restarts. |
| T08 | Quota/alert thresholds, exact fit/exhaustion, replacement/removal/cancellation, callbacks, restoration, TCP/GSO/CPU sharing, concurrent alerts and netd/framework ownership/reconnection. | Complete for the local candidate's scoped IPv4 `eth0` paths. Framework-owned ordinary-UID hard-limit, TCP/GSO shared-CPU denial and restoration, associated/global alert coexistence, and netd/framework recovery passed with full packet, callback, runtime and cleanup checks. Continuous restart-window enforcement and unflushed durability are not qualified. |
| T09 | Defined combined app/network/restart soak and multi-instance/resource workload. Stable usable interaction and no unexplained unbounded growth; distinguish caches from leaks. | Complete for the local candidate's scoped workload. Twenty ordinary-app DNS/HTTPS/WebView rounds passed across a real netd/framework restart, with full pre/post runtime checks, unchanged app UID and Docker/OCI identity, and per-round cgroup memory samples. Anonymous memory remained bounded across the observed post-restart rounds; file cache varied separately. The reference-host bundle passed two simultaneous instances with full runtime checks. Constrained 768/896 MB graphical trials failed, so no minimum RAM, day-long endurance or speed claim follows. |
| T10 | Reviewed final-image reference-host bundle: kernel/Binder/BPF/cgroup/PSI, readable configuration, Docker/Compose/security, isolation and host ownership. | Complete for the local candidate on the tested rootful Docker host. The checksummed bundle passed kernel/host/image, runtime/Binder, single/multi-instance and graphical gates; readable kernel configuration and policy identities were retained. The candidate memory sweep records lower-limit graphical-capture failures. No minimum RAM or broader host compatibility is established. |
| T11 | Review same-candidate evidence, reconcile stale claims, publish scoped support status/runtime instructions and retain checksummed local image/archive provenance. | Complete for the local candidate. The archive digest matches its sidecar, the imported immutable image matches the accepted gates, the reference-host bundle verifies, and the user guides state the tested scope and limitations. No remote image was published. |

## Existing implementation

The accepted local candidate includes scoped corrections for software presentation ordering, synthetic vsync, low-RAM software worker budgets, optional Settings capabilities, host-control ownership and IPv4 policy/accounting. Its clean build and named real-image gates establish only the tested baseline; another host, image or profile needs its own review.

Use the reproducible contracts in [validation](validation.md), [graphics](graphics.md), [network quotas](network-quotas.md) and [runtime qualification](runtime-qualification.md). Record exact image/source/configuration and checksums in generated evidence, with full failed outcomes retained. Do not duplicate private trial histories in user documentation.

## Separate compatibility and comparison work

- Independently qualify a pinned comparator on a disposable kernel-isolated host, or under a separately reviewed common containment policy. Review actual build/renderer/configuration parity and host-global side effects before execution.
- Run at least five alternating fresh-data repetitions per image using [common measurements](benchmarking.md#preliminary-android-15-comparison-gate). Retain failures, report ranges and mark unmeasured metrics explicitly. A preliminary comparison need not wait for other Android versions or unrelated peripheral work.
- Other Android versions, arm64, alternative profiles, host GPU, rootless/alternative engines, minimum-capability promotion and physical peripherals are outside this baseline. IPv6-only, multi-NIC, VPN/private-DNS and additional certificate-failure cases require separate qualification.
