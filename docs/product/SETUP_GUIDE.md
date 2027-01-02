# First dashboard connection

For the experimental combined app, follow [NAV-13 installation](../../NavigationExperiment/NAV_13.md#install-and-choose-a-mode). The steps below apply to the original mirror app.

Start with a signed [installation](INSTALLATION.md). Park the motorcycle and open MotoPlay's pairing screen. Keep the iPhone unlocked. Silence notifications and close sensitive apps before sharing. [Privacy](PRIVACY.md) explains the connection and what others can see.

## Pair

1. On **My bike**, tap **Scan QR** when unpaired. Allow camera access and scan your own dashboard's pairing QR.
2. For URL import or additional checks, open **Advanced Pairing**. Use **Scan Pairing QR** or enter the URL in **Pairing URL** and tap **Import**.
3. Check the displayed network name before joining. The tested configuration showed **Ordinary AP** and **WPA personal**. Do not share the URL or a screenshot of it.

Scanning or importing does not join Wi-Fi. The home status shows **Pairing required**, **Ready to join** or **Wi-Fi verified**. Import alone does not verify the connection. Use **Done** to close Advanced Pairing.

## Connect

1. Leave **Dashboard IPv4 address (optional)** empty for normal discovery. An empty Router field in iOS was observed on the tested bike.
2. Tap **Join Wi-Fi** on home and approve the iOS prompt. If already connected, use **Verify Current Wi-Fi** in **Advanced Pairing**. Look for **Wi-Fi verified**. The bike network can show no internet access.
3. In **Advanced Pairing**, optionally tap **Find Dashboard** and allow local network access. **Endpoint check passed** means the app could reach the service at that moment. Mirroring discovers the service again.

Tap **Check again** to refresh the **Wi-Fi verified** checkmark, which lasts 60 seconds or until the app goes to the background and expires without disconnecting Wi-Fi.

## Choose a short first test

- For a connection check without screen sharing, open **Settings → Developer Tools**, then tap **Start HELLO 450NK**. Stay in the app. Look for color bars and a moving white marker. After about ten seconds the normal TFT should return.
- For live video, close **Advanced Pairing** with **Done** if it is open. Tap **Mirror Display to Bike** and follow the [consent steps](USER_GUIDE.md). **Until stopped** has no app timer. Tap **Stop** after confirming movement. The test pattern is optional.

If you leave setup, open the app again and check the network before retrying. See [troubleshooting](TROUBLESHOOTING.md) if the expected status does not appear.
