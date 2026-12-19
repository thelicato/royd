# Runtime integration

## Host contract

Before running a locally imported image, check the host with:

```sh
make runtime-host-check
```

The host must run Linux and advertise binderfs. Android 15 preflight also requires matching live loop-control and device-mapper registrations for APEX. It reads sysfs and `/proc/misc` without opening control devices or loading modules. Docker Engine is the configured primary runtime interface and must be installed and reachable for the repository tooling. Podman and other engines are not yet qualified substitutes. cgroup v2 and memory PSI are strongly preferred and reported as warnings when unavailable. Preflight is a prerequisite check; Android support still requires runtime qualification. See [`hardware-contract.md`](hardware-contract.md) and [`runtime-engines.md`](runtime-engines.md).

The portable graphics baseline is AOSP SwiftShader and does not require `/dev/dri`. Android 10 and newer also have experimental AOSP Mesa/minigbm host-GPU backends with explicit `/dev/dri` passthrough. These backends are implemented but remain unqualified on real hosts. See [`hardware-contract.md`](hardware-contract.md) and [`host-gpu.md`](host-gpu.md).

## Repository-owned Android layer

royd owns both sides of its Android integration. `device/royd` defines the royd products and `vendor/royd` supplies container-specific userspace components. Source synchronisation copies both projects into the pinned AOSP tree.

No external Android container device tree, vendor tree, patch repository, or runtime helper is required.

## Binder startup

royd includes its own small `royd-binder-alloc` binary. It uses the Linux binderfs `BINDER_CTL_ADD` ioctl to request Binder devices from the container's private binderfs mount.

During Android `early-init`, `royd-binder-setup`:

1. Creates `/dev/royd-binderfs` if necessary, keeping the private royd Binder instance separate from Android's own `/dev/binderfs` mount.
2. Mounts a private binderfs instance if `binder-control` is not already available.
3. Allocates `binder`, `hwbinder`, and `vndbinder` when they are missing.
4. Sets the allocated Binder device nodes to mode `0666`, matching Android's normal Binder device access contract.
5. Exposes those devices through `/dev/binder`, `/dev/hwbinder`, and `/dev/vndbinder`.
6. Prints basic cgroup and graphics diagnostics to container output.

A missing binderfs implementation is considered a host compatibility failure. royd does not attempt DKMS, kernel module installation, or distribution-specific repair.

Linux binderfs is specifically designed to provide independent Binder device sets per binderfs instance, which is the isolation model royd intends to use for multiple containers.

Android 16's [memory setup](../android/patches/android-16.0.0_r4/0016-libprocessgroup-delegate-container-memory-subtree.patch) uses the existing OCI cgroup-v2 domain. Android init moves into `/sys/fs/cgroup/royd/init` before enabling memory delegation and grants the Android system UID control of the `royd` subtree. Docker's cgroup root retains its ownership. An unavailable or busy controller is reported if setup cannot complete within the retry deadline.

Android 16 selects sealed memfd at post-fs-data. When the container gate applies, libcutils accepts a host without ashmem compatibility ioctls after it verifies memfd creation, sizing and sealing. The container requests non-executable memfd descriptors.

If the WebView renderer's sandbox denies a shared-memory descriptor path lookup with `EPERM`, libcutils can verify the descriptor under the same container gate. It requires an anonymous regular file with no execute bits and kernel seals against execution, growth and shrinkage. WebView keeps its existing sandbox and shared-memory protections.

Android 16 vold prepares user storage when the kernel lacks SELinux. Only a directory context operation that returns `EINVAL` inside the container gate can continue without applying a label. Android retains its user-storage ownership, modes, encryption policy and app-data mount setup.

Android 16 [netd uses this delegated subtree](../android/patches/android-16.0.0_r4/0022-connectivity-use-private-container-bpf-cgroup.patch) for its network BPF programs when the container gate applies. It checks the OCI cgroup domain and PID 1's membership before opening the attachment target. Any program load, attachment or verification failure remains fatal to netd startup.

Android 16 netd omits legacy bandwidth setup only when the container gate applies and sysfs confirms that both legacy filter providers are absent. Routing and XFRM initialisation still run. Legacy bandwidth and policy requests retain their stock error handling.

