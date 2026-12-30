# Agent Status

A small Mac window that lists your Claude, Codex, Antigravity and Cursor sessions as **Needs you**, **Working** or **Finished**,
with recent ChatGPT chats and how much of your Claude and Codex plan limits is used.
It only watches: clicking a session opens its chat, and there is nothing to approve or answer in the app itself.

<p align="center">
  <img src="docs/light.png" width="49%" alt="The window in light mode: three sessions need you, three are working, one online chat, three finished, one pinned, and four plan limit bars">
  <img src="docs/dark.png" width="49%" alt="The same window in dark mode">
</p>

This is a personal project, shared as it is, with no promise of support or updates. It is not made or endorsed by Anthropic,
OpenAI, Google or Cursor. It relies on file formats and links those tools do not document, so one of their updates can break it.

## What you see

The pictures on this page show the real window with made-up sessions.

| Mark | Listed under | Meaning |
|---|---|---|
| Orange exclamation mark | Needs you | Waiting for your approval or answer, or ended by asking you a question |
| Blue dot | Working | Running now, with what it is doing and for how long |
| Cloud | Online chats | A ChatGPT chat that changed in the last hour; whether it is working is not known |
| Green tick | Finished | Done |
| Red cross | Finished | Stopped with an error |
| Grey square | Finished | Stopped before it was done |
| Pin | Any | You pinned it, so it stays until you unpin it |
| Dashed circle | Pinned | It was working or waiting when its tool last listed it; what it does now is not known |

A plan limit bar is blue, turns orange at 80% and red at 95%.

**In the menu bar:** how many need you and how many are working, only working, or neither. Clicking it opens the list.

<p align="center">
  <img src="docs/menubar.png" width="360" alt="Three states of the menu bar item: 3 need you and 3 working, 2 working, and a plain list icon"><br><br>
  <img src="docs/menu.png" width="500" alt="The menu bar list, with the sessions that need you, the ones working, and the Play Sounds setting">
</p>

**When a tool can't be read**, or the list is out of date, the bottom of the window says so. On the right, the window with nothing to list.

<p align="center">
  <img src="docs/broken.png" width="49%" alt="The window warning that Codex can't be read right now and that the list was last updated 41 seconds ago">
  <img src="docs/empty.png" width="49%" alt="The window with no recent sessions">
</p>

## What you need

