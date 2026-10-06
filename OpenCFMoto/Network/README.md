# Network

`CaptureReceiver.swift` is an opt-in, finite TLS development receiver client. It accepts only explicit private IPv4 Wi-Fi endpoints in the phone UI, pins the receiver certificate and authenticates with a one-run token. This is not the production EasyConnect transport, association, routing or bike identity implementation. See [probe boundary](../../docs/engineering/CAPTURE_RECEIVER.md).

`EasyConnectSession.swift` adds a separate asynchronous, pull-only synthetic dashboard session around the existing protocol core. It prepares phone-side callback listeners before wake, filters the selected simulator peer, and ends after twelve generated frames or thirty seconds. Its invented identity is not bike authentication. See [simulator boundary and checks](../../docs/engineering/EASYCONNECT_SIMULATOR.md).
