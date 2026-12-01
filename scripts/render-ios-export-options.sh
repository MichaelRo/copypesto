#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Renders an App Store Connect ExportOptions.plist for `make upload-mobile`.
set -euo pipefail

team="${1:-}"
out="${2:-}"

if ! [[ "$team" =~ ^[A-Z0-9]{10}$ ]]; then
  echo "error: APPLE_TEAM_ID must be a 10-character alphanumeric team ID, got '$team'" >&2
  exit 1
fi
if [[ -z "$out" ]]; then
  echo "usage: $0 <team_id> <out_path>" >&2
  exit 1
fi

mkdir -p "$(dirname "$out")"
cat > "$out" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>destination</key>
	<string>upload</string>
	<key>manageAppVersionAndBuildNumber</key>
	<true/>
	<key>method</key>
	<string>app-store-connect</string>
	<key>signingStyle</key>
	<string>automatic</string>
	<key>teamID</key>
	<string>$team</string>
	<key>uploadSymbols</key>
	<true/>
</dict>
</plist>
PLIST