On the same hosts, idle tether statistics return an empty result while netd has no forwarding pairs or tether configuration. Active or previously configured pairs retain stock counter queries and error handling.

When Data Saver stops tethering, Android 16 skips Wi-Fi or USB hardware calls only under the container SELinux gate and only when the hardware is unadvertised and no pending request, serving request or tracked interface needs cleanup. Provisioning and actual Ethernet teardown still run.

The Android 16 image adds an IPv4 rule at priority 31999 after boot. This lets replies to Docker-published connections use the OCI main route table after Android's own routing rules have had priority. Docker keeps ownership of interface addresses and routes.

Under the container SELinux gate, Android 16 also offers the observed OCI IPv4 `eth0` and resolver configuration to ConnectivityService using Ethernet transport. The publisher leaves OCI link configuration and Android network selection in their respective owners. The private cgroup BPF programs enforce metered UID restrictions and Data Saver for this interface, with conservative metering while the publisher establishes its identity.

When a TCP socket-cleanup dump receives a matching kernel `ENOENT` reply under the container SELinux gate, Android 16 ends that dump immediately and reports the unavailable diagnostic handler once. Other replies retain their usual handling. Later socket-cleanup requests still probe the kernel, so cleanup resumes when the handler becomes available.

Android 16's CLAT startup check accepts an unsupported SELinux xattr only on the BPF filesystem under the container gate. It still verifies ownership, modes and BPF object access. A label read successfully must match the expected context.

Under the container SELinux gate, Android 16 reports the unrounded capacity of the filesystem backing `/data` through the primary storage helpers and the internal-volume StorageStats API. This is the capacity of the shared backing pool. A volume or container quota requires separate accounting.

Android 16 second-stage init supplies the stock `/mnt` staging tmpfs under the container SELinux gate when `/mnt` is part of the OCI root filesystem. Vold uses this writable staging area to mount and publish emulated storage for Android apps.

Android 16 init gives `/metadata/aconfig` a restricted, writable bind mount when the directory is on the container root mount. This lets stock aconfigd finish initialising the built image's flag maps after the root becomes read-only. An explicitly mounted metadata filesystem keeps its own storage and mount policy.

Android 16 init reads the entrypoint's resource-profile properties before publishing boot defaults. The low-memory profile uses the AOSP 512 MB-class Dalvik preset and retains per-app memory cgroups.

Android 16 Zygote preserves app-data tmpfs and bind isolation when kernel labels are unavailable. Under the container gate, a directory label lookup that returns `ENODATA` omits the corresponding relabel operation. Successful lookups and other errors retain their stock handling.

Android 16 installd can prepare an existing app directory when its initial label lookup returns `ENODATA`, the container gate applies and libselinux reports disabled. The directory ownership, modes, cache setup, and handling for new directories or interrupted relabelling follow the stock behaviour.

Android 16's [device coldboot](../android/patches/android-16.0.0_r4/0017-ueventd-discover-container-apex-devices-without-host-replay.patch) reads kernel registration metadata for APEX controls and loop devices. It handles live loop and device-mapper events for the container's `/dev`. Discovery leaves host sysfs ownership, modes and event controls alone.

Android 16 includes the upstream AIDL audio APEX and royd's timing-only audio configuration. The APEX provides the default audio module and its matching init and VINTF declarations. The configuration requires no physical ALSA device.

Android 16 Codec2 clients select the software AIDL component store provided by the stock media APEX. The graphical software profile uses a local AIDL input surface and gralloc-backed linear buffers for H.264 recording.

Android 16 uses the AOSP reference Power HAL to provide support information to HintManagerService. The reference service reports CPU and GPU headroom as unavailable and does not tune the host's power controls.

## Container logging

Android 16 [init retains the OCI output streams](../android/patches/android-16.0.0_r4/0020-init-preserve-container-logging.patch) and sends startup diagnostics to stderr when the royd container gate applies and kernel SELinux is unavailable. Stdin still points to `/dev/null`.

