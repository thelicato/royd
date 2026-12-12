# Graphics validation

See [graphics](../graphics.md) for the available rendering backends.

## Android 15 software Vulkan presentation ordering

Patch0085 makes the Android Vulkan loader submit a presentation batch's binary semaphore waits once before releasing its images. It applies only on x86_64 with `ROYD_CONTAINER=1`, an SELinux enforcement-interface probe failing exactly with `ENOENT`, and a queried `VK_DRIVER_ID_GOOGLE_SWIFTSHADER`. Missing property-query support, another driver and every other environment retain the stock path. Zero-wait batches require no extra submission. Submission errors are returned for the batch and its per-swapchain results; surface damage, timing, present fences/modes and image-release errors retain their existing handling.

The pinned SwiftShader Android release hook ignores its wait-semaphore arguments and drains only its own queue before returning an already-signalled native fence. A producer on another queue/device can therefore remain pending when an image is released. Android's [Vulkan implementation contract](https://source.android.com/docs/core/graphics/implement-vulkan#release-images) requires those dependencies to finish. The loader also forwards the same waits to each swapchain, so adding consumption independently to every image release would consume a batch's waits repeatedly. The scoped loader submission handles the dependencies once and leaves SwiftShader's existing synchronous queue drain and image preparation intact. It emits one `ROYD: consuming software Vulkan presentation semaphores once per batch` marker per process after the first successful wait submission. An unused path need not emit it.

The separate native probe exercises pending producers through public one/two-swapchain presentation and exact pixel readback. Explicit wait-submission controls isolate semaphore ordering. These checks qualify the ordering invariant only; they do not establish a universal cause of historical input/visual stalls.

Build the diagnostic separately from the product image:

```sh
./runtime/scripts/vulkan-present-build.sh .work/vulkan-present-probe-new
```

Use an owned disposable Android 15 software container and a fresh in-container directory. Verify its init environment before supplying the container gate to an exec process, which does not inherit init's exported environment:

```sh
docker exec "$container" sh -ec 'tr "\000" "\n" < /proc/1/environ | grep -Fxq ROYD_CONTAINER=1'
probe_dir=$(docker exec "$container" mktemp -d /data/local/tmp/royd-vulkan-present.XXXXXX)
docker cp .work/vulkan-present-probe-new/probe "$container:$probe_dir/probe"
docker exec "$container" chmod 0755 "$probe_dir/probe"
docker exec "$container" env ROYD_CONTAINER=1 timeout 15 "$probe_dir/probe" 0 1 0
docker exec "$container" env ROYD_CONTAINER=1 timeout 15 "$probe_dir/probe" 1 1 0
docker exec "$container" env ROYD_CONTAINER=1 timeout 15 "$probe_dir/probe" 2 2 0
docker exec "$container" env ROYD_CONTAINER=1 timeout 15 "$probe_dir/probe" 1 1 1
docker exec "$container" env ROYD_CONTAINER=1 timeout 15 "$probe_dir/probe" 2 2 1
```

Arguments are wait count, swapchain count and explicit diagnostic wait submission. The last two cases exercise the positive control without relying on the loader fix. The probe requires the CPU SwiftShader identity, real ImageReader swapchains, pending imported binary-semaphore producers and exact red/green pixel readback. Its host-signal receipt assertion targets this known synchronous SwiftShader path, not generic Vulkan return latency or every renderer. No wait lacking a pending signal is submitted. Retain command exits, source/ELF checksums, full logs/inspect and pre/post runtime checks before removing the owned container. Repository contracts alone do not qualify the rebuilt path or ordinary-app permissions.

## SurfaceFlinger buffer hand-off ordering

Android 15 tracks a buffer's producer ID and frame number together. A replacement producer can start again at frame one, so the old producer's high frame number cannot advance the new producer's frontier or satisfy its buffer barrier. A pending buffer in the same transaction flush satisfies an explicit barrier only when its producer matches and its frame number has reached the barrier. The existing bypass for buffers without explicit frame numbers remains, as do stale-buffer release, backpressure and fence checks. `make android15-surface-barrier-test` exercises the sequence rules and checks that the owned AOSP patch is wired into both merge and readiness paths. Live graphical validation checks committed callback order and final captured pixels. A prerequisite superseded in the same frame can correctly have latch time `-1`.

## Android 15 Settings splash and hand-off attribution

A stock opaque Settings splash can cover application buffers that continue advancing. Captured main-thread HWUI waits have overlapped BufferQueue dequeue backpressure, followed by Binder/BLAST condition signalling and queue progress. This explains the specific observed transitions and waits; it does not establish continuous visual quality, bounded launch latency or the causes of historical ANRs/watchdogs.

Explicit shell launches and launcher-intent launches have different task semantics. A shell launch can create a duplicate Settings activity, which [SettingsHomepageActivity](https://android.googlesource.com/platform/packages/apps/Settings/+/refs/tags/android-15.0.0_r36/src/com/android/settings/homepage/SettingsHomepageActivity.java) finishes in favour of the existing task. Launcher intents can reuse that task. Preserve the original acceptance workload when comparing these paths rather than changing launches to obtain quieter logs.

The equivalent launch intents can be inspected on a healthy instance:

```sh
adb -s "$serial" shell am start -W -n com.android.settings/.Settings
adb -s "$serial" shell am start -W \
  -a android.intent.action.MAIN -c android.intent.category.LAUNCHER \
  -f 0x10200000 -n com.android.settings/.Settings
```

When diagnosing a new visual/input failure, retain original video timestamps, app/render/consumer/Binder lifetimes, layer/transaction state and pre-trigger coverage. Report dropped/out-of-order records, late attachments, unknown unwind frames, discrete sampling gaps and observer overhead. A later progressing queue or passing recording does not erase an earlier failure. See [responsiveness limitations](../known-limitations.md#responsiveness-and-visual-quality).
