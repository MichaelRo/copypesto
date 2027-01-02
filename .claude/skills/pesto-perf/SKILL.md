---
name: pesto-perf
description: End-to-end smoothness and performance benchmarking, measurement-gap audit, multi-agent architectural root-cause review, and critic-audited reporting for Pesto across macOS, iPhone, iPad, Simulators, and live PestoKeyboard — with a self-learning feedback loop that evolves the skill after every run. Use when benchmarking Pesto, verifying performance waves, auditing scroll smoothness or memory, or generating a before-vs-after smoothness report.
---

# Pesto Smoothness & Performance Benchmarking

Run isolated, reproducible `Profile (-O)` benchmarks across Mac, physical iPhone/iPad, Simulators, and live `PestoKeyboard`; verify every root cause against real source code with a multi-agent architectural board; audit the final report with an independent critic; and evolve this skill after every run.

**Separate measuring from optimizing:** fix broken benchmarks, harness skew, or test-only blockers (reviewed via `/review-grid` before trusting their numbers), but do **not** mix product performance fixes into a measurement run unless the maintainer explicitly asks. Product optimizations belong in the report's prioritized action waves.

Ask for a smaller run by naming a scope: `"iPhone only"`, `"Mac only"`, `"keyboard only"`, `"gap-check only"`, or `"verify Wave N"`.

Read [LESSONS.md](LESSONS.md) **before** starting any build or measurement so you do not repeat past traps or misread instrumentation artifacts as product regressions.

---

## The walls

**Never touch the maintainer's real clipboard history, Keychain sync keys, or iCloud Drive.**

- **`Profile (-O)` only for every timing, hitch, and memory number.** Never report `Debug` timings as performance metrics (`make bench-undo` and `make bench-sync` run Debug by default — use `make bench-ci` or explicit `Profile` / `-Xswiftc -O` invocations instead). Pass `-enableCodeCoverage NO` when running `xcodebuild -scheme Pesto -configuration Profile` tests (`gatherCoverageData: true` leaks `CLANG_COVERAGE_MAPPING = YES` and distorts tight Swift decode loops by 5–6×).
- **Strict sandbox isolation:** every Mac benchmark runs in `-UITestMode` with an ephemeral `PESTO_UITEST_DIR` (`make bench-latency` saves/restores the live clipboard; `make soak-memory` writes synthetic text via `pbcopy`, which is safe for personal history because the real `Pesto` app is quit); every live keyboard run uses the auto-expiring `bench-quick-insert/` sandbox. Never run `make run`, `make install`, `PESTO_DEV_RESET`, or open a built `Pesto.app` without `-UITestMode`.
- **Quit the real `Pesto` app before Mac UI/memory benchmarks** (`pgrep -x Pesto` must match no installed copy — CoreSimulator paths are Simulators).
- **Respect `mac-lock`:** check `mac-lock status` (or `pgrep -fl 'xcodebuild|filmrender'`) before heavy runs; Makefile targets use `scripts/with-locks.sh`.
- **Restore hardware state on exit:** live `PestoKeyboard` tests must restore the system keyboard in teardown; keep the device awake only inside `-UITestMode`.
- **Verify walls before and after:**
  1. `stat -f %m "$HOME/Library/Application Support/net.copypesto.pesto"` is unchanged (unless the real Pesto was running).
  2. Zero leftover `.trace` files and zero leaked `$TMPDIR/instruments*.ktrace` bundles remain on disk (Instruments on newer macOS can leak tens of GB per run).
  3. Free disk space (`df -h /`) is healthy before and after.

---

## Step 0: Orient & schedule hardware

1. Read [LESSONS.md](LESSONS.md) and [BOARD.md](BOARD.md).
2. Find the latest baseline document under `docs/perf/` (e.g. `docs/perf/smoothness-action-plan-*.md`, `docs/perf/budgets-*.md`, `docs/perf/shelf-*.md`) and inspect `git log` since that baseline commit/tag.
3. Ask the maintainer about **hardware order** if both Mac and physical iPhone/iPad are in scope (for example, running the physical iPhone first frees the phone quickly so they can use it while Mac/Simulator runs continue).
4. Record hardware metadata upfront for every run: Mac chip/RAM/macOS/Hz, physical iPhone/iPad model/OS/Hz/thermal state (`nominal`), Xcode version, and exact `git rev-parse --short HEAD`.

