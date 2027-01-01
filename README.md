# Even Keel

[![CI](https://github.com/treasure567/evenkeel/actions/workflows/ci.yml/badge.svg)](https://github.com/treasure567/evenkeel/actions/workflows/ci.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)
![macOS 15+](https://img.shields.io/badge/macOS-15%2B-lightgrey.svg)
![Apple Silicon](https://img.shields.io/badge/Apple%20Silicon-MacBook-lightgrey.svg)

A free, open-source menu bar app that keeps your MacBook's battery healthy. It stops charging at a level you choose, such as 80%, and your Mac runs straight from the charger after that.

Batteries wear fastest when they sit at 100% for hours, and when they are hot. If your Mac is plugged in most of the day, a lower limit keeps the battery lasting longer.

<p align="center">
  <img src="docs/screenshots/popover-light.png" width="360" alt="The Even Keel menu bar window: battery at 95%, draining to an 80% limit, with the charge limit slider and quick options">
  &nbsp;&nbsp;
  <img src="docs/screenshots/popover-dark.png" width="360" alt="The same window in dark mode">
</p>

## Features

Every option in the app has a one-line explanation next to it. The names below are the ones you see in the app.

| In the app | What it does |
| --- | --- |
| Stop charging at | Charging stops at a level you choose, 20–100%. The Mac keeps running from the charger, so nothing changes in how you use it. Three quick choices: Longest life (60%), Everyday (80%), Full (100%). |
| Drain to limit | If the battery is above your limit, for example after a full charge, the charger is paused and the Mac runs on battery until it gets down to the limit. |
| Keep draining with the lid closed | Lets "Drain to limit" continue with the lid closed, for example with an external display. |
| Let it drift | After reaching the limit, the battery may drop a few percent before charging starts again, instead of topping up every 1%. |
| Pause when hot | Charging pauses while the battery is above a temperature you set, and resumes 2 °C lower. |
| Charge to 100% once | For a day away from power. Your limit comes back after you unplug. |
| Recalibrate | If the percentage seems wrong: uses the battery down to 15%, charges to 100%, rests there for an hour, then comes back down to your limit. Keep the charger connected. |
| Schedule | Charge to 100%, recalibrate, or change the limit on chosen days and times. |
| Stay awake until the limit is reached | While the Mac sleeps, charging can't be stopped, so this keeps the Mac awake only while it charges toward the limit. The screen still turns off. |
| Don't charge while the Mac sleeps | Pauses charging for the whole sleep, so the limit is never passed. |
| Low Power Mode | Leave it to macOS, turn it on while draining, or turn it on when the battery is low. |
| MagSafe light | Green: resting at your limit. Orange: charging. Off: draining. |
| Shortcuts | Set Charge Limit, Turn Battery Protection On or Off, Turn Drain to Limit On or Off, Charge to 100% Once, Recalibrate Battery, Get Battery Status. |
| Menu bar icon | Icon and/or percentage, five icon styles, and a small status symbol. Settings › Appearance explains each symbol. |
| Menu bar window | Choose which sections it shows. The battery bar marks where charging stops. |

<p align="center">
  <img src="docs/screenshots/settings-charging-light.png" width="480" alt="The Charging tab of Even Keel's settings, with an explanation under every option">
</p>

## Requirements

- A MacBook with Apple Silicon (M1 or later).
- macOS 15 Sequoia or later.
- Tested on an Apple Silicon MacBook running macOS 26.6. Intel Macs use different charging controls and are not supported.

## Install

Even Keel is not notarized yet, so for now you build it yourself. It takes about a minute and needs Xcode 16 or later.

```bash
git clone https://github.com/treasure567/evenkeel.git
cd evenkeel
xcodebuild -project EvenKeel.xcodeproj -scheme EvenKeel -configuration Release -derivedDataPath build/DerivedData build
ditto "build/DerivedData/Build/Products/Release/Even Keel.app" "/Applications/Even Keel.app"
open "/Applications/Even Keel.app"
```

Click the Even Keel icon in the menu bar, then **Set Up Even Keel**. macOS asks for your password once, to install the small background helper that switches charging on and off.

Then turn off **Optimized Battery Charging** (System Settings › Battery › the (i) button next to Battery Health). It is macOS's own charge pause, and it can get in the way of "Charge to 100% once" and Recalibrate. Even Keel's General settings tab has a button that opens the right page.

## Uninstall

Open Even Keel's settings, go to **General**, and click **Uninstall Helper**. Charging goes back to macOS control straight away. Then quit Even Keel and move it to the Trash.

From Terminal:

```bash
sudo "/Applications/Even Keel.app/Contents/MacOS/evenkeel-helper" --uninstall
```

## How it works

- `Helper/` is `evenkeel-helper`, a root LaunchDaemon. It reads the battery from IOKit every 10 seconds and on every power change, runs the charging rules, and writes three SMC keys:
  - `CHTE`: charging on or off.
  - `CHIE`: power adapter on or off (used by "Drain to limit").
  - `ACLC`: MagSafe light.

  Older firmware uses `CH0B`/`CH0C` and `CH0I` instead; the helper picks whichever keys exist. It keeps running when the app is closed.
- `App/` is the SwiftUI menu bar app. It talks to the helper over a Unix socket at `/var/run/app.evenkeel.helper.sock`. The helper only accepts connections from root and from the user who installed it.
- `Sources/EvenKeelCore/` holds the charging rules (`Engine.swift`), schedule, settings and message types. It is compiled into both targets. The rules are plain functions, so the tests run without touching hardware.

### Safety

- Before the Mac sleeps, the helper always switches the adapter back on, so nothing can drain while it isn't watching.
- It never drains below 5%.
- If an SMC write fails, it switches the adapter back on.
- When the helper stops, it switches the adapter back on and gives the MagSafe light back to macOS. It leaves the charge stop in place, so a Mac shut down at its limit doesn't charge to 100% while off.
- Uninstalling switches everything back to macOS control.
- While the Mac is shut down, the firmware is in charge and may charge past the limit.

Even Keel changes low-level charging settings. It is provided as is, without warranty; see [LICENSE](LICENSE).

## Command line

```bash
"/Applications/Even Keel.app/Contents/MacOS/evenkeel-helper" --probe
```

`--probe` needs no root. It prints the battery and the current values of the charging keys, which is the most useful thing to include in a bug report.

## Files on the system

| Path | What |
| --- | --- |
| `/Library/PrivilegedHelperTools/app.evenkeel.helper` | Helper binary (root-owned) |
| `/Library/LaunchDaemons/app.evenkeel.helper.plist` | launchd job |
| `/Library/Application Support/EvenKeel/settings.json` | Settings |
| `/Library/Application Support/EvenKeel/state.json` | "Charge to 100% once", recalibration and drift state |
| `/Library/Logs/EvenKeel/helper.log` | Log |

## Contributing

Bug reports, ideas and pull requests are welcome. Start with [CONTRIBUTING.md](CONTRIBUTING.md). Please follow the [Code of Conduct](CODE_OF_CONDUCT.md), and report security problems privately as described in [SECURITY.md](SECURITY.md).

## License

[MIT](LICENSE)
