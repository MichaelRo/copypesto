# Lessons from earlier performance runs

Read this before every run. Update, correct, or prune it after every run (see Step 5 of [SKILL.md](SKILL.md)). Keep under 80 lines; keep all entries generic (no private paths, personal names, or device UDIDs).

## Instrumentation & build skew

- 2026-12: `Pesto.xcscheme` with `gatherCoverageData: true` leaks `CLANG_COVERAGE_MAPPING = YES` (+ `ENABLE_TESTABILITY = YES`) into `-scheme Pesto -configuration Profile` test runs, causing 5–6× slowdowns on tight Swift decode loops (`autofill_sync_read`, widget decode). Pass `-enableCodeCoverage NO` (or use `-scheme PestoBenchmarksCI` when applicable), and always time the isolated primitive before blaming production crypto/envelope code.
- 2026-12: macOS 27 `xctrace` leaks multi-gigabyte `$TMPDIR/instruments*.ktrace` bundles even after successful runs (can exceed 170 GB across a full suite). Snapshot `$TMPDIR/instruments*.ktrace` per run and delete new ones on exit/trap, and check `df -h /` before and after.
- 2026-12: On macOS 27, `hitches-frame-lifetimes.xml` can omit the `<process>` column and emit display-track rows only. Fall back to display-track attribution **only** when `<process>` is absent; remain fail-closed when `<process>` exists with zero Pesto rows.
- 2026-12: Running `vmmap -summary` against a live Pesto process mid-scroll calls `task_suspend` and stalls the app 360–850 ms per sample, poisoning frame-cadence numbers. Use non-suspending `proc_pid_rusage(pid, RUSAGE_INFO_V4)` for in-flight memory telemetry.
- 2026-12: Always run steady-state Mac memory/soak benchmarks with `MallocLargeCache=0` (via `LSEnvironment` when launching through LaunchServices/app bundle) so libmalloc's large-cache retention doesn't mask or inflate Swift/CoreData memory curves.

## Physical iPhone, iPad & PestoKeyboard

- 2026-12: Long physical-device UI benchmarks dim and lock the screen mid-run unless `-UITestMode` sets `UIApplication.shared.isIdleTimerDisabled = true`. Keep the idle timer override strictly gated to `-UITestMode`.
- 2026-12: Record device `thermalState` alongside every physical-device result; thermal throttling (`.fair`/`.serious`) invalidates FPS and hitch comparisons against `.nominal` baselines.
- 2026-12: Live `PestoKeyboard` launch benchmarks must verify genuine dismiss→reopen cycles (`count` + focus exit + keyboard switch/paste). If the text view keeps focus or reopens directly into PestoKeyboard without dismissing, iterations 2..N measure a no-op instead of launch latency.
- 2026-12: Always restore the system keyboard in `addTeardownBlock` after live `PestoKeyboard` UI tests so subsequent tests and the maintainer's own typing are not left stuck on PestoKeyboard.
- 2026-12: Check `screenSharingPrivacy` / screen-capture blur behavior on physical iPhone runs: if QuickTime mirroring or test capture triggers `isCaptured`, a keyboard privacy bug will render blurred placeholders instead of real clip cards and skew layout/render timings.
- 2026-12: Search/filter selectors in live UI tests must use unambiguous titles (e.g. a unique pinned card title, not a substring like `"Checklist"` that matches multiple `RealisticSeed` cards).

## Seeds, scale & cross-platform parity

- 2026-12: Short or uniform feeds hide real-world cache thrashing and SwiftData faulting. Use 5,000 complicated `RealisticSeed` clips (`PESTO_UITEST_REALISTIC_COUNT=5000`) for sustained browsing, thumb scrub, and memory soak; keep `mixed`/`imported` unchanged only when doing strict apples-to-apples comparisons against legacy baselines.
- 2026-12: Short-swipe scrolling misses slow memory leaks and progressive degradation. Always include long one-way sustained browsing (60+ sweeps/flicks) AND interactive scroll-bar thumb scrubbing (`0% → 100% → 0%`), which triggers synchronous faulting and concurrent image-decode storms that gentle flicks never expose.
- 2026-12: Keep Bash benchmark scripts (`scripts/profile-scroll.sh`, `scripts/bench-shelf.sh`, `scripts/bench-sustained.sh`, `scripts/soak-memory.sh`) safe for macOS's `/bin/bash` 3.2 (`${arr[@]+"${arr[@]}"}` under `set -u`, guard empty globs with `[[ -e "$f" ]]`).
- 2026-12: When Mac and iOS runs use different seeds or clip counts than the historical baseline, label the scale explicitly in every table row so readers never confuse a 5k realistic stress number with a 1.2k/mixed regression.

## Review & reporting discipline

- 2026-12: Run `/review-grid` on benchmark and harness edits *before* collecting final numbers — harness bugs (double-counted `logical_writes`, leaked caches between iterations, missing `defer { controller.close() }`, wrong fixture arguments) silently corrupt measurements.
- 2026-12: An independent Principal Engineer Critic reading raw logs + `file:line` catches real errors even after 3 specialist architects agree (wrong cache-size math, conflated cold vs. warm timings, unverified hypotheses stated as fact). Never skip the Critic pass before publishing.
