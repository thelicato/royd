#!/bin/sh
set -eu

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# shellcheck disable=SC1091
. "$script_dir/common.sh"

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT INT TERM
mkdir -p "$tmp/build/soong" "$tmp/system/core/libcutils"
printf '%s\n' 'mock ashmem backend' > "$tmp/system/core/libcutils/ashmem-dev.c"

cat > "$tmp/build/envsetup.sh" <<'MOCK'
lunch() {
  case "$1" in
    royd_x86_64-bp1a-userdebug|royd_x86_64-bp4a-userdebug|royd_x86_64-cp2a-userdebug|royd_x86_64-userdebug)
      MOCK_PRODUCT=royd_x86_64
      MOCK_ARCH=x86_64
      ;;
    royd_arm64-bp1a-userdebug|royd_arm64-bp4a-userdebug|royd_arm64-cp2a-userdebug|royd_arm64-userdebug)
      MOCK_PRODUCT=royd_arm64
      MOCK_ARCH=arm64
      ;;
    *)
      return 1
      ;;
  esac
  export MOCK_PRODUCT MOCK_ARCH
}

get_build_var() {
  case "$1" in
    TARGET_PRODUCT|TARGET_DEVICE) printf '%s\n' "$MOCK_PRODUCT" ;;
    TARGET_ARCH) printf '%s\n' "$MOCK_ARCH" ;;
    TARGET_NO_BOOTLOADER|TARGET_NO_KERNEL) printf '%s\n' true ;;
    PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS) printf '%s\n' false ;;
    BOARD_SYSTEMIMAGE_FILE_SYSTEM_TYPE|BOARD_VENDORIMAGE_FILE_SYSTEM_TYPE|BOARD_SYSTEM_EXTIMAGE_FILE_SYSTEM_TYPE|BOARD_PRODUCTIMAGE_FILE_SYSTEM_TYPE) printf '%s\n' ext4 ;;
    TARGET_COPY_OUT_VENDOR) printf '%s\n' vendor ;;
    TARGET_COPY_OUT_SYSTEM_EXT) printf '%s\n' system_ext ;;
    TARGET_COPY_OUT_PRODUCT) printf '%s\n' product ;;
    PLATFORM_SECURITY_PATCH) printf '%s\n' "${MOCK_PLATFORM_PATCH-2025-12-05}" ;;
    VENDOR_SECURITY_PATCH) printf '%s\n' "${MOCK_VENDOR_PATCH-2025-12-05}" ;;
    *) return 1 ;;
  esac
}
MOCK

cat > "$tmp/build/soong/soong_ui.bash" <<'MOCK'
#!/bin/sh
set -eu
[ "$#" -eq 2 ]
[ "$1" = --dumpvars-mode ]
case "$2" in --vars=*) ;; *) exit 2 ;; esac
printf '%s\n' "$MOCK_PRODUCT" >> "$MOCK_DUMPVARS_LOG"
. build/envsetup.sh
for name in ${2#--vars=}; do
  [ "$name" != "${MOCK_OMIT-}" ] || continue
  value=$(get_build_var "$name")
  printf "%s='%s'\n" "$name" "$value"
done
[ "${MOCK_DUPLICATE-0}" != 1 ] || printf '%s\n' "TARGET_PRODUCT='royd_x86_64'"
MOCK
chmod +x "$tmp/build/soong/soong_ui.bash"
export MOCK_DUMPVARS_LOG="$tmp/dumpvars.log"

for version in 8.0 8.1 9 10 11 12 13 14 15 16 17; do
  output=$(ROYD_ANDROID_VERSION="$version" ROYD_ANDROID_SRC="$tmp" "$script_dir/config-check.sh")
  printf '%s\n' "$output" | grep -Fq 'Android build contract checks passed'
done

[ "$(wc -l < "$MOCK_DUMPVARS_LOG")" -eq 2 ]
grep -Fxq royd_x86_64 "$MOCK_DUMPVARS_LOG"
grep -Fxq royd_arm64 "$MOCK_DUMPVARS_LOG"

for setting in 'MOCK_OMIT=TARGET_COPY_OUT_VENDOR' 'MOCK_DUPLICATE=1'; do
  if env "$setting" ROYD_ANDROID_VERSION=16 ROYD_ANDROID_SRC="$tmp" \
      "$script_dir/config-check.sh" x86_64 >"$tmp/dumpvars-failure.log" 2>&1; then
    printf 'error: config check accepted incomplete or duplicate AOSP output for %s\n' "$setting" >&2
    exit 1
  fi
done

for vendor_patch in '' 2025-11-05; do
  if ROYD_ANDROID_VERSION=16 ROYD_ANDROID_SRC="$tmp" MOCK_VENDOR_PATCH="$vendor_patch" \
      "$script_dir/config-check.sh" >"$tmp/vendor-patch.log" 2>&1; then
    printf '%s\n' 'error: config check accepted an absent or mismatched Android 16 vendor patch level' >&2
    exit 1
  fi
  grep -Fq 'Android 16 vendor security patch differs from the resolved platform patch' "$tmp/vendor-patch.log"
done

# Prove that Android 15 rejects the kernel OTA metadata setting that AOSP
# otherwise defaults to true for modern shipping API levels.
python3 - "$tmp/build/envsetup.sh" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace(
    "PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS) printf '%s\\n' false ;;",
    "PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS) printf '%s\\n' true ;;",
)
p.write_text(s)
PY
if ROYD_ANDROID_VERSION=15 ROYD_ANDROID_SRC="$tmp" "$script_dir/config-check.sh" >/dev/null 2>&1; then
  printf '%s\n' 'error: config check accepted kernel OTA VINTF enforcement for the kernel-less product' >&2
  exit 1
fi
python3 - "$tmp/build/envsetup.sh" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace(
    "PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS) printf '%s\\n' true ;;",
    "PRODUCT_OTA_ENFORCE_VINTF_KERNEL_REQUIREMENTS) printf '%s\\n' false ;;",
)
p.write_text(s)
PY

# Prove that a resolved AOSP value which violates the contract is rejected.
python3 - "$tmp/build/envsetup.sh" <<'PY'
from pathlib import Path
import sys
p = Path(sys.argv[1])
s = p.read_text().replace('TARGET_COPY_OUT_PRODUCT) printf \'%s\\n\' product ;;', 'TARGET_COPY_OUT_PRODUCT) printf \'%s\\n\' system/product ;;')
p.write_text(s)
PY
if ROYD_ANDROID_VERSION=15 ROYD_ANDROID_SRC="$tmp" "$script_dir/config-check.sh" >/dev/null 2>&1; then
  printf '%s\n' 'error: config check accepted a broken product copy-out path' >&2
  exit 1
fi

printf '%s\n' 'Android resolved build contract test passed for versions 8.0 through 17'
