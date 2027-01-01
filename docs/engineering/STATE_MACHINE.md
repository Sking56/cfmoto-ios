# Session lifecycle

The [Gate 1 review](verification/GATE_1_HARDENING.md) covers the synthetic negotiation core. The following describes the current app's live workflow. UI labels come from three owners. A capture state and a network state can change at different times.

| Owner | State and responsibility |
|---|---|
| `WiFiConnectionModel` | Main actor. Owns pairing, join, SSID checks, discovery, transport admission, retry and the final report. |
| `ScreenCaptureProbe` | Main actor. Owns picker, stream and cleanup. The capture output queue offers valid frames to a one-slot mailbox. |
| `EasyConnectTestSession` | Serial transport queue. Owns one attempt, callback listeners, evidence, negotiation, paced video requests and ordered writes. |

## Starting

1. Import a valid pairing plan. Join or verify the network. A pending system apply keeps the model busy until the callback settles, including after Stop.
2. Mirror requires explicit consent. Reserve the model before the picker. A cancelled picker releases admission without starting network setup. Wait for a complete frame after capture starts.
3. Allow for the [fresh join window](PAIRING_WIFI.md#gate-6-fresh-join-check). Check the exact SSID, discover one EasyConnect service and recheck the SSID. Stop on setup backgrounding or page exit.
4. Start listeners and open the wake connection. Validate the private Wi-Fi endpoint and callback peers. A positive wake reply and five pieces of dashboard evidence are required before video start. The strict synthetic profile has nine steps.
5. Accept Media 112, enqueue 113 and enter Streaming. This state precedes the first video pull. Only Media 114 schedules an encoded response. [Repeated starts](EASYCONNECT_PROTOCOL.md#repeated-video-starts) preserve per-socket order and request a new keyframe.

## Streaming and teardown

The selected duration starts at the first queued frame. A successful write is local transport evidence. The owner must observe the TFT to confirm rendering. An established session may continue when the navigation app becomes foreground. This requires at least one successful video write. An opted-in recovery of a previously established stream may also continue. Backgrounding after Media 112 but before the first successful write stops setup. A stalled transport, encoder failure, lost consent and explicit Stop are separate events.

A connection or send failure after a successful frame can enter [bounded recovery](PAIRING_WIFI.md#gate-6-diagnostics-and-recovery) if enabled. An attempt generation keeps stale callbacks from mutating a later attempt. The existing capture grant, peer constraints and first-frame deadline survive the transport change. A fresh transport renegotiates and requests a keyframe. Successful resumption is counted after a new completed video write.

The picker remains on the main actor. A dedicated serial worker owns the stream and its output, including synchronous setup and shutdown calls. Cancellation and start submission share a lock. An already submitted start must settle before teardown, and a late start cannot reopen frame admission. An uncertain stop blocks reuse until confirmed termination.

Stop closes frame admission, cancels pending timers and network operations and settles owned resources. When the window expires, the transport stops taking new pulls and allows pending writes to drain. Final capture cleanup may briefly outlast the transport status. Starting a new capture remains disabled until cleanup settles. A blocked capture timeout may require relaunch. A new manual start resets the report and requests consent again.

See [hardware observations](HARDWARE_INTEGRATION.md) for the observed lock behavior, manual restart and intermittent startup failure.
