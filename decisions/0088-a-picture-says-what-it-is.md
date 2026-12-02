# 0088. A picture says whether it is a screenshot, and whether it is transparent

Status: Accepted (owner, 2026-12-02, backlog: picture signals stored per clip); extends ADR 0080.

## Context
- ADR 0080 tells a screen capture by its source app alone. A screenshot pasted from Messages or Slack, AirDropped, or
  copied from Preview loses that, is treated as a photo, and a square one has its edges cropped.
- A transparent picture (a logo, an icon, a window captured with its shadow) shown whole stood on a blurred,
  darkened copy of itself, which shows through its clear parts as a muddy smear. The widget and keyboard thumbnails
  are JPEG, which has no alpha, so there the clear parts were black.
- ADR 0080 left both for later because they need a fact stored per clip.
- Measured on this Mac (macOS 27.3, 2026-12-02): every screenshot `screencapture` saved, full screen and region, and
  every one on the Desktop back to May, carries `{Exif}UserComment = "Screenshot"`. Each also declares an alpha
  channel while being opaque, so the declared channel says nothing. An AI-generated JPEG in Downloads carries
  `{TIFF}Make = "Ideogram AI"`, so a maker's name is not a camera. A 32-pixel sample of a full 3024 × 1964 Retina
  screenshot takes 36 ms (almost all of it the PNG decode), 1 to 7 ms for ordinary pictures.
- Not measured: an iPhone screenshot (Apple writes the same comment; a hand check), and which chat apps strip it.

## Decision
- **One sealed fact per picture, `ItemMetadata.pictureSignals`** (`PictureSignals`, Core/Model): a kind (screen
  capture, photo or none) and whether it is transparent. Never the camera's make or model, its place or anything else
  the file records. It is read from the stored bytes when the picture is copied (`PictureSignalReader`), as a third
  pass beside the 8 × 8 hash and the fingerprint (ADR 0077), so a copy waits for the slowest of three, not the sum.
  It is read again when a still becomes a GIF, and is never synced or backed up: sync and a restore copy the picture
  again and read it there. A kind a later version adds reads as none, so the rest of the metadata still opens.
- **Kind**: `UserComment` "Screenshot" is a screen capture; an exposure, aperture or lens is a photo; anything else is
  neither. A screen capture by its own mark is placed as one from a screenshot app (ADR 0080), wherever it came from.
  A photo is placed as today; the kind is stored so that later uses need no second reading.
- **Transparency**: a picture that declares alpha is drawn at 32 pixels or less, and it is transparent when at least
  2% of it is see-through, summed as coverage (a half-clear sample counts half), so a thin clear edge a small sample
  smears across a column stays thin and a rounded corner does not count.
- **A transparent picture is always shown whole** (a logo or an icon is an object, not a scene to crop) **on the
  card's own ground** (`PictureBackdrop`), on the Mac shelf, the iOS library, the keyboard and AutoFill card and both
  platforms' widgets. The widget and quick-insert snapshots carry the signals; a transparent picture's thumbnail
  there is a PNG, made smaller (240, 180, 120, 80 pixels) until it fits the 24 KB bound, else none.
- No backfill: pictures already in the history keep today's look until they are copied again.

## Consequences
- A screenshot from a chat, AirDrop or another Mac is no longer cropped; a logo stands on the card in light and dark.
- A picture copy reads one more small decoded copy, in parallel with the two it already read.
- A chat app that strips the comment still loses the screenshot; it is treated as a picture, as before.
- A transparent PNG thumbnail in a snapshot can be larger than the JPEG was, within the same bound.

## Docs affected
- `decisions/README.md`; `docs/design/ios-library.md` (Picture row); `docs/design/website-shelf-spec.md` (Picture shown
  whole); `docs/feature-reference.md`; `Sources/Core/Storage/CLAUDE.md`
