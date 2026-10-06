# Installation

There is no downloadable iOS build or App Store release. This is a development prototype, not verified motorcycle compatibility.

Open the primary `OpenCFMoto.xcodeproj` on a Mac with an iOS 27+ SDK, choose the OpenCFMoto scheme and an iOS 27+ simulator or your physical iPhone, then build/run. Retain your local development team and signing settings. Unsigned native builds and synthetic simulator UI checks pass; earlier finite capture/simulator phone tests are separate from the new pairing/Wi-Fi device checks.

The reviewed pairing/Wi-Fi increment requests Hotspot Configuration and Access WiFi Information. The signed provisioning profile must authorize both; availability depends on [Apple program membership](https://developer.apple.com/help/account/reference/supported-capabilities-ios/). If Xcode reports a capability/provisioning error, stop and share only the sanitized error, not account identifiers or credentials. Do not strip entitlements to claim joining works.

Start with the [import-only phone check](../engineering/PAIRING_WIFI.md#first-phone-check-without-the-bike-qr), which needs no bike QR. Real joining, camera/privacy behavior and TFT projection remain unverified. See the [verification record](../engineering/verification/PAIRING_WIFI.md#local-integration) and [repository README](../../README.md) for the tested scope and build tools.
