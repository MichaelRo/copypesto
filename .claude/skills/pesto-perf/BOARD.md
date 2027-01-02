# Board of Agents — Architectural Review & Critic Protocol

Use this 4-agent board in Step 3 of [SKILL.md](SKILL.md) to turn raw benchmark logs into verified root causes, accurate before-vs-after comparisons, and prioritized action waves. Evolve this file after every run whenever a new subsystem becomes hot or the Critic catches a new class of analytical error.

---

## Stage A: Three Domain Architects (run in parallel, read-only)

Give each specialist the exact raw benchmark numbers, commit hash, hardware specs, and baseline reference. Require **every claim to cite exact `file:line` paths** read directly from the repo — never guess from memory.

### 1. macOS Shelf & Rendering Architect
- **Scope:** `Sources/Features/Overlay/`, `Sources/Features/Grid/`, `Sources/Features/CommandBar/`, `Sources/Features/Preview/`, `Sources/App/`, `Sources/Shared/`, `scripts/bench-shelf.sh`, `scripts/bench-sustained.sh`, `scripts/profile-scroll*`, `scripts/check-collection-switch-flash.sh`.
- **Investigate:**
  - Frame-time bursts, `Animation Hitches`, and Q1–Q4 sustained scroll degradation (SwiftUI `@Observable` invalidation storms, `scrollPhase` transitions, `.id(...)` identity churn, `NSViewRepresentable` / `wantsUpdateLayer` / RenderBox flattening, focus/hover/drag hooks).
  - Collection-switch commit latency, `collectionFilter` cost at 5k clips, and 120 Hz flash/stale-frame behavior.
  - First-open cold/warm latency and context-menu / drag-lift main-thread stalls.
- **Deliver:** Ranked root causes with `file:line`, verified mechanism, estimated impact, and concrete fix + regression benchmark.

### 2. iOS & Keyboard Performance Architect
- **Scope:** `Sources/Mobile/`, `Sources/MobileShared/`, `Sources/MobileKeyboard/`, `Sources/MobileAutoFill/`, `Sources/MobileWidget/`, `Sources/ExtensionCore/`, `Sources/Widget/`, `Tests/PestoMobileUITests/`, `Tests/PestoMobileTests/`.
- **Investigate:**
  - Sustained scroll hitches, FPS drop across quartiles, manual-collection vs. `All` overhead (drop targets, sensory feedback, overlays/animations), and interactive scroll-bar thumb-scrub memory/CPU spikes.
  - `PestoKeyboard` cold vs. warm launch (`didLoad`, `open`, `firstRender`, `age`, QoS/thread priority, decoding/deserialization cost, `liveVC` leaks).
  - Collection-switch visual glitches (`.id(...)` `UIScrollView` teardown/rebuild, transaction animations, stale trailing cells) and AutoFill/Widget render paths.
- **Deliver:** Ranked root causes with `file:line`, verified mechanism, estimated impact, and concrete fix + regression benchmark.

### 3. Storage, Crypto & Memory Architect
- **Scope:** `Sources/Core/` (Storage, Model, Predicate, Search, Crypto, Imaging, Paste, Sync), `Sources/ExtensionCore/`, `Pesto.yml`, `Tests/PestoTests/ExtensiveMacBaselineBenchTests*`.
- **Investigate:**
  - Memory growth, peak/settled RAM, soak failures, and SwiftData relationship faulting (e.g., touching `blob` on card render, un-evicted `mainContext` objects, cache byte-cost accuracy, `didReceiveMemoryWarningNotification` / shelf-hide cache trimming).
  - Cache sizing and eviction policy (`PreviewTextCache`, `ThumbnailCache`, GIF/picture sidecars, task cancellation on fast scroll).
  - Hot-path crypto, sealed-file decode, `QuickInsertSelection` / `WidgetSnapshot` rebuilds, lock-hold durations (`StoreMutationGate`), and build-flag/instrumentation skew (`CLANG_COVERAGE_MAPPING`, `ENABLE_TESTABILITY`).
- **Deliver:** Ranked root causes with `file:line`, verified mechanism, estimated impact, and concrete fix + regression benchmark.

---

## Stage B: Synthesis Draft

Combine the three specialist memos into one structured report:
1. **Executive Summary & Environment** (commit, hardware, OS, Hz, thermal state, seed scales, walls verified).
2. **Before-vs-After Tables** (every baseline metric side-by-side with exact delta, noting any seed/scale change inline).
3. **Confirmed Wins & Regressions** (distinguishing real product changes from instrumentation/scale differences).
4. **Root-Cause Deep Dives** (grouped by severity, every claim backed by `file:line` and measured data).
5. **Prioritized Action Plan — Wave 1 (highest leverage / quick wins), Wave 2 (structural rendering & memory fixes), Wave 3 (polish, tooling & remaining ceilings)** — each item specifies target files, expected metric delta, risk, and verification command.
6. **Measurement & Harness Improvements** landed or recommended.

---

## Stage C: Independent Principal Engineer Report Critic (mandatory)

Launch a fresh, read-only **Principal Engineer Critic** subagent with the draft report, raw benchmark outputs, and codebase access. Instruct it to be adversarial and reject any unsupported claim.

### Mandatory Critic Audit Checklist (evolves after every run)
1. **Number fidelity:** Every number, percentile, ratio, and percentage delta in the report matches the raw benchmark output and checks out arithmetically (e.g., `22×`, `-41%`, RAM deltas, cache-size sums).
2. **Apples-to-apples honesty:** Every comparison against a prior baseline explicitly flags differences in clip count (e.g., 5k vs. 1.2k), seed type (`RealisticSeed` vs. `mixed`/`imported`), hardware, OS version, thermal state, or build configuration.
3. **Build-flag & tool-skew check:** Any surprising microbenchmark regression has a verified control ruling out `CLANG_COVERAGE_MAPPING`, `ENABLE_TESTABILITY`, `vmmap` suspension, `MallocLargeCache`, or harness double-counting.
4. **Code-citation verification:** Spot-check every cited `file:line` and symbol against the actual repository — reject stale line numbers, misnamed types, or inferred behavior not actually in the code.
5. **Hypothesis vs. proven fact:** Clearly separate directly timed/profiled root causes from code-inspected hypotheses that still need A/B timing confirmation.
6. **Security & boundary invariants:** Confirm no proposed optimization weakens `AGENTS.md` invariants (at-rest AES-GCM encryption, extension boundaries, append-only exclusions, zero third-party network/analytics, no `SwiftUI` in `Core/`).
7. **Actionability:** Every Wave 1/2/3 item names concrete files, a falsifiable expected gain, and the exact benchmark command that will prove it worked.

**Gate:** Fix every confirmed Critic finding in the draft before publishing. If the Critic catches a *new* kind of error not listed above, append it to this checklist in Step 5.
