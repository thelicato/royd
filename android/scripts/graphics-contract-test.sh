#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
android_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

check_version() {
  version=$1
  composer=$2
  allocator=$3
  mapper=$4
  env_file="$android_dir/versions/$version.env"
  actual_composer=$(sh -c '. "$1"; printf "%s" "$ANDROID_GRAPHICS_COMPOSER"' sh "$env_file")
  actual_allocator=$(sh -c '. "$1"; printf "%s" "$ANDROID_GRAPHICS_ALLOCATOR"' sh "$env_file")
  actual_mapper=$(sh -c '. "$1"; printf "%s" "${ANDROID_GRAPHICS_MAPPER:-}"' sh "$env_file")
  [ "$actual_composer" = "$composer" ] || fail "Android $version graphics composer mismatch: $actual_composer"
  [ "$actual_allocator" = "$allocator" ] || fail "Android $version graphics allocator mismatch: $actual_allocator"
  [ "$actual_mapper" = "$mapper" ] || fail "Android $version graphics mapper mismatch: $actual_mapper"
}

check_version 8.0 2.1 gralloc0-memfd ''
check_version 8.1 2.1 gralloc0-memfd ''
check_version 9 2.2 gralloc0-memfd ''
check_version 10 2.3 gralloc0-memfd ''
for version in 11 12 13 14; do
  check_version "$version" 2.4 gralloc0-memfd ''
done
check_version 15 aidl4-client aidl2-stablec5-memfd stablec5-royd
check_version 16 aidl4-client aidl2-stablec5-memfd stablec5-royd
check_version 17 2.4 gralloc0-memfd ''

legacy_bp="$android_dir/royd/vendor/royd/Android.bp"
legacy_gralloc="$android_dir/royd/vendor/royd/gralloc/gralloc_royd.cpp"
modern="$android_dir/graphics/allocator-aidl2"
allocator="$modern/allocator/Allocator.cpp"
mapper="$modern/mapper/Mapper.cpp"
modern_bp="$modern/Android.bp"
composer="$android_dir/graphics/composer-aidl4"
composer_bp="$composer/Android.bp"
composer_cpp="$composer/composer/Composer.cpp"

# Legacy contract remains available for Android versions that still select it.
grep -Fq 'name: "gralloc.royd"' "$legacy_bp"
grep -Fq 'SYS_memfd_create' "$legacy_gralloc"
grep -Fq 'const_cast<uint32_t&>(device->flags) = 0;' "$legacy_gralloc"

