# Agent Status

A small Mac window that lists Claude, Codex and Antigravity sessions as **Needs you**, **Working** or **Finished**.
Clicking a session opens its chat. The app itself only watches: there is nothing to approve or answer in it, and it runs locally on one Mac.

```sh
sh scripts/check.sh   # checks on made-up sessions
sh scripts/build.sh   # builds "build/Agent Status.app"
sh scripts/install.sh # builds, then puts it in Applications and opens it
```

Only Apple's Command Line Tools are needed, not Xcode. That is why the code avoids `@State` and other SwiftUI macros.

The number on the Dock icon is how many sessions need you. The menu bar shows that number and how many are working.
Closing the window leaves both running; quit from the menu bar or with ⌘Q.

A sound plays when a session starts to need you (Glass) or finishes (Pop), but not when you stop one yourself.
Turn sounds off with the speaker in the window or **Play Sounds** in the menu bar.

**Plan limits** shows each limit with the time it was recorded:

- **Codex:** the `rate_limits` in its newest session log.
- **Claude:** `~/Library/Application Support/Agent Status/claude-limits.json`, written by the small Claude add-on in `claude-mod`.
  Claude tells the add-on the 5-hour and weekly percentages after a reply. The add-on saves those, the reset times and the time
  of the reading, and nothing else. Without the add-on there is no Claude bar.
- **Antigravity:** saves none, checked on 29 December 2026.

To install the add-on for every Claude Code session on this Mac, or remove it (`claude` is Claude Code's command):

```sh
claude plugin marketplace add "$PWD/claude-mod" && claude plugin install agent-status-limits@agent-status
claude plugin uninstall agent-status-limits@agent-status && claude plugin marketplace remove agent-status
```

Claude reads it from this folder, so keep the folder in place. Open sessions pick it up when they restart.

## Opening a chat

| | Opens |
|---|---|
| Claude | `claude://claude.ai/epitaxy/local_…`; nothing for sessions in a terminal |
| Codex | `codex://threads/<id>` |
| ChatGPT | `https://chatgpt.com/c/<id>`, handed to the ChatGPT app |
| Antigravity | only the app, as it has no link to a conversation |

These links are not documented by the tools. A link only opens a chat and never carries a prompt.

## Rules

- The app never writes to another tool's files, changes its settings or adds hooks to it. The optional `claude-mod` is the one
  thing that runs inside another tool, and it writes only the file named above.
- Never go online. Never read `auth.json`, `*.key` files or tokens.
- Message text may be checked for a closing question mark. It is never shown, kept or logged.
- One tool failing must not hide the others.

## Where each state comes from

| | List | Working / finished | Needs you |
|---|---|---|---|
| Claude | `~/.claude/sessions/*.json`, plus the app's session records | `status` is `busy` / `idle` | `status` is `waiting` |
| Codex | `threads` in `~/.codex/state_N.sqlite` | `task_started` / `task_complete` / `turn_aborted` in the chat's log | open permission call while `approvals_reviewer` is `user`, or an open `request_user_input` |
| Antigravity | `conversation_summaries.db` | `status` is `…RUNNING` / `…IDLE` | a step with status 9 in `conversations/<id>.db` |

ChatGPT chats run on ChatGPT's servers, also when opened in the same app as Codex. Only their title and last change are
stored locally (`local_thread_catalog` in `~/.codex/sqlite/codex.db`), so they are listed under **Online chats** without a status.
Checked on 29 December 2026: `active_chat_turns` in that database was empty, and the app's log called a chat `idle` while it kept growing.

In the other three, a finished turn whose last message ends with a question also counts as **Needs you**, for up to a day.
Finished sessions stay for an hour. Codex's automatic review sessions are hidden.

These are the tools' private formats, seen working on 29 December 2026 (Claude 2.1.358, Codex 0.180 alpha, Antigravity 2.42).
An update can change them. Not yet seen live: Claude plan approvals and permission prompts, and Codex `require_escalated` or question prompts waiting for a person.

`scripts/icon.swift` drew `Resources/AppIcon.icns` (run it with an `.iconset` folder name, then `iconutil -c icns`).
`Checks/dump.swift` prints what the window would show; `Checks/preview.swift` draws it with sample sessions;
`Checks/app.swift` tests the counts, closing and reopening in a real app that appears for a few seconds.
