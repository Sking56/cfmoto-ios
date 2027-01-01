# Installation from source

There is no App Store or downloadable release. These steps apply to the Gate 6 development checkout. The [tested configuration](COMPATIBILITY.md) and [requirements](REQUIREMENTS.md) describe the current scope.

1. Open `OpenCFMoto.xcodeproj` on the Mac. Select the **OpenCFMoto** scheme and your connected iPhone as the run destination.
2. In the app target's **Signing & Capabilities**, choose your development team. Use a unique bundle identifier if needed. Keep personal signing edits local.
3. Confirm the development profile supports **Hotspot Configuration** and **Access WiFi Information**. If signing fails, resolve the provisioning error before testing Wi-Fi. Keep both capabilities enabled.
4. Build and run from Xcode. On the iPhone, look for **My bike**, a generic motorcycle drawing, the **Settings** gear, **Scan QR** and **Advanced Pairing**. If you see only a prototype placeholder, check the source revision.
5. Continue with [first setup](SETUP_GUIDE.md).

An unsigned build or simulator launch cannot verify signed Wi-Fi access. Clean-install acceptance of the Gate 6 build is pending.