---

## Step 1: Benchmark gap check & harness hardening

Before spending hardware time, audit recent commits and existing harnesses for blind spots or measurement flaws:

1. **Seed parity:** Verify scroll, shelf, and memory stress runs use the complicated 5,000-clip `RealisticSeed` (`PESTO_UITEST_REALISTIC_COUNT=5000` / `PESTO_UITEST_SEED=realistic`) where intended, not tiny or artificially uniform feeds (keep `mixed` / `imported` untouched when comparing directly against historical baselines that used them).
2. **Real-world stress coverage:** Check whether recent features or reported glitches have a dedicated stress test:
   - Very long, fast, sustained one-way browsing (`make bench-sustained` on Mac; 60-flick downward scroll + interactive right-edge scroll-bar thumb scrub on iPhone).
   - Manual-collection / drop-target scrolling vs. `All`.
   - Fast large↔small collection switching in `PestoKeyboard` (both deterministic Simulator pixel/latency test and live-device flow).
   - Genuine cold/warm keyboard dismiss→reopen cycles (verify the keyboard actually dismisses between iterations and is not obscured by screen-capture privacy).
   - High-frequency cross-surface paths (context menus, drag lift, QuickInsert/AutoFill/Widget rebuilds and decodes).
3. **Instrumentation sanity:** Check that memory samplers never suspend the target process mid-scroll (prefer non-suspending `proc_pid_rusage` over live `vmmap -summary`), `MallocLargeCache=0` is set where measuring steady-state retention, and Instruments XML parsers handle OS schema changes without silently reporting `0` hitches.
4. **Propose & harden first:** If gaps or harness bugs exist, propose them, implement the benchmark fixes, run `/review-grid` + unit tests (`make test-scripts`, `make lint`, targeted Swift tests), and fix every confirmed review finding before collecting final numbers.

---

## Step 2: Execute the `Profile (-O)` matrix

Run only the sections matching the requested scope. Note thermal state and any environmental interruptions alongside raw outputs.

| Surface | Primary commands / suites | Key metrics captured |
|---|---|---|
| **Physical iPhone / iPad** | `make bench-ios-device` (`MobileScrollPerformanceTests`: baseline Light/Dark, sustained 5k 60-flick, 5k manual collection, live keyboard launch/dismiss, live large↔small keyboard switch, 5k interactive scroll-bar thumb scrub) | Hitch ms/s (avg & med), drag/decel FPS, quartile RAM growth & peak/settled RAM, cold/warm keyboard `didLoad` / `open` / `firstRender` / `age`, `liveVC`, `thermalState` |
| **iOS / iPadOS Simulators** | `KeyboardCollectionSwitchTests` (`Profile -O` on iPhone Simulator); optional Simulator UI scroll sanity | Deterministic switch p50/max ms, `t0` trailing phantom-pixel ratio, settled anomalies, `shelfScrollViewCount` |
| **Mac headless microbenchmarks** | `ExtensiveMacBaselineBenchTests` (`-scheme Pesto -configuration Profile -enableCodeCoverage NO`), `make bench-ci` (includes `-Xswiftc -O` sync & core budgets), and `UndoPerformanceTests` / `UndoHistoryMemoryTests` under `-configuration Profile -enableCodeCoverage NO` | Context menu cold/warm & `willOpen`, drag lift, cross-surface storm writes/latencies, QuickInsert/AutoFill/Widget build & decode, search/filter/undo/sync budgets |
| **Mac live UI & memory** | `make bench-sustained`, `make bench-scroll` (Light/Dark/Liquid Glass, 5k realistic + baseline seeds), `make bench-shelf`, `scripts/bench-first-open.sh`, `scripts/check-memory-budget.sh`, `make soak-memory`, `make check-flash`, and optional `make bench-latency` (real target app; saves/restores clipboard) | Q1–Q4 frame gap p50/p95/max & peak body-build bursts, Animation Hitches total/worst/p95, `collectionFilter` & `benchCycleCollections` p95, cold/warm first-open ms, steady-state & soak RAM, 120 Hz blank/stale frames, end-to-end copy/paste latency |
| **Oldest supported macOS (optional)** | Ephemeral Tart VM (see `scripts/vm/README.md` or `pesto-qa`) when validating macOS 15-specific regressions | App launch, shelf open, scroll sanity, baseline parity |