# Android 15's software allocator is repository-owned and implements the
# allocator V2 plus stable-C mapper V5 boundary without emulator dependencies.
grep -Fq 'name: "android.hardware.graphics.allocator-service.royd"' "$modern_bp"
grep -Fq 'stem: "android.hardware.graphics.allocator-service"' "$modern_bp"
grep -Fq 'init_rc: ["allocator/android.hardware.graphics.allocator-service.royd.rc"]' "$modern_bp" || fail 'modern allocator init rc basename is not repository-specific'
grep -Fq 'defaults: ["android.hardware.graphics.allocator-ndk_shared"]' "$modern_bp"
grep -Fq 'name: "mapper.royd"' "$modern_bp"
grep -Fq 'libimapper_providerutils' "$modern_bp"
grep -Fq 'SYS_memfd_create' "$allocator"
grep -Fq 'getIMapperLibrarySuffix' "$allocator"
grep -Fq '*suffix = "royd";' "$allocator"
grep -Fq 'allocate2(' "$allocator"
grep -Fq 'isSupported(' "$allocator"
grep -Fq 'ANDROID_HAL_STABLEC_VERSION = AIMAPPER_VERSION_5' "$mapper"
grep -Fq 'ANDROID_HAL_MAPPER_VERSION = AIMAPPER_VERSION_5' "$mapper"
grep -Fq 'AIMapper_loadIMapper' "$mapper"
grep -Fq 'StandardMetadataType::STRIDE' "$mapper"
grep -Fq "return fourcc('A', 'B', '2', '4');" "$mapper" || fail 'mapper must report RGBA_8888 as DRM ABGR8888'
grep -Fq "case PixelFormat::YV12:" "$allocator" || fail 'allocator must implement Android YV12'
grep -Fq 'descriptor.width & 1' "$allocator" || fail 'YV12 allocator must reject odd widths'
grep -Fq 'descriptor.height & 1' "$allocator" || fail 'YV12 allocator must reject odd heights'
grep -Fq 'align16(static_cast<uint64_t>(descriptor.width), &stride)' "$allocator" || fail 'YV12 allocator must align the Y stride to 16 pixels'
grep -Fq 'align16(stride / 2, &chromaStride)' "$allocator" || fail 'YV12 allocator must align chroma stride to 16 pixels'
grep -Fq 'static_cast<uint64_t>(BufferUsage::VIDEO_ENCODER)' "$allocator" || fail 'allocator must support software video-encoder input surfaces'
grep -Fq "return fourcc('Y', 'V', '1', '2');" "$mapper" || fail 'mapper must report YV12 as DRM YVU420'
grep -Fq 'crPlane.horizontalSubsampling = 2;' "$mapper" || fail 'YV12 Cr plane must report 4:2:0 horizontal subsampling'
grep -Fq 'crPlane.verticalSubsampling = 2;' "$mapper" || fail 'YV12 Cr plane must report 4:2:0 vertical subsampling'
grep -Fq 'cbPlane.offsetInBytes = ySize + chromaSize;' "$mapper" || fail 'YV12 Cb plane must follow the Cr plane'
! grep -Fq 'return encode(static_cast<uint32_t>(0));' "$mapper" || fail 'mapper must not publish zero as the generic pixel-format FOURCC'
for unsupported_usage in FRONT_BUFFER CAMERA_OUTPUT CAMERA_INPUT SENSOR_DIRECT_DATA; do
  ! grep -Fq "BufferUsage::$unsupported_usage" "$allocator" || fail "allocator must not advertise unvalidated $unsupported_usage usage"
done
for type in DATASPACE BLEND_MODE SMPTE2086 CTA861_3; do
  grep -Fq "case StandardMetadataType::$type:" "$mapper" || fail "stable-C mapper does not advertise required setter $type"
done
! grep -ERiq 'cuttlefish|goldfish|ranchu|qemu' "$modern" || fail 'modern software allocator contains a prohibited runtime dependency/reference'

# Android 15's composer builds against the current AIDL composer3 V4 source
# interface and requests
# client composition rather than implementing device-side scanout.
grep -Fq 'name: "android.hardware.graphics.composer3-service.royd"' "$composer_bp"
grep -Fq 'defaults: ["android.hardware.graphics.composer3-ndk_shared"]' "$composer_bp"
grep -Fq 'android.hardware.graphics.composer3-command-buffer' "$composer_bp"
grep -Fq '#pragma clang diagnostic ignored "-Wsign-compare"' "$composer_cpp" || fail 'composer must locally suppress the Android 15 ComposerServiceWriter sign-compare warning'
for method in getMaxLayerPictureProfiles startHdcpNegotiation getLuts; do
  grep -Fq "$method(" "$composer/composer/Composer.h" || fail "composer3 current V4 method missing: $method"
