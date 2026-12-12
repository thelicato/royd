# Comparative measurements

Use the [memory benchmarking guide](../benchmarking.md) for royd-only workloads.

## Competitive performance comparison

Performance comparisons against another Android container runtime must control the host, Android version and architecture, renderer, display dimensions and frame rate, CPU and memory limits, storage state, scrcpy codec and bit rate, and application workload. Report at least boot-to-home time, application launch latency, rendered frame timing, encoder throughput, host CPU time, peak and settled memory, and workload success or failure.

The current Android 15 software profile is a portable compatibility baseline. It must not be described as matching a competing runtime until an identical-host comparison demonstrates that result. Software and host-GPU results belong in separate comparison groups. A high-resource royd profile must also be compared with the low-memory profile so increased responsiveness is not mistaken for an uncontrolled memory regression.

### Preliminary Android 15 comparison gate

A preliminary single-host comparison does not require completing the other Android versions, qualifying reduced privileges or eliminating every warning. It requires a frozen, functioning Android 15 baseline and an independently qualified comparator. It is not release acceptance or a support claim. Keep the external comparator entirely outside royd's build, image and normal runtime dependencies.

Before measuring:

1. Pin both image digests and record Android build/security-patch identities, x86_64 ABIs, installed application versions and actual renderer/driver versions. An available registry manifest alone does not establish bootability or configuration parity. An Android 15 image is not necessarily the same AOSP revision. Review privileged host-global side effects before launching an external image; never share its Android data volume with royd or silently change host prerequisites.
2. Require passing baseline runtime, ordinary-UID native/WebView DNS/HTTPS and certificate-rejection evidence, plus a longer Settings/scroll/Home stream with full pre/post checks. Validate equivalent user-visible functionality independently on the comparator; royd-specific properties and service names are not comparator requirements. Retain unresolved diagnostics and explain their observed impact rather than requiring an empty log.
3. Match host, renderer, effective display size/density/frame rate, CPU allocation, memory/swap limits, fresh-data policy, scrcpy version/codec/bit rate and named workload. Verify the effective configuration, not just launch arguments. Different software renderers are not a renderer-controlled comparison; resolve that mismatch before publishing a controlled graphics ranking. Do not switch royd to an unqualified GPU backend to manufacture parity.
4. Use a common measurement procedure that does not depend on royd's product-specific assertions. Retain raw boot-to-Home, cold application launch, frame-timing, cgroup CPU and peak/settled memory observations and workload failures. A real-time recording's size, average frame rate and completion time do not measure unconstrained encoder throughput or interactive input latency. Mark unmeasured metrics explicitly.
5. Alternate the two images for at least five fresh-data repetitions each, running one measured instance at a time. Report medians and ranges, retain failed repetitions and distinguish fresh Android data from cold host page cache. Never clear host caches or change host networking, clocks or kernel settings as a hidden preparation step.

Qualify the exact candidate's ordinary-UID native/WebView DNS/HTTPS and both certificate-denial controls in both DNS modes, alongside full runtime and streaming acceptance. Preserve any failed repetitions, visual limitations and unexplained diagnostics. Earlier local results do not automatically qualify a later image; [known limitations](../known-limitations.md) remain explicit.

The first comparison should use the current low-memory baseline only. Performance-profile speed claims remain deferred; adding that profile later requires its own controlled comparison and memory accounting. Broader applications, long network/restart soaks, clean-build/reference-host review and other architectures remain separate work, not reasons to indefinitely delay an explicitly preliminary result.

The resource-profile runner above is not a cross-runtime harness: its boot-to-Home interval includes royd-specific runtime assertions before the Home launch, and its launch/provenance paths assume a royd image. Do not reuse those timings as neutral comparative boot measurements. The single-trial tool below provides separate measurements; independent comparator qualification and repeated paired trials are still required before a comparative result.

### External-image safety review

Review a pinned comparator image statically before privileged execution. Inspect installed init rules, native clock/power setters and other host-global controls. A pulled manifest or successful image inspection is not clearance to start Android on a shared host.

A statically reviewed Android 15 comparator requests global PID-limit/perf-policy writes and has a native `settimeofday` path. Linux PID namespaces do not make those operations private. Use a disposable host with a separate kernel, or a separately reviewed common containment policy. Never use the shared build host for an unreviewed privileged comparison.

Record actual build/security-patch identities, ABIs and live renderer/driver behaviour for both images. Matching ANGLE strings or ELF build IDs alone does not establish runtime renderer/configuration parity, and differences must remain visible in the results.

Qualify both images in the same resulting environment and retain before/after host state. The measurement tool's `--privileged` acknowledgement does not authorise unrelated host-global mutations. This host review is a prerequisite for comparator execution.

### Neutral single-trial measurements