- A Mac with macOS 14 or later. Built and used on Apple silicon; Intel has not been tried.
- Apple's free Command Line Tools. If you don't have them, run `xcode-select --install` in Terminal.
- At least one of Claude (the desktop app's Code tab or Claude Code in a terminal), Codex in the ChatGPT app,
  Antigravity, or Cursor (its agents window only; chats in the editor window and cloud agents are not listed).
  Tools you don't have are simply not listed.

## Install

1. **Download it.** On [the repository page](https://github.com/madtod/agent-status) choose **Code → Download ZIP** and open the
   file, or use `git clone https://github.com/madtod/agent-status.git`.
2. **Put the folder somewhere permanent**, not in Downloads. The Claude add-on is read from it.
3. **Open Terminal in that folder:** type `cd `, drag the folder into the Terminal window and press Return.
4. **Install the app:**

   ```sh
   sh scripts/install.sh
   ```

   This builds it on your Mac, puts it in Applications and opens it. To share it, send people this page, not the finished app:
   it is not signed with an Apple developer account, so macOS is likely to block a copy that was downloaded.
5. **Add the Claude limit bars** (optional, see below):

   ```sh
   sh scripts/install-mod.sh
   ```

   Then quit and reopen Claude, send any message, and wait for the reply.

To have it open by itself, add Agent Status in System Settings → General → Login Items.

## Using it

- **Dock icon:** the number is how many sessions need you.
- **Menu bar:** shows that number and how many are working. Its list opens a chat too.
- **Closing the window** leaves both running. Quit from the menu bar or with ⌘Q.
- **Sounds:** Glass when a session starts to need you, Pop when one finishes, none when you stop one yourself.
  Turn them off with the speaker in the window or **Play Sounds** in the menu bar.
- **Finished** sessions stay for an hour. Choose 1, 6 or 24 hours at the bottom of the window. **Clear now** takes them and
  the online chats off the list at once; the chats themselves stay in their own apps, and one you continue is listed again.
- **Pin a chat** to keep it in the list until you unpin it: point at it and click the pin, or right-click it. A pinned chat that is working
  or needs you is listed with the others and otherwise under **Pinned**, however old it is and also after **Clear now**.
- **A session that ended with a question** counts as **Needs you** for up to a day.
- **Online chats** are ChatGPT chats. They run on ChatGPT's servers, so there is no live status for them.

## Plan limits and the Claude add-on

| | Where the bar comes from |
|---|---|
| Codex | Its newest session log. Appears by itself once Codex has been used. |
| Claude | The add-on in `claude-mod`. Needs a paid Claude plan; there are no plan limits with API billing. |
| Antigravity, Cursor | No bar: they save no figure. |

Each bar shows when its figure was recorded. Click **Plan limits** to hide the bars or show them again; the app remembers your choice.
While they are hidden, that line still warns you about a limit that is 80% used or more:

<p align="center">
  <img src="docs/folded.png" width="49%" alt="The window with the plan limit bars hidden and a warning that the Codex 5-hour limit is 84% used">
</p>

Claude keeps no up-to-date figure where the app can read it, so the add-on (a Claude Code plugin, or "mod") does that. After a reply,
Claude tells it the 5-hour and weekly percentages. It saves those, their reset times and the time of the reading to
`~/Library/Application Support/Agent Status/claude-limits.json`. It saves no messages or sign-in details and does not go online.

- **It runs in every Claude Code session on your Mac**, after a restart. `install-mod.sh` adds two entries to
  `~/.claude/settings.json`: the add-on, and where to find it.
- **The bars move only after a reply in Claude Code on this Mac.** Use on your phone or the web shows up at the next one.
- **The weekly figure can be a point lower** than the one Claude shows.
- **Claude may warn** that it could not check the add-on and that it might approve or rewrite tool calls. It does not:
  all of its code is in `claude-mod/hooks/register.ts`.
- **Keep the folder where it is.** If you move it, run `sh scripts/install-mod.sh remove`, then install the add-on again.

## Update

Get the new version into the same folder (`git pull`, or download the ZIP again and replace the folder), then run
`sh scripts/install.sh`. The add-on is updated with the folder; restart Claude to use it.

## Remove

1. Run `sh scripts/install-mod.sh remove` if you added the Claude bars.
2. Quit Agent Status and move it from Applications to the Trash.
3. Delete this folder and `~/Library/Application Support/Agent Status`.

## If something is wrong

| | Try |
|---|---|
| No Claude bars | Restart Claude, send a message and wait for the reply. Check that you are on a paid plan, and that your organization allows plugins. |
| "Claude Code was not found" | Open the Code tab in the Claude app once, then run `install-mod.sh` again. |
| `swiftc` or developer tools are missing | Run `xcode-select --install`, wait for it to finish, then try again. |
| "… can't be read right now" | If it goes away by itself, the tool's files were only busy. If it stays, that tool may have changed its files in an update. The other tools keep working. |
| A click does nothing useful | Claude sessions in a terminal have no chat to open, and Antigravity can only be brought forward. |

## Privacy

Everything stays on your Mac. The app reads the tools' own local files, never goes online and never reads sign-in files or tokens.
It shows each chat's title as the tool itself lists it, in the window and in the menu bar list, so anyone who sees your screen sees those
titles. A Codex chat that has no name yet is listed by the first line of your first message.
For a pinned chat, the app keeps the title, folder name, last state and link in its own preferences until you unpin it.
Apart from that, it checks whether a last message ends with a question mark, but never shows, keeps or logs message text.
Cursor's list of running chats also holds your prompts and an account id; the app uses neither.

## Licence

[MIT](LICENSE)

---

The rest is for changing the app.

## Opening a chat

| | Opens |
|---|---|
| Claude | `claude://claude.ai/epitaxy/local_…`; nothing for sessions in a terminal |
| Codex | `codex://threads/<id>` |
| ChatGPT | `https://chatgpt.com/c/<id>`, handed to the ChatGPT app |
| Antigravity | only the app, as it has no link to a conversation |
| Cursor | `cursor://anysphere.cursor-deeplink/agent?id=<id>` |

These links are not documented by the tools. A link only opens a chat and never carries a prompt.

## Rules

- The app never writes to another tool's files, changes its settings or adds hooks to it. One thing does change on disk:
  reading a database makes SQLite refresh the small lock file (`-shm`) that the tool already keeps beside it. Its data is not touched.
- The optional `claude-mod` is the one thing that runs inside another tool. It writes only `claude-limits.json`, and only
  `install-mod.sh` changes Claude's settings.
- Never go online. Never read `auth.json`, `*.key` files or tokens.
- Message text may be checked for a closing question mark. It is never shown, kept or logged. The one exception is a title:
  a Codex chat with no name yet is listed by the first line of its first message.
- One tool failing must not hide the others, and one unreadable chat must not hide the rest of its tool.
- A database that is busy, or whose tables an update has changed, is an error for that refresh, never a reason to show what
  it held earlier. It is read as an unchanging file only when it will not open at all and has no `-wal` or `-shm` file
  beside it, which is how a closed app leaves it.
- What cannot be read is not guessed. A tool's last rows, a chat's last row and a conversation's last approval state stay for
  up to ten seconds, with the warning and without a sound, and are then dropped.

## Where each state comes from

| | List | Working / finished | Needs you |
|---|---|---|---|
| Claude | `~/.claude/sessions/*.json`, plus the app's session records | `status` is `busy` / `idle` | `status` is `waiting` |
| Codex | `threads` in `~/.codex/state_N.sqlite` | `task_started` / `task_complete` / `turn_aborted` in the chat's log | open permission call while `approvals_reviewer` is `user`, an open `request_user_input`, or a `request_user_input_async` question with no typed answer yet |
| Antigravity | `conversation_summaries.db` | `status` is `…RUNNING` / `…IDLE` | a step with status 9 in `conversations/<id>.db` |
| Cursor | `~/.grok/agent-host-daemon/sessions/<id>/meta.json` | the chat has an entry in `interrupted-turns.json` / the entry is gone | that entry has `awaiting`: `approval` or `input` |

A Claude session file left behind by a crash is ignored when its process is gone, or when the process id now belongs to a
program that started at another time than the `procStart` the file records.

Cursor's `interrupted-turns.json` is in `~/Library/Application Support/Cursor/molten`. An entry left behind by a crash is ignored when it has
a stop time, when Cursor's agent service is gone, or when its `heartbeat.json` says that nothing is running. The service rewrites
that file every two seconds, so one left alone for a minute also means the service is gone (except just after the Mac wakes).
A finished Cursor chat is dated by when its messages were last saved, not by the chat's own time, which also moves when a
prompt is sent. A reply that was already the chat's last message before its latest turn
belongs to an earlier turn: with no newer message, that turn counts as stopped, not as done. The message itself is compared, by
its number and key in the database, because the database's own time also moves when it tidies up. A database that is missing
is not known, which is different from holding nothing newer. If the list of running turns vanishes while chats are running, they keep their state for five seconds first.

ChatGPT chats run on ChatGPT's servers, also when opened in the same app as Codex. Only their title and last change are
stored locally (`local_thread_catalog` in `~/.codex/sqlite/codex.db`), so they are listed under **Online chats** without a status.
Checked on 29 December 2026: `active_chat_turns` in that database was empty, and the app's log called a chat `idle` while it kept growing.

In the other four, a finished turn whose last message ends with a question also counts as **Needs you**, for up to a day.
Finished sessions stay for the time chosen in the window, at most a day; online chats for an hour. Codex's automatic review sessions are hidden.

These are the tools' private formats, seen working on 29 December 2026 (Claude 2.1.358, Codex 0.180 alpha, Antigravity 2.42, Cursor 3.32).
An update can change them. Not yet seen live: Claude plan approvals and permission prompts, Codex `require_escalated` prompts waiting for a person,
and a Cursor chat that failed; it would probably be listed as stopped.

A Codex question card comes from `request_user_input_async`, which returns at once while the card stays open and Codex works on.
The chat counts as **Needs you** from that call until the next message you type in the same turn, which is how the answer is
logged. If the turn ends with the card still open, the chat stays **Needs you** as a question, and the answer then starts a new turn.
Worked out from a saved log of 17 November 2026 and seen live on 29 December 2026, both ways. An online ChatGPT chat stores nothing
locally about a waiting question, so its card cannot be shown.

Seen live in Cursor on 29 December 2026: a chat waiting for approval stays counted in `heartbeat.json` as an active turn (43 seconds
in the test). A prompt sent to an existing chat is saved first and listed as a running turn within 0.3 seconds; the chat's own time
does not move until the turn ends. The list of running turns was never missing.

## Building and checking

```sh
sh scripts/check.sh   # checks on made-up sessions
sh scripts/build.sh   # builds "build/Agent Status.app" without installing it
claude plugin test claude-mod   # checks the add-on; needs the `claude` command
```

Only the Command Line Tools are needed, not Xcode. That is why the code avoids `@State` and other SwiftUI macros.

`scripts/icon.swift` drew `Resources/AppIcon.icns` (run it with an `.iconset` folder name, then `iconutil -c icns`).
`Checks/dump.swift` prints what the window would show with finished chats kept for 24 hours; `Checks/preview.swift` draws the pictures in `docs/` with sample sessions;
`Checks/app.swift` tests the counts, closing and reopening in a real app that appears for a few seconds.
