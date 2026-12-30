# Evanth AI

The app is called Jarvis (bundle id local.jarvis).

An open source AI assistant for the Mac, with an iPhone companion. Press **⌥Space** over any app and a glass bar opens.
It answers in place, can act in your apps, and asks before doing anything serious.

## Features

- **Glass bar over every app.** Ask a question, summarize selected text (⌥⇧Space), or paste the answer back into the
  app you're in.
- **Acts in apps, safely.** Clicks, types, opens apps and runs shell commands. Sending, posting, deleting, paying or
  `sudo` always ask **Allow / Deny** first. **⌥Esc** stops any task from anywhere.
- **Your day.** Apple Calendar and Reminders, a morning brief, and mail triage that only archives, never deletes.
- **Voice.** Wake word, natural speech, and on-device speech recognition.
- **Memory, rules and history.** Learns your preferences, and everything can be undone. Blocked apps and words are
  never read or touched.
- **Background tasks and routines.** Run tasks in the background, or schedule them.
- **iPhone app.** Pair with a QR code to chat, approve steps and run routines from your phone. Includes widgets, a Live
  Activity and a share extension.
- **Private by default.** Data stays on your Mac as local JSON. Your API key lives in the Keychain.

## Requirements

- macOS 14 or later on Apple silicon
- Xcode (with the Swift 6 toolchain) for the Mac and iPhone apps
- Node.js 22+ and npm for the dev checks
- [XcodeGen](https://github.com/yonaskolb/XcodeGen) and SwiftLint: `brew install xcodegen swiftlint`
- A Claude API key

## Setup

### Mac app

```bash
git clone <repo-url> ~/Projects/evanth-ai
cd ~/Projects/evanth-ai
npm install          # dev tools: oxlint and Prettier
./mac/build.sh       # builds the app and installs it into ~/Applications
./mac/test.sh        # runs the Mac logic tests
```

Self-update looks for the source at `~/Projects/evanth-ai`. To keep it elsewhere, run
`defaults write local.jarvis projectFolder ~/path/to/repo`.

### iPhone app

```bash
cd ios && xcodegen   # generates the Xcode project
open JarvisPhone.xcodeproj
```

In Xcode, choose your own team under **Signing & Capabilities** (or set `DEVELOPMENT_TEAM` in `ios/project.yml`), then
run it on your phone. See [docs/ios.md](docs/ios.md) for pairing.

### Add your API key

Open the Mac app, go to **Settings**, and paste your Claude API key. It is stored in the Keychain only.

## Layout

| Folder     | What's in it                                                           |
| ---------- | ---------------------------------------------------------------------- |
| `mac/`     | The Mac app: `sources/`, `tests/`, `resources/`, `build.sh`, `test.sh` |
| `ios/`     | The iPhone app, its widgets, share extension and tests                 |
| `web/`     | Static web pages                                                       |
| `docs/`    | All the Markdown docs                                                  |
| `scripts/` | Dev tooling                                                            |
| `LICENSE`  | Apache License 2.0                                                     |
| `NOTICE`   | Attribution notices                                                    |

## Docs

| Doc                                                        | What's in it                                               |
| ---------------------------------------------------------- | ---------------------------------------------------------- |
| [docs/product.md](docs/product.md)                         | What the product is for                                    |
| [docs/rules.md](docs/rules.md)                             | Rules for design, code and file structure. Read first      |
| [docs/system-and-features.md](docs/system-and-features.md) | Every feature, and how the system works                    |
| [docs/developer.md](docs/developer.md)                     | Setup, toolchain, settings, files and code health          |
| [docs/flow.md](docs/flow.md)                               | How requests, tools and approvals flow                     |
| [docs/ios.md](docs/ios.md)                                 | The iPhone app                                             |
| [docs/plan.md](docs/plan.md)                               | Product plan and phases                                    |
| [docs/core-problems.md](docs/core-problems.md)             | Open product problems and proposed fixes                   |
| [docs/research.md](docs/research.md)                       | Research notes                                             |

## Contributing

Run `npm run check` and `./mac/build.sh` before sending a change.

## License

Licensed under the [Apache License 2.0](LICENSE). See [NOTICE](NOTICE).
