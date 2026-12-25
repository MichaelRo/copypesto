# Scripts

Run them from the repository root. `make help` lists the `make` targets that wrap most of them.

## The gate
| Script | What it does |
|---|---|
| `verify.sh` | The full gate: lint, Core tests, Debug build with warnings as errors, hosted and UI tests, screenshots. About an hour (`make verify`; `--fast` skips the UI tests). |
| `verify-changed.sh` | Lint, Core and hosted tests, plus only the UI suites the changed files can affect. |
| `verify-rerun-failed.sh` | Re-runs just the tests that failed in a gate run. |
| `verify_judge.py`, `verify_failures.py`, `verify-allowed-skips.txt` | Judge a run (test counts, allowed skips) and list failures. Used by the scripts above. |
| `check-memory-budget.sh`, `check-release-build.sh` | Gate steps: the memory budget on a 5,000-clip history, and an ad hoc signed Release build. |

## Benchmarks
| Script | What it does |
|---|---|
| `bench-latency.sh` (+ `bench-latency/`) | Paste, copy, shelf-open, hover and memory timings with a real target app (`make bench-latency`). |
| `bench-scroll.sh`, `profile-scroll.sh` (+ `profile-scroll/`) | Animation Hitches traces of the shelf while a scroll runs (`make bench-scroll`). The recording stops a second after the scroll ends (a longer one takes Instruments longer to finish and has hung it); a trace still stuck after three minutes is stopped, and `bench-scroll.sh` goes on to the next history. |
| `bench-scroll-cadence.sh` (+ `profile-scroll/scroll_cadence.py`) | Scroll smoothness without a profiler: the gaps between the shelf's frames from the moment the bench opens it. `--where` places the longest gaps (sweep, frame, card bodies built, events inside). |
| `bench-ci.sh`, `bench_report.py`, `bench-thresholds.json` | `make bench-ci`: headless CPU, memory, and latency suite + threshold report (used on pushes to `main` by `.github/workflows/benchmarks.yml`). |
| `review_grid.py` | `make review-grid`: maps a git diff onto Pesto's 6 scoped review lenses and runs static diff guards (`--json` emits sequential subagent prompts). |
| `run-with-deadline.sh` | Runs a command and stops it, and what it started (also a helper that left its process group, like xctrace's `DTServiceHub`), after a number of seconds (exit 124); macOS has no `timeout`. |

## Release
| Script | What it does |
|---|---|
| `make-dmg.sh`, `make-dmg-background.swift` | Build the installer disk image. |
| `render-export-options.sh` | Writes `exportOptions.plist` with the team ID filled in. |
| `install-tools.sh`, `tool-versions.env`, `select-xcode.sh` | Pinned lint and project tools, and Xcode selection, for CI. |

## Documentation and housekeeping
| Script | What it does |
|---|---|
| `export-doc-images.sh` | Copies the documentation screenshots from the newest gate run into `docs/images`. |
| `take-pictures.sh` | `make pictures`: retakes the documentation and website pictures from one build and stamps the commit (`docs/pictures.md`). |
| `make-phone-row.swift` | Puts the iPhone captures side by side for the README and the guide. |
| `name-chat.swift` | Puts "Nonna" over the phone number in a capture of the Simulator's Messages. |
| `store-set.sh` | Captures the screens inside the App Store pictures, and the website's keyboard, widget and snippet pictures, on a Simulator of its own (`StoreSetTests`). |
| `store-film.sh`, `web-film.sh` | Record the App Store previews and the website's short videos: iPhone and iPad (`StoreFilmTests`), Mac (`WebFilmTests`). `film_camera.py` starts and stops the camera and logs every touch. |
| `export-marketing-images.sh` | Copies the website pictures out of the newest UI-test result (`make marketing-images`). |
| `clean-test-defaults.sh` | Removes throwaway preferences files that old test runs left in `~/Library/Preferences` (`--dry-run` lists them). |
| `sort-decisions-readme.py` | `make sort-decisions`: sorts `decisions/README.md` rows ascending by ADR number after `merge=union` (`--check` verifies order without modifying). |

## Developer tools (`dev/`)
| Script | What it does |
|---|---|
| `probe-pasteboard.swift` | Read-only: records what each copy puts on the pasteboard. |
| `record-network-check.sh` | Records a dated snapshot of a running Pesto's sockets with `lsof` and `nettop`, for the privacy page's network check. |
| `pre-release-suite.sh` | Walks the manual pre-release checklist in `docs/testing.md`, asking at each step (`--auto-only` runs just the automatic ones). |
