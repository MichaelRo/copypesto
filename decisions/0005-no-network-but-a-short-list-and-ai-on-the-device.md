# 0005. Pesto uses the network only for a closed list, and every AI feature runs on the device

Status: Accepted

## Context
Clipboard text is the most private text on a device, so "no clip content leaves the device" holds only if exceptions
are closed and auditable. A narrow set of features uses the network (updates, opt-in link previews, and user-opened
browser/App Store/feedback links). Cloud AI providers would add endpoints, stored keys and data exposure; Apple's
on-device model keeps every AI feature local at the cost of platform availability.

## Decision
**Closed network allowlist**, enforced by `Tests/PestoRegressionTests/NetworkGuardTests.swift`:
- **Updates:** Sparkle appcast host in `Info.plist` (`copypesto.net`) and the update download host named in the appcast
  (`github.com` releases, only after the person accepts an update).
- **Link previews & animated image upgrades:** bounded direct downloads in `URLMetadataFetcher` / `BoundedDownload`
  (routed through the sandboxed `PestoMediaHelper.xpc` helper on macOS, ADR 0019; `LPMetadataProvider` is not used).
- **User-opened links (never fetched by Pesto):** `maps.apple.com`, UPS/USPS/FedEx/DHL tracking pages, `apps.apple.com`
  (companion iOS app link, ADR 0001), and the three fixed GitHub issue/advisory forms plus a blank support `mailto:` in
  `FeedbackLinks.swift` (carrying zero clip data, diagnostics or device info).
- No third-party analytics or telemetry SDKs exist anywhere (`ModuleBoundaryTests` and CI grep fail on known SDK names).
- A new network endpoint requires a new ADR, a `NetworkGuardTests` allowlist update and a privacy-copy review.

**Link previews and browser GIF upgrades.**
- `Setting.linkPreviews` defaults to `false` in storage; new installs turn it on once during setup
  (`OnboardingDefaults.applyOnce`, ADR 0012), leaving restored or existing choices untouched. Always off in test hosts
  and UI-test launches.
- Only addresses vetted by `LinkPreviewEligibility` are fetched: no localhost/LAN/private addresses, no credentials in
  URLs, no token/code/signature query parameters, and no reset/verify/unsubscribe paths. Under Strict filtering,
  previously flagged links never fetch previews (ADR 0003).
- When an app copies an image as a still alongside HTML carrying an `https` `.gif`, `.webp` or APNG `<img src>` in the
  first 100 KB (`ImageSourceAddress`), Pesto waits for the still's screening verdict (ADR 0006), checks
  `LinkPreviewPolicy.mayFetchGIF` (switch on, eligible, history unlocked), downloads up to 32 MB on Mac (16 MB on
  iPhone and iPad) within 15 s (HTTP 200,
  animated image header), screens the animation, and replaces the still re-encrypted bound to the clip (ADR 0002).

**On-device AI only.**
- Every AI feature (Summarize, Translate, Extract, Describe Image, picture screening, Ask Pesto, snippet question naming
  in ADR 0016, and keyboard Ask in ADR 0022) runs exclusively on Apple's on-device model via `AppleIntelligenceClient`.
  `NetworkGuardTests.noAIProviderHosts` forbids cloud AI hosts; `LegacyAIKeyCleanup` removes any legacy key;
  `AIActionCoordinator` keeps the only injectable completion seam. Background or automatic network AI calls are
  prohibited.
- Text actions send up to `AIInputBudget` (`(contextSize - 1,200) * 3` chars, clamped `4,000...40,000`; `8,000` fallback)
  and report truncation (`AIResult.coverage`). One switch (`AIAvailability.isUserEnabled`, on by default) disables all
  AI actions.
- Unavailable states follow one rule (`AIAvailability.presentation`): permanently unsupported devices hide controls;
  fixable states (`notEnabled`, `modelNotReady`, `turnedOff`) disable them with the reason and System Settings link.
  Ask Pesto degrades cleanly to `RuleBasedQueryInterpreter`.
- **Picture screening:** when the content filter detects content (Blur, Hide or Strict), captured pictures and fetched
  link-preview images are downscaled to 768 px (`OnDeviceImageScreener`) and screened via on-device model guardrails
  (`guardrailViolation` / `refusal` flags the clip; reply discarded).

## Consequences
- Zero clip content reaches any cloud AI service and Pesto holds no AI credentials.
- With link previews on, eligible copied URLs and browser GIF URLs contact their origin host (the privacy guide states
  this plainly). Links behind logins or tokens stay plain links or stills.
- Well-known NAT64 addresses (`64:ff9b::/96`) are judged by their embedded IPv4 address under the same public-only rule.
  Private or loopback proxy endpoints remain refused so DNS-rebinding and SSRF checks stay intact, but a `.blocked`
  refusal does not permanently stamp `linkPreviewFetched = true` on the clip.
- On-device screening is best-effort and depends on OS model availability; any card can be marked manually (ADR 0003).
- `NetworkGuardTests` cites this record by path (`decisions/0005-no-network-but-a-short-list-and-ai-on-the-device.md`).
- Tests: `NetworkGuardTests`, `GIFUpgradeTests`, `ImageSourceAddressTests`, `LinkPreviewEligibilityTests`,
  `LinkPreviewPolicyTests`, `OnboardingDefaultsTests`, `ModuleBoundaryTests`.

## Docs affected
`AGENTS.md` (security invariants 1 and 5), `docs/guide/privacy-and-security.md`, `docs/guide/settings.md`,
`Sources/Core/AI/CLAUDE.md`, `README.md`.
