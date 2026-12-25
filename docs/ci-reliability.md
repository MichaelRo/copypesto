# CI Reliability Audit & Runner Architecture

This note summarizes the December 2026 audit of the last 40 failed GitHub Actions runs on `MichaelRo/copypesto`, the alternatives evaluated, and the guardrails added so recurring workflow failures do not return.

> **Account billing constraint:** `MichaelRo/copypesto` is public and runs on GitHub's free macOS runners (`xcode-27`). `MichaelRo/copypesto-website` has no paid GitHub Actions billing, so website builds and Cloudflare deploys run locally (`npm run verify`, `npm run deploy`).

## Classification of Recent Failed Runs

| Failure Pattern | Example Run(s) | Root Cause | Fix Applied |
| --- | --- | --- | --- |
| **App Store screenshot timeout** | `47817606170` (60m ceiling) | Serial iPhone + iPad `xcodebuild test` took 57m 37s before framing even finished | Split into parallel `capture-iphone` + `capture-ipad` (`build-for-testing` + `test-without-building`) + `frame-screenshots` with single-browser CDP. These jobs are gone: the App Store pictures are made on a Mac (`docs/app-store-ios.md`) |
| **Retarget HTTP 422** | `49046341019` | `retarget.yml` dispatched `ci.yml` on `pull_request: edited` after the PR closed or its head branch was deleted | Guard with `pull_request.state == 'open'` and check `git/ref/heads/$HEAD_REF` before dispatching |
| **Opaque iOS unit failures** | `48514949573` | `verify.sh` grepped raw `xcodebuild` logs for `error:`, surfacing `[IPC]` simulator noise instead of the failing test | Parse `xcresulttool` JSON via `verify_failures.py --mobile-tree`, plus `$GITHUB_STEP_SUMMARY` publishing |
| **Benchmarks desktop-session error** | `48555248349` | `benchmarks.yml` ran on headless `xcode-27` on `push` to `main` when `PESTO_BENCH_PROFILE_RUNNER` was unset | Degrade gracefully to `PESTO_BENCH_SKIP_PROFILE=1` on `push` when no self-hosted profile runner is configured |
| **Genuine code / scan catches** | `49092493165`, `48681010381`, `48515706871` | Real regressions caught by `PestoCoreTests`, `PestoRegressionTests`, or `PestoTests` | Working as intended; faster surface via `$GITHUB_STEP_SUMMARY` and fail-fast `verify.sh` |

## Runner Alternatives Evaluated

1. **GitHub-hosted `xcode-27` (current PR & release runners)**
   - *Pros:* Zero infra maintenance, ephemeral clean VMs, free on public repos, matches `WorkflowSafetyTests` & `ReleasePipelineTests` isolation model.
   - *Cons:* No desktop WindowServer session (UI tests and `footprint` profile checks must run locally or on a dedicated desktop runner); 3-core throughput makes unparallelized iOS UI capture slow.
2. **Self-hosted Mac mini / Tart VMs**
   - *Pros:* Fast local NVMe, persistent DerivedData/SwiftPM caches, real WindowServer for UI tests & `footprint`.
   - *Cons:* **Security risk on public repos** (never attach a persistent self-hosted runner to untrusted PRs); requires host maintenance. Best reserved for `PESTO_BENCH_PROFILE_RUNNER` on `main`-only triggers or local Tart VM runs (`scripts/vm/`).
3. **Xcode Cloud / Third-party macOS clouds (Orka, Namespace)**
   - *Pros:* Managed macOS fleets or native App Store Connect integration.
   - *Cons:* Paid tiers or extra secret/vendor coupling; unnecessary once `ios-app-store.yml` parallelizes capture and `ci.yml` keeps stages split.

## Local Validation Ergonomics

- **Fail-fast by default (`scripts/verify.sh`)**: Stops immediately on the first failing stage instead of monopolizing the Mac for ~1.5 hours; pass `--keep-going` when you want every stage's status in one pass.
- **Scoped & staged runs**: Use `scripts/verify.sh --scoped` during branch iteration, `--fast` for lint + Core + Debug build, or `--stage=core|app|mobile` to isolate one slice.
- **Desktop-friendly UI isolation**: Because UI tests and `make pictures` drive real windows, run them either in a Tart VM (`scripts/vm/`) or a secondary macOS user session when you don't want your primary desktop interrupted.
