# Gate 6 Mac verification

Gate 6 remains open. The [hardware record](../HARDWARE_INTEGRATION.md#ec-bike-013-five-minute-projection-and-first-connection-delay) covers the owner's separate five-minute mirror and manual restarts. No motorcycle, phone or captured user screen was used in the following Mac checks.

## Manual mirroring and recovery controls

The default now has no session timer. A disposable Mac harness used the transport and Wi-Fi model from `5f8ea49` and the split-channel display fixture. The harness selected manual duration, kept pulling past 65 seconds and explicitly stopped the sender at about 70 seconds. The receiver independently decoded 883 of 883 synthetic frames across 68.789 seconds of video. The last frame arrived at 69.336 seconds of sender time and Stop completed at 70.069 seconds. This checks the former one-minute cutoff. It cannot establish indefinite operation or physical dashboard endurance. The normal command-line fixture still requires finite runs.

At `43b4a44`, the unsigned iPhone build and analysis passed. All 194 Swift tests passed with `RECOVERY_PYTHON` set, including the seven Mac recovery scenarios. The resume scenario used manual duration. Tests covered bursts during negotiation and streaming, phase and first-write ordering, and changing retry after a mocked association without making any more Wi-Fi calls. This last check cannot measure UI latency on the bike network. See the [owner report](../HARDWARE_INTEGRATION.md#ec-bike-017-pairing-and-recovery-control).

The 14 simulator tests passed on the initial integrated rider UI at `669fbb8`. After refinements to home actions, error messages and delivery of session updates, five targeted simulator checks passed at `43b4a44` covering home, diagnostics duration, recovery controls and both pairing import paths. Neither a real Wi-Fi join nor locked-phone behavior was simulated.

## Environment and isolation

Apple silicon, macOS 27.0.1, Xcode 27.0 build 27A266a, Swift 6.4 and Python 3.12.16. The endurance process used a Git archive of `a413f61b6a8d3d636b1ad40b3d8030c428b605a8` and its own build directory. Work on the app, test wrapper and documentation did not alter its inputs. Integrated checks used separate local clones that exclude the owner's uncommitted signing and Xcode workspace settings.

## 30-minute Mac endurance result

**PASS** on `a413f61` using `python3 -u Tools/verify_easyconnect.py --minutes 30` with idle sleep inhibited. The standard loopback command ran to a successful exit. The receiver and sender used only synthetic imagery and localhost sockets. This revision predates the later capture-worker and write-notification changes.

| Observation | Result |
|---|---|
| Configured session | 30 minutes, four callback channels, split control and video |
| Independent decode | 31,064 frames at 800 × 400, matching completed video writes |
| Media 112 starts | 708 acknowledged, including repeated requests within one connection |
| First to last queued frame | 1,798,566 ms (29 minutes 58.566 seconds) |
| Termination | Normal close and final partial decode batch verified |

The receiver stops pulling about one second before the sender's deadline to allow orderly closure. The wrapper checks at least 1,797,000 ms between the first and last queued frames and 1,799,900 ms from first frame to session end. A pass requires matching frame and start counts. The independent decoder verifies the moving marker, calibration colors, geometry and startup keyframes in bounded batches of up to 88 frames. The 708 starts are video commands, not reconnections. Batch decoding pauses pulls, so the count does not measure the dashboard's display rate.

## Integrated baseline

`python3 Tools/verify_capture_probe.py` passed on clean commit `a639786ee81d91b394ece2795c5e035498570dac`. The app source was unchanged from the endurance revision. This is a local verification run. A hosted CI run and signed installation are separate checks.

- 58 Python tests and 177 Swift tests across nine test targets passed. The integrated script repeats the Swift suite during receiver checks. Counts here exclude duplicate runs.
- Repository structure, documentation links, iOS capture SDK, framing, dashboard TCP faults, independent H.264 decode and TLS capture fixtures passed.
- All 10 simulator UI tests passed. Both simulator and unsigned generic iPhone builds and static analyses passed. Both generated app plists passed the same permission checks as the source.

## Test harness changes

At `66e2dd4`, 61 Python tests passed, including rejection of invalid duration arguments and consistency checks for key control labels in the setup and user guides. The longer test now reports progress on standard error after each minute's next complete decode batch. It still prints the result on standard output.

An initial one-minute invocation against an obsolete local executable exited with usage text. After rebuilding both Swift products, the updated wrapper passed a separate one-minute check with 989 decoded frames, 26 Media starts, 193,327 H.264 payload bytes and a 58,521 ms video span. The longest interval between received frames was 1,752 ms, including time spent decoding batches. This metric is a property of the test harness and host workload.

## Independent review

A separate read-only reviewer examined `66e2dd4` relative to `mvp-gate-5` for consent and Stop, bounded recovery, diagnostic privacy, Media 112/114 ordering and the streaming lifecycle. No additional actionable defects were reported. The separately identified delay publishing the first successful video write was excluded from that review. Review scope did not include subsequent changes, hardware verification or release approval.

## Startup and recovery review

The owner reported a delay after sharing approval. The candidate moves the stream worker off the main actor, times post-approval milestones, reports progress and publishes the first completed video write immediately. A filtered run in a restricted test environment failed to create a VideoToolbox encoder with code -12908. The same 19 transport tests at `bf4941a` passed twice with normal Mac framework access, including once in a fresh build directory.

Static review of `c89578c` identified a gap between cancellation and capture submission, background continuation before the first successful video write, and first-write timing that included main-actor delay. A follow-up review of `1f65b047a3fa4e033705b425d25b45a64e250f2c` found all three addressed. The review covered the changed source and tests. It did not run the picker or establish physical behavior. See [post-consent startup](../PAIRING_WIFI.md#gate-6-post-consent-startup) for the timing definitions.

## Host listener allocation

At `1f65b04`, all 181 Swift and 61 Python tests passed. The legacy fourth video fixture then exited with `listenerFailed` before receiving any pulls. The legacy fixture selected ports from the system's ephemeral range. The actual conflict was not identified. Commit `3b10100` switches that fixture to the existing loopback allocator, which checks four ports together outside the usual Mac outbound range. It never retries a failed exchange. All four legacy video cases passed on the next integrated run at `6c11261`.

## Integrated startup build

The complete `python3 Tools/verify_capture_probe.py` run passed from a fresh local clone of `6c11261f0758750d5082b4615d898e8b6e69abab`. Its tracked tree stayed clean. The merged tree at `428509e` was identical. The only change after the static review at `1f65b04` was the legacy host port selection described above.

- 61 Python tests and 181 Swift tests across nine targets passed. Tests include cancellation before start, late callbacks, recovery watchdog cancellation, early backgrounding and consent-relative timing.
- SDK checks, legacy and dashboard TCP cases, repeated starts, TLS receiver cases, independent decoding and explicit failure-path checks passed.
- All 10 simulator UI tests passed. Xcode built and analyzed the simulator and unsigned generic iPhone targets. The integrated verifier checked the permissions of both built applications.

The UI tests cover app controls and admission. The simulator did not authorize physical screen sharing or join the bike network. A signed device retest is needed to assess the freeze.

## Acceptance boundary

The [Mac-only procedure](../EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) uses a moving synthetic image and TCP loopback. It cannot establish continuous iPhone capture, radio reliability, battery use, thermal behavior, TFT rendering, cellular coexistence or automatic recovery on a real dashboard. The physical 30-minute criterion remains open. Extended parked testing is deferred. See the [short device checks](../../product/TESTING_GUIDE.md#parked-checks) for startup, recovery and diagnostic export.

## Recovery and toggle verification

The seven-case Mac recovery suite passed at `d1230b1`. After interrupt cleanup, the wrapper passed again. The full Swift run at `5c7d688` explicitly set `RECOVERY_PYTHON` and passed all 188 tests with no skips. All 69 Python tests passed.

| Scenario | Validated decoded frames |
|---|---:|
| Disabled recovery | 8 |
| Stop during recovery | 8 |
| Early disconnect | 0 |
| Resume | 16 |
| Twice | 16 |
| Stall | 16 |
| Recovery timeout | 8 |

The timeout case stalled the second wake and checked `.recoveryTimeout` within 19–25 seconds. Static review found no blockers in its scope.

At `73d253c`, simulator build and analysis passed along with 10 UI tests, including the recovery switch on/off/on. The unsigned generic iOS build and analysis passed at `5c7d688` after the checked Sendable warning fix.

These local results do not establish hosted CI or physical automatic recovery. The [owner retest](../HARDWARE_INTEGRATION.md#ec-bike-014-connection-and-recovery-toggle-retest) reported the hang before the toggle mitigation. The [later owner retest](../HARDWARE_INTEGRATION.md#ec-bike-015-recovery-toggle-responsiveness) reported no hang.

## Diagnostics preview verification

At `d925599`, all 190 Swift tests passed with no skips, including the seven loopback JSON checks using `RECOVERY_PYTHON`. All 69 Python tests passed after the documentation update.

The simulator preview test parsed the Stopped JSON, checked `schemaVersion` 1 and cleared the report. It did not tap **Share JSON** or use real content. Signed phone export remains pending.

Simulator build and analysis passed, as did the unsigned generic iPhone Release build and analysis. Both app permission checks passed and the binary fixture was absent. The earlier nonfatal invalid frame dimension warning when opening Pairing also appeared in this run. Independent static review found no blockers.
