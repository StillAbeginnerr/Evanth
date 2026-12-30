# Jarvis: System Flow

How Jarvis works, from the full map down to each subsystem, and how to change each part safely.
Read § 1 for the big picture, then jump to the section you need. Each section ends with **How to change it**.

Terms, settings, files, ports and environment variables are defined in [`developer.md`](developer.md).

_Last updated: 2026-12-11. Line numbers drift; search for the function name if one doesn't match._

| §   | Section                                                                        | Main files                                                                                      |
| --- | ------------------------------------------------------------------------------ | ----------------------------------------------------------------------------------------------- |
| 1   | [Full map](#1-full-map)                                                        | all                                                                                             |
| 2   | [Startup](#2-startup)                                                          | `main.swift`                                                                                    |
| 3   | [One request, end to end](#3-one-request-end-to-end)                           | `ui/bar/BarView.swift`, `backend/agent/ChatSession*.swift`                                      |
| 4   | [Tools: what Claude can do on the Mac](#4-tools-what-claude-can-do-on-the-mac) | `ToolDefinitions.swift`, `ChatSession+*Tools.swift`, `UIElements.swift`, `Mac.swift`            |
| 5   | [Approvals and safety](#5-approvals-and-safety)                                | `ChatSession+Approval.swift`, `Safety.swift`, `Shell.swift`, `AlwaysAllow.swift`, `Vault.swift` |
| 6   | [Slash commands and quick actions](#6-slash-commands-and-quick-actions)        | `Commands.swift`, `QuickActions.swift`, `Claude.swift`                                          |
| 7   | [Running many things at once](#7-running-many-things-at-once)                  | `BackgroundTasks.swift`, `Routines.swift`                                                       |
| 8   | [State and storage](#8-state-and-storage)                                      | `Store.swift`, `Models.swift`                                                                   |
| 9   | [Self-update](#9-self-update-jarvis-changes-its-own-code)                      | `SelfUpdate.swift`                                                                              |
| 10  | [Learning](#10-learning-signals-reflection-lessons)                            | `Learning.swift`, `Evolve.swift`                                                                |
| 11  | [Voice and persona](#11-voice-and-persona)                                     | `Voice.swift`, `Endpoint.swift`, `WakeWord.swift`, `Announcer.swift`                            |
| 12  | [Today, briefing and timers](#12-today-briefing-and-timers)                    | `Today.swift`, `Briefing.swift`, `TodayCard.swift`                                              |
| 13  | [The iPhone app](#13-the-iphone-app)                                           | `backend/phone/`, `ios/`                                                                        |
| 14  | [UI structure](#14-ui-structure)                                               | `ui/bar/`, `ui/settings/`, `ui/common/`                                                         |
| 15  | [Change recipes](#15-change-recipes-i-want-to)                                 | —                                                                                               |

---

## 1. Full map

```mermaid
flowchart LR
    subgraph User
        K[Hotkeys ⌥Space / ⌥⇧Space / ⌥Esc]
        V[Voice: dictation, 'Hey Jarvis']
        S[Selected text in any app]
        P[iPhone app / Siri Shortcut]
    end

    subgraph Mac["Jarvis.app (one process, main actor)"]
        AD[AppDelegate<br/>main.swift]
        BAR[BarView + JarvisPanel<br/>BarView.swift]
        QA[QuickActions<br/>QuickActions.swift]
        CS[ChatSession<br/>ChatSession.swift]
        BG[BackgroundTasks<br/>≤4 sessions]
        RT[Routines<br/>30 s timer]
        LANE[AppLane<br/>one task on mouse+keys]
        TOOLS[Tool executor<br/>ChatSession.execute]
        SRV[PhoneServer :51789 / :51790<br/>PhoneRelay iCloud]
        ST[(Store<br/>JSON + UserDefaults)]
        KC[(Keychain)]
        LRN[Learning + Evolve]
        SU[SelfUpdate]
        BRF[Briefing / Today / Announcer]
    end

    subgraph macOS
        AX[Accessibility AX]
        CG[CGEvent keys/mouse]
        SC[screencapture]
        EK[EventKit<br/>Reminders, Calendar]
        SH[zsh shell]
        CC[claude -p<br/>Claude Code CLI]
    end

    API[(Claude Messages API<br/>api.anthropic.com)]

    K --> AD --> BAR --> CS
    V --> BAR
    S --> QA --> API
    P --> SRV --> CS
    BAR -- "& prefix" --> BG --> CS
    RT --> CS
    CS <-- "stream SSE" --> API
    CS --> TOOLS
    TOOLS --> LANE --> AX & CG & SC
    TOOLS --> EK & SH & CC & ST
    CS --> ST
    ST --- KC
    CS -- "after a run" --> LRN --> API
    SU --> CC
    BRF --> EK & ST
```

**In words:**

1. **Entry points** feed a `ChatSession`: the bar (hotkey or Dock), a background task (`&…`), a routine (timer),
   the iPhone (HTTP), or the Siri Shortcut (HTTP or iCloud Drive).
2. A `ChatSession` is **one conversation**. It runs the **agent loop**: stream a reply from Claude, run any tools,
   send results back, repeat.
3. **Tools** touch macOS (Accessibility, keyboard and mouse, screenshots, EventKit, the shell, Claude Code) and Jarvis's
   own `Store`. Serious steps stop for **approval**.
4. **Store** keeps everything locally. Nothing leaves the Mac except calls to the Claude API.
5. **Side loops** run on timers: routines, morning briefing, spoken announcements, weekly reflection, iCloud relay.

Everything is on the **main actor** (`@MainActor`). Slow work (screenshots, shell, AX, networking) goes off the main
thread with `Task.detached` or the `background {}` helper and comes back with `await`.

---

## 2. Startup

`main.swift` builds `NSApplication` with `AppDelegate`. `applicationDidFinishLaunching` runs, in order:

```
buildMainMenu()            app menu (makes ⌘C/⌘V work in text fields)
buildPanel()               JarvisPanel (borderless, non-activating, floating) hosting BarView(session)
buildMenu()                ✨ menu bar item
registerHotKeys()          Carbon: 1 = ⌥Space, 2 = ⌥⇧Space, 3 = ⌥Esc  →  AppDelegate.hotKey(id)
QuickActions.start()       watch text selection in other apps
Mac.requestNotifications()
Learning.start()           6 h timer → weekly reflection
PhoneRelay.start()         3 s timer → iCloud Drive requests (if on)
PhoneServer.start()        NWListener on 51789 + TLS 51790 (if on)
Routines.start()           30 s timer → due routines
Announcer.start()          60 s timer → morning brief, battery (spoken)
BriefingScheduler.start()  60 s timer → daily briefing notification
HUD.start()                glowing ring overlay
WakeWord.start()           "Hey Jarvis" listener (if on)
```

Then launch arguments: `--demo` seeds a sample chat, `--show`/`--demo` open the bar; without either, Settings opens
if no API key or `ant` sign-in exists (`Auth.available`).

**Hotkey handling** (`AppDelegate.hotKey`):

- ⌥Esc stops the bar session, all routines and all background tasks.
- ⌥Space toggles the bar. Before showing, if another app is in front, `Mac.capture()` records that app, its window
  title and the selected text into `session.context`.
- ⌥⇧Space does the same with a ⌘C fallback for the selection, then `summarizeSelection()`.

**How to change it:** a new long-lived service gets a `static let shared` singleton and a `start()` call here. Keep
`start()` cheap; defer heavy work with a timer or `DispatchQueue.main.asyncAfter`. A new global shortcut needs a new
id in `registerHotKeys()` and a branch in `hotKey(_:)`.

---

## 3. One request, end to end

```mermaid
sequenceDiagram
    autonumber
    actor U as User
    participant Bar as BarView.submit()
    participant CS as ChatSession
    participant API as Claude API
    participant T as execute(tool)
    participant M as macOS

    U->>Bar: types question, Return
    alt starts with "&"
        Bar->>Bar: BackgroundTasks.start() (see § 7)
    else starts with "/"
        Bar->>CS: run(command, extra)  (see § 6)
    else
        Bar->>CS: send(question)
    end
    CS->>CS: checks: auth, budget, Briefing.isRequest (answered locally)
    CS->>CS: converse(): build user content<br/>[screenshot?] [iPhone images?] <context> + question
    loop agent loop
        CS->>API: POST /v1/messages (stream) system + tools + messages
        API-->>CS: SSE: thinking / text / tool_use deltas
        CS-->>U: text appears live in the card
        alt stop_reason = tool_use
            CS->>T: execute(each tool_use block)
            T->>CS: approve()? (only serious steps, § 5)
            T->>M: AX / CGEvent / shell / EventKit…
            M-->>T: result
            T-->>CS: tool_result (+ screenshot)
        else pause_turn
            CS->>CS: resend (server web search continues)
        else end_turn / refusal / max_tokens
            CS->>CS: stop
        end
    end
    CS->>CS: logTurn → conversations.json, recordUsage → usage.json
    CS->>CS: reviewRun → Evolve lesson (if ≥2 tool calls or trouble)
```

### 3.1 Building the request (`converse`, `streamOnce`)

| Part                          | Source                                     | Notes                                                                                                                                        |
| ----------------------------- | ------------------------------------------ | -------------------------------------------------------------------------------------------------------------------------------------------- |
| `system`                      | `systemPrompt()`                           | Role and rules, app writing style, memory, active rules, lessons (`Evolve.promptSection()`). **Frozen** on the first turn of a conversation. |
| `tools`                       | `ChatSession.tools` (+ `web_search` if on) | Routines that don't use apps get a reduced set. Also frozen.                                                                                 |
| `messages`                    | `apiMessages`                              | User turns hold the `<context>` block (`contextText`), images, and the question.                                                             |
| Memory/rules changes mid-chat | appended as a `system` message             | Never edit the frozen prompt: the API rejects a changed system prompt mid-conversation with thinking.                                        |
| `compactHistory()`            | before each turn                           | Shrinks old screenshots and tool results so long tasks stay within limits.                                                                   |

### 3.2 Streaming (`streamOnce`)

Parses SSE events: `message_start` (input tokens), `content_block_start/delta/stop` (`text_delta` → `appendText`,
`thinking_delta` → `appendThinking`, `signature_delta`, `input_json_delta` → tool input), `message_delta`
(stop reason, output tokens), `error`. Returns a `Turn` with the blocks, stop reason and usage.

### 3.3 Loop guards

- **Same tool call 5 times in a row** → stop ("repeated the same step five times").
- **Every 200 steps** → `checkpoint()` asks "Keep going?" (routines and remote sessions pause and set `needsAttention`).
- **Stop** (`stop()`, ⌥Esc, Esc, phone) cancels `task`, resolves waiting approvals as deny, and `endRun(token)` makes
  late results from a stopped run a no-op.

**How to change it:**

- Prompt wording: `systemPrompt()` in `SystemPrompt.swift`. Keep it stable within a conversation; anything per-turn goes
  into `contextText()`.
- Model, effort, thinking, `max_tokens`, beta headers: `streamOnce` and `thinkingConfig`.
- A new kind of attachment: add a content block in `converse()` before the text block.

---

## 4. Tools: what Claude can do on the Mac

Tools are declared in **one list** and run by **one group function per area** (all in `backend/agent/`):

```
static let tools: [[String: Any]]       // ToolDefinitions.swift: name, description, JSON schema
func execute(_ block:) async            // ChatSession+Tools.swift: shared checks, then asks each group
func runAppTool / runMemoryTool / runShellTool / runDayTool(_ call: ToolCall)   // one file per group
```

A group returns `nil` for a tool it doesn't own. `ToolCall` carries the id, name and input, with `ok`, `fail` and `arg`.

Before asking the groups, `execute` checks: cancelled → fail; invalid JSON input → fail; **blocked app/title**
(Settings → Apps) for any tool that touches the app → fail.

| Group (file)                        | Tools                                                                                                 | Implemented with                                                 |
| ----------------------------------- | ----------------------------------------------------------------------------------------------------- | ---------------------------------------------------------------- |
| Read the app (`+AppTools`)          | `read_window`, `look_at_screen`                                                                       | `UIElements.read` (AX tree → `e1…eN`), `Mac.screenshot`          |
| Act in the app (`+AppTools`)        | `click`, `set_text`, `type_text`, `press_keys`, `click_at`, `open_app`, `open_url`                    | `UIElements.press/setText`, `Mac` CGEvent helpers, `NSWorkspace` |
| Memory and rules (`+MemoryTools`)   | `remember`, `forget`, `update_memory`, `add_rule`, `remove_rule`, `update_rule`                       | `Store` (undoable in History)                                    |
| Commands (`+MemoryTools`)           | `add_command`, `remove_command`                                                                       | `Store.customCommands`                                           |
| Calendar and to-dos (`+DayTools`)   | `add_reminder`, `list_reminders`, `complete_reminder`, `add_event`, `list_events`, `morning_briefing` | `Today` (EventKit), `Briefing`                                   |
| Shell and code (`+ShellTools`)      | `run_command`, `check_internet`, `ask_claude_code`, `change_code_with_claude`                         | `Shell`, `NetDiag`, `ClaudeCodeCLI`                              |
| Other (`+DayTools`, `+MemoryTools`) | `save_lead`, `notify_user`, `update_plan`, `search_history`                                           | `Store`, `Mac.notify`                                            |
| Server                              | `web_search`                                                                                          | Anthropic runs it; results show as source chips                  |

App-touching tools first take the **app lane** (`takeAppLane`) so only one session drives the mouse and keyboard
(§ 7), then call `settle()` to let the UI update before reading results back. Results that change the screen are
returned `withShot()` so Claude sees the new state.

**How to change it: add a tool**

1. Add a `tool("name", "description for Claude", [props], [required])` entry to `ChatSession.tools`. Write the
   description for the model: what it does, when to use it, what it returns.
2. Add `case "name":` in `execute`. Read inputs with `arg("key")`, return `ok(content)` or `fail("message")`.
3. Serious? Call `await approve("Plain description", risky: true)` before acting (§ 5).
4. Record it: `store.record("🔧", "What happened", undo: …)` and `add(.activity, "✓ …")` for the card.
5. Touches an app? Add its name to `touchesApp` (blocked-app check) and take the app lane.
6. Should routines without apps have it? Add it to the `keep` set in `streamOnce`.
7. If a Settings button does the same thing, the tool must exist too (see "lessons" in `system-and-features.md`).
8. Document it in the tools table of `system-and-features.md`.

The tool list is frozen per conversation, so test in a **new chat**.

**Planned refactor** (lint warning: `execute` is ~400 lines): move each group into its own file with a handler
type and dispatch through a `[String: ToolHandler]` dictionary. Keep the declaration and implementation of a tool
in the same file.

---

## 5. Approvals and safety

```mermaid
flowchart TD
    A[tool wants to act] --> B{risky?<br/>description has a riskyWord,<br/>Return key, multi-line typing,<br/>shell kind ≠ lookOnly}
    B -- no --> RUN[run]
    B -- yes --> C{protected?<br/>money / delete words}
    C -- no --> D{Always-allowed key?}
    D -- yes --> RUN
    D -- no --> E{Allow-for-1-hour active?}
    E -- yes --> RUN
    E -- no --> F
    C -- yes --> F{running as a routine?}
    F -- "yes, secretary & not protected" --> RUN
    F -- "yes, otherwise" --> SKIP[skip, needsAttention, notify]
    F -- no --> G[approval card in bar / phone<br/>typed-text preview + live screenshot]
    G -- Allow --> RUN
    G -- "Allow for 1 hour" --> H[allowUntil = now+1h] --> RUN
    G -- Deny --> DENY[tool_result: user denied; log 'denied' signal]
```

`approve()` suspends the agent loop on a `CheckedContinuation` stored in `waiters[item.id]`. The bar's buttons, the
iPhone (`POST /api/chat/{id}/decide` or `/api/now/{id}/decide`) and `stop()` resume it via `decide(id, decision)`.

**Word lists** (`Safety.swift`): `riskyWords` (send, post, delete, pay, submit, share, merge, archive…) and
`protectedWords` (pay, buy, delete, erase, uninstall, reset, trash, remove, empty…).

**Shell commands** (`Shell.classify`):

| Kind            | Examples                                                                                                | Rule                                                                       |
| --------------- | ------------------------------------------------------------------------------------------------------- | -------------------------------------------------------------------------- |
| `lookOnly`      | `ls`, `cat`, `git status/log/diff`, `brew list`, `ps`, `ping`                                           | Runs straight away. Routines may only run these.                           |
| `changes`       | `brew install`, `npm install`, `mkdir`, anything with `; && \| > < $(`                                  | Asks; covered by "Allow for 1 hour".                                       |
| `destructive`   | `rm`, `git push`, `reset --hard`, `kill`, `uninstall`, `curl … \| sh`, **any non-read-only `git`/`gh`** | Always asks.                                                               |
| `needsPassword` | `sudo …`                                                                                                | Needs the Vault password, always asks; output is scrubbed of the password. |

Commands run in `zsh -lc` with the env from [developer.md § 5.1](developer.md#51-set-by-jarvis-for-child-processes-mac),
stdin closed, 15-minute timeout, cancellable with ⌥Esc. Network commands that fail fall back to `NetDiag`.

**Other guards:** blocked apps and window-title words (`Store.isBlocked`), the clipboard is restored after pasting,
screenshots only on request or for a task the user started.

**How to change it:**

- Make something ask (or stop asking): edit `riskyWords` / `protectedWords`, or the shell lists in `Shell.swift`.
  Add a test case to `mac/tests/main.swift` if you move logic into a pure file.
- Never weaken: protected words bypassing "Allow for 1 hour", `AlwaysAllow.neverAllowed`, the git guardrail.
- New approval surface (e.g. a notification action): call `session.decide(itemID, .allow/.deny)`.

---

## 6. Slash commands and quick actions

**Slash commands.** `commands` (built-ins) + `Store.customCommands` → `allCommands()`. `Command.Action`:

| Action                                                     | Behaviour in `ChatSession.run`                                            |
| ---------------------------------------------------------- | ------------------------------------------------------------------------- |
| `.prompt(template)`                                        | `{src}` is replaced with the selection (or "this"), then `send()`.        |
| `.custom(prompt)`                                          | User commands and `/claude`: prompt + selection + extra words → `send()`. |
| `.screen`, `.clipboard`                                    | Attach a screenshot / clipboard, then send the extra words.               |
| `.newChat`, `.recent`, `.tasks`, `.studyMode`, `.sidePane` | UI actions, no API call.                                                  |
| `.tab(Tab)`                                                | Opens that Settings tab.                                                  |

**Quick actions** (`QuickActions.swift`): watches mouse-up in other apps; if AX reports a selection of a few words,
shows `BubbleView` above it. Fix / Shorter / Translate call the one-shot `Claude.complete()` (no tools, no streaming)
and paste the result over the selection; Reply / Ask open the bar with the selection.

**How to change it:**

- New built-in command: add a `Command(...)` to `commands`. Prompt commands need no other code.
- New action type: add a case to `Command.Action` and handle it in `ChatSession.run` (and the bar's list if it needs UI).
- New quick action: add a button in `BubbleView` and a branch in `QuickActions`.

---

## 7. Running many things at once

```mermaid
flowchart LR
    Bar -- "&task" --> BT[BackgroundTasks<br/>queue, max 4 running]
    BT --> S1[ChatSession remote=true]
    BT --> S2[ChatSession remote=true]
    RT[Routines tick / 30 s] --> R1[ChatSession routine=r]
    PH[iPhone POST /api/chat] --> P1[ChatSession remote=true]
    S1 & S2 & R1 & P1 & MAIN[bar ChatSession] --> LANE{{AppLane<br/>one holder}}
    LANE --> APPS[mouse + keyboard]
```

- **BackgroundTasks**: each `&` message gets its own `ChatSession` (`remote = true`, so approvals don't pop the bar;
  they notify instead). `pump()` starts queued tasks up to `maxRunning = 4`. Finishing records a completion for the
  phone (`PhoneServer.recordCompletion`) and a Mac notification.
- **Routines**: `Routine` has a schedule, an instruction, `usesApps` and `secretary`. Every 30 s `tick()` runs due ones
  through `ChatSession.runHeadless`. App-using routines wait until the user is away (idle ≥ 90 s, screen unlocked,
  bar not busy) and run one at a time; a slot missed by 30 min is skipped. Time limit 10 min (15 with apps).
  Results go to `routine-runs.json`, a notification and the phone.
- **AppLane**: tasks that only research, run shell or ask Claude Code never wait. Only app-touching tools queue, showing
  "⏳ Waiting: another task is using the apps".
- **iPhone chats**: `PhoneServer.remoteSessions[chatId]`, one `ChatSession` per phone chat.

**How to change it:** raise concurrency with `BackgroundTasks.maxRunning` (mind API rate limits). New schedule
types go in `Routine.next(after:)`. Anything new that clicks or types must go through the app lane.

---

## 8. State and storage

- **`Store.shared`** owns every persisted list as an `@Published` property whose `didSet` writes its JSON file
  (`save(value, "file.json")`). SwiftUI views observe it directly. Files are listed in
  [developer.md § 7](developer.md#7-data-files-library-application-support-jarvis).
- **History with undo**: `record(icon, summary, undo: UndoOp?)`. `UndoOp` cases know how to reverse memory, rule,
  reminder and event changes; History's Undo button applies them.
- **Usage**: `recordUsage` prices each turn with the current `ModelOption` (input, output, cache read/write, searches)
  and `totals(since:)` sums it for the Usage tab and budget.
- **Conversations**: `logTurn` appends to `conversations.json` (180 days, 1,000 chats); `search_history` searches them.
- **Settings** live in `UserDefaults` (keys in [developer.md § 6](developer.md#6-settings-userdefaults-domain-localjarvis)),
  secrets in the Keychain.

**How to change it:**

- New persisted list: add `@Published var x: [T] = [] { didSet { save(x, "x.json") } }` to `Store`, load it in
  `init()` with a default, make `T: Codable`. Add new fields to existing types **as optionals or with defaults**,
  or old files will fail to decode and load as empty.
- New setting: `UserDefaults` key with a default via `object(forKey:) as? T ?? default`, or `@AppStorage` in views.
  Add it to the developer.md table.
- Never put secrets in JSON or `UserDefaults`: use the `Keychain` pattern.

---

## 9. Self-update: Jarvis changes its own code

```mermaid
sequenceDiagram
    actor U as User
    participant SU as SelfUpdate
    participant G as git (repo)
    participant CC as claude -p
    U->>SU: "Update Jarvis itself: …" / /update / Build it now
    SU->>G: snapshot(): init if needed, commit "Snapshot before self-update"
    SU->>CC: run in the project folder (projectFolder), acceptEdits,<br/>allowed: read/edit/write + swiftc -typecheck,<br/>git write commands denied, $15 budget
    CC-->>SU: JSON result (summary, cost)
    SU->>SU: swiftc -typecheck (every file in mac/sources)
    alt fails
        SU->>G: reset --hard snapshot
    else no diff
        SU-->>U: "finished without changing anything"
    else ok
        SU->>G: add -A, commit "Jarvis self-update: …"
        SU-->>U: summary + diff, Install / Discard
        U->>SU: Install → mac/build.sh, relaunch
    end
```

Undo reverts to the snapshot before the last installed update and rebuilds. `ask_claude_code` (and `/claude`) uses
the same `ClaudeCodeCLI.run` **read-only** (`dontAsk`, Edit/Write disallowed, $5 budget) in the user's code folder.

**How to change it:** permissions and budgets are the argument lists in `ClaudeCodeCLI.run` and `runClaude`.
`swiftFiles()` finds Swift files in every subfolder of `mac/sources/`. Self-update commits the **whole** working
tree (`git add -A`), so commit your own work before using it.

---

## 10. Learning: signals, reflection, lessons

Two loops, both local except for the summarized call to Claude:

1. **Per task (`Evolve`)**: after a run with ≥ 2 tool calls or an error/denial, `reviewRun` asks Claude (cheap model)
   "did this meet the objective?" and may write a one-line **lesson** (`lessons.json`). The 30 newest lessons are added
   to every system prompt. Missing abilities become feature-idea suggestions. Off with `learnEachTask`.
2. **Weekly (`Learning`)**: `store.logEvent(kind, detail, app:)` records signals (👍/👎, Shorter, errors, denials,
   commands, pastes). Every 6 h it checks: ≥ 7 days since `lastReflection` and ≥ 30 new signals → `reflect()` asks
   Claude for up to 8 suggestions (rule, command, app style, memory, feature idea) with a JSON schema. Nothing applies
   until the user clicks **Apply**; feature ideas go to `improvements.md`.

**How to change it:** log a new signal with `store.logEvent` where it happens. Change what reflection may propose in
`Learning.system` / `Learning.schema` and handle the new kind in `apply()`.

---

## 11. Voice and persona

```
Mic → AVAudioEngine → SFSpeechRecognizer (on-device when possible)
        → partial text into the bar
        → Endpointer (timer, 0.2 s) → EndpointState (pure logic) → send / keep listening
```

- **Endpointing** (`Endpoint.swift`, tested): `EndpointPolicy` decides when speech is over using silence length
  (`pauseSeconds`), dangling words ("and", "the"…), `NoiseFloor` and `SegmentGuard`. Keep it free of AVFoundation.
- **Wake word** (`WakeWord.swift`): a continuous recognizer restarted every ~50 s, paused while dictating
  or speaking; hearing "Jarvis …" opens the bar and sends the rest.
- **Speaking**: `Speaker` (`Voice.swift`) and `JarvisVoice.best` (prefers British Premium/Enhanced voices).
- **Announcer**: 60 s timer for the morning brief on wake/unlock, routine-ready, battery 20/10 %;
  silent 23:00–07:00 and while locked.
- **HUD**: the small glowing ring window (listening, working, speaking).

**How to change it:** speech timing → `EndpointPolicy` + a test in `mac/tests/main.swift`, then `./mac/test.sh`. A new spoken
alert → a check in `Announcer`'s tick, respecting quiet hours. Logs: `~/Library/Logs/Jarvis/voice.log`.

---

## 12. Today, briefing and timers

- **`Today`** wraps EventKit: list/add/complete reminders, list/add events, and reads unread Apple Mail through Apple
  Events only when Mail is running. It never deletes.
- **`TodayModel` / `TodayCard`** (`ui/bar/TodayCard.swift`) show events and due to-dos in the empty bar, refreshed on open.
- **`Briefing.gather()`** builds Yesterday / Today / Achieved from Reminders, Calendar and Jarvis's own history. It's
  read-only and used by: the bar ("morning briefing" is answered locally, no API call), the `morning_briefing` tool,
  `BriefingScheduler` (notification at `briefingTime`, once a day), `DailyReport.copy()` and `GET /api/briefing`.

| Timer                 | Interval              | Owner                    |
| --------------------- | --------------------- | ------------------------ |
| Routines              | 30 s                  | `Routines.tick`          |
| Briefing notification | 60 s                  | `BriefingScheduler.tick` |
| Announcer             | 60 s                  | `Announcer`              |
| iCloud relay          | 3 s                   | `PhoneRelay.tick`        |
| Reflection check      | 6 h                   | `Learning.maybeReflect`  |
| Dictation endpointing | 0.2 s while listening | `Endpointer`             |
| HUD animation         | 0.15 s while visible  | `HUD`                    |

---

## 13. The iPhone app

### 13.1 Transport

```mermaid
flowchart LR
    subgraph iPhone
        UI[SwiftUI tabs] --> AM[AppModel / ChatModel]
        AM --> JC[JarvisClient]
        W[Widgets / Live Activity] --- SS[(App Group<br/>SharedStore)]
        SH[Share extension] --> JC
        BGR[BGTask refresh] --> JC
    end
    JC -- "HTTPS :51790, pinned cert,<br/>HMAC-signed" --> PS
    SC[Siri Shortcut] -- "HTTP :51789,<br/>X-Jarvis-Token" --> PS
    SC2[Shortcut via iCloud Drive] -- "Requests/ → Replies/" --> PR
    subgraph Mac
        PS[PhoneServer<br/>NWListener] --> API[api(method, path)]
        API --> RS[remoteSessions: ChatSession]
        API --> STO[Store / Routines / Briefing]
        PR[PhoneRelay] --> RS2[ChatSession]
    end
```

- **Pairing**: Settings → iPhone shows `jarvis://pair?host&port&token&tls&fp`. The phone saves host/ports/fingerprint in
  the App Group and the token in the shared Keychain (`Pairing.save`).
- **Every request** from `JarvisClient.raw` is signed (`Signing.swift` ↔ `PhoneSigning`) and goes over TLS pinned to
  `fp`. The Mac accepts private addresses only, checks the signature (or the legacy token), then routes `/api/*` in
  `PhoneServer.api`.
- **Errors** map to `JarvisError` (`unreachable`, `wrongCode`, `wrongCertificate`, `busy` = HTTP 409, `notFound`) with a
  plain-language message each.

### 13.2 A phone chat

1. `POST /api/chat {text, chatId?, attachments?}` → the Mac creates or reuses `remoteSessions[chatId]`, saves uploads,
   calls `send()`. Returns `chatId` (409 if still busy).
2. The phone **polls** `GET /api/chat/{id}` every 0.6 s while busy or waiting for approval, every 3 s otherwise
   (`ChatModel.startPolling`). The response is the session's `items` (text, steps, thinking, approvals).
3. Approval cards: Allow / Allow for 1 hour need **Face ID** (`AppModel.confirm`), then `POST …/decide`.
4. **Status loop**: `GET /api/status` every 4 s while anything runs, 15 s otherwise. It lists "now" items (bar chat,
   phone chats, routines, background tasks) with pending approvals; the Mac tab acts on them via `/api/now/{id}/…`.
5. **Background**: `BGAppRefreshTask` `local.jarvis.phone.refresh` checks status and `GET /api/events/{since}` to
   notify "Jarvis needs you" / "done". Widgets read a snapshot written to the App Group; the Live Activity updates
   while the app runs.

There is no push: the phone only learns things when it asks. See `core-problems.md` for the relay/APNs plan.

**How to change it: add a phone feature**

1. Mac: add a `case ("GET"|"POST", n) where p[0] == "name":` in `PhoneServer.api` returning `(status, json)`.
   Return only JSON-safe types; dates via `iso()`.
2. iPhone: add a `Decodable` model in `ios/shared/Models.swift` (fields optional for older Macs) and a method in
   `JarvisClient`.
3. Use it from `AppModel` / a view. Add a decoding test in `ios/tests/JarvisPhoneTests.swift`.
4. New files: run `xcodegen`. Shared code used by widgets or the Share extension goes in `ios/shared/`.
5. Don't change the signing canonical string on one side only: both `PhoneSigning` and `Signing.swift` must match.

---

## 14. UI structure

| Piece                                              | Type                                                                                          | File                                               |
| -------------------------------------------------- | --------------------------------------------------------------------------------------------- | -------------------------------------------------- |
| Floating window                                    | `JarvisPanel: NSPanel`                                                                        | `main.swift`                                       |
| Bar (capsule, input, chips, command list, card)    | `BarView`                                                                                     | `ui/bar/BarView.swift`                             |
| Card content, grouped steps, sources, working edge | `ProcessGroup`, `SourceChips`, `WorkingEdge`                                                  | `ui/bar/AnswerCard.swift`                          |
| Glass material                                     | `Glass`, `VisualEffect` (`NSVisualEffectView`)                                                | `ui/common/GlassControls.swift`                    |
| Design tokens, ring, Today card, key hints         | `Jv`, `JarvisRing`, `TodayCard`, `KeyHints`                                                   | `ui/common/Design.swift`, `ui/bar/TodayCard.swift` |
| Settings window and tabs                           | `SettingsRoot`, `Tab`, `MemoryView`, `RulesView`, `HistoryView`, `UsageView`, `SettingsView`… | `ui/settings/` (one file per page)                 |
| Feature settings                                   | `ImproveView`, `LeadsView`, `RoutinesView`, `PhoneServerSection`, `SelfUpdateSection`         | their feature files                                |
| Background tasks list and live strip               | `TasksCard`, `ProcessStrip`                                                                   | `ui/bar/TasksCard.swift`                           |

A `ChatSession`'s `items: [ChatItem]` is the single source of truth for what the card shows. Roles: `user`,
`assistant`, `thinking`, `activity` (✓ steps), `error`, `approval`. The same items are serialised for the phone.

**How to change it:** new card element → a new `ChatItem.Role` or field, rendered in `AnswerCard`/`BarItemView`
**and** mapped in `PhoneServer.item(_:)` for the phone. Follow `CLAUDE.md`: one cyan accent, glass, minimal words.

---

## 15. Change recipes ("I want to…")

| I want to…                               | Touch                                                                                                | Verify                                          |
| ---------------------------------------- | ---------------------------------------------------------------------------------------------------- | ----------------------------------------------- |
| Let Claude do a new thing on the Mac     | `tools` in `ToolDefinitions.swift` + a case in the right `ChatSession+…Tools.swift` group (§ 4)      | New chat in the bar                             |
| Make an action ask (or not) for approval | `riskyWords`/`protectedWords` in `Safety.swift`, `Shell.classify` (§ 5)                              | Try it; check History                           |
| Add a `/command`                         | `commands` in `Commands.swift` (§ 6)                                                                 | Type `/`                                        |
| Change the system prompt                 | `systemPrompt()` (§ 3.1)                                                                             | New chat                                        |
| Change the default model or prices       | `ModelCatalog.builtIn` / `defaultID` in `Models.swift`                                               | `./mac/test.sh`                                 |
| Save a new kind of data                  | `Store.swift` (§ 8)                                                                                  | Inspect `~/Library/Application Support/Jarvis/` |
| Add a setting                            | `UserDefaults`/`@AppStorage` + a control in the right `ui/settings/` file                            | Settings window                                 |
| Add a scheduled job                      | a `Routine` (user-level) or a timer service started in `main.swift` (§ 2, § 7)                       | Wait for the tick                               |
| Change speech timing                     | `Endpoint.swift` + test (§ 11)                                                                       | `./mac/test.sh`, `voice.log`                    |
| Add an iPhone screen or API              | `PhoneServer.api` + `ios/shared` + view (§ 13)                                                       | `xcodegen`, `xcodebuild test`, device           |
| Add a global shortcut                    | `registerHotKeys` + `hotKey` in `main.swift` (§ 2)                                                   | Rebuild, press it                               |
| Change the look                          | `Jv` in `ui/common/Design.swift`, `Glass` in `ui/common/GlassControls.swift`; read `CLAUDE.md` first | `--demo` launch                                 |
| Change what self-update may do           | `ClaudeCodeCLI.run`, `SelfUpdate.runClaude` (§ 9)                                                    | Small `/update` request                         |
| Split a big file                         | Move a job into `Type+Job.swift` in the same folder (rules C2, S5); build and self-update find it    | `npm run check && ./mac/build.sh`               |

After any change: `npm run check`, `./mac/build.sh`, try it in the real app, update `system-and-features.md` for
user-visible behaviour and this file for flow changes.
