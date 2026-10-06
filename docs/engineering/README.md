# Engineering index

The controlling brief is ../../CFMoto_IOS_MVP_V1.md. Read STATUS.md, MVP_TASKS.md, and PRODUCT_REQUIREMENTS.md first. Research precedes architecture and implementation; product claims follow verification.

Documents: OPENCFMOTO_RESEARCH.md, EASYCONNECT_PROTOCOL.md, IOS_PLATFORM.md, NETWORKING.md, LICENSING.md, SYSTEM_ARCHITECTURE.md, VIDEO_PIPELINE.md, STATE_MACHINE.md, TEST_ARCHITECTURE.md, DASH_SIMULATOR.md, HARDWARE_INTEGRATION.md, SECURITY_PRIVACY.md, RISKS.md, DECISIONS.md, AGENT_WORKFLOW.md.

Resume using [Mac handoff](MAC_HANDOFF.md). Exact reviewed/merge revisions are in [Gate 0](verification/GATE_0.md) and [cross-review](verification/CROSS_REVIEW.md). Architecture and Gate 1 core are integrated; historical checks are recorded in [hardening verification](verification/GATE_1_HARDENING.md). [Gate 2 synthetic video evidence](verification/GATE_2_HOST.md) and [capture-probe checks](verification/CAPTURE_PROBE.md) record their separate scopes; [status](STATUS.md) records integration/checkpoint state. [Gate 3 finite readiness](verification/GATE_3_READINESS.md) records owner-reported phone-to-Mac Waze capture and lifecycle results; physical TFT mirroring remains unverified.

The finite [LAN receiver](verification/CAPTURE_RECEIVER.md) and [private preview guide](CAPTURE_PREVIEW.md) retain a separate, opt-in boundary from the bike protocol. Owner-reported finite decode/readable moving Waze output and stop/cancel/manual-restart checks now pass. Revision-linked closeout remains separate; no new Gate 3 tag, upload, endurance or TFT claim.

Gate 4 preparation includes the validated [synthetic simulator profile](EASYCONNECT_SIMULATOR.md) and a separate [offline legacy identity candidate](LEGACY_IDENTITY.md). Identity recovery against an independent host implementation is not bike authentication, signed-phone crypto evidence or TFT acceptance; [identity review and verification](verification/LEGACY_IDENTITY.md) retain those limits.

The [pairing/Wi-Fi probe](PAIRING_WIFI.md) adds a separate foreground ordinary-AP setup and zero-payload endpoint check; [candidate verification](verification/PAIRING_WIFI.md) distinguishes model/native compilation from actual signing/radio/TFT acceptance.
