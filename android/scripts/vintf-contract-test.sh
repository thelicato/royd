#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
android_dir=$(CDPATH= cd -- "$script_dir/.." && pwd)

fail() {
  printf 'error: %s\n' "$*" >&2
  exit 1
}

manifest_rel=$(sh -c '. "$1"; printf "%s" "${ANDROID_DEVICE_MANIFEST:-}"' sh "$android_dir/versions/15.env")
[ "$manifest_rel" = vintf/manifest-15.xml ] || fail "Android 15 device manifest metadata mismatch: $manifest_rel"
manifest="$android_dir/royd/device/royd/$manifest_rel"
[ -f "$manifest" ] || fail "Android 15 device manifest missing: $manifest"

python3 - "$manifest" <<'PY'
import sys
import xml.etree.ElementTree as ET

path = sys.argv[1]
root = ET.parse(path).getroot()
expected = {
    "version": "1.0",
    "type": "device",
    "target-level": "202404",
}
if root.tag != "manifest":
    raise SystemExit(f"error: {path} root element is {root.tag!r}, expected 'manifest'")
for key, value in expected.items():
    if root.get(key) != value:
        raise SystemExit(
            f"error: {path} {key}={root.get(key)!r}, expected {value!r}"
        )
hals = []
for hal in root.findall("hal"):
    name = hal.findtext("name")
    version = hal.findtext("version")
    interface = hal.find("interface")
    interface_name = interface.findtext("name") if interface is not None else None
    instance = interface.findtext("instance") if interface is not None else None
    hals.append((hal.get("format"), name, version, interface_name, instance))
expected_hals = [
    ("aidl", "android.hardware.graphics.allocator", "2", "IAllocator", "default"),
    ("native", "mapper", "5.0", None, "royd"),
    ("aidl", "android.hardware.graphics.composer3", "4", "IComposer", "default"),
]
if hals != expected_hals:
    raise SystemExit(f"error: {path} HAL declarations mismatch: {hals!r}")
PY

# Android 15 declares the modern graphics family it actually installs.
grep -Fq '<name>android.hardware.graphics.composer3</name>' "$manifest" || fail 'Android 15 manifest lacks composer3 AIDL declaration'
! grep -Fq '<name>android.hardware.graphics.composer</name>' "$manifest" || fail 'Android 15 manifest still declares legacy HIDL composer'
grep -Fq '<name>android.hardware.graphics.allocator</name>' "$manifest" || fail 'Android 15 manifest lacks allocator AIDL declaration'
grep -Fq '<name>mapper</name>' "$manifest" || fail 'Android 15 manifest lacks mapper native declaration'

grep -Fq 'PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false' "$android_dir/compat/modern/product.mk" || \
  fail 'modern product family does not disable OTA kernel metadata enforcement'
! grep -R -Fq 'PRODUCT_ENFORCE_VINTF_MANIFEST := false' "$android_dir/compat" "$android_dir/royd" || \
  fail 'repository-owned Android product disables normal VINTF validation'

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT INT TERM
mkdir -p "$work/build"
ROYD_ANDROID_VERSION=15 "$script_dir/install-royd.sh" "$work" standard >/dev/null
! grep -Fq 'VENDOR_SECURITY_PATCH' "$work/device/royd/BoardConfigVersion.mk" || \
  fail 'Android 15 unexpectedly selected the Android 16 vendor patch level'
cmp "$manifest" "$work/device/royd/$manifest_rel"
grep -Fxq 'DEVICE_MANIFEST_FILE := device/royd/vintf/manifest-15.xml' "$work/device/royd/BoardConfigVersion.mk" || \
  fail 'Android 15 installed board fragment does not select the repository-owned device manifest'
grep -Fxq 'PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS := false' "$work/device/royd/container_version.mk" || \
  fail 'Android 15 installed product does not retain the kernel-less OTA VINTF setting'
grep -Fxq '$(call inherit-product, frameworks/native/build/phone-hdpi-512-dalvik-heap.mk)' "$work/device/royd/container_version.mk" || \
  fail 'Android 15 installed product does not select its low-memory Dalvik heap profile'
grep -Fxq 'SYSTEM_EXT_PRIVATE_SEPOLICY_DIRS += device/royd/sepolicy/system_ext/private' "$work/device/royd/BoardConfigVersion.mk" || \
  fail 'Android 15 installed board fragment does not include stable-C mapper service policy'
