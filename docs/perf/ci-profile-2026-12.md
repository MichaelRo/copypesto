# Hosted CI Profiling Baseline (2026-12-13)

Measured from GitHub Actions `xcode-27` run `49095440281` (`verify-logs-lint-core` and `verify-logs-ios-unit`) before changing any CI test sizing.

## Summary

| Job | Suite / Test | Hosted CI Duration | Share of Job Test Time |
| --- | --- | ---: | ---: |
| `lint-core` | `SyncPerformanceTests/passCosts()` (2,000 clips) | 50.52 s | 8.2% |
| `lint-core` | `SyncPerformanceTests/ingestCost()` (2×2,000 clips) | 34.46 s | 5.6% |
| `lint-core` | `DocsAgreeWithToolingTests` (`docs/testing.md` cites) | 41.64 s | 6.8% |
| `lint-core` | `PasteImportStreamingTests` (2,000-clip ingest) | 23.19 s | 3.8% |
| `ios-unit` | `SyncPerformanceTests/passCosts()` (2,000 clips) | 69.82 s | **18.0%** |
| `ios-unit` | `SyncPerformanceTests/ingestCost()` (2×2,000 clips) | 62.31 s | **16.0%** |
| `ios-unit` | `LibraryResizeHostingTests` (all 4 cases) | **3.01 s** | **0.8%** |

## Findings

1. **`SyncPerformanceTests` (2,000-clip fixture) ran twice on PR CI for 217.1 s total (3m 37s):**
   - `lint-core`: 84.98 s (`19.6 s` ingest + `3.73 s` send + `23.97 s` receive in `passCosts`, plus `34.46 s` in `ingestCost`).
   - `ios-unit`: 132.13 s (**34.0% of all 957 iOS unit tests**, `388.4 s` total) because `PestoMobileTests` compiles `Tests/PestoCoreTests/Sync` in Debug on iOS Simulator.
   - Its latency budgets are already disabled on CI (`if !onCI`), and `.github/workflows/benchmarks.yml` runs `PESTO_SYNC_PERF_CLIPS=2000` with `-O` on `main`.
   - **Action:** `scripts/verify.sh` now defaults `PESTO_SYNC_PERF_CLIPS=200` (`TEST_RUNNER_PESTO_SYNC_PERF_CLIPS=200` for iOS) when `CI` is set, preserving full sync/crypto/AES-GCM/X-Wing/ML-DSA round-trips while keeping 2,000 clips in `benchmarks.yml` and local `verify.sh`.
2. **`LibraryResizeHostingTests` is not a bottleneck (3.01 s total, 0.8% of `ios-unit`):**
   - `whenACompactWindowBecomesRegular_thenTheSidebarStartsCollapsed()` = 1.91 s; `whenHostedAtAWidth_thenTheLayoutAndColumnsFollow(_:)` = 1.10 s; pure layout unit tests = < 0.01 s. No refactor needed.
3. **`DocsAgreeWithToolingTests` (`41.64 s` in `lint-core`):**
   - Flagged as an unexpected doc-scan outlier for future optimization.
