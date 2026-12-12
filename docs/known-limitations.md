# Known limitations

royd is experimental. Build and import the image locally. Compatibility evidence applies to the specific host, image and profile tested. See the [support policy](support-policy.md).

## Android 15 scope

The active baseline is x86_64, standard graphical, software rendering, low-memory resource mode, privileged rootful Docker and one IPv4 `eth0`. Other Android versions, arm64, alternative profiles, host GPU, Podman and rootless operation have separate validation requirements. A configured option is not a compatibility guarantee.

Printing, Bluetooth, NFC, camera, telephony and other optional peripherals may be omitted. Their absence is intentional for this baseline; arbitrary forced links into unsupported features are not all qualified. The image uses software reference security components and provides no hardware-backed key-protection claim. Privileged operation is not isolation from hostile container root. Read [security](security.md) before deployment.

## Responsiveness and visual quality

The causes of earlier WebView and Launcher focus ANRs, SystemUI service-start ANRs and SystemServer pre-watchdogs remain partly unknown. A late thread sample cannot establish the cause or duration of an earlier wait. Release validation rejects ANRs, input timeouts and pre-watchdogs even when Android recovers.

Some sampled blank Settings transitions showed an opaque Android splash while the app continued rendering. Specific buffer waits showed backpressure followed by progress. These observations apply to the sampled transitions. Decodable recordings and screenshots provide limited evidence of visual continuity and launch latency. See [graphics](graphics.md).

## Networking and storage

IPv4 application DNS/HTTPS, UID policies and the scoped quota/accounting backend have dedicated qualification procedures. This does not establish IPv6-only, multi-NIC/default, VPN/private-DNS, forwarding or general browser compatibility. Platform TLS trust remains unchanged; optional public test endpoints can fail independently of the runtime.

Quota enforcement and sampled alerts are separate. Notifications have scheduling/Binder delay; a sampled threshold is not packet-path enforcement. Listener registration is owned by netd and requires explicit re-registration after service replacement. Continuous enforcement throughout restart windows and unflushed crash/host-power-loss history durability are unqualified. Public integer NetworkStats APIs do not support Ethernet history; recorder validation does not change that API.

Storage totals describe the `/data` filesystem's shared backing pool, not reserved per-instance allocation or a disk quota. Persisted restart checks do not qualify image upgrades or sudden host power loss.

## Host and resource requirements

The kernel must provide the required Binder/binderfs and enabled network-backend facilities; [hardware contract](hardware-contract.md) describes the current requirements. Missing host-global GPU/memory tracepoint and CPU-frequency data is reported as unavailable rather than measured zero. Container-scoped tracing/energy attribution is not implied by a successful boot.

Measured memory and responsiveness vary by host, image, profile and workload. Minimum RAM and performance comparisons remain unqualified. See [benchmarking](benchmarking.md) for measuring your workload.