done
grep -Fq 'c3::Composition::CLIENT' "$composer_cpp" || fail 'composer3 does not request client composition'
grep -Fq 'setChangedCompositionTypes' "$composer_cpp" || fail 'composer3 does not report composition changes'
grep -Fq 'getMaxVirtualDisplayCount' "$composer_cpp" || fail 'composer3 virtual-display boundary missing'
grep -Fq '*count = 0;' "$composer_cpp" || fail 'composer3 must not advertise virtual displays'
grep -Fq 'callback->onHotplug(kDisplayId, true)' "$composer_cpp" || fail 'composer3 does not announce the physical display'
grep -Fq 'callback->onVsync' "$composer_cpp" || fail 'composer3 does not provide vsync callbacks'
grep -Fq 'command.brightness.has_value()' "$composer_cpp" || fail 'composer3 must reject unsupported display brightness commands'
grep -Fq 'case c3::PowerMode::DOZE:' "$composer_cpp" || fail 'composer3 must explicitly reject unsupported doze power modes'
grep -Fq 'case c3::PowerMode::ON_SUSPEND:' "$composer_cpp" || fail 'composer3 must explicitly reject unsupported suspend power mode'
grep -Fq 'dataspace != common::Dataspace::SRGB_LINEAR' "$composer_cpp" || fail 'composer3 must reject unsupported saturation-matrix dataspaces'
! grep -Fq 'eventfd(' "$composer_cpp" || fail 'composer3 must not publish eventfd descriptors as sync_file fences'
grep -Fq 'c3::Capability::PRESENT_FENCE_IS_NOT_RELIABLE' "$composer_cpp" || fail 'composer3 must declare its lack of a physical present timestamp'
! grep -Fq 'setPresentFence' "$composer_cpp" || fail 'composer3 must omit present fences without a physical scan-out timeline'
! grep -ERiq 'cuttlefish|goldfish|ranchu|qemu' "$composer" || fail 'modern composer contains a prohibited runtime dependency/reference'

grep -Fq 'ifeq ($(ROYD_GRAPHICS_ALLOCATOR),aidl2-stablec5-memfd)' "$android_dir/graphics/software.mk"
grep -Fq 'android.hardware.graphics.allocator-service.royd' "$android_dir/graphics/software.mk"
grep -Fq 'mapper.royd' "$android_dir/graphics/software.mk"
grep -Fq 'ifeq ($(ROYD_GRAPHICS_COMPOSER),aidl4-client)' "$android_dir/graphics/software.mk"
grep -Fq 'android.hardware.graphics.composer3-service.royd' "$android_dir/graphics/software.mk"
grep -Fq 'hwcomposer.default' "$android_dir/graphics/software.mk"

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT INT TERM
mkdir -p "$work/build" "$work/external/minigbm" "$work/external/mesa3d"

ROYD_ANDROID_VERSION=15 "$script_dir/install-royd.sh" "$work" standard >/dev/null
grep -Fxq 'ROYD_ANDROID_VERSION := 15' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_SOFTWARE_EGL := angle' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_SOFTWARE_EGL := angle' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_ALLOCATOR := aidl2-stablec5-memfd' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_COMPOSER := aidl4-client' "$work/vendor/royd/graphics_backend.mk"
grep -Fq '$(SRC_TARGET_DIR)/product/angle_default.mk' "$work/vendor/royd/graphics_backend.mk"
grep -Fq 'ro.hardware.vulkan=pastel' "$work/vendor/royd/graphics_backend.mk"
grep -Fq 'vulkan.pastel' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_ALLOCATOR := aidl2-stablec5-memfd' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_GRAPHICS_MAPPER := stablec5-royd' "$work/vendor/royd/version.mk"
grep -Fq 'ro.vendor.royd.graphics_allocator=aidl2-stablec5-memfd' "$work/vendor/royd/version.mk"
grep -Fq 'ro.vendor.royd.graphics_mapper=stablec5-royd' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_GRAPHICS_COMPOSER := aidl4-client' "$work/vendor/royd/version.mk"
! grep -Fq 'android.hardware.graphics.composer@' "$work/vendor/royd/version.mk" || fail 'Android 15 unexpectedly installs legacy HIDL composer service'
grep -Fq 'ro.vendor.royd.graphics_backend=software' "$work/vendor/royd/graphics_backend.mk"
grep -Fq 'android.hardware.graphics.allocator-service.royd' "$work/vendor/royd/graphics_backend.mk"
test -f "$work/vendor/royd/graphics_allocator/allocator/Allocator.cpp"
test -f "$work/vendor/royd/graphics_allocator/allocator/android.hardware.graphics.allocator-service.royd.rc"
test ! -e "$work/vendor/royd/graphics_allocator/allocator/allocator.rc"
test -f "$work/vendor/royd/graphics_allocator/mapper/Mapper.cpp"
test -f "$work/vendor/royd/graphics_composer/composer/Composer.cpp"
grep -Fq 'case PixelFormat::YV12:' "$work/vendor/royd/graphics_allocator/allocator/Allocator.cpp" || fail 'installed allocator lost YV12 support'
grep -Fq 'ANDROID_HAL_MAPPER_VERSION = AIMAPPER_VERSION_5' "$work/vendor/royd/graphics_allocator/mapper/Mapper.cpp" || fail 'installed mapper lost Android 15 VTS version symbol'
grep -Fxq 'SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += device/royd/sepolicy/system_ext/private' "$work/device/royd/BoardConfigVersion.mk"
grep -Fxq 'BOARD_VENDOR_SEPOLICY_DIRS += device/royd/sepolicy/vendor' "$work/device/royd/BoardConfigVersion.mk"
grep -Fxq 'mapper/royd    u:object_r:hal_graphics_mapper_service:s0' "$work/device/royd/sepolicy/system_ext/private/service_contexts"
grep -Fq 'android\.hardware\.graphics\.composer3-service\.royd' "$work/device/royd/sepolicy/vendor/file_contexts"

