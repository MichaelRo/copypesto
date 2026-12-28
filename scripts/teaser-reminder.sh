#!/usr/bin/env bash
# SPDX-License-Identifier: MIT
# A reminder, never a failure: lists changes since the website film was last recorded that show up in it.
# Called by .githooks/pre-push. It needs the website checkout (PESTO_WEBSITE, ../copypesto-website or ~/Projects/copypesto-website).
set -u
cd "$(dirname "$0")/.."
website="${PESTO_WEBSITE:-}"
if [ -z "$website" ]; then
  for candidate in ../copypesto-website "$HOME/Projects/copypesto-website"; do
    if [ -f "$candidate/video/film/capture/pesto-capture.base" ] || [ -f "$candidate/video/teaser/FRAMES-SOURCE" ]; then
      website="$candidate"
      break
    fi
  done
fi
stamp=""
if [ -n "$website" ] && [ -f "$website/video/film/capture/pesto-capture.base" ]; then
  stamp="$website/video/film/capture/pesto-capture.base"
elif [ -n "$website" ] && [ -f "$website/video/teaser/FRAMES-SOURCE" ]; then
  stamp="$website/video/teaser/FRAMES-SOURCE"
fi
[ -n "$stamp" ] || exit 0
since="$(sed 's/+uncommitted//' "$stamp" | head -1)"
git cat-file -e "$since^{commit}" 2>/dev/null || exit 0
changed="$(git diff --name-only "$since"..HEAD -- Sources/Features/Grid Sources/Features/Overlay Sources/Shared Sources/Mobile Sources/MobileKeyboard Sources/Widget \
  Sources/Core/Seeding/MarketingSeed.swift Sources/Core/Seeding/LunchRushSeed.swift Sources/Core/Runtime/ShowcaseArt | head -12)"
[ -n "$changed" ] || exit 0
printf '\033[33m%s\033[0m\n' "[pre-push] These files show up in the website film and media (last recorded at $since):"
printf '  %s\n' $changed
printf '\033[33m%s\033[0m\n' "[pre-push] If the shelf, a card, mobile or the glass looks different, remake media via docs/remaking-media.md (video/pictures/make.sh & video/film/make-film.sh)."
exit 0
