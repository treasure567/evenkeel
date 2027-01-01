# Contributing to Even Keel

Thanks for helping. Bug reports, ideas, documentation fixes and code are all welcome.

## Before you start

- **Bugs**: open an issue with the bug report form. Include your Mac model, macOS version, Even Keel version, and the output of `evenkeel-helper --probe` (see the README). Lines from `/Library/Logs/EvenKeel/helper.log` around the time of the problem help a lot.
- **Ideas and bigger changes**: open an issue first, so we can agree on the approach before you spend time on it.
- **Security problems**: don't open a public issue. See [SECURITY.md](SECURITY.md).

## Setting up

You need Xcode 16 or later on an Apple Silicon Mac.

```bash
git clone https://github.com/treasure567/evenkeel.git
cd evenkeel
swift test
xcodebuild -project EvenKeel.xcodeproj -scheme EvenKeel -configuration Debug -derivedDataPath build/DerivedData build
```

`swift test` runs the charging rules, schedule and settings tests in `Tests/EvenKeelCoreTests`. They don't touch the hardware, so they run anywhere.

To try a build on your own Mac, copy the app to `/Applications`, open it and click **Set Up Even Keel**. If you changed anything in `Helper/` or in the messages the app and helper exchange, bump `HelperInfo.version` in `Sources/EvenKeelCore/Models.swift`. The app then offers to install the new helper.

## Project layout

| Folder | What's in it |
| --- | --- |
| `Sources/EvenKeelCore/` | Charging rules (`Engine.swift`), schedule, settings, battery reading and the app–helper messages. Shared by both targets and by the Swift package used for tests. |
| `Helper/` | The root background helper: SMC access, the socket server, sleep and wake handling, install and uninstall. |
| `App/` | The SwiftUI menu bar app, settings window and Shortcuts actions. |
| `Tests/EvenKeelCoreTests/` | Swift Testing tests for `EvenKeelCore`. |

## Guidelines

- **Keep the rules testable.** Charging decisions belong in `Engine.decide`, which is a plain function of settings, battery and state. Add or update a test in `EngineTests.swift` for any change in behaviour.
- **Safety first.** The helper runs as root and controls charging. Any change must keep the guarantees listed under "Safety" in the README, for example always switching the adapter back on before sleep and on exit.
- **Plain words in the UI.** Most people don't know what "discharge" or "calibration" means. Every option gets a short title and a one-line explanation, written for someone who has never thought about batteries. Use the same names in the app, the Shortcuts actions and the README.
- **Comments explain why, not what.** Name things so the code reads on its own. Add a short comment only where the reason isn't obvious, such as a hardware quirk or an ordering constraint.
- **No new dependencies** without discussing it in an issue first.
- **Match the existing style**: four-space indentation, Swift 5 language mode, and no compiler warnings.

## Pull requests

1. Fork the repository and create a branch from `main`.
2. Make your change, with tests where it makes sense.
3. Run `swift test` and the `xcodebuild` command above. Both must pass with no warnings.
4. If the change is visible in the app, add a screenshot to the pull request.
5. Add a line to the "Unreleased" section of [CHANGELOG.md](CHANGELOG.md).
6. Open the pull request and fill in the template.

By contributing, you agree that your contributions are licensed under the [MIT License](LICENSE).
