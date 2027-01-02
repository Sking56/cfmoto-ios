# Roadmap

| Milestone | Recorded outcome |
|---|---|
| Gates 0–2 | Research, protocol tests and synthetic H.264 video with independent decode |
| Gate 3 | Full-display capture to a Mac with Waze in the foreground |
| Gate 4 | Moving HELLO pattern and dashboard restoration on the owner's 450NK |
| Gate 5 | Short live Waze projection and manual restart on the 450NK |
| Gate 6 | In progress. Startup reliability, endurance, recovery, diagnostics, documentation and release checks |

[Hardware observations](../engineering/HARDWARE_INTEGRATION.md) and [engineering status](../engineering/STATUS.md) distinguish device results from Mac checks. Initial connection and direct restart improved by owner report, and Apple Maps projected. The owner reported successful pairing and earlier diagnostics checks. The recovery toggle freeze appears to recur after connection. Automatic recovery, physical endurance and independent clean-install acceptance remain open. No release date is set.

## Experimental navigation

Earlier standalone tests demonstrated locked projection, rerouting and live map detail on the owner's 450NK. NAV-12 introduced continuous map display without a route. [NAV-13 Ride Display](../../NavigationExperiment/NAV_13.md) brings that planner and mirroring into one experimental app. Combined device acceptance, power measurements and release review remain open.

[NAV-14](../../NavigationExperiment/NAV_14.md) adds nearby categories, distance sorting and explicit area searches to the experimental planner.

[NAV-15](../../NavigationExperiment/NAV_15.md) adds an eight-stop trip queue, automatic next-leg planning, local search and searches within the visible map. Validate the 450NK return to map and locked next-leg transitions before treating these as confirmed on hardware.

[NAV-16](../../NavigationExperiment/NAV_16.md) adds reusable trip plans, detours that preserve the original destination, and a pre-ride summary. The next combined alpha candidate is targeted after NAV-16 stabilization and the NAV-15 hardware regression checks. A candidate is for device testing. Release acceptance and power measurements remain separate.

[Ride Display Alpha 2](../../NavigationExperiment/ALPHA_2.md) combines the two modes in a separate candidate app with a revised planner and QR flow. The owner reported that the NAV-15 fixes appeared to work. Confirm the clean-install experience, locked next-leg and detour behavior on hardware before promoting this build.
