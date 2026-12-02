#!/bin/sh
set -eu

container=${1:?usage: android15-java-command.sh CONTAINER content|uiautomator [ARG ...]}
command=${2:?usage: android15-java-command.sh CONTAINER content|uiautomator [ARG ...]}
shift 2

case "$command" in
  content|uiautomator) ;;
  *) printf 'error: unsupported Android Java command: %s\n' "$command" >&2; exit 64 ;;
esac

exec docker exec --user 0:0 "$container" sh -ec '
  [ "$(getprop ro.build.version.sdk)" = 35 ]
  [ "$(id -u)" = 0 ]
  classpath=/data/system/environ/classpath
  [ -r "$classpath" ]
  BOOTCLASSPATH=$(sed -n "s/^export BOOTCLASSPATH //p" "$classpath")
  DEX2OATBOOTCLASSPATH=$(sed -n "s/^export DEX2OATBOOTCLASSPATH //p" "$classpath")
  [ -n "$BOOTCLASSPATH" ] && [ -n "$DEX2OATBOOTCLASSPATH" ]
  export BOOTCLASSPATH DEX2OATBOOTCLASSPATH
  export ANDROID_DATA=/data ANDROID_ROOT=/system ANDROID_STORAGE=/storage
  export EXTERNAL_STORAGE=/sdcard
  export ANDROID_ART_ROOT=/apex/com.android.art
  export ANDROID_I18N_ROOT=/apex/com.android.i18n
  export ANDROID_TZDATA_ROOT=/apex/com.android.tzdata
  export USER_ID=0 ROYD_CONTAINER=1
  command=$1
  shift
  exec "/system/bin/$command" "$@"
' sh "$command" "$@"
