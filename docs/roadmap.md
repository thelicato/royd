# Roadmap

The defined Android 15 container baseline has passed local acceptance on the tested host. Detailed gates and their scope live in the [completion checklist](android15-completion.md). The image has not been published, and other hosts, profiles and releases require separate validation. Read [known limitations](known-limitations.md) before interpreting local results.

## Android 15 baseline

| Area | Locally accepted baseline | Beyond this baseline |
| --- | --- | --- |
| Product/build | Pinned AOSP and owned integration, clean resolved build, verified OCI archive and imported image identity. | Publication and another image revision require a fresh provenance review. |
| Container lifecycle | Init as PID 1, private Binder, Docker/Compose, persistent data, both ADB modes and service/container restart gates. | Other engines and reduced privileges remain separate. |
| Apps and graphics | Ordinary app/search/storage/media, software rendering and timed scrcpy with full runtime checks. | Continuous visual quality and every historical responsiveness cause remain unestablished. |
| Networking | OCI-owned IPv4 `eth0`, both DNS modes, ordinary-app TLS, UID policy, accounting, quotas/alerts and named recovery gates. | IPv6-only, VPN, multiple interfaces, forwarding and uninterrupted restart-window enforcement remain separate. |
| Resources | Combined WebView/network restart workload, two simultaneous instances and reviewed memory samples. | No supported RAM minimum, day-long endurance or speed advantage follows. |
| Host/security | Reviewed kernel/security evidence and verified reference-host bundle on privileged rootful Docker. | Another host needs its own compatibility evidence. |

Historical ANR/watchdog causes remain partly unestablished and are accepted as documented uncertainty. This does not waive any final-candidate responsiveness or security check, change Watchdog policy or permit passing retries to erase failures.

## Compatibility evaluation

- [x] Evaluate rootless operation separately. The host feasibility probe is implemented; real Android boot, security, resource limits and engine acceptance remain unqualified. See [rootless operation](rootless.md).

## Follow-up priorities

1. Independently qualify a pinned Android-container comparator on a safe disposable host and perform repeated matched measurements. This is separate from product dependencies and wider release support.
2. Measure normal-RAM/performance resource behaviour under representative workloads; tune only demonstrated bottlenecks.
3. Qualify host-GPU backends on real DRM hardware, with separate evidence from software rendering.
4. Investigate minimum capabilities/devices/mounts with one-at-a-time removals and real workloads before promoting restricted mode.
5. Qualify arm64 and other pinned Android releases through clean build, package and runtime gates.
6. Evaluate Podman/rootless and broader network/storage compatibility as separate contracts.

A comparable phone AVD is the Android-facing feature ceiling. Optional omitted peripherals are not required merely for feature completeness. The OCI image remains the product; no roadmap item may make the CLI, a daemon or a host bootstrap service mandatory.

## Contribution and evidence rules

Keep each change cohesive, tested at the affected layer and independently revertible. Use [build validation](build-validation.md), [runtime qualification](runtime-qualification.md) and [reference-host evidence](reference-hosts.md) before changing support claims. Generated evidence stays outside Git; retain failures and exact image/configuration identities. User documentation describes current interfaces and limitations rather than a development-task log.
