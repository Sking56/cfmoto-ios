# Gate 6 Mac verification

Gate 6 remains open. The [hardware record](../HARDWARE_INTEGRATION.md#ec-bike-013-five-minute-projection-and-first-connection-delay) covers the owner's separate five-minute mirror and manual restarts. No motorcycle, phone or captured user screen was used in the following Mac checks.

## Environment and isolation

Apple silicon, macOS 27.0.1, Xcode 27.0 build 27A266a, Swift 6.4 and Python 3.12.16. The endurance process used a Git archive of `a413f61b6a8d3d636b1ad40b3d8030c428b605a8` and its own build directory. Work on the app, test wrapper and documentation did not alter its inputs. Integrated checks used separate local clones that exclude the owner's uncommitted signing and Xcode workspace settings.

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

## Acceptance boundary

The [Mac-only procedure](../EASYCONNECT_SIMULATOR.md#mac-only-display-stress-test) uses a moving synthetic image and TCP loopback. It cannot establish continuous iPhone capture, radio reliability, battery use, thermal behavior, TFT rendering, cellular coexistence or automatic recovery on a real dashboard. The physical 30-minute criterion remains open. Extended parked testing is deferred. See the [short device checks](../../product/TESTING_GUIDE.md#parked-checks) for startup, recovery and diagnostic export.