grep -Fxq 'mapper/royd    u:object_r:hal_graphics_mapper_service:s0' "$work/device/royd/sepolicy/system_ext/private/service_contexts" || \
  fail 'Android 15 mapper service context is missing'
grep -Fxq 'BOARD_VENDOR_SEPOLICY_DIRS += device/royd/sepolicy/vendor' "$work/device/royd/BoardConfigVersion.mk" || \
  fail 'Android 15 board fragment does not include composer3 vendor policy'
grep -Fq 'hal_graphics_composer_default_exec:s0' "$work/device/royd/sepolicy/vendor/file_contexts" || \
  fail 'Android 15 composer3 executable label is missing'
# The upstream AIDL Health module owns and installs its source V4
# device-manifest fragment. Stable-AIDL release handling emits frozen V3 for
# bp1a. Keep it out of the central manifest to avoid a duplicate declaration,
# but require the Android 15 product to install that module.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.health-service.example' "$work/vendor/royd/version.mk" || \
  fail 'Android 15 product does not install the module-owned AIDL Health VINTF fragment'
# The upstream AIDL Power module likewise owns its init rules and source V6
# device-manifest fragment. Stable-AIDL release handling emits frozen V5 for
# bp1a, so keep this declaration out of royd's central device manifest.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.power-service.example' "$work/vendor/royd/version.mk" || \
  fail 'Android 15 product does not install the module-owned AIDL Power VINTF fragment'
# The Audio APEX owns its init rules and source AIDL V3 device-manifest
# fragment. Stable-AIDL release handling emits frozen V2 for bp1a, so keep
# those declarations out of royd's central device manifest.
grep -Fxq 'PRODUCT_PACKAGES += com.android.hardware.audio' "$work/vendor/royd/audio/aosp-aidl.mk" || \
  fail 'Android 15 product does not install the module-owned AIDL Audio VINTF fragment'
cmp "$android_dir/royd/vendor/royd/audio/aosp-aidl.mk" "$work/vendor/royd/audio/aosp-aidl.mk"
! grep -Fq '<name>android.hardware.audio.' "$manifest" || \
  fail 'Android 15 central device manifest duplicates the Audio APEX declarations'
# The AOSP software KeyMint reference module owns its early-HAL init rule,
# hardware-keystore permission and KeyMint, SharedSecret and SecureClock VINTF
# fragments. Keep those declarations out of royd's central device manifest.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.security.keymint-service' "$work/vendor/royd/version.mk" || \
  fail 'Android 15 product does not install the module-owned software KeyMint service'
! grep -Fq '<name>android.hardware.security.' "$manifest" || \
  fail 'Android 15 central device manifest duplicates the KeyMint module declarations'
# The media software-codec APEX contributes the software component-store
# framework declarations. Select its AIDL implementation without duplicating
# those declarations in the device manifest.
grep -Fxq 'PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl' "$work/vendor/royd/version.mk" || \
  fail 'Android 15 product does not select the AIDL software Codec2 store'
! grep -Fq '<name>android.hardware.media.c2</name>' "$manifest" || \
  fail 'Android 15 central device manifest duplicates the software Codec2 declarations'

# Other configured versions must not silently inherit Android 15's target FCM.
rm -rf "$work/device/royd" "$work/vendor/royd"
ROYD_ANDROID_VERSION=14 "$script_dir/install-royd.sh" "$work" standard >/dev/null
! grep -Fq 'DEVICE_MANIFEST_FILE' "$work/device/royd/BoardConfigVersion.mk" || \
  fail 'Android 14 unexpectedly selected the Android 15 device manifest'
! grep -Fq 'ROYD_HEALTH_SERVICE :=' "$work/vendor/royd/version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 AIDL Health'
! grep -Fq 'ROYD_POWER_SERVICE :=' "$work/vendor/royd/version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 AIDL Power'
! grep -Fq 'ROYD_AUDIO_SERVICE :=' "$work/vendor/royd/version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 AIDL Audio'
! grep -Fq 'ROYD_KEYMINT_SERVICE :=' "$work/vendor/royd/version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 software KeyMint'
! grep -Fq 'ROYD_CODEC2_HAL :=' "$work/vendor/royd/version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 Codec2 AIDL'
! grep -Fq 'dalvik-heap.mk' "$work/device/royd/container_version.mk" || \
  fail 'Android 14 unexpectedly selected Android 15 Dalvik heap policy'

