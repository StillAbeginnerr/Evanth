# Jarvis: Developer Guide

Everything a developer needs to build, run, test, lint and change Jarvis: the toolchain, the commands, every
environment variable, setting, file, port and term used in the code.

- How the system fits together, with diagrams and change recipes: [`flow.md`](flow.md)
- What the product does, feature by feature: [`system-and-features.md`](system-and-features.md)
- iPhone app details: [`ios.md`](ios.md)

_Last updated: 2026-12-11_

---

## 1. What Jarvis is, technically

| Part            | What it is                                                                                                                                                                                                                                         | Where                                                                        |
| --------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| **Mac app**     | A native macOS menu-bar app in Swift 6 (SwiftUI + AppKit). It has **no Xcode project and no Swift Package**: `mac/build.sh` compiles every file in `mac/sources/` (all subfolders) with one `swiftc` call. Logic is in `backend/`, views in `ui/`. | `mac/sources/`                                                               |
| **iPhone app**  | A native SwiftUI app (iOS 17+) with a widget extension and a Share extension. The Xcode project is generated from `ios/project.yml` by XcodeGen.                                                                                                   | `ios/`                                                                       |
| **Logic tests** | A tiny test runner (no XCTest) for the pure-logic Mac files.                                                                                                                                                                                       | `mac/tests/main.swift`, `mac/test.sh`                                        |
| **Web pages**   | Static landing and launch pages, plain HTML/CSS/JS with no build step.                                                                                                                                                                             | `web/`                                                                       |
| **AI**          | The Claude Messages API over HTTPS, called directly with `URLSession` (Swift has no official SDK).                                                                                                                                                 | `mac/sources/backend/agent/` (`ChatSession+Streaming.swift`, `Claude.swift`) |
| **Storage**     | JSON files in `~/Library/Application Support/Jarvis/`, settings in `UserDefaults`, secrets in the Keychain.                                                                                                                                        | `mac/sources/backend/store/`                                                 |

There is no server and no database. The Mac app is the only "backend": the iPhone talks straight to it.

---

## 2. Repository layout

```
jarvis/
├── mac/                     The Mac app
│   ├── sources/             One swiftc module, ~10k lines, one job per file
│   │   ├── main.swift       App shell: menu bar, hotkeys, windows
│   │   ├── backend/         Logic: agent/, phone/, store/, system/, voice/, today/, learning/, common/
│   │   └── ui/              Views: bar/, settings/, overlays/, common/
│   ├── tests/main.swift     Logic tests for Endpoint.swift + Models.swift
│   ├── resources/           App icon (.icns + 1024 px PNG)
│   ├── build.sh             Build, sign and install the Mac app into ~/Applications
│   └── test.sh              Compile and run the Mac logic tests
├── ios/                     The iPhone app
│   ├── project.yml          XcodeGen spec: targets, Info.plist keys, entitlements
│   ├── app/                 App target: App entry, core/ (state, background), ui/ (screens)
│   ├── shared/              Compiled into app + widgets + share: client, pairing, signing, models
│   ├── widgets/             Home/Lock Screen widget + Live Activity
│   ├── share/               Share-sheet extension ("Share to Jarvis")
│   └── tests/               XCTest unit tests for the iPhone app
├── web/                     Static web pages (landing, launch, product docs page, phone screenshots)
├── docs/                    Markdown docs
│   ├── system-and-features.md   Feature reference
│   ├── rules.md                 Strict rules for design, code quality and structure
│   ├── developer.md             This file
│   ├── flow.md                  How the system fits together
│   ├── ios.md                   iPhone app details
│   ├── plan.md                  Product plan and phases
│   ├── core-problems.md         Product problems and proposed fixes (relay, setup, positioning)
│   └── research.md              Research notes
├── scripts/lint-web.mjs     Runs oxlint on the inline <script> blocks in web/*.html
├── README.md                Product summary
├── CLAUDE.md                Project rules for AI agents (stays at the top so Claude Code finds it)
├── LICENSE                  Apache License 2.0
├── NOTICE                   Attribution notices
├── package.json             Lint/format scripts (npm is only used for dev tools)
├── .swiftlint.yml           SwiftLint rules
├── .swift-format            swift-format style
├── .oxlintrc.json           oxlint rules for the web/ JavaScript
├── .prettierrc.json         Prettier style for HTML and Markdown
└── .editorconfig            Editor defaults (UTF-8, LF, 4-space Swift, 2-space web/JSON/YAML)
```

