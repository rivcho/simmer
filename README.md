# ChargeManager

A small AlDente-style menu bar app that caps your MacBook's charge level to reduce battery wear.

## How it works

On Apple Silicon Macs with macOS 26 or later, macOS has a built-in **Manual Charge Limit (MCL)**, which lives in the private
`PowerUI.framework` (`PowerUISmartChargeClient`). ChargeManager drives that API directly:

- no root, no privileged helper, no kernel or SMC writes
- the limit is enforced by macOS itself, so it keeps working through sleep, and even when the app isn't running
- macOS only accepts limits of **80 / 85 / 90 / 95 / 100%**

The older SMC charge-inhibit keys (`CHTE`, `CH0B`/`CH0C`) that tools used before macOS 26 are **not present** on this firmware,
so limits below 80% aren't possible here yet. `chargectl smc` and `chargectl smc-dump` are there to investigate that.

## Build & run

```sh
./scripts/build-app.sh          # -> dist/ChargeManager.app, dist/chargectl
open dist/ChargeManager.app      # or copy it to /Applications first (recommended for Launch at login)
```

## CLI

```sh
dist/chargectl status          # battery %, health, cycles, current limit
dist/chargectl limit 85        # set the limit
dist/chargectl limit off
dist/chargectl full            # charge to 100% once, then macOS restores the limit
dist/chargectl smc CHIE CHTE   # read SMC keys
```

## Caveats

- This uses a private Apple API, so a future macOS update could change or remove it.
- Run only one charge-limiting app at a time (quit AlDente). Both write the same system setting.