ROYD_ANDROID_VERSION=16 "$script_dir/install-royd.sh" "$work" standard >/dev/null
grep -Fxq 'PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 Codec2 clients do not select AIDL'
grep -Fxq 'PRODUCT_VENDOR_PROPERTIES += debug.stagefright.c2inputsurface=-1' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 software graphics omits the local AIDL input surface'
grep -Fxq 'PRODUCT_VENDOR_PROPERTIES += debug.stagefright.c2-poolmask=786432' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 software graphics omits the gralloc-backed Codec2 pool'
grep -Fxq '$(call inherit-product, frameworks/native/build/phone-hdpi-512-dalvik-heap.mk)' \
  "$work/device/royd/container_version.mk" || fail 'Android 16 product omits its low-memory Dalvik heap profile'
grep -Fxq 'PRODUCT_COPY_FILES += frameworks/native/data/etc/android.software.app_widgets.xml:$(TARGET_COPY_OUT_VENDOR)/etc/permissions/android.software.app_widgets.xml' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 graphical product omits the stock AppWidget feature'
grep -Fxq 'VENDOR_SECURITY_PATCH = $(PLATFORM_SECURITY_PATCH)' \
  "$work/device/royd/BoardConfigVersion.mk" || fail 'Android 16 vendor patch level is not bound to the platform release'
manifest_rel=vintf/manifest-16.xml
cmp "$android_dir/royd/device/royd/$manifest_rel" "$work/device/royd/$manifest_rel"
grep -Fxq "DEVICE_MANIFEST_FILE := device/royd/$manifest_rel" "$work/device/royd/BoardConfigVersion.mk"
# BatteryService needs the default IHealth instance.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.health-service.example' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 product omits the module-owned Health service'
# HintManagerService requires the default IPower instance and its support information.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.power-service.example' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 product omits the module-owned Power service'
# AudioFlinger needs the default module supplied by the AOSP audio APEX.
grep -Fxq '$(call inherit-product, vendor/royd/audio/aosp-aidl.mk)' "$work/vendor/royd/version.mk" || \
  fail 'Android 16 product omits the AIDL audio configuration'
grep -Fxq 'PRODUCT_PACKAGES += com.android.hardware.audio' "$work/vendor/royd/audio/aosp-aidl.mk" || \
  fail 'Android 16 product omits the module-owned audio APEX'
grep -Fq 'PRODUCT_PRODUCT_PROPERTIES +=' "$work/vendor/royd/audio/aosp-aidl.mk" || \
  fail 'Android 16 audio properties must be owned by the product partition'
! grep -Fq 'PRODUCT_SYSTEM_PROPERTIES +=' "$work/vendor/royd/audio/aosp-aidl.mk" || \
  fail 'Android 16 audio configuration adds properties to the generic system partition'
# Android 16 uses the nonsecure implementation and its module-owned fragments.
grep -Fxq 'PRODUCT_PACKAGES += android.hardware.security.keymint-service.nonsecure' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 product omits its software KeyMint service'
! grep -Fxq 'PRODUCT_PACKAGES += android.hardware.security.keymint-service' \
  "$work/vendor/royd/version.mk" || fail 'Android 16 product selects two KeyMint implementations'
python3 - "$work/device/royd/$manifest_rel" <<'PY'
import sys
import xml.etree.ElementTree as ET

root = ET.parse(sys.argv[1]).getroot()
assert root.tag == "manifest" and root.get("type") == "device"
assert root.get("target-level") == "202504"
assert [
    (hal.get("format"), hal.findtext("name"), hal.findtext("version"), hal.findtext("fqname"))
    for hal in root
] == [
    ("aidl", "android.hardware.graphics.allocator", "2", "IAllocator/default"),
    ("native", "mapper", None, "@5.0/royd"),
    ("aidl", "android.hardware.graphics.composer3", "4", "IComposer/default"),
]
PY

ROYD_ANDROID_VERSION=16 ROYD_HAL_PROFILE=headless "$script_dir/install-royd.sh" "$work" standard >/dev/null
if grep -Eq '^PRODUCT_VENDOR_PROPERTIES \+= debug\.stagefright\.c2(inputsurface|-poolmask)=' \
    "$work/vendor/royd/version.mk"; then
  fail 'Android 16 headless unexpectedly selects graphical Codec2 settings'
fi

printf '%s\n' 'Android VINTF foundation contract test passed'
