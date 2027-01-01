# First dashboard connection

Start with a signed [installation](INSTALLATION.md). Park the motorcycle and open MotoPlay's pairing screen. Keep the iPhone unlocked. Silence notifications and close sensitive apps before sharing. [Privacy](PRIVACY.md) explains the connection and what others can see.

## Pair

1. Scroll near the bottom of the app's home screen and tap **Pairing & Wi-Fi**.
2. Tap the QR viewfinder (**Scan Pairing QR**) beside **Import**. Allow camera access and scan your own dashboard's pairing QR. If you already have the pairing URL, enter it in **Pairing URL** and tap **Import** instead.
3. Check that **Network** exactly matches the full network name in the iPhone's Wi-Fi list. A prefix can be part of the name. The tested configuration showed **Ordinary AP** and **WPA personal**. Do not share the URL or a screenshot of it.

## Connect

1. Leave **Dashboard IPv4 address (optional)** empty for normal discovery. An empty Router field in iOS was observed on the tested bike.
2. Tap **Join Wi-Fi** and approve the iOS prompt. If already connected, use **Verify Current Wi-Fi**. Look for **Wi-Fi verified**. The bike network can show no internet access.
3. Optionally tap **Find Dashboard** and allow local network access. **Endpoint check passed** means the app could reach the service at that moment. Mirroring discovers the service again.

## Choose a short first test

- For a connection check without screen sharing, tap **Start HELLO 450NK**. Stay on this page. Look for color bars and a moving white marker. After about ten seconds the normal TFT should return.
- For live video, select **1 min** under **Live display** and follow the [user guide](USER_GUIDE.md). The test pattern is optional.

If you leave setup, open the app again and check the network before retrying. See [troubleshooting](TROUBLESHOOTING.md) if the expected status does not appear.