---

## 3. Toolchain and setup

| Tool                       | Version used                                | Needed for                                                  | Install                  |
| -------------------------- | ------------------------------------------- | ----------------------------------------------------------- | ------------------------ |
| Xcode / Command Line Tools | Xcode 27.2, Swift 6.4                       | `swiftc`, `swift format`, iOS builds                        | App Store                |
| macOS                      | 14+ to run, built on 27.x                   | —                                                           | —                        |
| XcodeGen                   | any                                         | Generating `ios/JarvisPhone.xcodeproj`                      | `brew install xcodegen`  |
| SwiftLint                  | 0.65                                        | Swift lint                                                  | `brew install swiftlint` |
| swift-format               | bundled with the toolchain (`swift format`) | Swift formatting                                            | —                        |
| Node.js + npm              | Node 22+                                    | Running oxlint and Prettier                                 | `brew install node`      |
| oxlint, Prettier           | see `package.json`                          | Web lint and formatting                                     | `npm install`            |
| Claude Code CLI (`claude`) | optional                                    | `/claude` questions and self-update                         | see Claude Code docs     |
| `ant` CLI                  | optional                                    | Sign in with a Claude Console account instead of an API key | —                        |
| Tailscale                  | optional                                    | Reaching the Mac from the phone away from home              | —                        |

First time:

```bash
cd ~/Projects/evanth-ai
npm install          # oxlint + prettier into node_modules/
brew install swiftlint xcodegen
```

> **The project path.** Self-update (`SelfUpdate.project`) looks for the repo at `~/Projects/evanth-ai`. To keep it
> elsewhere, run `defaults write local.jarvis projectFolder ~/path/to/repo`, or Settings → Improve → Update Jarvis
> itself won't find it. See [flow.md § 9](flow.md#9-self-update-jarvis-changes-its-own-code).

---

### Renaming the product

What people see and hear comes from one setting per app:

| App                         | Change                                    | Then                             |
| --------------------------- | ----------------------------------------- | -------------------------------- |
| Mac                         | `NAME="…"` near the top of `mac/build.sh` | `./mac/build.sh`                 |
| iPhone, widget, share sheet | `BRAND_NAME: …` in `ios/project.yml`      | `cd ios && xcodegen`, then build |

Code reads it as `Brand.name` (`mac/sources/backend/common/Brand.swift`, `ios/shared/Brand.swift`), and the wake word
follows it. Bundle ids, Keychain names, the data folder, the iCloud Drive folder, `jarvis://` links and the
`X-Jarvis-*` headers deliberately keep their names (rule C9), so a rename never breaks an install or a paired phone.
The docs and web pages are prose: rename them with find and replace. Icons: the menu bar ring is `BrandMark`
(`ui/common/BrandMark.swift`), the Mac Dock icon is `mac/resources/AppIcon.icns` (master: `AppIcon-1024.png`, 2048 px),
and the iPhone icon (light, dark and tinted) is in `ios/app/Assets.xcassets/AppIcon.appiconset`.

## 4. Everyday commands

| Command                                                                                                                           | What it does                                                                                                                                                                         |
| --------------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `./mac/build.sh`                                                                                                                  | Compiles `mac/sources/**/*.swift` with `swiftc -O -target arm64-apple-macosx14.0`, writes `Info.plist`, signs, quits the running Jarvis and installs to `~/Applications/Jarvis.app`. |
| `open ~/Applications/Jarvis.app`                                                                                                  | Run it.                                                                                                                                                                              |
| `open -a Jarvis --args --show`                                                                                                    | Run and open the bar straight away.                                                                                                                                                  |
| `open -a Jarvis --args --demo`                                                                                                    | Run with a sample conversation in the bar (for screenshots and UI work).                                                                                                             |
| `./mac/test.sh`                                                                                                                   | Compiles `backend/voice/Endpoint.swift`, `backend/agent/Models.swift`, `backend/learning/ClaudeLimit.swift`, `backend/common/Brand.swift` and `mac/tests/*.swift` into `mac/build/jarvis-tests` and runs it.                                             |
| `swiftc -typecheck -target arm64-apple-macosx14.0 $(find mac/sources -name '*.swift')`                                            | Fast type-check without building (what self-update uses).                                                                                                                            |
| `cd ios && xcodegen`                                                                                                              | Regenerate the Xcode project after changing `project.yml` or adding/removing iOS files.                                                                                              |
| `xcodebuild test -project ios/JarvisPhone.xcodeproj -scheme JarvisPhone -destination 'platform=iOS Simulator,name=iPhone 17 Pro'` | iPhone unit tests.                                                                                                                                                                   |
| `npm run lint`                                                                                                                    | SwiftLint + oxlint.                                                                                                                                                                  |
| `npm run check`                                                                                                                   | Lint, then the Mac logic tests. Run this before every commit.                                                                                                                        |