# Android 14 remains on the legacy allocator until its exact graphics-family
# boundary is researched separately.
rm -rf "$work/device/royd" "$work/vendor/royd"
ROYD_ANDROID_VERSION=14 "$script_dir/install-royd.sh" "$work" standard >/dev/null
grep -Fxq 'ROYD_ANDROID_VERSION := 14' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_SOFTWARE_EGL := swiftshader' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_SOFTWARE_EGL := swiftshader' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_ALLOCATOR := gralloc0-memfd' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_COMPOSER := 2.4' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_ALLOCATOR := gralloc0-memfd' "$work/vendor/royd/version.mk"
! grep -Fq 'ROYD_GRAPHICS_MAPPER :=' "$work/vendor/royd/version.mk" || fail 'Android 14 unexpectedly selects stable-C mapper'
test ! -e "$work/vendor/royd/graphics_allocator"
test ! -e "$work/vendor/royd/graphics_composer"
! grep -Fq 'SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS' "$work/device/royd/BoardConfigVersion.mk" || fail 'Android 14 unexpectedly selects mapper service policy'
! grep -Fq 'BOARD_VENDOR_SEPOLICY_DIRS' "$work/device/royd/BoardConfigVersion.mk" || fail 'Android 14 unexpectedly selects composer3 vendor policy'
grep -Fq 'PRODUCT_PACKAGES += android.hardware.graphics.composer@2.4-service' "$work/vendor/royd/version.mk"

ROYD_ANDROID_VERSION=16 "$script_dir/install-royd.sh" "$work" standard >/dev/null
grep -Fxq 'ROYD_SOFTWARE_EGL := angle' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_SOFTWARE_EGL := angle' "$work/vendor/royd/version.mk"
grep -Fxq 'ROYD_GRAPHICS_ALLOCATOR := aidl2-stablec5-memfd' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_COMPOSER := aidl4-client' "$work/vendor/royd/graphics_backend.mk"
grep -Fxq 'ROYD_GRAPHICS_MAPPER := stablec5-royd' "$work/vendor/royd/version.mk"
! grep -Fq 'android.hardware.graphics.composer@' "$work/vendor/royd/version.mk" || fail 'Android 16 selects a HIDL composer'
test -f "$work/vendor/royd/graphics_allocator/mapper/Mapper.cpp"
test -f "$work/vendor/royd/graphics_composer/composer/Composer.cpp"

printf '%s\n' 'Android graphics contract test passed'
