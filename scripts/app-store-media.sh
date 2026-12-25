#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# Carries the finished App Store pictures and preview videos from the Mac that made them to the iOS App Store workflow,
# which holds the App Store Connect key. They travel in a draft GitHub release: only people who can write to the
# repository see it, and git does not grow with every retake.
#   scripts/app-store-media.sh send    on the Mac, after video/pictures/make.sh in the website repo
#   scripts/app-store-media.sh fetch   in the workflow; needs GH_TOKEN with contents: write to see a draft
set -euo pipefail
cd "$(dirname "$0")/.."
tag="app-store-media"
name="app-store-media.tar"
store=".build/app-store"
box="$store/media"

check() {
    node scripts/upload-app-store-screenshots.mjs --dry-run
    node scripts/upload-app-store-previews.mjs --dry-run
    node scripts/upload-app-store-motion.mjs --dry-run
}

case "${1:-}" in
    send)
        check
        draft="$(gh release view "$tag" --json isDraft --jq .isDraft 2>/dev/null || echo none)"
        if [[ "$draft" == false ]]; then
            echo "The release $tag is public. Make it a draft again, or delete it, before sending the pictures." >&2
            exit 1
        fi
        rm -rf "$box" && mkdir -p "$box"
        COPYFILE_DISABLE=1 tar -cf "$box/$name" -C "$store" framed previews motion
        (cd "$box" && shasum -a 256 "$name" >"$name.sha256")
        if [[ "$draft" == none ]]; then
            gh release create "$tag" --draft --title "App Store pictures and previews" \
                --notes "Not a version of Pesto. The iOS App Store workflow reads these files. Keep it a draft."
        fi
        gh release upload "$tag" "$box/$name" "$box/$name.sha256" --clobber
        ;;
    fetch)
        rm -rf "$box" "$store/framed" "$store/previews" "$store/motion" && mkdir -p "$box"
        gh release download "$tag" --pattern "$name*" --dir "$box"
        (cd "$box" && shasum -a 256 -c "$name.sha256")
        tar -xf "$box/$name" -C "$store"
        check
        ;;
    *)
        echo "usage: scripts/app-store-media.sh <send|fetch>" >&2
        exit 2
        ;;
esac
