// Every tool Claude can call on this Mac, with the description and inputs it sees.
import AppKit

@MainActor
extension ChatSession {
    static let tools: [[String: Any]] = {
        func tool(_ name: String, _ desc: String, _ props: [String: Any] = [:], _ required: [String] = []) -> [String: Any] {
            [
                "name": name,
                "description": desc,
                "eager_input_streaming": true,
                "input_schema": [
                    "type": "object", "properties": props, "required": required, "additionalProperties": false,
                ] as [String: Any],
            ]
        }
        func str(_ d: String) -> [String: Any] { ["type": "string", "description": d] }
        func num(_ d: String) -> [String: Any] { ["type": "number", "description": d] }
        return [
            tool("read_window", "List the controls and text in the target app's front window. Each gets an id like e12 for click and set_text. Call it again after acting to check the result."),
            tool("click", "Click a button, link, checkbox, tab or menu item listed by read_window.", ["element_id": str("Element id, e.g. e12")], ["element_id"]),
            tool("set_text", "Replace the contents of a text field or text area listed by read_window.", ["element_id": str("Element id"), "text": str("The full new text")], ["element_id", "text"]),
            tool("type_text", "Type text at the current keyboard focus in the target app.", ["text": str("Text to type")], ["text"]),
            tool("press_keys", "Press a key or shortcut in the target app, e.g. \"return\", \"tab\", \"escape\", \"down\", \"cmd+l\", \"cmd+shift+t\".", ["keys": str("Key combination")], ["keys"]),
            tool("look_at_screen", "Take a screenshot of the target app's window, to see what's visible or before click_at."),
            tool("click_at", "Click a point on the most recent screenshot, in that image's pixel coordinates. Use only when read_window doesn't list the control.", ["x": num("x in screenshot pixels"), "y": num("y in screenshot pixels"), "target": str("What you're clicking, e.g. 'Send button'")], ["x", "y", "target"]),
            tool("open_app", "Open or switch to an app by name, e.g. Mail, Notes, Google Chrome. It becomes the target app.", ["name": str("App name")], ["name"]),
            tool("open_url", "Open a web address in the default browser, which becomes the target app.", ["url": str("Full URL including https://")], ["url"]),
            tool("remember", "Save a lasting fact about the user, their work, people or preferences.", ["fact": str("The fact as a short standalone sentence")], ["fact"]),
            tool("forget", "Delete a saved memory by id.", ["memory_id": str("Memory id, e.g. m3")], ["memory_id"]),
            tool("add_rule", "Add a standing instruction to follow in every future answer.", ["rule": str("The rule as a short instruction")], ["rule"]),
            tool("add_command", "Create or update a custom slash command the user can pick from the / menu in the bar, e.g. /vocab-quiz. Running it sends the prompt to you as a new request. Use this whenever the user asks for a command or shortcut; never imitate one with a rule.", ["name": str("Short lowercase name without the slash, words joined by hyphens, e.g. vocab-quiz"), "prompt": str("The full instruction you should follow when the command runs, written as the user speaking to you")], ["name", "prompt"]),
            tool("remove_command", "Delete one of the user's custom slash commands.", ["name": str("The command name, with or without the slash")], ["name"]),
            tool("remove_rule", "Delete a standing rule by id.", ["rule_id": str("Rule id, e.g. r2")], ["rule_id"]),
            tool("update_rule", "Change the wording of an existing standing rule, keeping its id.", ["rule_id": str("Rule id, e.g. r2"), "rule": str("The new rule as a short instruction")], ["rule_id", "rule"]),
            tool("update_memory", "Change an existing saved memory, keeping its id.", ["memory_id": str("Memory id, e.g. m3"), "fact": str("The corrected fact as a short standalone sentence")], ["memory_id", "fact"]),
            tool("run_command", "Run a shell command on the user's Mac (zsh with their PATH and Homebrew; internet access) and get its output and exit code. Look-only commands run at once; changes wait for the user's approval; destructive ones always ask; sudo works only if the user saved their Mac password in Settings; it always asks first.", [
                "command": str("The exact command, e.g. brew install --cask discord"),
                "folder": str("Folder to run in, e.g. ~/Projects/my-project. Defaults to the home folder."),
                "why": str("One short line the user sees in the approval card"),
            ], ["command", "why"]),
            tool("check_internet", "Find out why the internet is slow or not working. Look-only, takes up to about a minute. Measures speed (Apple's networkQuality, or a download test if that fails), pings the router and a public host, checks name lookups (DNS) and traces the route when needed. Returns a plain-language verdict, next steps and the measurements."),
            tool("ask_claude_code", "Ask Claude Code (the user's coding agent, on their subscription) to research a folder on their Mac: read and search code and documents, explain how things work, find where something happens, spot bugs, summarize. Read-only: it can't edit files or run commands. Takes from under a minute to a few minutes.", [
                "folder": str("Folder to work in, e.g. ~/Projects/my-project"),
                "task": str("What to find out, written so it can be done without this conversation"),
            ], ["folder", "task"]),
            tool("change_code_with_claude", "Ask Claude Code to make code changes in a folder on the user's Mac: edit and create files, run builds and tests. The user approves each run first. Use only when the user asks for code to be changed.", [
                "folder": str("Folder to work in, e.g. ~/Projects/my-project"),
                "task": str("Exactly what to change, written so it can be done without this conversation"),
            ], ["folder", "task"]),
            tool("save_lead", "Save a potential early user found in a public post. Duplicates are refused.", [
                "handle": str("Their public username or name as shown in the post"),
                "platform": str("Where the post is, e.g. Reddit r/CharacterAI, X, Hacker News"),
                "url": str("Link to the post or comment"),
                "quote": str("Their own words describing the problem, copied exactly, up to 2 sentences"),
                "why": str("One line: why they fit the lead profile"),
                "fit": ["type": "integer", "description": "1 (weak) to 5 (perfect fit)"] as [String: Any],
                "message": str("Draft reply for the founder to send personally"),
                "post_date": str("When they posted, if shown, e.g. 2026-11-28 or '3 days ago'"),
            ], ["handle", "platform", "url", "quote", "why", "fit", "message"]),
            tool("notify_user", "Send the user a Mac notification. Use for anything urgent, anything that needs their decision, or a result they should see right away.", ["message": str("One or two short sentences"), "urgent": ["type": "boolean", "description": "True if it needs the user's attention soon"] as [String: Any]], ["message"]),
            tool("add_reminder", "Add a to-do to Apple Reminders (syncs to iPhone). With a time, it alerts then.", [
                "title": str("Short to-do, e.g. Call the dentist"),
                "due": str("Optional local due date/time, \"YYYY-MM-DD HH:mm\" or \"YYYY-MM-DD\""),
                "notes": str("Optional notes"),
                "list": str("Optional Reminders list name; defaults to the default list"),
            ], ["title"]),
            tool("list_reminders", "List open to-dos from Apple Reminders with their ids, soonest due first.", [
                "due_by": str("Optional: only those due on or before this local date/time, e.g. end of today \"YYYY-MM-DD 23:59\". Overdue ones are included."),
            ]),
            tool("complete_reminder", "Mark a to-do in Apple Reminders as done.", ["reminder_id": str("Id from list_reminders")], ["reminder_id"]),
            tool("morning_briefing", "Read-only morning briefing in plain language: Yesterday (what the user and \(Brand.name) did), Today (events and reminders due, as a plan) and Achieved (what got finished). Show its text to the user as is.", [:]),
            tool("add_event", "Add an event to Apple Calendar (syncs to iPhone). Never invites anyone.", [
                "title": str("Event title"),
                "start": str("Local start, \"YYYY-MM-DD HH:mm\", or \"YYYY-MM-DD\" for all day"),
                "end": str("Optional local end, \"YYYY-MM-DD HH:mm\". Defaults to one hour after start."),
                "location": str("Optional place"),
                "notes": str("Optional notes"),
                "calendar": str("Optional calendar name; defaults to the default calendar"),
            ], ["title", "start"]),
            tool("list_events", "List Apple Calendar events between two local dates/times.", [
                "from": str("Local start, \"YYYY-MM-DD HH:mm\" or \"YYYY-MM-DD\""),
                "to": str("Local end, \"YYYY-MM-DD HH:mm\" or \"YYYY-MM-DD\" (inclusive of that whole day)"),
            ], ["from", "to"]),
            tool("update_plan", "Show the user your plan for a multi-step task and its progress. Call it at the start of any task longer than about five steps, and again whenever steps finish or the plan changes.", [
                "steps": ["type": "array", "description": "Every step, in order", "items": [
                    "type": "object",
                    "properties": ["text": str("The step, a few words"), "done": ["type": "boolean"] as [String: Any]],
                    "required": ["text", "done"], "additionalProperties": false,
                ] as [String: Any]] as [String: Any],
            ], ["steps"]),
            tool("search_history", "Search the user's past conversations with you and your past actions, stored on their Mac. Returns the best-matching exchanges with dates and apps.", ["query": str("Keywords to look for, e.g. 'Sam pricing reply'. Empty string for the most recent items."), "days": num("Optional: only look back this many days, e.g. 1 for today and yesterday")], ["query"]),
        ]
    }()
}
