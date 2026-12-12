# Roadmap

## Android compatibility

Use the [Android 15 reference scope](release-validation.md#android-15-reference-scope) for the next software-rendered x86_64 Docker ports. The [version matrix](../android-versions.md) shows which releases have pinned build configurations. Each release needs its own build, image and runtime evidence.

1. Bring up Android 16 first to establish how to carry the container fixes forward across AOSP revisions, then qualify Android 17 on a reviewed pin.
2. Bring up Android 14 and work backwards through Android 13, 12 and 11. Check each release's graphics, storage, network policy and shared-memory interfaces before porting version-specific changes.
3. Qualify Android 10 with its legacy build tools and memfd compatibility layer. Validate ordinary app and media workloads on a modern Binder host.

For each port, validate clean build, OCI boot and Binder before adding app, streaming, persistence, network enforcement and resource gates. Record unsupported capabilities explicitly. See [release validation](release-validation.md).

## Other compatibility work

- Qualify arm64, host GPU and alternative profiles with their own evidence.
- Evaluate Podman and rootless engines separately. The [rootless feasibility probe](../rootless.md) covers the host prerequisites for further testing.
- Qualify reduced privileges using real workloads and a versioned capability, device and mount inventory.
- Measure normal-RAM behaviour under representative workloads before making performance claims.
