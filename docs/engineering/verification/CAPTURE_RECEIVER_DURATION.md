# Capture receiver duration boundary

Date: 2026-10-05. Candidate `016a3c3116f28cb91028abebf2670cffb37de864`, based on primary main `e3cfeca64a7460dbb52f93ff85193158ac136f27`, branch `codex/capture-receiver-duration`. Mac-only receiver/tests change; Gate 3 remains open. [Owner result](../HARDWARE_INTEGRATION.md#cap-phone-013-legible-larger-source-with-receiver-timeout), [private test guide](../CAPTURE_PREVIEW.md).

## Report And Diagnosis

Owner reports STOPPED / media_header / timeout / 691 decoded / elapsed 43.899 seconds. Phone source 800 x 1600, raw crop 736 x 1600, upright crop 1600 x 736 and fit 0.5 accompany sharper, legible preview. Follow-up confirms continued movement until the preview closed, no specified receiver timeframe, final Idle/Stopped, one encoder reset at submit and error `receiver test stopped (connection)`. This is quality/geometry and terminal-state evidence, not a clean receiver PASS or measured FPS.

The receiver normally runs for 30 seconds after accepting a connection; reported elapsed time includes the preceding connection wait. The old loop checks that deadline only before pulling, then uses the same absolute deadline for frame reads. A duration expiry while waiting at an empty next-frame boundary raises an undifferentiated TimeoutError instead of reaching normal STOP/decoder finalization. A socketpair regression reproduces that defect on the old source after a modeled validated decode. The owner result is consistent with this defect, but does not establish whether that specific timeout was duration or idle expiry.

## Scope And Guards

`exact` distinguishes absolute duration expiry from earlier idle timeout with a TimeoutError subclass holding only the consumed-byte count. It retains the ten-second per-read cap and uses the remaining duration captured before receiving; a delayed idle timeout is not reclassified just because its handler runs after the deadline. No media deadline is renewed or extended.

Only zero-consumed media-header duration expiry after at least one independently validated decoder acknowledgment enters normal finalization. STOP must send successfully and the decoder must finish with exit zero; existing count/geometry checks remain. Partial header/body, authentication/decoder expiry, early idle timeout, EOF, invalid data, no decoded frames, STOP-send failure, decoder exit/finish timeout and preview user close remain failures. User close retains the `preview_closed` category. This is finite-test completion, not a continuity/quality guarantee, retry or reconnect.

No phone, project/plist, capture dimensions, layout revision, image transform, wire/parser/authentication/bitrate, Stop/reset policy, permission or media persistence is changed. The receiver command and 5..60-second bounds remain unchanged; no iPhone reinstall is needed for this Mac-only increment.

## Verification

Coordinator 22 focused receiver tests and all 53 portable Python tests PASS. Twelve added tests cover the old-source red/new-source green socketpair duration boundary, partial headers/body, no decoded frames, decoder finish/timeout, STOP-send failure, preview close, duration versus early/delayed idle timeout, fragmented byte-count-only diagnostics, authentication/decoder expiry and cleanup/sanitized reports. Socketpair framing tests use a modeled decoder acknowledgment and mocked process, not actual TLS or phone pixels.

`Tools/verify_capture_receiver.py` exits 0: all 90 Swift tests and ten existing actual synthetic TLS/decode cases PASS (BGRA, NV12, fragmented commands, wrong pin/token, BGRA/NV12 preview, bad-ready, unknown-command, idle deadline). Those positive cases use their existing frame bound; they are regression checks, not a full TLS duration-boundary test or physical completion proof. No new native simulator/UI/device build is required by unchanged phone/UI source; the source-resolution native evidence remains historical at its exact revision.

Ramanujan independently approves exact `016a3c3116f28cb91028abebf2670cffb37de864` against `e3cfeca64a7460dbb52f93ff85193158ac136f27`, with no actionable findings. Bundled Python 3.12.14 passes all 53 portable tests including 22 receiver tests. Three isolated synthetic TLS boundary checks pass: clean header expiry completes and partial header/body expiry remains failure. Their decoder is mocked, so these establish TLS timeout/framing behavior, not independent media decoding or phone completion. The reviewer confirms unchanged idle classification, STOP-send/decoder-finish requirements, preview close, cleanup and sanitized reports; no edits, personal-settings access, phone capture or real-pixel inspection.

Ignored evidence is preserved in primary `build/CaptureReceiverDuration/016a3c3/`: `cfmoto-receiver-duration-{red,focused,python,host}.log`. The initial red remains distinct from the final PASS. Repository validation and whitespace checks PASS. No actual receiver code, screen pixels, destinations, signing values or owner image is saved; no push/tag/hosted-CI claim.

## Local Integration

Source/evidence checkpoint `36dce6d` merges into primary local main at `c99bfa24f10d40c00490d65ed474cb90eb5d5225`, retaining `codex/capture-receiver-duration`. Executable/package/test/tool source is byte-identical to approved `016a3c3`; phone/UI/Swift/project/plist sources are unchanged from base `e3cfeca`. Personal project/plist edits remain unstaged and the existing workspace is untouched. Structured signing preservation passes before/after integration and final checks, without exporting personal values.

Integrated primary repeats all 53 portable Python tests, 90 Swift tests, ten synthetic TLS cases and repository validation successfully. Ignored logs are `build/CaptureReceiverDuration/016a3c3/integrated-main-{python,host,repository}.log`. No second native device/UI build or signed install/capture is claimed. The current primary receiver script is ready for the private rerun; installed Layout revision 4 and Mac tool binaries need no reinstall/rebuild for this change.

## Physical Follow-Up

Rerun the same receiver command from the integrated primary checkout with a fresh private code and Full Display consent. Keep the installed revision-4 phone app, unlocked/screen on, and compare motion/readability in portrait/both landscapes. Let the finite run end without manually closing the window; leave Maps landscape until then. Report Mac result, final phone Status/Receiver/reset/error fields and any freeze. PASS remains independent decode/finalization only, not complete Gate 3 visual/lifecycle/long-duration or TFT acceptance.

Later owner result, 2026-10-05: [CAP-PHONE-014](../HARDWARE_INTEGRATION.md#cap-phone-014-clean-receiver-completion-after-duration-correction) reports PASS / 672 decoded / 800 x 384, Receiver Stopped / Status Idle, text receiver test finished and no other errors. This supports clean finite completion after the Mac-only correction handoff, not proof of which deadline path ran or why the earlier attempt timed out. Exact executed/installed revisions, current motion/dimensions/reset/consent fields and measured sharing-indicator/counter stability were not supplied; the earlier 691-run values remain separate. No code change is required by this success report. Remaining physical Stop/cancel/fresh-consent restart/navigation coverage is listed in the [test guide](../CAPTURE_PREVIEW.md#remaining-checks); Gate 3 stays open, no new push/tag.

Subsequent lifecycle result: [CAP-PHONE-015](../HARDWARE_INTEGRATION.md#cap-phone-015-early-stops-and-manual-restart-behave-as-expected) records owner-expected STOPPED for in-app/system early stops and PASS on manual restart. Follow-up explicitly confirms phone Idle/Stopped, sharing-indicator disappearance, ten-second unchanged counters for both stops and reset counters after manual restart. Those observations strengthen terminal/restart evidence without assigning prior frame counts or native reset values to the new cases. Waze is available, not tested. Picker cancellation and Waze/per-direction visual checks remain the immediate private follow-up; no implementation change or new acceptance tag.
