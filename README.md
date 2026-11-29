# Simmer

A small AlDente-style menu bar app that caps your MacBook's charge level to reduce battery wear.

## How it works

Two layers:

1. **macOS native charge limit** (Apple Silicon, macOS 26+). This is the private `PowerUI.framework` "Manual Charge Limit", which accepts
   80/85/90/95/100% only. It needs no root, and macOS enforces it even when nothing is running. Simmer always sets it as a ceiling.
2. **Root helper** (`simmerd`, optional, installed from the menu). It enforces everything else by toggling exactly three things:
   - SMC `CHIE`: cut the power adapter (`08`) so the Mac runs from battery while plugged in, or restore it (`00`)
   - SMC `ACLC`: MagSafe LED (`03` green, `04` amber, `00` system)
   - `pmset lowpowermode`

This firmware has no pure "pause charging" key (`CHTE`/`CH0B`/`CH0C` are gone, and `CHLT` is read-only), so anything that stops
charging below the native limit does it by running on battery:

| Feature | Behaviour |
|---|---|
| Limits below 80% / off-step | **Sailing**: run on battery from the limit down to limit − range, then charge back up |
| Discharge / Automatic discharge | Run on battery until the charge reaches the limit |
| Discharge with lid closed | Off by default: discharge and sailing pause in clamshell mode |
| Keep awake while discharging | Idle-sleep assertion while a discharge runs |
| Heat protection | Cut the adapter above the threshold, resume 2 °C below it |
| Stop charging while sleeping | Cut the adapter on sleep. Otherwise the adapter stays on during sleep and the native ceiling bounds the charge |
| MagSafe LED | Amber while charging, green otherwise |
| Low Power Mode | On while on battery, or below a threshold |
| Top up | Lifts the native limit to 100%, and the helper stands down until full |
| Calibration | Charge to 100% → rest 60 min on the adapter → discharge to 15% → back to the limit. The Mac is kept awake, and progress survives restarts |
| Schedule | Rules like "Fri 08:00: top up", "weekdays 22:00: set limit 60%", or discharge/calibrate. Run by the app, and missed runs fire within 6 h |

When the bundled helper differs from the installed one, the panel offers **Update helper…**.

Safety: the helper restores the adapter on exit, when you unplug, and below 10%. Settings live in
`/Library/Application Support/Simmer/config.json` (writable by admins only). The helper writes `status.json` next to it
and logs to `/var/log/simmer.log`. Physical adapter presence is read from SMC `AC-W`, because IOKit reports
"unplugged" while `CHIE` cuts the adapter.

## Build & run

```sh
./scripts/install-app.sh        # build, copy to /Applications and relaunch
./scripts/build-app.sh          # build only -> dist/Simmer.app, dist/simmerctl
open dist/Simmer.app      # or copy it to /Applications first (recommended for Launch at login)
```

## CLI

```sh
dist/simmerctl status          # battery %, health, cycles, current limit
dist/simmerctl limit 85        # set the limit
dist/simmerctl limit off
dist/simmerctl full            # charge to 100% once, then macOS restores the limit
dist/simmerctl smc CHIE CHTE   # read SMC keys
```

## Caveats

- This uses a private Apple API, so a future macOS update could change or remove it.
- Run only one charge-limiting app at a time (quit AlDente). Both write the same system setting.
- The app keeps the native limit in sync with the helper's config, so top-up, calibration and schedules need the app running (it launches at login).

## Battery health history

The helper records battery usage around the clock into `/Library/Application Support/Simmer/history/`
(`daily.jsonl` holds one line per finished day, `today.json` the day in progress): time above 80% and 90%, time at or above 35 °C,
average charge and temperature, time plugged in and charging, plus a daily capacity snapshot (macOS Maximum Capacity,
nominal and design mAh, and cycles). **Settings → Battery Health** shows it as stat tiles, a lifespan projection (a linear fit,
after 30 days of data) and charts. Click the stats row in the popover to open it.

For UI previews with sample data, set `SIMMER_HISTORY_DIR=<dir>`.

## Notifications & icon

The app notifies you when the charge limit is reached (once per plug-in), when charging pauses because the battery is hot,
and when a top-up, discharge or calibration finishes. Toggle this under *MagSafe, power & alerts*.
The menu bar icon and the app icon are the same mark, drawn in `Sources/SimmerApp/SimmerGlyph.swift`. `build-app.sh` renders the `.icns` with `Simmer --render-icon <dir>` + `iconutil`.

## Tests

`swift test` runs the charge-policy unit tests. `scripts/hw-test.sh` (root, plugged in) probes the SMC keys on real hardware.
