#!/usr/bin/env bash
# Called by both Codemagic workflows from the project root.
set -euo pipefail
fail() { echo "ERROR: $*" >&2; exit 1; }
valid_number() { [[ "$1" =~ ^(0|[1-9][0-9]{0,9})$ ]]; }

platform=${1:?expected ios or android}
manual=${2:--1}
if [[ "$manual" != -1 ]] && ! valid_number "$manual"; then
  fail "Enter the highest build already used as a whole number, or -1 for automatic lookup."
fi

# The number after + also covers release builds made outside Codemagic.
project=$(sed -nE 's/^version:[[:space:]]+[^+[:space:]]+[+]([0-9]+)[[:space:]]*$/\1/p' pubspec.yaml)
valid_number "$project" || fail "Check the version and build number in pubspec.yaml."

latest=""
case "$platform" in
  android)
    if [[ -n "${GOOGLE_PLAY_SERVICE_ACCOUNT_CREDENTIALS:-}" ]]; then
      latest=$(google-play get-latest-build-number --package-name "$PACKAGE_NAME" \
        --include-uploaded-builds --log-stream stderr) || latest=""
    fi
    ;;
  ios)
    if [[ -n "${APP_STORE_APPLE_ID:-}" ]]; then
      latest=$(app-store-connect get-latest-testflight-build-number "$APP_STORE_APPLE_ID" \
        --all-versions --log-stream stderr) || latest=""
    fi
    ;;
  *) fail "Expected ios or android." ;;
esac

# A workflow counter cannot tell us what has already reached the store.
if ! valid_number "$latest" || [[ "$latest" == 0 ]]; then
  if [[ "$manual" == -1 || ( "$manual" == 0 && "$platform" == android ) ]]; then
    fail "Could not verify the latest $platform build. Check the store and enter its highest build in latestBuild."
  fi
  echo "Using the manually checked $platform build."
  latest=$manual
fi
if (( manual > latest )); then latest=$manual; fi
if (( project > latest )); then latest=$project; fi
next=$((latest + 1))
echo "Using $platform build number $next"
echo "PEBBLE_BUILD_NUMBER=$next" >> "${CM_ENV:?missing Codemagic environment file}"
