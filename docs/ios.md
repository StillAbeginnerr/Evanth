# Jarvis for iPhone

A native SwiftUI app that talks to Jarvis on your Mac. iOS 17 or later; built with Xcode 27.2 (Swift 6 language mode).

## What it does

- **Pair** by scanning the QR code in Jarvis → Settings → iPhone, or by typing the address and access code.
- **Chat**: only your messages and Jarvis's answers. Its steps, thinking and settled approvals fold into a **Show activity** row under each answer, collapsed by default. Copy, share, 👍/👎, Stop, New chat, and past chats you can resume.
- **Offline**: the last status, Today's briefing, the chat list and each chat are saved on the phone (`Application Support/offline/`). At launch and while the Mac is away they show at once, with “Offline, showing saved data from …”. They refresh when the Mac answers; a failed request never deletes them. Unpairing does.
- **Approvals**: serious steps on the Mac (send, post, delete, pay…) show up as cards. **Allow** and **Allow for 1 hour** need Face ID (or your passcode); **Deny** never does. If the phone can't confirm it's you (no passcode, Face ID locked), it says why.
- **Tabs**: Chat, Today, Routines, Mac.
- **Today**: the daily briefing (Yesterday, Today, Achieved), how many steps wait for your OK, and the daily report to share.
- **Mac → Now**: the Mac's live screen and everything running on it (your Mac chats, iPhone chats, routines, background tasks). Tap one to allow, deny or stop it. The Mac tab shows a badge when something needs you.
- **Notifications**: “Jarvis needs you” when a step waits for approval, from a background check that iOS runs every 15 minutes to a few hours (no push: that needs a paid developer account).
- **Widgets**: the Mac at a glance on the Home Screen and Lock Screen (Ready / Working / Needs you, battery).
- **Live Activity**: on the Lock Screen and in the Dynamic Island while Jarvis works. It starts while the app is open and updates while the app runs.
- **Share to Jarvis**: from any app's Share sheet, send a link or text to the Mac with an instruction (“summarize this”). The app opens that chat next time.
- **Routines**: run routines, read results, and work through the leads the lead finder saved. The Mac's screen is view only.
- **Siri**: “Hey Siri, ask Jarvis”, plus the Action button and Shortcuts.

## Security

- Newer Macs: the app connects over **HTTPS on port 51790**, pinned to the Mac's certificate fingerprint from the pairing code, and **signs every request** (HMAC-SHA256 with the access code, a timestamp and a one-time nonce). The access code never travels.
- Pairing **by hand** has no fingerprint to pin: the app trusts the first certificate it sees (scanning is safer).
- Older Macs: the plain port 51789 with the access code header, as before.
- The access code is kept in the Keychain (shared with the Share extension); the address in the App Group.

## Build and install

1. Xcode 27.2 (or later), with your Apple ID in Xcode → Settings → Accounts.
2. On the iPhone: Settings → Privacy & Security → **Developer Mode** → on (it restarts).
3. Generate the project and open it:
   ```bash
   brew install xcodegen          # once
   cd ~/Projects/evanth-ai/ios && xcodegen
   open JarvisPhone.xcodeproj
   ```
4. For **each of the three targets** (JarvisPhone, JarvisWidgets, JarvisShare) → Signing & Capabilities → **Team**: your Apple ID.
   Xcode registers the App Group (`group.local.jarvis.phone.<team>`) and Keychain group for you.
5. Plug in the iPhone, pick it as the run destination, press **⌘R**. The first time, trust the developer on the phone:
   Settings → General → VPN & Device Management.

With a free Apple ID the app stops opening after 7 days; press ⌘R again to reinstall. A paid developer account ($99/yr) removes that limit.
If Xcode refuses App Groups for your account, the app still works, but the widgets show “Open Jarvis” and Share to Jarvis can't find the pairing.

## First run

