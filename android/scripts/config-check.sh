#!/usr/bin/env bash
set -e

script_dir=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
# shellcheck disable=SC1091
. "$script_dir/common.sh"
set +u

src=$(source_dir)
profile=${ROYD_ANDROID_PROFILE:-standard}
profile=$($script_dir/profile.sh "$profile")
[ -d "$src/build" ] || fail "Android source tree not found at $src; run android/scripts/sync.sh first"

read_android16_build_vars() {
  local contract=$1 name quoted output
  local vars=(TARGET_PRODUCT TARGET_DEVICE TARGET_ARCH PLATFORM_SECURITY_PATCH VENDOR_SECURITY_PATCH)
  while IFS='=' read -r name _; do
    case "$name" in ''|'#'*) continue ;; esac
    vars+=("$name")
  done <<< "$contract"

  output=$(build/soong/soong_ui.bash --dumpvars-mode --vars="${vars[*]}") || return
  while IFS='=' read -r name quoted; do
    if [[ ! "$name" =~ ^[A-Z_][A-Z0-9_]*$ || "$quoted" != \'*\' ||
          ${resolved_vars[$name]+present} ]]; then
      printf 'error: invalid AOSP build variable output: %s\n' "$name" >&2
      return 1
    fi
    resolved_vars[$name]=${quoted:1:-1}
  done <<< "$output"

  for name in "${vars[@]}"; do
    if [[ ! ${resolved_vars[$name]+present} ]]; then
      printf 'error: AOSP did not return %s\n' "$name" >&2
      return 1
    fi
  done
}

resolved_build_var() {
  if [ "$ANDROID_VERSION" = 16 ]; then
    printf '%s\n' "${resolved_vars[$1]}"
  else
    get_build_var "$1"
  fi
}

check_product() {
  arch=$1
  case "$arch" in
    x86_64)
      product=$ANDROID_PRODUCT_X86_64
      expected_arch=x86_64
      ;;
    arm64)
      product=$ANDROID_PRODUCT_ARM64
      expected_arch=arm64
      ;;
    *)
      fail "unsupported architecture: $arch"
      ;;
  esac

  ROYD_GRAPHICS_ARCH="$arch" "$script_dir/install-royd.sh" "$src" "$profile"
  lunch_target=$("$script_dir/lunch-target.sh" "$arch")
  printf 'Checking resolved AOSP configuration for %s\n' "$lunch_target"

  (
    cd "$src"
    # shellcheck disable=SC1091
    . build/envsetup.sh >/dev/null
    lunch "$lunch_target" >/dev/null

    contract=$("$script_dir/contract-lines.sh")
    declare -A resolved_vars=()
    if [ "$ANDROID_VERSION" = 16 ]; then
      read_android16_build_vars "$contract"
    fi

    actual_product=$(resolved_build_var TARGET_PRODUCT)
    actual_device=$(resolved_build_var TARGET_DEVICE)
    actual_arch=$(resolved_build_var TARGET_ARCH)

    [ "$actual_product" = "$product" ] || {
      printf 'error: TARGET_PRODUCT=%s, expected %s\n' "$actual_product" "$product" >&2
      exit 1
    }
    [ "$actual_device" = "$product" ] || {
      printf 'error: TARGET_DEVICE=%s, expected %s\n' "$actual_device" "$product" >&2
      exit 1
    }
    [ "$actual_arch" = "$expected_arch" ] || {
      printf 'error: TARGET_ARCH=%s, expected %s\n' "$actual_arch" "$expected_arch" >&2
      exit 1
    }

    while IFS='=' read -r name expected; do
      case "$name" in
        ''|'#'*) continue ;;
      esac
      actual=$(resolved_build_var "$name")
      [ "$actual" = "$expected" ] || {
        printf 'error: %s=%s, expected %s for %s\n' "$name" "$actual" "$expected" "$lunch_target" >&2
        exit 1
      }
      printf '  %s=%s\n' "$name" "$actual"
    done <<< "$contract"

    if [ "$ANDROID_VERSION" = 16 ]; then
      platform_patch=$(resolved_build_var PLATFORM_SECURITY_PATCH)
      vendor_patch=$(resolved_build_var VENDOR_SECURITY_PATCH)
      if [[ ! "$platform_patch" =~ ^[0-9]{4}-[0-9]{2}-[0-9]{2}$ || "$vendor_patch" != "$platform_patch" ]]; then
        printf 'error: Android 16 vendor security patch differs from the resolved platform patch\n' >&2
        exit 1
      fi
      printf '  VENDOR_SECURITY_PATCH=%s\n' "$vendor_patch"
    fi

    printf '  TARGET_PRODUCT=%s\n' "$actual_product"
    printf '  TARGET_DEVICE=%s\n' "$actual_device"
    printf '  TARGET_ARCH=%s\n' "$actual_arch"
  )
}

if [ "$#" -eq 0 ]; then
  check_product x86_64
  check_product arm64
else
  for arch in "$@"; do
    check_product "$arch"
  done
fi

printf '%s\n' 'Android build contract checks passed'
