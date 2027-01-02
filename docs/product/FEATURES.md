# Features

[Ride Display](../../NavigationExperiment/NAV_13.md) is an experimental combined build. It adds a continuous dashboard map, destination comparison by map or list, route guidance and a separate phone mirroring mode.

## Observed on the owner's 450NK

- Import the MotoPlay pairing QR, check the matching Wi-Fi network and find the dashboard.
- Display a ten-second **HELLO 450NK** test pattern with a moving marker.
- Share the full screen and view Waze upright in portrait and landscape.
- Stop projection, return to the normal dashboard and restart manually.

See the [hardware log](../engineering/HARDWARE_INTEGRATION.md) for observations and the intermittent startup issue.

## Gate 6 controls awaiting full device verification

Mirroring defaults to **Until stopped**. Home shows active status and **Stop**. Use **Settings** to opt into one reconnect attempt. **Mirroring diagnostics** offers 1, 5, 15 and 30-minute diagnostic runs, performance counters and JSON export after teardown. See the [testing guide](TESTING_GUIDE.md).

Open **Settings → Developer Tools** for capture metadata, the Mac receiver and simulated dashboard tests. **Settings → Connection Details** shows raw handshake information. Start with **Scan QR** on home, check the network name and tap **Join Wi-Fi**. **Advanced Pairing** provides URL import and additional checks. Return home to mirror.