### Lint and format scripts (`package.json`)

| Script           | Tool                                                 | Scope                                      | Changes files? |
| ---------------- | ---------------------------------------------------- | ------------------------------------------ | -------------- |
| `lint:swift`     | SwiftLint (`.swiftlint.yml`)                         | `Sources`, `Tests`, `ios/*` Swift          | no             |
| `lint:swift:fix` | SwiftLint autocorrect                                | same                                       | **yes**        |
| `lint:web`       | oxlint (`.oxlintrc.json`) via `scripts/lint-web.mjs` | inline `<script>` in `web/**/*.html`       | no             |
| `format:swift`   | swift-format (`.swift-format`)                       | all Swift                                  | **yes**        |
| `format:web`     | Prettier (`.prettierrc.json`)                        | `web/**/*.html`, root and `docs/` Markdown | **yes**        |
| `format:check`   | both formatters in check mode                        | as above                                   | no             |
| `lint` / `check` | combinations                                         | —                                          | no             |

**Why each tool:**

- **SwiftLint** catches readability problems: oversized files, functions and types, needless complexity, unused
  imports, `count == 0` instead of `isEmpty`. Its size limits are what keep the architecture readable (see § 12).
- **swift-format** is Apple's formatter, bundled with Swift, so it needs no extra install and always matches the compiler.
- **oxlint** is a fast JavaScript linter. It only reads `.js`/`.ts` files, so `scripts/lint-web.mjs` copies each
  inline `<script>` from `web/*.html` into a temp file (keeping line numbers) and maps results back to
  `web/<page>.html:line:col`.
- **Prettier** formats HTML and Markdown.

**The formatters have not been applied yet.** Running them now would touch nearly every file (about 1,400 Swift
changes, all docs pages). Do it once, in its own commit with no other changes, so `git blame` stays useful:
`npm run format && ./mac/test.sh && ./mac/build.sh`, then commit as "Format the codebase". After that, keep it clean with
`npm run format:check`.

**Deliberate SwiftLint exceptions** (in `.swiftlint.yml`, with reasons):

- `reduce_boolean` is off: the access-code and signature checks in `PhoneRelay.swift` use `reduce` on purpose,
  because `allSatisfy` stops early and would leak timing. Don't "fix" them.
- `optional_data_string_conversion` is off: `String(decoding:as:)` never fails, which is right for process output.
- `identifier_name`, `force_unwrapping`, `force_cast`: the code uses short local names (`d`, `p`, `s`) and force-unwraps
  constant URLs by design.

---

## 5. Environment variables

Jarvis reads almost nothing from its own environment: its settings live in `UserDefaults` (§ 6). Environment
variables matter in three places: what Jarvis **sets** for the commands it runs, what it **removes**, and the
**debug-only** variables of the iPhone app.

### 5.1 Set by Jarvis for child processes (Mac)