- On the Mac: Jarvis → Settings → iPhone → **Answer my iPhone directly** must be on. It says whether the encrypted connection is on.
- On the iPhone: allow **Local Network** and **Notifications** when asked. The first pairing attempt can fail while the Local Network prompt is up; just scan again.
- **Away from home:** install Tailscale on both, then Status → _Change address_ → the Mac's `100.x.y.z` address (the IP address, not the `ts.net` name).
- Already paired with an older build? Scan the code again once, to switch to the encrypted connection.

## Tests

```bash
cd ~/Projects/evanth-ai/ios && xcodegen
xcodebuild test -project JarvisPhone.xcodeproj -scheme JarvisPhone -destination 'platform=iOS Simulator,name=iPhone 17 Pro'
```

`tests/JarvisPhoneTests.swift` covers pairing-link parsing, decoding the Mac's JSON (older and newer Macs), unique ids and request signing.

## The simulator

- Xcode 27.2 has no Simulator app; open simulators in **DeviceHub** (Xcode → Open Developer Tool, or `/Applications/Xcode.app/Contents/Applications/DeviceHub.app`).
- If `simctl` or a build hangs, two simulator services may be running: `killall -9 com.apple.CoreSimulator.CoreSimulatorService`, then try again.
- Debug builds can pair and pick a tab from the launch environment, since the simulator has no camera:
  ```bash
  SIMCTL_CHILD_JARVIS_PAIR_LINK="jarvis://pair?host=127.0.0.1&port=51789&token=<code>&tls=51790&fp=<fingerprint>" \
  SIMCTL_CHILD_JARVIS_TAB=status xcrun simctl launch booted local.jarvis.phone.dev
  ```
  Release builds ignore these. Without a team the bundle id is `local.jarvis.phone.dev`.

## Files

| Path                                                 | What                                                                                                                                                               |
| ---------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `project.yml`                                        | XcodeGen project: app, widgets, Share extension, tests; Info.plist keys and entitlements                                                                           |
| `app/JarvisApp.swift`                                | App entry, tabs, links, notification taps                                                                                                                          |
| `app/core/AppModel.swift`                            | App state, status loop, chat, approving and stopping, Face ID, haptics                                                                                             |
| `app/core/AppModel+Offline.swift`                    | Showing saved data at launch and while the Mac is away                                                                                                             |
| `shared/OfflineCache.swift`                          | The offline copy of status, Today, the chat list and chats                                                                                                         |
| `app/ui/ActivityGroup.swift`                         | Folding steps under each answer behind “Show activity”                                                                                                             |
| `app/core/Background.swift`                          | Background check, notifications, widget data, Live Activity                                                                                                        |
| `app/core/Voice.swift`, `app/core/ImageShrink.swift` | Dictation and reading replies aloud; shrinking photos before upload                                                                                                |
| `app/ui/*`                                           | One file per screen or piece: Pair, Chat (`ChatView`, `ItemRow`, `ApprovalCard`, `PastChatsView`), Routines, Leads, Screen, Status, Briefing, Details, shared look |
| `app/Intents.swift`                                  | Siri / Shortcuts: Ask Jarvis, Open Jarvis                                                                                                                          |
| `shared/JarvisClient.swift`                          | Every Mac endpoint, HTTPS pinning, signed requests                                                                                                                 |
| `shared/Pairing.swift`, `shared/Signing.swift`       | Pairing link and storage; request signatures                                                                                                                       |
| `shared/Models.swift`, `shared/SharedStore.swift`    | The Mac's JSON; App Group data, widget snapshot, Live Activity attributes                                                                                          |
| `widgets/JarvisWidgets.swift`                        | Status widget and Live Activity                                                                                                                                    |
| `share/ShareViewController.swift`                    | Share to Jarvis                                                                                                                                                    |
| `tests/JarvisPhoneTests.swift`                       | Unit tests                                                                                                                                                         |

## Not built yet

Control Center button; push notifications (need a paid developer account); quick logs from the phone.
