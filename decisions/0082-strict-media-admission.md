# 0082. Strict media admission requires a positive on-device verdict

Status: Accepted

## Context

The regular content filter can blur a picture after storage. People who turn on Skip Sensitive Media want a decision before a picture reaches history.

## Decision

Strict screening is off by default and applies per device. It requires a positive screening result for new images and each frame in a bounded animation. An unavailable model, invalid payload, unavailable browser animation, or an animation beyond the frame limit stops admission. The browser fetch still uses the existing Link Previews policy. Incoming sync records can be skipped while the device advances its journal, with no outgoing deletion. Existing history continues to use the display policy.

## Consequences

Pictures can take longer to appear in strict mode. Without on-device screening, new pictures are skipped. An encrypted share-inbox entry may exist temporarily until the app processes it. The share extension has access only to the public inbox key.

## Docs affected

- README.md
- docs/guide/settings.md
- docs/guide/privacy-and-security.md