| Variable                                                                           | Value                                                                                      | Set in                                               | Why                                                                                                   |
| ---------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------ | ---------------------------------------------------- | ----------------------------------------------------------------------------------------------------- |
| `PATH`                                                                             | `/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin:~/.local/bin:` + inherited | `Shell.run`, `SelfUpdate.env()`, `ClaudeCodeCLI.run` | Apps launched from Finder get a bare PATH; this finds Homebrew, `claude`, `node`, `bun`.              |
| `NONINTERACTIVE`                                                                   | `1`                                                                                        | `Shell.run`                                          | Homebrew never waits for keyboard input.                                                              |
| `CI`                                                                               | `1`                                                                                        | `Shell.run`                                          | Many CLIs (npm, bun, test runners) skip prompts and colours.                                          |
| `SUDO_ASKPASS`                                                                     | path to a temp script                                                                      | `Vault` → `Shell.run`                                | `sudo -A` reads the Mac password from this helper instead of a terminal.                              |
| `JARVIS_ASKPASS_FILE`                                                              | path to a temp file holding the password                                                   | `Vault`                                              | The askpass script `cat`s this file; it is deleted after the command. Claude never sees the password. |
| `GIT_AUTHOR_NAME`, `GIT_AUTHOR_EMAIL`, `GIT_COMMITTER_NAME`, `GIT_COMMITTER_EMAIL` | `Jarvis` / `jarvis@localhost` **only if not already set**                                  | `SelfUpdate.env()`                                   | Self-update snapshot commits work even without a git identity.                                        |

### 5.2 Removed by Jarvis

| Variable                                    | Where                                  | Why                                                                |
| ------------------------------------------- | -------------------------------------- | ------------------------------------------------------------------ |
| `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` | `AntAuth.run` (calls to the `ant` CLI) | A stray key in the environment would override the Console sign-in. |

Jarvis itself **does not read `ANTHROPIC_API_KEY`**. The API key comes from the Keychain (§ 8).

### 5.3 iPhone app, debug builds only

Read in `AppModel.init` (inside `#if DEBUG`) and `Background.swift`. Release builds ignore them. When launching
in the simulator with `xcrun simctl launch`, prefix each with `SIMCTL_CHILD_`.

| Variable             | Example                                                          | Effect                                                                       |
| -------------------- | ---------------------------------------------------------------- | ---------------------------------------------------------------------------- |
| `JARVIS_PAIR_LINK`   | `jarvis://pair?host=127.0.0.1&port=51789&token=…&tls=51790&fp=…` | Pairs on launch (the simulator has no camera to scan the QR code).           |
| `JARVIS_TAB`         | `today` · `routines` · `mac`                                     | Opens that tab.                                                              |
| `JARVIS_CHAT`        | a chat id from the Mac                                           | Opens that chat (needs pairing).                                             |
| `JARVIS_SCREENSHOTS` | `1`                                                              | No permission prompts and no notifications, for clean App Store screenshots. |

```bash
SIMCTL_CHILD_JARVIS_PAIR_LINK="jarvis://pair?host=127.0.0.1&port=51789&token=<code>&tls=51790&fp=<fingerprint>" \
SIMCTL_CHILD_JARVIS_TAB=mac xcrun simctl launch booted local.jarvis.phone.dev
```

### 5.4 Build settings (iOS, `project.yml`)

| Setting                    | Meaning                                                                                                                        |
| -------------------------- | ------------------------------------------------------------------------------------------------------------------------------ |
| `DEVELOPMENT_TEAM`         | Your Apple team id. Empty means simulator-only builds.                                                                         |
| `JARVIS_ID`                | `local.jarvis.phone.<team>` (or `.dev` with no team). Bundle id of the app; extensions append `.widgets` / `.share`.           |
| App Group                  | `group.$(JARVIS_ID)`: shared storage for app, widgets and Share extension. Exposed to code as Info.plist key `JarvisAppGroup`. |
| Keychain group             | `$(AppIdentifierPrefix)$(JARVIS_ID).shared`: shared access code. Info.plist key `JarvisKeychainGroup`.                         |
| `SWIFT_STRICT_CONCURRENCY` | `complete` (Swift 6 mode). Every cross-actor value must be `Sendable`.                                                         |

---

## 6. Settings (`UserDefaults`, domain `local.jarvis`)

Read or reset one from the terminal: `defaults read local.jarvis <key>` / `defaults delete local.jarvis <key>`.

