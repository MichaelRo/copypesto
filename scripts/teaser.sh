#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Retakes the website film's frames from this build (the shelf on the plain backdrop, light and dark), draws the film's
# pictures with the app's own drawing code, imports both into the website checkout and, unless --frames-only, renders,
# mixes and finishes both films there. Run by `make teaser` and `make teaser-frames`; docs/teaser.md is the guide.
#   scripts/teaser.sh [--website DIR] [--music FILE] [--frames-only]
set -euo pipefail
source "$(dirname "$0")/lib-lock.sh"
take_locks heavy screen -- "$@"
cd "$(dirname "$0")/.."

export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
website="${PESTO_WEBSITE:-}"
music="${PESTO_TEASER_MUSIC:-}"
frames_only=0
while [ $# -gt 0 ]; do
  case "$1" in
    --website) [ $# -ge 2 ] || { echo "teaser.sh: --website requires a path" >&2; exit 2; }; website="$2"; shift 2 ;;
    --music) [ $# -ge 2 ] || { echo "teaser.sh: --music requires a file" >&2; exit 2; }; music="$2"; shift 2 ;;
    --frames-only) frames_only=1; shift ;;
    *) echo "teaser.sh: unknown option $1" >&2; exit 2 ;;
  esac
done
if [ -z "$website" ]; then
  for candidate in ../copypesto-website "$HOME/Projects/copypesto-website"; do
    [ -d "$candidate/video/teaser" ] && website="$candidate" && break
  done
fi
[ -d "$website/video/teaser" ] || { echo "teaser.sh: the website checkout is not found. Pass --website DIR or set PESTO_WEBSITE." >&2; exit 2; }
if [ "$frames_only" = 0 ] && [ -z "$music" ]; then
  music="$website/video/audio-in/morning_in_the_piazza.mp4"
fi
if [ "$frames_only" = 0 ] && [ ! -f "$music" ]; then
  echo "teaser.sh: the film needs the music track (--music FILE, PESTO_TEASER_MUSIC, or $music), or use --frames-only." >&2
  exit 2
fi
if pgrep -x Pesto >/dev/null; then
  echo "teaser.sh: Pesto is running. Quit it and run this again." >&2
  exit 2
fi

raw=".build/teaser/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$raw"
TEST_SIGN_ARGS=()
if [ -n "${CI:-}" ] || ! security find-identity -v -p codesigning 2>/dev/null | grep -q "Apple Development"; then
  TEST_SIGN_ARGS=(CODE_SIGN_IDENTITY=- CODE_SIGNING_ALLOWED=YES CODE_SIGNING_REQUIRED=YES CODE_SIGN_STYLE=Manual DEVELOPMENT_TEAM=)
fi
for mode in light dark; do
  echo "taking the $mode frames..."
  result="$raw/$mode.xcresult"
  if [ "$mode" = dark ]; then export TEST_RUNNER_PESTO_TEASER_MODE=dark; else unset TEST_RUNNER_PESTO_TEASER_MODE; fi
  # The first launch after a build can miss the app's 90 s seeding wait (2026-11-13); the frames are one story from a
  # clean launch, so a second attempt starts over, and a second failure is real.
  for attempt in 1 2; do
    rm -rf "$result"
    if xcodebuild -project Pesto.xcodeproj -scheme Pesto -configuration Debug -destination 'platform=macOS' \
      -derivedDataPath .build/xcode \
      ${TEST_SIGN_ARGS[@]+"${TEST_SIGN_ARGS[@]}"} \
      -only-testing:PestoUITests/TeaserFramesTests -resultBundlePath "$result" test >"$raw/$mode.log" 2>&1; then
      break
    fi
    if [ "$attempt" = 2 ]; then
      echo "teaser.sh: the $mode frames failed twice, see $raw/$mode.log" >&2
      exit 1
    fi
    echo "teaser.sh: the $mode frames failed once, taking them again (log: $raw/$mode.log)" >&2
    mv "$raw/$mode.log" "$raw/$mode-attempt1.log"
  done
  rm -rf "$website/video/teaser/public/frames/$mode"
  python3 "$website/video/teaser/scripts/import_frames.py" "$result" "$mode"
done

echo "copying the menu bar icons..."
cp Sources/Resources/Assets.xcassets/MenuBarIcon.imageset/menubar@2x.png "$website/video/teaser/public/brand/menubar.png"
cp Sources/Resources/Assets.xcassets/MenuBarIconHidden.imageset/MenuBarIconHidden@2x.png "$website/video/teaser/public/brand/menubar-hidden.png"

ffmpeg -v error -y -i Sources/Resources/Assets.xcassets/AppIconBasil.imageset/AppIconBasil.png -vf scale=256:256 "$website/video/teaser/public/brand/app-icon.png"

echo "drawing the film's pictures..."
"$website/video/teaser/scripts/render_art.sh" "$PWD"

commit="$(git rev-parse --short HEAD)$(git diff --quiet HEAD -- Sources Tests || echo '+uncommitted')"
printf '%s\n' "$commit" >"$website/video/teaser/FRAMES-SOURCE"
echo "frames and pictures are in $website/video/teaser (app commit $commit)."

if [ "$frames_only" = 1 ]; then
  echo "Next: (cd $website/video/teaser && npm run film) renders the films."
  exit 0
fi
(cd "$website/video/teaser" && ./scripts/make_film.sh --music "$music")
echo "Done. In $website run: npm run build && npm run poster && npm run og && npm run build && npx vitest run, then look at both films and posters."
