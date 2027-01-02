#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# End-to-end live sync relay across real Mac, iPhone, and iPad builds sharing one folder and Recovery Key:
#   1. Mac creates sync vault + Recovery Key and pushes a clip
#   2. iPhone joins via Recovery Key, verifies Mac clip, and pushes an iPhone clip
#   3. iPad joins via Recovery Key, verifies Mac + iPhone clips, and pushes an iPad clip
#   4. A fresh empty Mac peer joins via Recovery Key and verifies iPhone + iPad clips
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
XPLAT_DIR="$(mktemp -d /tmp/pesto-xplat-sync-XXXXXX)"
SYNC_FOLDER="$XPLAT_DIR/Sync"
mkdir -p "$SYNC_FOLDER"
trap 'rm -rf "$XPLAT_DIR"' EXIT

RUN_ID="$$"
MAC_MARKER="Mac-XPlat-${RUN_ID}"
PHONE_MARKER="iPhone-XPlat-${RUN_ID}"
PAD_MARKER="iPad-XPlat-${RUN_ID}"

TEST_SIGN_ARGS=()
if [[ -n "${CI:-}" ]] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi

make generate >/dev/null

echo "==> [1/4] Mac publishes sync vault & marker clip ($SYNC_FOLDER)"
TEST_RUNNER_PESTO_XPLAT_SYNC_FOLDER="$SYNC_FOLDER" \
TEST_RUNNER_PESTO_XPLAT_MAC_MARKER="$MAC_MARKER" \
xcodebuild test \
  -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/xcode \
  ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
  -only-testing:PestoUITests/CrossPlatformSyncUITests/test_whenMacPublishesCrossPlatformSync_thenWritesVaultKeyAndMarkerClip \
  | tee "$XPLAT_DIR/hop1.log"

RECOVERY_KEY="$(grep -m1 '^XPLAT_RECOVERY_KEY=' "$XPLAT_DIR/hop1.log" | sed 's/^XPLAT_RECOVERY_KEY=//' | tr -d '\r\n')"
if [[ -z "$RECOVERY_KEY" ]]; then
  echo "error: failed to capture XPLAT_RECOVERY_KEY from hop 1" >&2
  exit 1
fi
if ! find "$SYNC_FOLDER" -name '*.pestolog' -print -quit | grep -q .; then
  echo "error: no .pestolog segment found in $SYNC_FOLDER after hop 1" >&2
  exit 1
fi

echo "==> [2/4] iPhone joins, verifies Mac clip ($MAC_MARKER), and pushes iPhone clip ($PHONE_MARKER)"
TEST_RUNNER_PESTO_XPLAT_SYNC_FOLDER="$SYNC_FOLDER" \
TEST_RUNNER_PESTO_XPLAT_RECOVERY_KEY="$RECOVERY_KEY" \
TEST_RUNNER_PESTO_XPLAT_MAC_MARKER="$MAC_MARKER" \
TEST_RUNNER_PESTO_XPLAT_OWN_MARKER="$PHONE_MARKER" \
xcodebuild test \
  -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPhone 17' -derivedDataPath .build/xcode \
  -only-testing:PestoMobileUITests/CrossPlatformSyncUITests/test_whenMobileJoinsCrossPlatformSync_thenPullsPriorPeersAndPushesOwnClip

echo "==> [3/4] iPad joins, verifies Mac + iPhone clips, and pushes iPad clip ($PAD_MARKER)"
TEST_RUNNER_PESTO_XPLAT_SYNC_FOLDER="$SYNC_FOLDER" \
TEST_RUNNER_PESTO_XPLAT_RECOVERY_KEY="$RECOVERY_KEY" \
TEST_RUNNER_PESTO_XPLAT_MAC_MARKER="$MAC_MARKER" \
TEST_RUNNER_PESTO_XPLAT_PHONE_MARKER="$PHONE_MARKER" \
TEST_RUNNER_PESTO_XPLAT_OWN_MARKER="$PAD_MARKER" \
xcodebuild test-without-building \
  -project Pesto.xcodeproj -scheme PestoMobile -configuration Debug \
  -destination 'platform=iOS Simulator,name=iPad Air 11-inch (M4)' -derivedDataPath .build/xcode \
  -only-testing:PestoMobileUITests/CrossPlatformSyncUITests/test_whenMobileJoinsCrossPlatformSync_thenPullsPriorPeersAndPushesOwnClip

echo "==> [4/4] Mac joins fresh peer and verifies iPhone + iPad clips"
TEST_RUNNER_PESTO_XPLAT_SYNC_FOLDER="$SYNC_FOLDER" \
TEST_RUNNER_PESTO_XPLAT_RECOVERY_KEY="$RECOVERY_KEY" \
TEST_RUNNER_PESTO_XPLAT_PHONE_MARKER="$PHONE_MARKER" \
TEST_RUNNER_PESTO_XPLAT_PAD_MARKER="$PAD_MARKER" \
xcodebuild test-without-building \
  -project Pesto.xcodeproj -scheme Pesto -configuration Debug \
  -destination 'platform=macOS' -derivedDataPath .build/xcode \
  ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
  -only-testing:PestoUITests/CrossPlatformSyncUITests/test_whenMacJoinsCrossPlatformSync_thenPullsPhoneAndPadClips

echo "PASS: Cross-platform live sync relay verified (Mac -> iPhone -> iPad -> Mac)"