| Key                                         | Type · default                         | Used by                      | Meaning                                                     |
| ------------------------------------------- | -------------------------------------- | ---------------------------- | ----------------------------------------------------------- |
| `modelID`                                   | String · `claude-haiku-5-5`            | `ModelCatalog`               | Selected Claude model.                                      |
| `customModels`                              | Data (JSON)                            | `ModelCatalog`               | Models added in Settings → Model.                           |
| `monthlyBudget`                             | Double · 5                             | `Store`                      | Budget warning in dollars.                                  |
| `webSearchOn`                               | Bool · true                            | `Store`                      | Adds the server-side `web_search` tool.                     |
| `quickActionsOn`                            | Bool · true                            | `Store`, `QuickActions`      | Bubble next to selected text.                               |
| `showThinking`                              | Bool · true                            | `AnswerCard`, `Bar`          | Show the "Thinking…" row.                                   |
| `glassOpacity`                              | Double · 0                             | `Bar`, `Views`               | Glass opacity slider.                                       |
| `sidePane`                                  | Bool                                   | `main.swift`, `Agent`        | Dock the bar on the right edge.                             |
| `studyMode`                                 | Bool                                   | `main.swift`, `Bar`, `Agent` | Blur the screen behind the bar.                             |
| `barX`, `barTop`                            | Double                                 | `main.swift`                 | Remembered bar position.                                    |
| `codeFolder`                                | String · `~/Projects/my-project`       | `Agent`                      | Default folder for `ask_claude_code`.                       |
| `projectFolder`                             | String · `~/Projects/evanth-ai`        | `SelfUpdate`, `Learning`     | Where the app's own source lives, for self-update.          |
| `pauseSeconds`                              | Double                                 | `Voice`                      | Silence before dictation sends.                             |
| `wakeWordOn`                                | Bool · true                            | `WakeWord`                   | "Hey Jarvis".                                               |
| `speakFirst`                                | Bool · true                            | `Announcer`                  | Morning brief and spoken alerts.                            |
| `hudOn`                                     | Bool · true                            | `HUD`                        | Glowing ring overlay.                                       |
| `briefMail`                                 | Bool · true                            | `Today`                      | Include unread Apple Mail in the brief.                     |
| `briefingOn`, `briefingTime`, `briefingDay` | Bool · true, Int minutes · 480, String | `BriefingScheduler`          | Daily briefing notification and the last day it ran.        |
| `learnEachTask`                             | Bool · true                            | `Evolve`                     | Review every task and write lessons.                        |
| `lastReflection`                            | Date                                   | `Learning`                   | Last weekly reflection.                                     |
| `leadProfile`                               | String                                 | `Store`                      | Lead-finder ideal-user profile.                             |
| `phoneRelayOn`                              | Bool · false                           | `PhoneRelay`                 | Watch the iCloud Drive request folder.                      |
| `phoneServerOn`                             | Bool · false                           | `PhoneServer`                | Listen on ports 51789/51790.                                |
| `phoneServerToken`                          | String (20 chars)                      | `PhoneServer`                | The iPhone access code.                                     |
| `vaultSaved`                                | Bool                                   | `Vault`                      | Whether a Mac password is in the Keychain.                  |
| `keychainResavedStableSigning`              | Bool                                   | `Keychain`                   | One-time re-save of the API key under the stable signature. |
| `next-<prefix>`                             | Int                                    | `Store.nextID`               | Counters for short ids (`m1`, `r4`, …); never reused.       |

---

## 7. Data files (`~/Library/Application Support/Jarvis/`)

All are pretty-printed JSON with ISO-8601 dates, written atomically by `Store.save` every time the matching
`@Published` property changes. Safe to inspect; quit Jarvis before editing by hand.

| File                                      | Swift type                  | Contents                                                                        |
| ----------------------------------------- | --------------------------- | ------------------------------------------------------------------------------- |
| `memory.json`                             | `[MemoryItem]`              | Facts Jarvis remembers.                                                         |
| `rules.json`                              | `[RuleItem]`                | Standing instructions (on/off).                                                 |
| `history.json`                            | `[HistoryEntry]`            | Action log with optional `UndoOp`.                                              |
| `usage.json`                              | `[UsageRecord]`             | Tokens, searches and cost per API call.                                         |
| `conversations.json`                      | `[Conversation]`            | Past chats (180 days, up to 1,000).                                             |
| `commands.json`                           | `[CustomCommand]`           | User slash commands.                                                            |
| `app-styles.json`                         | `[AppStyle]`                | Per-app writing styles.                                                         |
| `blocked-apps.json`, `blocked-words.json` | `[String]`                  | Privacy blocks.                                                                 |
| `always-allowed.json`                     | `[AlwaysAllowEntry]`        | "Always allow" grants (never money/delete/send).                                |
| `routines.json`, `routine-runs.json`      | `[Routine]`, `[RoutineRun]` | Schedules and results.                                                          |
| `leads.json`                              | `[Lead]`                    | Lead-finder results.                                                            |
| `usage-signals.json`                      | `[UsageEvent]`              | Learning signals (local only).                                                  |
| `suggestions.json`                        | `[Suggestion]`              | Improvements waiting for Apply.                                                 |
| `lessons.json`                            | `[Lesson]`                  | Lessons from task reviews, added to every prompt.                               |
| `auto-continue.json`                      | `[PendingContinue]`         | Chats paused at Claude Code's usage limit, resumed after the reset.             |
| `phone-tls.p12`                           | PKCS#12                     | Self-signed TLS identity for port 51790 (mode 0600, passphrase `jarvis-local`). |

