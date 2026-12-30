# Jarvis — Plan

A personal Mac assistant for work on the user's own project and daily life. Built slowly, one phase at a time;
each phase ships something usable on its own.

_Last updated: 2026-12-10_

## Decisions

| Topic     | Decision                                                                                                                                                                                                                                                         |
| --------- | ---------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| Form      | Native macOS app (Swift), menu bar icon + global hotkeys, usable over every app                                                                                                                                                                                  |
| Design    | **Glass bar** (design 2 on the design canvas): a glass capsule that grows into a glass answer card. Memory, Rules, History, Usage and Settings live in a separate window. Style: minimal, glass, Apple-like |
| Agent     | Jarvis can click, type and press keys in apps. Ordinary steps run on their own; only serious ones (send, post, delete, pay, submit…) ask Allow / Deny                                                                                                            |
| Location  | `~/Projects/evanth-ai` by default (UserDefaults `projectFolder`)                                                                                                                                                                                                 |
| AI model  | Claude Haiku 5.5 (`claude-haiku-5-5`), $0.10 / $0.50 per 1M input/output tokens                                                                                                                                                                                  |
| AI access | Claude API key, stored in the macOS Keychain (never in files)                                                                                                                                                                                                    |
| Data      | Local only: JSON files in `~/Library/Application Support/Jarvis`                                                                                                                                                                                                 |
| To-dos    | Apple Reminders through EventKit, so they sync to iPhone                                                                                                                                                                                                         |
| Calendar  | Apple Calendar through EventKit; covers Google/iCloud accounts already added there                                                                                                                                                                               |
| Gmail     | Gmail API (OAuth). Purpose: **hide useless mail**, surface what matters                                                                                                                                                                                          |
| Safety    | Jarvis never sends anything on its own. Archiving only, never deleting; everything reversible                                                                                                                                                                    |

**Why native Swift instead of a Node/Bun backend:** the Mac has 8 GB RAM and was swapping heavily.
A native app idles around 50–60 MB with no background server. Swift has no official Anthropic SDK,
so the app calls the Messages API over HTTPS directly.

**Estimated AI cost:** triaging about 100 emails a day plus normal chat should come to well under $1 a month on Haiku 5.5.

## Out of scope (decided)

- Sales / CRM
- WhatsApp
- Voice ("Hey Jarvis"), habits and other extras

## Phases

### Phase 1: Assistant over every app ✅ built (v0.1)

- ⌥Space opens the glass bar over any app; ⌥⇧Space summarizes the selection; ⌥Esc stops a task
- Sees the current app, selected text, the clipboard (on request) and the screen (on request)
- Answers stream in, with Paste into [app], Copy, Shorter and New buttons
- `/` commands: summarize, explain, reply, fix, shorter, translate, screen, clipboard, new…
- Agent actions in apps: read controls, click, fill fields, type, press keys, open apps and URLs.
  Only serious steps (send, post, delete, pay…) ask for approval
- Memory you can see and edit, rules in plain English, history with undo, usage and cost with a budget
- Full details: `system-and-features.md`

**Still to do in Phase 1:**

- Test with a real API key
- Fix whatever the first week of real use turns up
- Optionally switch to Apple's Liquid Glass after moving to macOS 26
- Optionally add DevPulse dev tools (stop dev processes, brew services, git status)

### Phase 2: To-dos + Calendar ✅ built (2026-12-10)

- "Remind me to call the dentist at 10" → Apple Reminders (with an alert); "Block 2 hours Friday for writing" → Apple Calendar
- "What's on today?" reads both; "done with the dentist" ticks it off. Everything added can be undone in History
- Fuller morning brief when the Mac wakes: calendar, to-dos due or overdue, the unread Apple Mail that matters, routines
- Today card in the empty bar: today's events and due to-dos, tick to mark done ✅ built (2026-12-10)

### Phase 3: Gmail filter (avoid useless mail)

- Haiku sorts each new email: **Important**, **Needs reply**, **FYI**, **Useless**
  (promotions, newsletters, notifications, cold spam)
- Useless mail gets the label `Jarvis/Skipped` and is archived (reversible, never deleted)
- First week runs in suggest-only mode: it labels mail but doesn't archive it, so you can check its accuracy
- Learns from corrections: mark something as "this was important", and similar mail is kept in future
- Weekly unsubscribe suggestions for senders that are always useless
- Inbox view in Jarvis shows only Important + Needs reply

### Phase 4: Daily brief

- Morning summary: today's calendar, open to-dos, important emails, PRs/CI status for the user's own project
- Shown when the Mac wakes in the morning, and also on demand ("brief me")

### Phase 5: Project marketing

- Turn git commits into release notes and changelog posts
- Draft X and LinkedIn posts in your voice (you approve, copy, and post yourself)
- Keep a content calendar using the to-do and calendar features from Phase 2

## One-time setup needed from you

- Phase 1: Claude API key (console.anthropic.com → API Keys), plus Accessibility and (optionally) Screen Recording permission
- Phase 2: allow Calendar and Reminders access when macOS asks
- Phase 3: a Google Cloud OAuth client for Gmail (I'll walk you through it, about 10 minutes)

## iPhone app (native) — decided 2026-12-09

The user chose a native iPhone app over a web app ("feel the power of iPhone").

- **Phase 0 (user):** install Xcode from the App Store, add Apple ID in Xcode → Settings → Accounts, turn on Developer Mode on the iPhone. A free Apple ID means the app must be reinstalled every 7 days; a paid account ($99/yr) removes that and enables push notifications.
- **Phase 1 ✅ (Mac side, built):** JSON control connection in Jarvis on port 51789, protected by the access code: status, chat with live updates, approvals (allow / allow for 1 hour / deny), stop, past chats and resume, routines (list, run, results), leads (list, set status), allow-for-1-hour, and a live screen view (JPEG). QR pairing code in Settings (`jarvis://pair?host=…&port=…&token=…`).
- **Phase 2 ✅ built (2026-12-11):** SwiftUI iPhone app in `ios/` (see `ios.md`), built with Xcode 27.2 in Swift 6 mode: scan-to-pair, chat with live answers, approvals behind Face ID for anything running on the Mac (Status → Now), haptics, tabs for Chat / Routines / Leads / Screen / Status, Siri and the Action button via App Intents, Share to Jarvis. Encrypted connection (TLS on port 51790, pinned certificate) with signed requests.
- **Phase 3 ✅ mostly built (2026-12-11):** Home and Lock Screen widget, Live Activity in the Dynamic Island while Jarvis works, notifications when Jarvis needs you (background check; no push without a paid account). Still to do: Control Center button.
- **Anywhere access:** Tailscale (free) on Mac and iPhone; the connection already accepts Tailscale addresses.
- **Full remote control of the Mac:** use macOS Screen Sharing (System Settings → General → Sharing) with an iPhone screen-sharing app; the Jarvis app's Screen tab is a live view, not full control.