`make runtime-measure-tool` builds the optional host-only `.work/tools/runtime-measure` using Go's standard library. It is not installed in Android and adds no normal runtime dependency. It requires a local Linux Docker Unix socket, an explicit installed Linux amd64 image ID and acknowledgement that the privileged image has already been independently reviewed and qualified. It never pulls an image or changes host prerequisites. For the current baseline:

```sh
image_id=$(docker image inspect --format '{{.Id}}' royd:dev)
.work/tools/runtime-measure \
  --image "$image_id" --privileged \
  --output "$PWD/.work/measure-baseline-01" \
  --post-check "$PWD/runtime/scripts/assert-runtime.sh" \
  -- royd.width=540 royd.height=960 royd.dpi=240 royd.fps=30 \
     royd.resource_profile=low-memory
```

Use a fresh output directory for every invocation. The tool creates a random labelled container and a fresh no-copy `/data` volume, verifies the effective mount and limits, and removes only verified owned resources after retaining evidence. Anonymous volumes belonging to its new container are removed too. Output is never replaced. Failed, interrupted and post-check-failing trials retain `result.json`, raw per-command stdout/stderr, command arguments/status/timing, image/host/Android/graphics provenance and full Docker log/inspect evidence where available. Evidence or cleanup failure fails the trial; ownership ambiguity leaves resources untouched for inspection. No ports are published. `--socket` selects the local socket explicitly, defaulting to `/var/run/docker.sock`; child-only Docker endpoint variables prevent an inherited remote context from redirecting the trial or post-check.

Docker logs preserve container stdout and stderr in the command's separate `.stdout` and `.stderr` files. Inspect both, especially for early init/entrypoint failures. `commands.jsonl` names both files; the result's evidence map points to command stdout, not a merged log.

The named `settings-home-v1` workload uses a private cgroup namespace, four-CPU quota, equal 4 GiB memory and memory-plus-swap limits, expected effective 540x960 at 240 dpi, five cold Settings launches and five Settings/scroll/Home cycles by default. Limits/counts are explicit flags and recorded in the result; configuration durations are stored in nanoseconds. Android entrypoint arguments following `--` are passed as an argument array, without shell evaluation; supply each image's independently verified equivalent configuration. Effective size/density must match, and raw SurfaceFlinger/display/build/package evidence must still be reviewed for renderer, refresh-rate, ABI and build parity. A trial is never automatically declared comparable or ranked against another image.

Startup timing uses the host monotonic clock from immediately before `docker start` until a successful explicit Home launch completes. A common ten-second passive startup interval precedes any Android exec and is included in that duration; polling then checks only stock `sys.boot_completed`, Docker state and normal Home APIs. No royd marker, health check or qualification assertion gates that interval. This is **observed start-to-Home-command completion**, not first visible Home, pure Android boot time or input latency. It includes polling, Docker CLI and observation overhead. Keep the passive delay and poll procedure identical across images. The boot deadline includes startup, polling and the wake/unlock/Home commands.

After startup, provenance collection and a common settle interval precede the workload. Normal wake/unlock input precedes each cold launch and frame phase so an idle display timeout cannot silently turn the workload into hidden launches. Each force-stopped Settings launch must report `LaunchState: COLD`, successful completion and a positive Android `TotalTime`; host command wall time is recorded separately. Frame totals/jank and p50/p90 come from a reset `gfxinfo` plus controlled scrolling; zero frames fail rather than becoming fabricated timing data. Cgroup-v2 CPU delta covers cold launches, wake/input preparation, frame collection and Settings/Home cycles, including background Android work, not host Docker-client CPU. Settled memory is sampled before that interval; its power/display state is not a controlled interactive-idle claim. `memory.peak` is the container's lifetime peak observed before any post-check, not a reset workload-only peak. Missing, malformed or regressing counters are failures, not measured zeroes. No cache dropping, controller reset, property override or host clock change is performed.

The optional trusted `--post-check` executable receives only the exact container ID after all measurements and runs outside every measured interval. A failing post-check fails the trial without deleting its measurements; an omitted post-check is recorded as `not_requested`, and a requested check not reached after an earlier failure is `not_run`. Neither establishes qualification. Require unchanged SystemServer identity after startup, measurement and the post-check, plus a running container without OOM or Docker restarts. Check both the Docker start timestamp and automatic restart count, since a manual restart need not increment that counter. Commands and trusted post-check process groups are bounded. First-visible-frame time, input latency and encoder throughput remain explicitly unmeasured. Existing streaming/network qualification stays separate. `make runtime-measure-contract-test` checks lifecycle, failure retention, timing separation, limits, parsers and ownership safeguards without an Android image. This single-trial tool does not yet constitute repeated cross-runtime evidence: independently qualify the comparator, review parity, then alternate at least five fresh-data trials per image with identical common flags and retain all failures.