Other locations:

- `~/Library/Logs/Jarvis/voice.log`: dictation and endpointing log (`VoiceLog`).
- `~/Library/Mobile Documents/com~apple~CloudDocs/Jarvis/{Requests,Replies}`: iCloud Drive phone relay.
- `~/Library/LaunchAgents/local.jarvis.plist`: the launch-at-login agent (`Mac.swift`).

---

## 8. Secrets (Keychain)

| Service                                               | Holds                                        | Code                                                |
| ----------------------------------------------------- | -------------------------------------------- | --------------------------------------------------- |
| `local.jarvis.anthropic-api-key`                      | Claude API key                               | `Keychain` in `Store.swift`, cached once per launch |
| `local.jarvis.mac-password`                           | Mac password for `sudo`                      | `Vault.swift`, unlocked with Touch ID for 1 hour    |
| `local.jarvis.phone` (iPhone, account `jarvis.token`) | Access code, shared with the Share extension | `ios/shared/Pairing.swift`                          |

**Auth order** (`enum Auth`): Keychain API key → `x-api-key` header; otherwise the `ant` CLI's short-lived token →
`Authorization: Bearer`. If neither exists Jarvis opens Settings on launch.

**Signing.** `mac/build.sh` signs with the identity **"Jarvis Local Signing"** if it exists in your keychain, otherwise
ad-hoc. Ad-hoc signing changes the code signature on every build, so macOS forgets the Accessibility, Screen Recording
and Keychain permissions each time. Create a self-signed code-signing certificate with that name in Keychain Access
(Certificate Assistant → Create a Certificate → Code Signing) to keep them.

---

## 9. Network surface

| Port / URL                              | Protocol                            | Auth                                       | Purpose                                             |
| --------------------------------------- | ----------------------------------- | ------------------------------------------ | --------------------------------------------------- |
| `https://api.anthropic.com/v1/messages` | HTTPS, SSE streaming                | API key or bearer                          | All AI calls.                                       |
| `:51789`                                | plain HTTP over `NWListener`        | `X-Jarvis-Token` header **or** a signature | Siri Shortcut (`POST /ask`) and older phone builds. |
| `:51790`                                | HTTP over TLS (self-signed, pinned) | signature                                  | The iPhone app.                                     |

Both ports accept connections **only from private addresses** (LAN, link-local, Tailscale `100.64.0.0/10`, this Mac);
see `PhoneServer.isPrivate`. Requests: headers up to 64 KB, bodies up to 48 MB.

**Request signing** (`PhoneSigning`, mirrored in `ios/shared/Signing.swift`):

```
canonical = METHOD \n path?query \n unix-time \n nonce \n hex(sha256(body))
X-Jarvis-Signature = hex(HMAC-SHA256(key: access code, canonical))
headers: X-Jarvis-Time, X-Jarvis-Nonce (8–64 chars), X-Jarvis-Signature
```

Rejected if the time is more than 5 minutes off or the nonce was seen in the last 10 minutes.

**Pairing link:** `jarvis://pair?host=<mac>&port=51789&token=<code>&tls=51790&fp=<sha256 of cert>`.

**Endpoints** (`PhoneServer.api`, all under `/api/`): `GET status`, `GET briefing`, `POST chat`, `GET chat/{id}`,
`POST chat/{id}/{decide|stop|new|rate}`, `GET chats`, `POST chats/{id}/resume`, `GET routines`,
`POST routines/{id}/run`, `GET runs`, `GET leads`, `POST leads/{id}` (status), `GET events[/{since}]`, `POST now/{id}/{decide|stop}`,
`POST allow-hour`, `GET|POST always-allow`, `GET memory`, `GET rules`, `GET history`, `GET settings-summary`,
`GET screen?w=&q=` (JPEG with `ETag`, `304` when unchanged). Plus `POST /ask` (plain text answer).

