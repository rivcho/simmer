# Simmer

A small macOS menu bar app that caps your MacBook's charge level to reduce battery wear. It's free and open source.

**Website:** https://rivcho.github.io/simmer/

<p align="center">
  <img src="docs/screenshot.png" width="366" alt="The Simmer menu bar panel: on battery at 64%, charge limit set to 80%, Top up and Discharge buttons, and battery health 98%, 43 cycles, 32° and -5.0 W">
</p>

- Set a charge limit from 20% to 100%
- Discharge, top up, calibrate, and schedule changes ("weekdays 22:00: set limit 60%")
- Heat protection, stop charging while asleep, MagSafe LED and Low Power Mode control
- Battery health history with charts and a lifespan projection

## Requirements

- An Apple Silicon MacBook running **macOS 26 or later**

## Install

1. Download the `.dmg` from the [latest release](https://github.com/rivcho/simmer/releases/latest).
2. Open it and drag **Simmer** into **Applications**.
3. Open Simmer from Applications. It appears in the menu bar.

Simmer is signed and notarized by Apple, so it opens without security warnings.

Limits of 80% and above work right away. For limits below 80% and the other features, open the panel and choose
**Install helper…**. This installs a small background helper (`simmerd`) that runs as root, so macOS asks for your admin password.
When you update Simmer and its helper changes, the panel offers **Update helper…**.

> Run only one charge-limiting app at a time. Quit AlDente or similar apps first: they write the same system setting.

## Features

<p align="center">
  <img src="docs/slider.gif" width="380" alt="Animated demo of the charge limit slider moving from 80% up to 95%, down to 20% and back. From 80% the panel says macOS holds the charge at that level; below 80% it says the charge sails between the limit minus 3% and the limit.">
</p>

| Feature | Behaviour |
|---|---|
| Limits below 80% | **Sailing**: run on battery from the limit down to limit − range, then charge back up |
| Discharge / Automatic discharge | Run on battery until the charge reaches the limit |
| Discharge with lid closed | Off by default: discharge and sailing pause in clamshell mode |
| Keep awake while discharging | Prevents idle sleep while a discharge runs |
| Heat protection | Runs on battery above a temperature threshold, resumes charging 2 °C below it |
| Stop charging while sleeping | Cuts the adapter on sleep. Otherwise the native limit bounds the charge during sleep |
| MagSafe LED | Amber while charging, green otherwise |
| Low Power Mode | On while on battery, or below a threshold |
| Top up | Charges to 100% once, then goes back to your limit |
| Calibration | Charge to 100% → rest 60 min → discharge to 15% → back to the limit. Keeps the Mac awake and survives restarts |
| Schedule | Rules like "Fri 08:00: top up" or "weekdays 22:00: set limit 60%". Missed runs fire within 6 h |
| Notifications | When the limit is reached, when charging pauses for heat, and when a top-up, discharge or calibration finishes |

## Battery health

The helper records battery usage around the clock: time above 80% and 90%, time at or above 35 °C, average charge and
temperature, time plugged in and charging, and a daily capacity snapshot (Maximum Capacity, nominal and design mAh, cycles).

**Settings → Battery Health** shows it as stat tiles, charts and a lifespan projection (a linear fit, after 30 days of data).
Click the stats row in the panel to open it. The data lives in `/Library/Application Support/Simmer/history/`.

## How it works

Simmer uses two layers:

1. **The macOS native charge limit.** This is the "Manual Charge Limit" in the private `PowerUI.framework`, which accepts
   80/85/90/95/100%. It needs no root access, and macOS enforces it even when Simmer isn't running. Simmer always sets it as a ceiling.
2. **The root helper** (`simmerd`, optional). It handles everything else by toggling exactly three things:
   - SMC `CHIE`: cut the power adapter (`08`) so the Mac runs from battery while plugged in, or restore it (`00`)
   - SMC `ACLC`: the MagSafe LED (`03` green, `04` amber, `00` system)
   - `pmset lowpowermode`

Current Apple Silicon firmware has no pure "pause charging" SMC key (`CHTE`/`CH0B`/`CH0C` are gone and `CHLT` is read-only),
so anything that stops charging below the native limit does it by running on battery.

Physical adapter presence is read from SMC `AC-W`, because IOKit reports "unplugged" while `CHIE` cuts the adapter.

### Safety

The helper restores the power adapter when it exits, when you unplug, and when the battery drops below 10%.

| What | Where |
|---|---|
| Settings (writable by admins only) | `/Library/Application Support/Simmer/config.json` |
| Helper status | `/Library/Application Support/Simmer/status.json` |
| Helper log | `/var/log/simmer.log` |

Top up, calibration and schedules are run by the app, so keep it running (it launches at login).

## Command line

`./scripts/build-app.sh` also builds `dist/simmerctl`:

```sh
dist/simmerctl status          # battery %, health, cycles, current limit
dist/simmerctl limit 85        # set the native limit
dist/simmerctl limit off
dist/simmerctl full            # charge to 100% once, then macOS restores the limit
dist/simmerctl smc CHIE ACLC   # read SMC keys
```

## Uninstall

1. Open **Settings → Charging helper** and choose **Uninstall…**. The helper restores the power adapter as it stops.
2. Quit Simmer and delete `/Applications/Simmer.app`.
3. Optionally, delete your settings and history: `sudo rm -rf "/Library/Application Support/Simmer"`.

The native macOS charge limit stays at its last value. To clear it, run `dist/simmerctl limit off` (or set the limit to 100% in
Simmer) before deleting the app.

## Caveats

- Simmer uses a private Apple API and undocumented SMC keys. A future macOS or firmware update could change or break them.
- It is provided as-is, without warranty (see [LICENSE](LICENSE)). It changes how your Mac charges, so use it at your own risk.

## Development

To build from source you need Xcode 16 or later. `./scripts/install-app.sh` builds Simmer, copies it to `/Applications`
and launches it.

```sh
./scripts/build-app.sh   # build only: dist/Simmer.app and dist/simmerctl
swift test               # charge-policy, calibration, schedule and health-history unit tests
sudo scripts/hw-test.sh  # probe the SMC keys on real hardware (plugged in; restores CHIE and CHLT on exit)
```

- The menu bar icon and the app icon are the same mark, drawn in `Sources/SimmerApp/SimmerGlyph.swift`. `build-app.sh` renders
  the `.icns` with `Simmer --render-icon <dir>` and `iconutil`.
- For UI previews with sample health data, set `SIMMER_HISTORY_DIR=<dir>`.
- `docs/index.html` is the landing page, served by GitHub Pages.
- `./scripts/release.sh` builds `dist/Simmer-<version>.dmg`, signed with a Developer ID and notarized by Apple, so it opens
  without warnings. It needs a paid Apple Developer Program membership; the one-time setup is at the top of the script.
  Bump the version in `scripts/build-app.sh` before each release.

Issues and pull requests are welcome.

## License

Made by [Ervin Petrisevac](https://www.ervinpetrisevac.com). Released under the [MIT license](LICENSE).