`init.royd.rc` waits for Android `logd` to report itself running, then starts `royd-logcat`. The helper runs `logcat -b all -v threadtime` and connects its output to PID 1's stdout and stderr. Android `/init` therefore remains PID 1 while normal OCI logging captures Android logs.

This does not consume or disable the Android logging buffers. `adb logcat` remains available independently. royd configures `adbd` to listen on TCP port 5555 and the OCI image exposes that port. See [`adb.md`](adb.md).

## Runtime display configuration

Runtime profiles use royd-owned OCI arguments:

```text
royd.width
royd.height
royd.dpi
royd.fps
royd.resource_profile
```

The OCI entrypoint validates those values, writes `/royd-runtime.conf` and the selected Android 15 properties to `/royd-resource.prop`, then uses `exec /init`. Android init therefore becomes PID 1 without receiving unsupported container arguments. Under the explicit royd container and SELinux-disabled gate, Android 15 loads the resource file before publishing boot properties. During Android `early-init`, `royd-display-bootstrap` publishes the validated display values as `vendor.royd.display.*` properties before graphics setup. The royd allocator consumes those properties when the virtual framebuffer is opened.

This removes the previous post-boot `wm` and settings mutation path. Display size, density metadata, and frame-rate metadata are now established before SurfaceFlinger starts.

## Root filesystem packaging

The runtime archive is produced from royd's AOSP build output rather than from a conventional Dockerfile. Root assembly follows the selected Android version's AOSP layout. Android 10 and newer use `system.img` as the OCI root, then merge the remaining partition images at their normal mount points:

```text
system.img       -> /
vendor.img       -> /vendor
system_ext.img   -> /system_ext, when present
product.img      -> /product, when present
odm.img          -> /odm, when present
```

Android 8 and 9 retain the older ramdisk-root layout, with `ramdisk.img` at `/` and `system.img` at `/system`. Sparse Android images are converted with AOSP's `simg2img` before mounting.

For Android 10 and newer, the OCI entrypoint starts `/system/bin/bootstrap/linker64` directly so `/system/bin/sh` can run before the Runtime APEX is activated, then executes `/royd-entrypoint`. Android 8 and 9 retain the direct `/royd-entrypoint` path. The script consumes only royd runtime arguments, writes the validated runtime configuration, then replaces itself with `/init` using `exec`. This keeps Android init as PID 1 while avoiding reliance on kernel-style `androidboot.*` command-line transport inside a container.

Display defaults are stored as the OCI image command so normal Docker arguments can replace them.

## Qualification scope

Android 15 x86_64 standard graphical, software rendering, low-memory mode and privileged rootful Docker passed local acceptance on the tested host. The reviewed candidate has clean-build provenance, full runtime and Binder isolation, timed scrcpy, ordinary-app DNS/HTTPS and policy enforcement, persistence/restarts, a combined WebView/network restart workload and a verified reference-host bundle. This covers the recorded configuration and workloads; it establishes no minimum RAM, native-host scheduling guarantee, other profile or general host compatibility.

See [known limitations](known-limitations.md) for responsiveness and compatibility limits.

## OCI image identity

royd assigns canonical image tags from the pinned AOSP release, Android image profile, HAL profile, and CPU architecture. Development aliases are added separately so local workflows stay short while published or cached images remain unambiguous.

Every packaged root filesystem contains `/royd-release`. The package step also writes a sidecar manifest with the archive SHA-256 digest. Import refuses archives whose digest no longer matches the manifest.

Imported images carry OCI metadata plus royd labels for image format, Android source ref, architecture, image profile, exact image-profile policy digest, HAL profile, and graphics backend. `runtime/scripts/image-inspect.sh` verifies this contract without booting Android.

## Host GPU runtime

Host GPU images are experimental and require `/dev/dri` to be passed into the container. Set `ROYD_GRAPHICS_BACKEND=host-gpu-generic` or `host-gpu-intel`; Compose adds the GPU device overlay automatically. Direct runtime scripts use `runtime/scripts/gpu-args.sh`. Software mode does not request a GPU device.

For system-root Android images, royd enters Android init at `second_stage`; the OCI runtime supplies a private tmpfs at `/dev/socket`. Android `/init` remains PID 1.