---

## 10. Claude API usage

| Setting             | Value                                                                       | Where                        |
| ------------------- | --------------------------------------------------------------------------- | ---------------------------- |
| Default model       | `claude-haiku-5-5` (switchable: Sonnet 5.5, Opus 5.5, Fable 5.2, custom)    | `Models.swift`               |
| `anthropic-version` | `2026-10-21`                                                                | `ChatSession.streamOnce`     |
| `anthropic-beta`    | `thinking-binding-controls-2026-08-01`                                      | same                         |
| `max_tokens`        | 16000                                                                       | same                         |
| Thinking            | `adaptive`, summarized display when supported                               | `ChatSession.thinkingConfig` |
| Effort              | `output_config.effort = medium`                                             | same                         |
| Prompt caching      | top-level `cache_control: ephemeral`                                        | same                         |
| Server tools        | `web_search_20260318`, `max_uses: 5` (when `webSearchOn`)                   | same                         |
| Client tools        | ~31 tools, see [flow.md § 4](flow.md#4-tools-what-claude-can-do-on-the-mac) | `ChatSession.tools`          |

Quick actions, learning, briefings and lesson reviews use the smaller one-shot helper `enum Claude`
(`QuickActions.swift`): no tools, no streaming.

---

## 11. Glossary

| Term                                                    | Meaning here                                                                                                                                                    |
| ------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **Glass bar**                                           | The floating capsule opened with ⌥Space (`BarView`, hosted in `JarvisPanel`). Grows into the answer card.                                                       |
| **`NSPanel`, non-activating**                           | A floating window that can take typing without making Jarvis the active app, so the app underneath keeps focus.                                                 |
| **Carbon hotkeys**                                      | `RegisterEventHotKey`: the old but only reliable API for global shortcuts (⌥Space, ⌥⇧Space, ⌥Esc).                                                              |
| **Accessibility (AX)**                                  | macOS API to read and press other apps' controls. `UIElements` turns a window into a list `e1, e2, …`.                                                          |
| **`AXManualAccessibility` / `AXEnhancedUserInterface`** | Attributes Jarvis sets so Electron and Chromium apps expose their controls.                                                                                     |
| **`CGEvent`**                                           | Synthetic keyboard and mouse events (typing, pasting, clicking a point).                                                                                        |
| **EventKit**                                            | Apple Reminders and Calendar access (`Today.swift`).                                                                                                            |
| **Agent loop**                                          | Send → stream → run tool calls → send results → repeat, until Claude stops asking for tools (`ChatSession.converse`).                                           |
| **Turn**                                                | One streamed API response: its content blocks, stop reason and token counts.                                                                                    |
| **Tool use / tool result**                              | Claude's request to run a tool, and the content Jarvis returns for it.                                                                                          |
| **Server tool**                                         | A tool Anthropic runs (web search). Can end a turn with `pause_turn`.                                                                                           |
| **Frozen system prompt**                                | The system prompt and tool list are fixed per conversation (`frozenSystem`, `frozenTools`); later memory/rule changes are appended as a system message instead. |
| **Risky / serious step**                                | An action whose description contains a word from `riskyWords` (send, post, delete, pay…). Needs approval.                                                       |
| **Protected step**                                      | Money or deleting (`protectedWords`). Always asks, even with "Allow for 1 hour", "Always allow" or secretary mode.                                              |
| **Allow for 1 hour**                                    | `Store.allowUntil`: skip approval for non-protected risky steps for an hour.                                                                                    |
| **Always allow**                                        | Per-action grants in `always-allowed.json`; never covers protected actions, sends, `git push`, `rm`, `kill`.                                                    |
| **App lane**                                            | `AppLane`: a lock so only one task at a time moves the mouse and types.                                                                                         |
| **Background task**                                     | A message starting with `&`: its own `ChatSession`, up to 4 at once (`BackgroundTasks`).                                                                        |
| **Routine**                                             | A scheduled instruction (`Routine`), run headless by `Routines` every 30 s tick.                                                                                |
| **Secretary mode**                                      | A routine flag letting it take non-protected risky steps without asking.                                                                                        |
| **Remote session**                                      | A `ChatSession` with `remote = true` (iPhone chats, background tasks): approvals don't pop up the Mac bar.                                                      |
| **Checkpoint**                                          | Every 200 agent steps the loop asks "Keep going?" (routines and remote sessions pause instead).                                                                 |
| **Endpointing**                                         | Deciding when the user has finished speaking (`Endpoint.swift`, pure logic, tested).                                                                            |
| **Lesson**                                              | A one-line learning from a task review (`Evolve`), injected into every later system prompt.                                                                     |
| **Reflection**                                          | Weekly review of usage signals that proposes rules, commands, styles, memory or feature ideas (`Learning`).                                                     |
| **Self-update**                                         | Jarvis runs `claude -p` on its own repo, type-checks, shows the diff, then rebuilds on Install (`SelfUpdate`).                                                  |
| **Vault**                                               | The Mac password in the Keychain, passed to `sudo` through `SUDO_ASKPASS`.                                                                                      |
| **Pairing**                                             | The phone scans `jarvis://pair?…`; stores host/ports/fingerprint in the App Group and the code in the Keychain.                                                 |
| **Certificate pinning**                                 | The phone only trusts the TLS certificate whose SHA-256 matches `fp` from pairing.                                                                              |
| **HMAC signing**                                        | Each phone request is signed with the access code so the code never travels and requests can't be replayed.                                                     |
| **App Group**                                           | Shared container between the iPhone app and its extensions.                                                                                                     |
| **Live Activity**                                       | Lock Screen / Dynamic Island card while Jarvis works (ActivityKit).                                                                                             |
| **BGTaskScheduler**                                     | iOS background refresh (`local.jarvis.phone.refresh`) used for "Jarvis needs you" notifications.                                                                |
| **XcodeGen**                                            | Generates the `.xcodeproj` from `project.yml`; don't edit the project file by hand.                                                                             |
| **`@MainActor`**                                        | Most app classes run on the main thread; long work goes through `Task.detached` / `background {}`.                                                              |
| **`ObservableObject` + `@Published`**                   | SwiftUI state. Many are singletons (`.shared`).                                                                                                                 |

---

## 12. Conventions and code health

**The rules** for design, code quality and file structure are in [`rules.md`](rules.md). They are mandatory, and
`npm run lint:structure` checks the ones that can be checked.

**Current lint baseline** (`npm run lint:swift`): 0 errors, 94 warnings, mostly long lines in prompt strings.

The big files were split on 2026-12-12: no Swift file is over 400 lines except `main.swift` (407). How they were split
is the pattern to follow:

| Before                                                | After                                                                                                                                                                                                                                              |
| ----------------------------------------------------- | -------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `Agent.swift` (1,492 lines, a 397-line tool `switch`) | `backend/agent/`: `ChatSession.swift` plus one extension per job (`+Loop`, `+Streaming`, `+Approval`, `+Actions`), `ToolDefinitions.swift`, and `+Tools.swift` dispatching a `ToolCall` to `+AppTools`, `+MemoryTools`, `+ShellTools`, `+DayTools` |
| `PhoneRelay.swift` (984, a 200-line route `switch`)   | `backend/phone/`: `PhoneServer.swift`, `PhoneServer+Media.swift`, `PhoneAPI.swift` dispatching a `PhoneRequest` to `+Chat`, `+Routines`, `+Approvals`, `+Details`; `PhoneSigning.swift`, `PhoneTLS.swift`, `PhoneRelay.swift`                      |
| `Views.swift` (794), `Bar.swift` (690)                | `ui/settings/`: one file per page or section; `ui/bar/` and `ui/common/`                                                                                                                                                                           |
| `Store.swift` (616)                                   | `backend/store/`: `Store.swift` plus `+Memory`, `+Conversations`, `+Usage`, `+Permissions`; `StoreModels.swift`, `AlwaysAllow.swift`, `Auth.swift`                                                                                                 |

Still over the limits, to split when next touched: `converse` in `ChatSession+Loop.swift` (~90 lines) and
`NetDiag.run` (~100 lines).

**Before you commit:** follow the definition of done in [rules.md § 6](rules.md#6-definition-of-done).
