#!/usr/bin/env bash
# Run from the repository root. Shell functions stand in for both store CLIs.
set -euo pipefail
unset GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS APP_STORE_APPLE_ID
PACKAGE_NAME=com.vix.pebble_routines
project=$(awk -F'+' '/^version:/ {print $2 + 0}' pubspec.yaml)
high=$((project + 10))

google-play() {
  [[ "$*" == "get-latest-build-number --package-name $PACKAGE_NAME --include-uploaded-builds --log-stream stderr" ]] || return 1
  printf '%s\n' "$response"
  return "$code"
}
app-store-connect() {
  [[ "$*" == "get-latest-testflight-build-number 123 --all-versions --log-stream stderr" ]] || return 1
  printf '%s\n' "$response"
  return "$code"
}

check() {
  local platform=$1 manual=$2 response=$3 code=$4 expected=$5 log actual
  # Capture the environment assignment in a subshell, never a real build file.
  if log=$(CM_ENV=/dev/stdout source tool/release_build_number.sh "$platform" "$manual" 2>&1); then
    actual=$(printf '%s\n' "$log" | sed -n 's/^PEBBLE_BUILD_NUMBER=//p')
  else
    actual=fail
    [[ "$log" != *PEBBLE_BUILD_NUMBER=* ]] || exit 1
  fi
  if [[ "$actual" != "$expected" ]]; then
    echo "Failed $platform manual=$manual store=$response exit=$code expected=$expected" >&2
    echo "$log" >&2
    exit 1
  fi
}

# No store connection. Only the first iOS build can start from zero.
check android -1 '' 0 fail
check android 0 '' 0 fail
check android 1 '' 0 "$((project + 1))"
check ios 0 '' 0 "$((project + 1))"
check ios "$high" '' 0 "$((high + 1))"

# A failed command may still print a number. Ignore its output.
GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS=fake
APP_STORE_APPLE_ID=123
check android -1 "$high" 0 "$((high + 1))"
check ios 1 "$high" 0 "$((high + 1))"
check android "$high" 1 0 "$((high + 1))"
check android -1 "$high" 1 fail
check ios -1 'no builds' 0 fail
check ios -1 0 0 fail
check android "$high" '' 1 "$((high + 1))"
check ios 5.5 "$high" 0 fail
echo 'Build number checks passed.'
