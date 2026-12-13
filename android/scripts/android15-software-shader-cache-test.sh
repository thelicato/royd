#!/bin/sh
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
software="$root/android/graphics/software.mk"

[ -f "$software" ] || { echo 'missing software graphics product fragment' >&2; exit 1; }
grep -F '$(call inherit-product, $(SRC_TARGET_DIR)/product/angle_default.mk)' "$software" >/dev/null
grep -F 'PRODUCT_VENDOR_PROPERTIES += ro.hardware.vulkan=pastel' "$software" >/dev/null

# Check the evaluated property lists for both ANGLE releases and legacy EGL.
for sdk in 34 35 36; do
  case "$sdk" in
    34) renderer=swiftshader; expected='|' ;;
    35) renderer=angle; expected='service.sf.prime_shader_cache=false|' ;;
    36) renderer=angle; expected='|service.sf.prime_shader_cache=false' ;;
  esac
  actual=$(make -s --no-print-directory -f - PLATFORM_SDK_VERSION="$sdk" ROYD_SOFTWARE_EGL="$renderer" <<EOF_MAKE
include $software
all:
	@printf '%s|%s\\n' '\$(PRODUCT_SYSTEM_PROPERTIES)' '\$(PRODUCT_PRODUCT_PROPERTIES)'
EOF_MAKE
  )
  if [ "$actual" != "$expected" ]; then
    printf 'SDK %s shader-cache properties: expected %s, got %s\n' "$sdk" "$expected" "$actual" >&2
    exit 1
  fi
done
! grep -Fq 'prime_shader_cache' "$root/android/graphics/host-gpu-generic.mk"
! grep -Fq 'prime_shader_cache' "$root/android/graphics/host-gpu-intel.mk"

printf '%s\n' 'Software shader-cache policy passed'
