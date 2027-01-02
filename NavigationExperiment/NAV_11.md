# NAV-11 · Dashboard guidance

[Nav11](Nav11.xcodeproj) installs separately from [Nav10](NAV_10.md). Sign the Nav11 target locally. Its settings and cache start fresh. The app retains the NAV-10 live map and projection controls.

## What changes

- **11A** eases the displayed distance along the route toward each accepted GPS match over 0.15 to 0.7 seconds. The camera never advances past the match. Large corrections, fix gaps, maneuver transitions and deviations reset interpolation. Heading still uses the existing course filter. The countdown and turn location use the latest match throughout.
- **11B** adjusts zoom based on speed, turn type and distance. Highway exits start their approach earlier and retain a wider view close to the exit. A brief hold between nearby turns reduces unnecessary zoom changes.
- **11C** gives major roads stronger outlines, increases label contrast in both themes and omits steep labels. Attribution remains in the map.
- **11D** enlarges the maneuver arrow and adds a **THEN** column when the next turn follows within 150 meters. The primary turn must be within 250 meters or 12 seconds of travel, whichever is farther, capped at 500 meters. The second distance is measured from the first turn. The preview uses the immediately following instruction and disappears during rerouting, deviation or uncertain guidance.

## Mac comparison

Use the public sample already prepared for NAV-10. On a fresh checkout, run `python3 Tools/Nav7Provider.py --download` once for that fixture. From the checkout root run

```sh
swift run Nav7Preview --guidance
swift run Nav7Preview --guidance --day
```

Open `build/Nav7/guidance.png` and `build/Nav7/guidance-day.png`. Each run renders 36 headings and saves the first 800 × 400 frame. The route overlay is a synthetic layout example on a public tile. It does not follow actual streets. Use `--native` instead of `--guidance` for a map-only comparison with the previous build.

## Hardware follow-up

Check day and night legibility on the parked dashboard. A stationary test can confirm layout and locked projection, but cannot establish camera smoothness through corners or the timing of back-to-back instructions. The Mac tests check those transitions with synthetic GPS inputs. This build has no change to route selection, location warnings or map download limits.

The rider reported a bike test pass on the 2024 450NK, with results comparable to NAV-10. The longest video write gap was 0.081 seconds. Cornering and closely spaced maneuvers remain unverified on the bike.