If a number jumps unexpectedly (e.g. a 5× microbenchmark regression), **run an immediate control experiment** (verify build flags, isolate the primitive, or A/B toggle the suspected cause) before attributing it in the report.

---

## Step 3: Architectural review (Board of Agents)

Never guess root causes from metrics alone. Follow [BOARD.md](BOARD.md):

1. Dispatch the **three read-only domain architects** in parallel against the measured results and current codebase so every bottleneck is tied to exact `file:line` paths and measured evidence:
   - **macOS Shelf & Rendering Architect**
   - **iOS & Keyboard Performance Architect**
   - **Storage, Crypto & Memory Architect**
2. Synthesize their verified findings into a draft report with before-vs-after tables, wins, regressions, root causes, and prioritized **Wave 1 / Wave 2 / Wave 3** action items (each with effort, expected impact, target `file:line`, and verification benchmark).
3. Dispatch the **Independent Principal Engineer Report Critic** (zero shared bias, read-only access to source and raw logs) using the audit checklist in [BOARD.md](BOARD.md).
4. **Resolve every confirmed Critic finding** before publishing — re-check code, fix arithmetic or apples-to-oranges comparisons, and downgrade or remove any unverified hypothesis.

---

## Step 4: Publish & clean up

1. Save the finalized report to a private notes/drafts folder outside this public repository (and/or `docs/perf/` when requested for the repo).
2. If benchmark/harness fixes were made, run local verification (`make test-scripts`, `make lint`, relevant unit tests, and `scripts/verify.sh --no-ui` if CI runners are unavailable), then open/merge the PR as directed.
3. Clean up all temporary `.trace` files, `$TMPDIR/instruments*.ktrace` bundles, and disposable scratch build folders, and re-run the wall checks from **The walls**.

---

## Step 5: Learn & evolve (mandatory closing step)

Every run must leave this skill sharper than it found it. At the end of a run (in a small dedicated PR or commit for maintainer approval; if a routine run surfaces no new trap, missing scenario, or Critic error class, note `"No skill updates needed"` explicitly rather than padding `LESSONS.md`):

1. **Update [LESSONS.md](LESSONS.md):**
   - Append any measurement trap, OS/Instruments quirk, harness failure mode, or control-experiment lesson that fooled you or cost >10 minutes, stamped with `YYYY-MM` (1–2 lines each).
   - **Correct or delete** any lesson that turned out wrong or obsolete (e.g., an Apple OS bug that was fixed or a script that was retired). Keep `LESSONS.md` concise (under 80 lines) so it stays readable before every run.
2. **Evolve [BOARD.md](BOARD.md):**
   - For every **new class of mistake** caught by the Principal Critic (e.g., unverified build flags, warm/cold mismatches, misread memory units), add one concrete rule to the Critic's mandatory checklist.
   - Adjust specialist lens boundaries if a new subsystem (e.g., Widgets, AutoFill, Sync, XPC decoders) becomes a recurring bottleneck.
3. **Evolve `SKILL.md`:**
   - If a user-visible hitch, memory spike, or visual glitch escaped the suite and had to be investigated manually, add its permanent scenario/command to Step 1 and Step 2.
   - **Walls may only get stricter** — never weaken an isolation, sandbox, or `Profile (-O)` rule without explicit maintainer approval.
4. **Keep the public repository clean:** Never write personal names, device UDIDs, private filesystem paths, or unfixed security details into `.claude/skills/pesto-perf/`. Those stay in private reports.
