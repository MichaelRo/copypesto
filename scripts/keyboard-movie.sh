#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
set -euo pipefail
cd "$(dirname "$0")/.."
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
for tool in xcodegen ffmpeg ffprobe; do command -v "$tool" >/dev/null; done
mkdir -p .build/motion
take="$(mktemp -d "$PWD/.build/motion/keyboard.XXXXXXXX")"
echo "$take"
device=""
runner=""
recording=""
cleanup() {
    if [[ -n "$recording" ]]; then kill -INT "$recording" 2>/dev/null || true; fi
    if [[ -n "$runner" ]]; then kill "$runner" 2>/dev/null || true; fi
    if [[ -n "$device" ]]; then
        xcrun simctl shutdown "$device" || true
        xcrun simctl delete "$device"
    fi
}
trap cleanup EXIT
case "${1:-iphone}" in
    iphone) type=iPhone-18-Pro-Max; width=880 ;;
    ipad) type=iPad-Pro-13-inch-M5-12GB; width=1080 ;;
    *) exit 2 ;;
esac
make generate >"$take/generate.log"
name="Pesto Keyboard Preview $(uuidgen)"
device=$(xcrun simctl create "$name" "com.apple.CoreSimulator.SimDeviceType.$type" com.apple.CoreSimulator.SimRuntime.iOS-27-2)
xcrun simctl boot "$device"
xcrun simctl bootstatus "$device" -b >"$take/boot.log"
xcrun simctl status_bar "$device" override --time 9:41 --batteryLevel 100 --batteryState charged
# A standalone simulator app exercises the real extension with no ability to send a message.
mkdir -p "$take/Draft.app"
cat >"$take/Draft.swift" <<'SWIFT'
// SPDX-License-Identifier: MIT
import SwiftUI

@main
struct Draft: App {
    var body: some Scene {
        WindowGroup {
            MessageView()
        }
    }
}

struct MessageView: View {
    @State private var text = ""
    @FocusState private var editing: Bool

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading) {
                Text("To:    Taylor").foregroundStyle(.secondary)
                Divider()
                Text("Tomorrow’s flight").font(.title2.bold())
                Divider()
                TextEditor(text: $text)
                    .focused($editing)
                    .onAppear { editing = true }
            }
            .padding()
            .navigationTitle("New Message")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}
SWIFT
cat >"$take/Draft.app/Info.plist" <<'PLIST'
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>net.copypesto.demo.draft</string>
<key>CFBundleName</key><string>Draft</string>
<key>CFBundleExecutable</key><string>Draft</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleVersion</key><string>1</string>
<key>UILaunchScreen</key><dict/>
<key>UIDeviceFamily</key><array><integer>1</integer><integer>2</integer></array>
</dict></plist>
PLIST
xcrun --sdk iphonesimulator swiftc -target "$(uname -m)-apple-ios18.0-simulator" -parse-as-library "$take/Draft.swift" -o "$take/Draft.app/Draft"
codesign -s - --force "$take/Draft.app"
xcrun simctl install "$device" "$take/Draft.app"

for appearance in light dark; do
    xcrun simctl ui "$device" appearance "$appearance"
    log="$take/$appearance.log"
    TEST_RUNNER_PESTO_MOVIE_SIM="$device" TEST_RUNNER_PESTO_MOVIE_NAME="$name" \
        xcodebuild -project Pesto.xcodeproj -scheme PestoMobile \
        -configuration Debug -derivedDataPath .build/xcode-ios-app -jobs 3 -destination "platform=iOS Simulator,id=$device" \
        -only-testing:PestoMobileUITests/KeyboardMovieUITests \
        -parallel-testing-enabled NO test >"$log" 2>&1 &
    runner=$!
    until grep -q 'Keyboard movie ready' "$log"; do
        if ! kill -0 "$runner" 2>/dev/null || ((SECONDS>600)); then tail -15 "$log"; exit 1; fi
        sleep 0.1
    done
    xcrun simctl io "$device" recordVideo --codec=h264 --mask=ignored "$take/$appearance.mov" >"$take/$appearance.video.log" 2>&1 &
    recording=$!
    sleep 6
    kill -INT "$recording"
    wait "$recording" || true
    recording=""
    wait "$runner"
    runner=""
    grep -q "KeyboardMovieUITests.* passed (" "$log"
    ffprobe -v error -select_streams v:0 -show_entries stream=duration -of csv=p=0 "$take/$appearance.mov" |
        awk '$1 >= 5 { ok=1 } END { exit !ok }'
    ffmpeg -v error -i "$take/$appearance.mov" -vf "fps=60,scale=$width:-2:flags=lanczos" \
        -t 5 -c:v libx264 -pix_fmt yuv420p -crf 14 -an -movflags +faststart "$take/$appearance.mp4"
    frames=$(ffprobe -v error -select_streams v:0 -show_entries stream=nb_frames -of csv=p=0 "$take/$appearance.mp4")
    [[ "$frames" == 300 ]] || { echo "Incomplete recording ($frames frames)" >&2; exit 1; }
    echo "$take/$appearance.mp4"
done
