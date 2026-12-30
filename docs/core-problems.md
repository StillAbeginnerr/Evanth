# Core problems

Products that let you chat with an AI from your phone already exist. These are the problems that decide whether
Jarvis is worth using over them. They are about the product, not about bugs. Written 2026-12-11.

## 1. It only works while your Mac is awake, online and running Jarvis

**How it works today**

- The iPhone talks straight to the Mac's `PhoneServer` (`mac/sources/PhoneRelay.swift`).
  - Plain HTTP with an access code on port 51789; HTTPS pinned to the Mac's own certificate on port 51790.
- At home it finds the Mac by its local address. Away from home it needs Tailscale on both devices and the Mac's
  Tailscale address (100.x.y.z).
- The phone keeps no work of its own. Every tab (Chat, Today, Routines, Mac) asks the Mac each time.

**What goes wrong**

- Each of these turns the phone app into an error message:
  - The Mac sleeps, its lid is closed, or it's switched off.
  - Jarvis isn't running on the Mac (it crashed, was quit, or `mac/build.sh` stopped it).
  - The Mac's local address changes (new Wi-Fi, router restart) or Tailscale is off on either device.
  - The phone is on a network that blocks it (office Wi-Fi, some mobile carriers, captive portals).
- The error doesn't say which of these happened. "Can't reach your Mac" covers all of them, so the user can't fix it.
- Messages and approvals can't wait anywhere. If the Mac is down, a request from the phone is simply lost.
- The Claude, ChatGPT and Apple apps run in the cloud and work wherever the phone has signal. Against them, this is
  the biggest gap.

**Fix**

- **A small relay service.** The Mac keeps a connection _out_ to the relay, and the phone talks to the relay.
  - The phone never needs the Mac's address, and there's nothing to set up on the router or Tailscale.
  - Works the same at home and away.
  - Keep it private: the relay only forwards traffic encrypted end to end between phone and Mac (keys agreed at
    pairing), so it can't read anything.
- **Hold requests while the Mac is down.** The relay keeps the phone's messages until the Mac returns, and the
  phone shows "Sent. Your Mac will start this when it wakes."
- **Say exactly what's wrong.** The relay knows when the Mac was last seen, so the phone can say:
  - "Your Mac is asleep (last seen 10:42)."
  - "Jarvis isn't running on your Mac."
  - "Your phone is offline."
- **Keep the Mac reachable.**
  - Offer to keep the Mac awake while Jarvis is working (a power assertion, only during tasks).
  - Turn on "Wake for network access" with a clear explanation.
  - Restart Jarvis automatically after a crash (login item / launch agent).

## 2. Setup is technical

**How it works today**

- Pair from Jarvis → Settings → iPhone on the Mac: turn on "Answer my iPhone directly", then scan the code or type
  the Mac's address.
- The pairing code carries the address, the access code, the HTTPS port and the certificate fingerprint.
- Away from home: install Tailscale on the Mac and the iPhone, sign in on both, and pair again with the Tailscale
  address.

**What goes wrong**

- Each step is a place to give up. People don't know what a Mac address is, why there are two networks, or what a
  certificate warning means.
- The QR code helps at home, but "away from home, install Tailscale" is where most people stop.
- After pairing, it can still break:
  - The local address changes and the phone has to be paired again (or the address edited by hand).
  - If the Mac's certificate is recreated, the phone shows "This isn't the Mac you paired with" (correct, but alarming).
  - iOS asks for Local Network permission. If it's refused, nothing works, and the error doesn't say why.
- Getting the app onto a phone at all needs Xcode and a developer account (see the note at the end).

**Fix**

- **The relay from problem 1 removes most of this.** Pairing becomes "scan this code" once, with no addresses,
  ports or Tailscale.
- **One-screen pairing.** The Mac shows a code, the phone scans it, done. No "Answer my iPhone directly" switch to
  find first: the pairing screen turns it on.
- **Plain-language recovery.** Every failure gets one sentence and one button:
  - "Local Network access is off for Jarvis. [Open Settings]"
  - "Your Mac got a new security key. [Pair again]"
- **Keep the direct (no relay) mode** for people who want nothing to leave their home network, as an advanced option.

## 3. It isn't yet clear what only Jarvis can do

**What other products already do well**

