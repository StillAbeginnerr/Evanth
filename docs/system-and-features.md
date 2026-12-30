# Jarvis: System and Features

Jarvis is a personal AI assistant for the Mac. You can open it on top of any app, it understands what you're
working on, and it can act in apps with your approval.

_Version 0.1 · last updated 2026-12-10_

---

## 1. Features

### Opening Jarvis

| Shortcut             | What it does                                                                                          |
| -------------------- | ----------------------------------------------------------------------------------------------------- |
| **⌥Space**           | Opens the glass bar over any app. Press again, or Esc, to close it.                                   |
| **⌥⇧Space**          | Summarizes the text you've selected.                                                                  |
| **⌥Esc**             | Stops any running task, from anywhere.                                                                |
| **⌥M** (bar open)    | Mic: speak your question. When you stop talking it sends; click the mic again to stop and edit first. |
| **✨ menu bar icon** | Open Jarvis, stop a task, open Memory / Rules / History / Usage / Settings, quit.                     |

### The glass bar (design 2)

- A glass capsule in the center of the screen that grows downward into a glass answer card.
- A mic button in the bar for speaking instead of typing. It pulses red while listening, with the text appearing live.
- Chips show the app you're in and your selected text (click × to remove it).
- Answer buttons: **Paste into [app]** (or Return on an empty bar), **Copy**, **Shorter**, **New**.
- Clicking elsewhere hides it, like Spotlight. It stays open during a task.
- Works in light and dark mode.
- A cyan **ring** at the left of the capsule glows at rest, spins while Jarvis works and breathes while it listens.
- **When the bar opens empty** it shows the Today card (today's events and due to-dos), recent chats, and key hints: ⌥Space close, `/` commands, `&` run in background, ⌥M speak.

### Jarvis mode (Settings → Jarvis mode)

- **"Hey Jarvis" wake word:** say "Jarvis" and your question. Jarvis plays a soft chime, answers in the bar and speaks the reply. Speech is recognised on the Mac only, and listening pauses while you dictate or while Jarvis speaks.
- **Natural voice:** picks the best installed English voice, preferring British Premium or Enhanced voices (Daniel, Jamie). Settings explains how to download one.
- **Speaks first:** a morning brief as soon as the Mac wakes or unlocks before noon (once a day): today's calendar, to-dos due today or overdue, the unread mail that matters, and routines. Also shown as a notification. Settings → Jarvis mode → **Brief me now** plays it any time. Then "your routine is ready", low battery at 20% and 10%. Silent from 11 pm to 7 am and when the screen is locked.
- **Personality:** calm, composed, a little dry; uses your first name now and then.
- **Glowing ring:** a small cyan ring at the top right while Jarvis listens (pulses with your voice), works (spins) or speaks.

### Seeing what Jarvis is doing

- **Thinking:** a collapsible "Thinking…" row above each answer streams Jarvis's reasoning; click it to read the whole thought process. Can be turned off in Settings → Appearance.
- **Background processes:** the "N running" chip counts background tasks and running routines. Each opens on its own row with its live steps, approvals and a Stop button.

### A calmer bar

- The bar shows only the **mic** and **study mode** buttons. Everything else is one `/` away: `/recent` (past chats), `/side` (side pane), `/tasks` (what's running), `/study`, `/settings`.
- While anything runs in the background, a **live strip** under the bar shows each task and routine with what it's doing this second (thinking, searching, writing, waiting for you). Click it for every step.

### Side pane and glass opacity

- **Side pane** (button in the bar, the ✦ menu, or Settings → Appearance): Jarvis docks on the right edge at full height and stays open while you work. Esc tucks it away.
- **Glass opacity** slider: from clear glass to nearly solid, for the bar, the card and the pane.

### Study mode

- **Graduation-cap button in the bar, or `/study`.** When it's on, opening Jarvis blurs and dims the whole screen behind the bar, including the Dock and the menu bar, so only Jarvis is in focus. Good for exam and language practice.
- **Jarvis becomes large and centred near the top, with bigger text,** so it feels like a full-screen study app.
- **Only Esc or ⌥Space closes it** in study mode. A stray click outside doesn't end a quiz; it just puts the cursor back in the bar. The setting is remembered until you turn it off.
- When Jarvis needs to act in an app, the blur steps aside so it can see the screen.

### Context Jarvis understands

- **Selected text** in the current app (Chrome, Mail, Notes, Slack, Cursor…).
- **Clipboard** text, when you ask for it (`/clipboard`).
- **Screen:** a screenshot of the current window, only when you ask (`/screen`) or Jarvis needs it.
- **Current app and window title**, plus the date and time.

### Commands (type `/`)

| Command                                            | What it does                                                   |
| -------------------------------------------------- | -------------------------------------------------------------- |
| `/summarize`                                       | Key points of the selected text                                |
| `/explain`                                         | Explains it simply; for errors, what's wrong and how to fix it |
| `/reply`                                           | Drafts a reply to it                                           |
| `/fix`                                             | Fixes grammar and clarity, keeping your voice                  |
| `/shorter`                                         | Makes it shorter                                               |
| `/translate`                                       | Translates it into English, or into the language you name      |
| `/screen`                                          | Asks about what's on screen                                    |
| `/clipboard`                                       | Asks about what you copied                                     |
| `/new`                                             | Starts a new conversation                                      |
| `/memory` `/rules` `/history` `/usage` `/settings` | Opens that section of the settings window                      |

Add words after a command to steer it, for example `/translate hindi` or `/reply politely decline`.

### Acting in apps (agent)

Jarvis can carry out tasks such as "open Notes and write a shopping list" or "reply to Sam and send it".

- **Sees** each app's buttons and fields through Accessibility, labelled e1, e2, …
- **Acts**: clicks, fills text fields, types, presses keys and shortcuts, opens apps and websites.
- **Falls back** to a screenshot and clicks a point on it when an app hides its controls.
- **Checks** the result after every step.

**Safety**

- **Ordinary steps run on their own:** reading the window, clicking, typing into fields, pressing keys, opening apps and websites. Each one shows as a ✓ line in the card and in History.
- **Only serious steps ask:** **Allow** or **Deny**, one step at a time. Serious means anything that looks like send, post, publish, delete, remove, archive, pay, buy, order, submit, share, invite, confirm, accept, approve, sign, deploy, merge, reset, erase or uninstall. Pressing Return/Enter and typing text with line breaks also count, because those can send a message.
- **Jarvis never sends, posts or buys** unless you asked for exactly that.
- **⌥Esc or Esc stops a task instantly.**
- **Every 200 steps Jarvis checks in** and asks "Keep going?". Routines and iPhone requests pause instead.

### Memory

- Say "remember that…" and Jarvis keeps the fact. It's used in every answer.
- See, edit and delete everything in **Memory**.

### Rules

- Standing instructions in plain English, for example "keep answers short" or "X posts under 280 characters".
- Add them by saying "from now on…" or in **Rules**. Each one can be switched on or off.

### History and undo

- A record of everything Jarvis did: memory and rule changes, screenshots, clicks, typing and pastes.
- Memory and rule changes can be **undone**. For actions in other apps, use ⌘Z in that app.

### Continue a past chat

- When the bar opens empty, it shows **"Continue where you left off"**: your recent chats, with the latest at the top. Click one to reopen it with its messages, and Claude gets the earlier conversation as context.
- The **clock button** in the bar lists past chats at any time.
- Routine runs aren't listed here. They're in Settings → Routines.

### To-dos and calendar (Apple Reminders and Calendar)

- **"Remind me to call the dentist at 10"** adds a to-do to Apple Reminders with an alert at 10. **"Block 2 hours Friday for writing"** adds an event to Apple Calendar. Both sync to your iPhone through iCloud.
- **"What's on today?"**, **"what do I have to do this week?"** read your calendar and open to-dos. **"Done with the dentist"** ticks it off.
- Adding runs straight away and shows as a ☑︎ or 📅 line; **every addition or tick can be undone in History**. Jarvis never invites anyone to an event and never deletes your to-dos or events.
- Access is asked the first time; manage it in **Settings → Jarvis mode → Today** or System Settings → Privacy & Security.
- **Mail in the brief:** Jarvis reads unread Apple Mail messages from the last day, **only if Mail is already open**, and mentions only the ones from real people that need a reply or decision. Nothing is marked read. Turn it off in Settings → Today.
- Routines can use these too, e.g. a Friday routine that lists next week's events.
- **Today card:** the empty bar shows up to four upcoming events (the next one in cyan, with "in N min" inside the hour) and up to four to-dos due today. Click a to-do's circle to mark it done (undoable in History); overdue ones say "late". It refreshes each time the bar opens.

### Past conversations (Jarvis searches its own history)

- Every question and answer is saved on your Mac, along with the action history.
- When you refer to earlier work ("what did I ask yesterday?", "send the same reply as last time", "continue the launch plan"), Jarvis searches them with its `search_history` tool, which shows as a 🔎 line in the card.
- Only the matching parts are sent to Claude, so costs stay low.
- Kept for 180 days (up to 1,000 conversations). **History → Clear history…** erases them. Memory and rules are kept.

### Usage and cost

- Requests, tokens and estimated cost for today, this week, this month and all time.
- A monthly budget warning (default $5).

---

### Quick actions next to selected text

- Select text with the mouse in any app (at least a few words) and a small dark row appears just above it:
  **Fix · Shorter · Translate · Reply · Ask…**
- **Fix, Shorter, Translate** rewrite the text and paste it over your selection. **⌘Z** in that app undoes it.
- **Translate** turns text into English. For English text, it uses the language your rules or memory name, so add a rule like "translate into Hindi".
- **Reply** and **Ask…** open the glass bar with the selection.
- It disappears when you click or type elsewhere, or after 8 seconds. It never appears in blocked apps.
- Switch it off in **Settings → Features**.

### Web search

- Jarvis looks things up online when it needs current facts (news, prices, docs, companies). You'll see 🌐 and the source sites in the card.
- Costs $10 per 1,000 searches (at most 5 per question), included in **Usage**. Switch it off in **Settings → Features**.

### Read aloud

- **Read aloud** under any answer speaks it with the Mac's voice. Click **Stop reading** to stop.

### Your own commands

- **Settings → Commands**: save prompts as `/name`, for example `/standup` or `/investor-update`. They appear at the top of the `/` list and include the selected text automatically.
- Or just ask: "make a /vocab-quiz command that…". Jarvis saves it with `add_command` (and deletes with `remove_command`); it shows in the `/` list at once.

### Writing style per app

- Jarvis adjusts how it writes to the app you're in:
  - **Email** (Mail, Outlook, Gmail): full, polite emails, in plain text
  - **Chat** (Slack, Messages, WhatsApp): short and casual
  - **Code** (Cursor, Xcode, Terminal): precise, with code blocks
  - **X**: posts under 280 characters
  - **LinkedIn**: professional
  - **Notes and Docs**: clear prose
- Add your own per app or website in **Settings → Apps**. Yours take priority over the built-in styles.

### Blocked apps

- **Settings → Apps → Blocked apps**: Jarvis never reads, screenshots or acts in these apps. The defaults are 1Password, Bitwarden, Keychain Access and Passwords.
- **Blocked words** also block any window or browser tab whose title contains them. The defaults are bank, paypal, password and wallet.

### Preview before serious steps

- Before a serious step (Send, Post, Delete, Pay…), the approval card shows:
  - everything Jarvis typed during this task
  - a screenshot of the window as it is right now, if Screen Recording is allowed

### Lead finder (early users)

- **Settings → Leads.** Describe your product and ideal early users in a short profile. Edit it anytime.
- **Find leads now** (or the **Lead finder** routine, weekdays at 10:00) searches public posts on Reddit, X, Hacker News, Product Hunt comments, forums and blogs for people describing that problem.
- Each lead has: handle, platform, link, their own words, post date, a fit score from 1 to 5 with the reason, and a **drafted personal reply**.
- Statuses: New → Contacted → Replied / Not a fit. You can open the post, copy the reply, and export everything to CSV. Duplicates are skipped.
- **You send every message yourself.** Jarvis never posts or DMs, and it never collects emails or phone numbers. Mass outreach breaks Reddit's and X's rules and gets accounts banned.
- About $0.10–0.20 per search run in web searches, shown in Usage.

### Learns and improves (Settings → Improve)

- **Signals, kept on this Mac only:** 👍/👎 on answers, Shorter presses, errors, denied steps, failed actions, commands, quick actions, pastes, routines that needed you, and which apps you use Jarvis in.
- **Reflection:** weekly (once at least 30 new signals have built up), or when you click **Improve Jarvis now**. Claude reviews the last 30 days of signals and proposes up to 8 improvements, each citing its evidence:
  - **Rule**, for example many Shorter presses → "keep answers short"
  - **Command**, for a prompt you keep repeating
  - **App style**, for an app where answers get corrected
  - **Memory**, for a fact the signals clearly show
  - **Feature idea**, for something the developer should build or fix
- **Nothing changes until you click Apply.** Rules and memory can be undone in History. Feature ideas go to `improvements.md` in the project folder, or **Copy for Claude Code**, ready to build.
- Reflection sends the summarized signals to Claude, about 1 cent per run. Nothing leaves your Mac otherwise.

### Updates itself (Settings → Improve → Update Jarvis itself, or `/update`)

- **Describe a change,** or click **Build it now** on a feature idea. Jarvis runs **Claude Code headless** (`claude -p`), using your Claude Code sign-in and subscription, inside the project folder (`~/Projects/evanth-ai` by default; set UserDefaults `projectFolder` to change it).
- **Claude Code is restricted:** it can only read, edit and write files in that folder and run `swiftc -typecheck`. It runs with `acceptEdits` permissions and a usage cap of $15 per update.
- **Jarvis checks the result compiles.** If it doesn't, the change is thrown away automatically.
- **You review it:** Claude Code's plain-English summary, the files changed, and the full set of changes. Then **Install & restart** (rebuilds and reopens Jarvis) or **Discard**.
- **Undo update** reverts the last installed update and rebuilds.
- Uses git in the project folder. Jarvis sets it up on first use and saves a snapshot before every update.
- A real update usually takes 2–10 minutes.

### Ask Claude Code about your code (`/claude`)

- **Ask questions about your code from the bar,** for example "/claude where do we calculate credits?" or "how does routing work in my-project?". Jarvis also uses this on its own for any question about files in a folder.
- **How it works:** Jarvis runs **your Claude Code** (`claude -p`, your subscription) in that folder, **read-only**. It can read, search and look at git history, but it can't edit files or run other commands. The answer comes back in the glass card with file paths.
- **Main code folder:** set in Settings → General → Code (default `~/Projects/my-project` if it exists, otherwise empty). Only folders inside your home folder are allowed.
- **Timing and cost:** usually under a minute to a few minutes, capped at $5 of usage per question. A small question costs about $0.10 of plan usage.
- **Auto-continue after a usage limit:** if Claude Code stops at its usage or rate limit (for example "You've hit your 5-hour limit · resets 12:50am"), the chat shows "Paused until 12:50 AM, will continue automatically" with a **Cancel** button. At the reset time (or every 5 minutes if no time was shown), Jarvis checks that Claude Code answers again, then sends "Continue where you left off" to the same chat and notifies you. It only resumes chats that still hold your original request. Routines are never resumed. Saved in `auto-continue.json`, so it survives a restart.

### Runs commands on your Mac (`run_command`)

- **Ask in plain words:** "install Discord with brew", "what's using port 3000?", "git status in my-project", "run bun test". Jarvis runs the command in your normal shell (zsh, your PATH, Homebrew, internet), in the folder you name.
- **Look-only commands run straight away:** `ls`, `cat`, `git status`/`log`/`diff`, `brew list`/`info`, `df`, `ps`, `--version` and similar.
- **Changes ask first:** `brew install`, `npm install`, `mkdir`, builds, and anything piped or redirected. "Allow for 1 hour" covers these.
- **Destructive commands always ask,** even with "Allow for 1 hour": `rm`, `git push`, `reset --hard`, `git clean`, `kill`, `uninstall`, `find -delete`, `curl … | sh` and similar.
- **`sudo` works only if you saved your Mac password in Settings,** and it always asks first. Without a saved password, Jarvis tells you to run it in Terminal.
- Commands can't answer prompts, so Jarvis adds `--yes`-style flags where it can. Each run stops after 15 minutes at most.
- **Routines** may only run look-only commands.
- Every command and its exit code is logged in History. ⌥Esc stops a running command.

### "Why is my internet slow?" (`check_internet`)

- **Ask in plain words:** "why is my internet so slow?", "is my Wi-Fi bad?". Jarvis runs a built-in, look-only check (no approval needed, up to about a minute).
- **What it checks:** speed with Apple's `networkQuality`; if that's missing, fails or times out, a 15-second download test instead. It also pings your router and a public host (1.1.1.1), times a website name lookup (DNS), and traces the route out when the internet side is slow.
- **The answer is in plain words:** where the problem is (Wi-Fi/cable to the router, your internet provider, slow name lookups, or nothing wrong so it's likely the website), what to try next, and a couple of key numbers. It never stops at a raw exit code.
- If a network command run through `run_command` fails, Jarvis switches to this check instead of reporting the exit code.

### The Jarvis iPhone app (`ios/`)

- **Encrypted and signed:** the app connects on port 51790 over TLS, pinned to a self-signed certificate made on the Mac (`~/Library/Application Support/Jarvis/phone-tls.p12`); its fingerprint is in the pairing QR code. Every request is signed with HMAC-SHA256 using the access code, a timestamp and a one-time nonce, so the code never travels and requests can't be replayed.
- **Acts on anything running:** `/api/status` lists every running chat, iPhone chat, routine and background task with an id and any step waiting for approval; `/api/now/{id}/decide` and `/api/now/{id}/stop` approve or stop it from the phone (Face ID on the phone).
- **Screen tab:** `/api/screen?w=&q=` sends a phone-sized JPEG and answers `304` when the screen hasn't changed beyond noise.
- **Compatible:** port 51789 and the `X-Jarvis-Token` header keep working for the Shortcut and older app builds.
- Widgets, a Live Activity, Share to Jarvis and "Jarvis needs you" notifications on the phone. Details: `ios.md`.

### Ask from your iPhone: fast, on the same Wi-Fi (recommended)

- **Settings → "iPhone · fast connection on the same Wi-Fi" → Answer my iPhone directly.** Jarvis listens on port 51789, only for private networks (home Wi-Fi, Tailscale, and same-network IPv6), and every request must carry your **access code** (header `X-Jarvis-Token`). You can make a new code anytime.
- **The Shortcut has 3 actions:** Ask for Input → **Get Contents of URL** (POST to `http://<your-mac>.local:51789/ask`, header `X-Jarvis-Token`, Request Body **Form** with field `q` = Provided Input) → **Speak Text** (Contents of URL). Answers usually arrive in 2–5 seconds plus thinking time.
- **Away from home,** install Tailscale on both devices and use the Mac's Tailscale address, or use the iCloud option below.
- The same rules apply as for the iCloud option: anything serious is held for approval at the Mac.

### Ask from your iPhone (Siri and Shortcuts, through iCloud Drive)

- **Settings → iPhone → "Take requests from my iPhone".** Jarvis watches `iCloud Drive/Jarvis/Requests` and writes answers to `Jarvis/Replies` with the same file name. There's no server: it's secured by your Apple ID.
- **The "Ask Jarvis" Shortcut** (setup steps are in Settings) dictates your request, saves it to iCloud Drive, waits for the reply, and reads it aloud or shows it. Works with "Hey Siri, Ask Jarvis", the Home Screen or the Action button.
- **Answers are short and in plain text,** made for listening. Follow-ups within 30 minutes continue the same chat; say "new" to start over.
- **From the phone, Jarvis can** answer questions, research, read apps, use `/claude` and run look-only commands. **Anything that sends, posts, installs or deletes is held** for your approval at the Mac, and you get a notification.
- Your Mac must be awake with Jarvis running. Requests older than 15 minutes are skipped. Don't share the Jarvis iCloud folder.

### Background tasks (start a message with `&`)

- **`& find 10 leads`**, **`& /claude explain our credits system`**, **`& run the tests in my-project`**: each runs as its own conversation in the background, so the bar is free straight away.
- **Up to 4 run at once.** More queue up and start automatically.
- **App lane:** tasks that click and type in apps take turns, one at a time, so they never fight over the mouse. You'll see "⏳ Waiting: another task is using the apps". Research, code questions and commands don't wait.
- **The "N running" chip in the bar** opens the task list: live status, results, approvals (labelled with the task), Copy answer, Stop and Remove.
- You get a notification when a task finishes or needs you. ⌥Esc stops all tasks.

## 2. System

### Overview

```
 You ──⌥Space──▶ Glass bar (SwiftUI, floating panel)
                     │
                     ▼
               ChatSession (agent loop)
                 │            │
                 │            └──▶ Tools ──▶ macOS (Accessibility, keyboard, mouse,
                 │                           screenshots, clipboard, open apps/URLs)
                 ▼
     Claude API (Haiku 5.5, streaming, HTTPS)
                 │
                 ▼
     Store (memory, rules, history, usage: local JSON) · Keychain (API key)
```

### Technology

| Part          | Choice                                                                                                                                                                                                          |
| ------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| App           | Native macOS app, Swift 6 compiler, SwiftUI + AppKit, no Xcode project                                                                                                                                          |
| Minimum macOS | 14 (Sonoma)                                                                                                                                                                                                     |
| AI model      | Claude Haiku 5.5 (`claude-haiku-5-5`) by default, effort `medium`. Settings → Model switches to Sonnet 5.5, Opus 5.5 or Fable 5.2, or adds any other Claude model ID (`mac/sources/backend/agent/Models.swift`) |
| AI connection | Claude Messages API over HTTPS with streaming. Swift has no official SDK, so Jarvis calls the API directly.                                                                                                     |
| Memory use    | About 50–60 MB when idle, with no background server                                                                                                                                                             |

### Source files (`mac/sources/`)

Logic lives in `backend/`, views in `ui/` (rule S5 in `rules.md`). Each file starts with a comment saying what it owns.

| Folder              | Responsibility                                                                                                               | Main files                                                                                                                                                                                       |
| ------------------- | ---------------------------------------------------------------------------------------------------------------------------- | ------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------ |
| `main.swift`        | App shell: menu bar icon, global hotkeys (Carbon), floating glass panel, settings window                                     |                                                                                                                                                                                                  |
| `backend/agent/`    | The conversation with Claude: the agent loop, streaming, tools, approvals, system prompt, background tasks                   | `ChatSession.swift` and its `+Loop`, `+Streaming`, `+Approval`, `+Tools` (with `+AppTools`, `+MemoryTools`, `+ShellTools`, `+DayTools`), `ToolDefinitions.swift`, `Safety.swift`, `Models.swift` |
| `backend/phone/`    | The iPhone app's connection: server, API routes, signing, TLS, uploads and screen pictures; the iCloud relay for Shortcuts   | `PhoneServer.swift`, `PhoneAPI.swift` and its `+Chat`, `+Routines`, `+Approvals`, `+Details`                                                                                                     |
| `backend/store/`    | Memory, rules, history with undo, usage and cost, conversations, "Always allow"; Keychain, sign-in, the Mac-password vault   | `Store.swift` and its `+Memory`, `+Conversations`, `+Usage`, `+Permissions`, `Auth.swift`, `Vault.swift`                                                                                         |
| `backend/system/`   | macOS bridge: selection, clipboard, keyboard and mouse, screenshots, Accessibility controls, shell commands, internet checks | `Mac.swift`, `UIElements.swift`, `Shell.swift`, `NetDiag.swift`                                                                                                                                  |
| `backend/voice/`    | Dictation and read-aloud, end-of-speech logic, the wake word, speaking first, the ring's state                               | `Voice.swift`, `Endpoint.swift`, `WakeWord.swift`, `Announcer.swift`, `HUD.swift`                                                                                                                |
| `backend/today/`    | Reminders and Calendar (EventKit), unread Mail, the morning briefing, scheduled routines, leads                              | `Today.swift`, `Briefing.swift`, `Routines.swift`, `Lead.swift`                                                                                                                                  |
| `backend/learning/` | Usage signals, reflection and lessons, self-update through Claude Code                                                       | `Learning.swift`, `Evolve.swift`, `SelfUpdate.swift`, `ClaudeCodeCLI.swift`                                                                                                                      |
| `ui/bar/`           | The glass bar: capsule, answer card, steps and thinking rows, Today card, background tasks list                              | `BarView.swift`, `BarItemView.swift`, `AnswerCard.swift`, `TasksCard.swift`                                                                                                                      |
| `ui/settings/`      | The settings window, one file per page or section                                                                            | `SettingsRoot.swift`, `SettingsView.swift`, `MemoryView.swift`…                                                                                                                                  |
| `ui/overlays/`      | Quick actions next to selected text, the top-right ring                                                                      | `QuickActions.swift`, `RingView.swift`                                                                                                                                                           |
| `ui/common/`        | Design tokens, glass controls, shared UI state, editable lists                                                               | `Design.swift`, `GlassControls.swift`, `AppState.swift`                                                                                                                                          |

### How a request flows

1. **⌥Space:** Jarvis records the frontmost app, window title and selected text, then shows the bar.
2. **You type a question:** Jarvis builds a message containing:
   - a `<context>` block with the app, time, selection and, if asked, the clipboard
   - your question
   - a screenshot, if one was asked for
3. **The system prompt** gives Jarvis its role and rules, plus your **memory** and active **rules**.
4. **The request is streamed to Claude.** Text appears in the card as it arrives.
5. **If Claude calls tools,** Jarvis runs them (asking for approval only for serious steps), sends the results back, and repeats. That's the agent loop, capped at 30 steps.
6. **Each reply's token usage is saved** and priced at the selected model's rates (Haiku 5.5: $0.10 in / $0.50 out per million tokens).

### Tools Claude can call

| Tool                                 | Approval                                          | What it does                                                                                     |
| ------------------------------------ | ------------------------------------------------- | ------------------------------------------------------------------------------------------------ |
| `read_window`                        | no                                                | Lists the target window's controls and text with ids                                             |
| `add_reminder` / `complete_reminder` | no (undo in History)                              | Adds a to-do to Apple Reminders, or marks one done                                               |
| `list_reminders`                     | no                                                | Open to-dos with ids, soonest due first                                                          |
| `add_event`                          | no (undo in History)                              | Adds an event to Apple Calendar; never invites anyone                                            |
| `list_events`                        | no                                                | Calendar events between two dates                                                                |
| `look_at_screen`                     | no                                                | Screenshot of the target window (resized to at most 1568 px)                                     |
| `click`                              | only if serious                                   | Presses a control by id (falls back to a mouse click)                                            |
| `set_text`                           | no                                                | Focuses a field, selects all, types new text                                                     |
| `type_text`                          | only with line breaks                             | Types at the current focus                                                                       |
| `press_keys`                         | only Return/Enter                                 | Presses a key or shortcut, e.g. `cmd+l`, `return`                                                |
| `click_at`                           | only if serious                                   | Clicks a point on the last screenshot                                                            |
| `open_app`                           | no                                                | Opens or switches to an app, which becomes the target                                            |
| `open_url`                           | no                                                | Opens an http(s) link in the default browser                                                     |
| `remember` / `forget`                | no (logged, undoable)                             | Edit memory                                                                                      |
| `add_rule` / `remove_rule`           | no (logged, undoable)                             | Edit rules                                                                                       |
| `web_search` (server tool)           | no                                                | Searches the web, at most 5 times per question; runs on Anthropic's side, $10 per 1,000 searches |
| `save_lead`                          | no                                                | Saves a lead from a public post; duplicates are refused                                          |
| `run_command`                        | changes and destructive ones ask; look-only don't | Runs a shell command on your Mac                                                                 |
| `ask_claude_code`                    | no (read-only)                                    | Runs your Claude Code in a folder to research code and documents                                 |
| `search_history`                     | no                                                | Keyword search over past conversations and actions (best 12 matches, optional time range)        |
| `add_command` / `remove_command`     | no                                                | Creates, updates or deletes the user's own slash commands                                        |
| `notify_user`                        | no                                                | Sends a Mac notification; routines use it for urgent items and decisions                         |

### How Jarvis talks to macOS

| Need                        | macOS feature                                                  | Permission                             |
| --------------------------- | -------------------------------------------------------------- | -------------------------------------- |
| Global shortcuts            | Carbon hotkeys                                                 | none                                   |
| Floating glass bar          | Non-activating `NSPanel` + `NSVisualEffectView` blur           | none                                   |
| Current app                 | `NSWorkspace`                                                  | none                                   |
| Selected text, app controls | Accessibility API (with a ⌘C fallback for ⌥⇧Space)             | **Accessibility**                      |
| Paste, typing, clicking     | Keyboard and mouse events (`CGEvent`)                          | **Accessibility**                      |
| Screenshots                 | `screencapture` of the target window                           | **Screen Recording**                   |
| Dictation                   | `AVAudioEngine` + Speech framework (on-device where supported) | **Microphone**, **Speech Recognition** |
| To-dos and events           | EventKit (Apple Reminders and Calendar)                        | **Reminders**, **Calendars**           |
| Unread mail for the brief   | Apple Events to Mail, only while it's open                     | **Automation**                         |
| API key                     | Keychain                                                       | none                                   |
| Start at login              | A LaunchAgent that opens the app                               | none                                   |

Electron apps (Cursor, Slack) and Chromium browsers are asked to expose their controls
(`AXManualAccessibility`, `AXEnhancedUserInterface`).

### Data and privacy

- **Sent to Anthropic:** your question, the context you attach (selection, clipboard, screenshot), memory and active rules. For the morning brief: today's events, due to-dos and (if Mail is open and the option is on) each unread message's sender, subject and a short snippet. With nothing to report, the brief makes no API call.
- **Stays on your Mac:** all files in `~/Library/Application Support/Jarvis/`:
  - `memory.json`, `rules.json`, `history.json`, `usage.json`, `conversations.json`, `commands.json`, `app-styles.json`, `blocked-apps.json`, `blocked-words.json`, `routines.json`, `routine-runs.json`, `leads.json`, `usage-signals.json`, `suggestions.json`
  - the API key, in the Keychain
- **Clipboard:** Jarvis puts your previous clipboard back after it pastes.
- **No automatic screenshots or recordings.** A screenshot is only taken when you ask, or for a task you started.

---

## 3. Build and run

```bash
cd ~/Projects/evanth-ai
./mac/build.sh                      # compiles, signs locally, installs to ~/Applications/Jarvis.app
open ~/Applications/Jarvis.app
```

Test flags:

- `open -a Jarvis --args --show` opens the bar.
- `open -a Jarvis --args --demo` opens the bar with a sample answer.

**First run**

1. ✨ → **Settings…** and add your Claude API key (from console.anthropic.com → API Keys).
2. Allow **Accessibility**, which Jarvis needs for selected text, pasting and actions.
3. Optionally allow **Screen Recording**, which Jarvis needs for screen questions.

**Known limits**

- **Permissions may need re-granting after each rebuild,** because the app is only signed locally on your Mac.
- **The glass is the standard macOS blur.** Apple's Liquid Glass needs macOS 26.
- **Jarvis can't appear on the login screen,** because macOS doesn't allow it.
- **Some web apps hide parts of their interface from Accessibility.** In those, Jarvis falls back to screenshots, which is less precise.
- **The cost shown is an estimate.** Your bill at console.anthropic.com is the source of truth.

---

## 4. Roadmap

| Phase                       | Status       | What                                                                                                |
| --------------------------- | ------------ | --------------------------------------------------------------------------------------------------- |
| 1. Assistant over every app | ✅ v0.1      | Glass bar, context, commands, memory, rules, history, usage, agent actions with approval            |
| 2. To-dos and calendar      | ✅ built     | Apple Reminders and Calendar, Today card, undo in History                                           |
| 3. Gmail filter             | planned      | Hide useless mail, surface what matters (label and archive, never delete)                           |
| 4. Daily brief              | partly built | Morning brief with calendar, to-dos and Apple Mail is built; Gmail and project PRs and CI to come   |
| 5. Project marketing        | planned      | Release notes from commits, X and LinkedIn drafts in your voice                                     |

Not planned: sales/CRM, WhatsApp. Mic dictation and the "Hey Jarvis" wake word are built.

Plan: `plan.md`

## Fixed issues (lessons)

### 2026-12-10 · "I can't register commands"

- **What happened:** asked to make /vocab-quiz, Jarvis said it couldn't add a real command and saved a rule (r11) to imitate one. Later it noticed /word-quiz _had_ been added and contradicted itself.
- **Why:** Jarvis had no tool for commands. The only way a command got added was the Improve tab's "Apply" button on a weekly suggestion; that's how /word-quiz appeared at 01:20. So the model was right that it had no tool, but wrong to guess about the history.
- **Fix:** new `add_command` and `remove_command` tools (they save to the same list as Settings → Commands and appear in the / menu at once), plus a prompt line: never fake a command with a rule. The r11 rule was converted into a real /vocab-quiz command and removed.
- **Lesson:** whenever the app can do something through a button, Jarvis needs a matching tool, or it will improvise or contradict itself.
