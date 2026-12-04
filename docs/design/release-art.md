# Release art

Every picture Pesto ships outside the app shares one ground. In this repository that is the installer window
(`scripts/make-dmg-background.swift`), the App Store frames (`scripts/frame-app-store-screenshots.mjs`), the App Store
Connect Creative Assets (`scripts/render-app-store-artwork.mjs`) and the announcement's QR code (`CompanionQRCode`, ADR 0106). On the website (`copypesto-website`) it is the App Store QR code
(`src/components/AppStoreQR.astro`) and the social card (`scripts/make-og.mjs`). Change the recipe here and in each of
them together.

| Part | Recipe |
|---|---|
| Ground | Garlic cream, `#FAF7EE` at the top to `#F6EFD9` at the bottom. |
| Basil round | `#2F7A49` at 5.5–6% opacity, low on the left, partly off the edge. |
| Gold round | `#C9A227` at 9–10% opacity, high on the right, mostly off the edge and clear of any line of type. |
| Sprigs | Two pale basil leaves in each lower corner (`#2F7A49` at 28% and 20%, a cream vein), or one sprig of two under a QR code. |
| Type | SF Pro bold in `#2B2F2A` for the line, the same at 68% or more for the line under it and 70% or more for small print (at least 4.5:1 on the cream). |
| Mark | The jar with its p from `design/master/pesto-jar.svg` (ADR 0100), on its basil ground. |

The pictures inside the frames come from `make pictures`. Whenever the pictures are retaken,
`make frame-app-store-screenshots` frames them again, so every release carries the current screens on the same ground.