| Feature in Jarvis                   | Already done by                                                   |
| ----------------------------------- | ----------------------------------------------------------------- |
| Chat with an AI                     | Claude, ChatGPT, Gemini apps                                      |
| Morning briefing, events, reminders | Apple (Siri suggestions, widgets), Google                         |
| Watching the Mac's screen           | Remote desktop apps (Screens, Jump Desktop, macOS Screen Sharing) |
| Leads list                          | CRMs                                                              |
| Siri / Shortcuts entry points       | Apple Shortcuts                                                   |

When Jarvis competes on these, it's a weaker copy: it needs the Mac to be on (problem 1) and is harder to set up
(problem 2).

**What only Jarvis does**

- It acts on **your own Mac**: your files, your apps, your logged-in sessions and your routines. Cloud assistants
  can't reach any of these.
- It stays **private**: the work happens on your Mac, not on someone else's server.
- It asks first: **Face ID approval** from the phone before anything serious (sending, deleting, paying).
- It keeps going while you're away: start something, close the app, get told when it's done.

**The job to lead with**

> "Start this on my Mac, tell me when it's done, and ask me before anything serious."

**What that means for the iPhone app**

- **Make the core loop excellent**, in this order:
  1. Send a task from anywhere (relay, problem 1).
  2. See what's running and how far it got (the Mac tab, the Live Activity).
  3. Approve or stop it in one tap with Face ID, from the notification itself.
  4. Get told reliably when it's done. This needs real push notifications (APNs), not background refresh, which iOS
     runs rarely and stops when the app is swiped away.
- **Treat the rest as secondary.**
  - The screen view, briefing and leads should support that loop, for example "see the screen to check what it did".
  - They shouldn't be destinations of their own. Don't add more features that copy other apps until the core loop
    works away from home.
- **Say it on the first screen.** The Pair screen and the landing page should state the job in one line, not list
  features.

## 4. The access code alone can approve actions on the Mac

Found 2026-12-11 while checking an outside review against the code. Most of that review was already handled
(see "Already in place" below). These three issues are real.

**How it works today**

- The iPhone app signs every request (HMAC with a nonce and a 5-minute window) and can use HTTPS on port 51790.
- Shortcuts send the plain access code in an `X-Jarvis-Token` header over plain HTTP on port 51789.
- Risky tools wait for approval (`approve()` in `mac/sources/Agent.swift`). Shell commands are sorted into look-only,
  changes, destructive and sudo (`Shell.classify` in `mac/sources/Shell.swift`).

**What goes wrong**

- **Approving with only the access code.** On port 51789 the code travels unencrypted, so anyone on the same Wi-Fi
  who sees one Shortcut request has it. With it they can:
  - start a task with `POST /api/chat`, then
  - approve its pending steps with `POST /api/chat/<id>/decide` and `"decision": "allow"`.
  - `decide` doesn't check `signed`, while `always-allow` does (`mac/sources/PhoneRelay.swift`). So approved shell
    commands can run on the Mac.
- **"Allow for the hour" is too broad.** While it's on, every command classed as "changes" runs without asking.
  The destructive check matches text like `rm `, so these count only as "changes" and run silently:
  - `perl -e 'unlink …'`
  - `python3 -c "import shutil; shutil.rmtree(…)"`
- **The access code is stored in UserDefaults** (a plain plist anyone with file access can read), not the Keychain
  like the API key.

**Fix**

- Require a signed request for `decide`, `stop` and `new`. Limit the plain access code to `/ask` and read-only
  routes.
- Treat interpreter one-liners (`-c`, `-e`, `eval`, `osascript`) as destructive, so they always ask.
- Move the access code to the Keychain.
- Small extra: `PhoneServer.hostName` runs `scutil` and waits for it on the main thread. Run it in the background.

**Already in place (not problems)**

- Pairing code, TLS with certificate pinning, signed requests and the private-network-only filter.
- Approval cards. Destructive actions always ask. "Always allow" never covers money, deletes or sends, and needs
  Face ID.
- Shell, screenshots and Accessibility calls run off the main thread.
- `Store` is `@MainActor` and writes atomically, so saves can't corrupt each other.
- Self-update takes a git snapshot, installs only when you click, and can be undone.
- `AppLane` already makes background tasks take turns with the mouse and keyboard.
- There are two Claude call sites (agent streaming and `Claude.complete`), not three. Merging them is optional.

## Note: distribution

Apps signed with a free Personal Team stop opening after 7 days and must be reinstalled from Xcode, and only on
your own devices. A paid Apple developer account ($99 a year) is needed for TestFlight, the App Store and push
notifications. It is the first step for problems 1 and 3.
