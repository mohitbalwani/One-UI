# One UI

One window for every AI coding session on your Mac. One UI finds the sessions
of Claude Code, Codex, GitHub Copilot, Cursor and Kiro, shows which are running,
and takes you to a session when you click it.

## Set up on a new Mac

You need macOS 14 or later and Apple's command line tools. Xcode is not required.

1. Install the command line tools, if `swift --version` does not work yet:

   ```bash
   xcode-select --install
   ```

2. Clone the repository and go into it:

   ```bash
   git clone <repository-url> one-ui
   cd one-ui
   ```

3. Build the app. The first build takes about a minute:

   ```bash
   ./build.sh
   ```

4. Open it:

   ```bash
   open "build/One UI.app"
   ```

5. Optional: keep it with your other apps.

   ```bash
   cp -R "build/One UI.app" /Applications/
   ```

The app is built and signed locally, so macOS opens it without a Gatekeeper
warning. To update later, pull and run `./build.sh` again.

## First run

- **Terminal permission.** The first time you click a session that runs in
  iTerm or Terminal, macOS asks whether One UI may control that app. Allow it;
  One UI only uses this to bring the right tab to the front. You can change it
  later in System Settings → Privacy & Security → Automation.
- **Nothing to configure.** One UI reads the session files each tool already
  keeps on disk. It only changes them when you delete a session, and it only lists tools that are
  installed and have sessions from the last 30 days.

## Using it

- **Views.** The toolbar switches between a list, cards, and columns (one
  resizable column per agent).
- **Sidebar and search.** Filter by tool, or search by title, project or app.
- **Menu bar.** The stack icon lists the running sessions from anywhere.
- **Right-click a session** to archive or delete it. Archive hides it in One UI
  and can be undone from the Archived entry in the sidebar. Delete asks first,
  then moves the session's files to the Trash so its own tool loses it too.
  Sessions that are still running cannot be deleted. Cursor and the GitHub
  Copilot app keep sessions in a database, so those are only removed from One UI.
- **Click a session** to go to it:

  | Session | Where a click takes you |
  |---|---|
  | Claude Code in the Claude app | That session |
  | Claude Code or Codex in a terminal | Its iTerm or Terminal tab |
  | Codex in VS Code | The folder's window, then that thread |
  | Copilot chat in VS Code, Cursor, Kiro | The editor window for that folder |
  | GitHub Copilot app | That session |
  | Ended terminal session | A new terminal that resumes it |

## Where sessions come from

| Tool | Read from |
|---|---|
| Claude Code | `~/.claude/sessions`, `~/.claude/projects`, and the Claude app's session records |
| Codex | `~/.codex/sessions` |
| GitHub Copilot | VS Code's workspace storage and `~/.copilot/data.db` |
| Cursor | Cursor's global state database |
| Kiro | `~/.kiro/sessions` |

An editor chat counts as running when its folder is open in that editor and the
chat was used in the last 24 hours.

## Development

```bash
swift build                                        # compile only
"build/One UI.app/Contents/MacOS/OneUI" --list     # print detected sessions, no window
```

- `Sources/OneUI/Providers` has one reader per tool. To support another tool,
  add a `SessionProvider` and register it in `SessionStore.swift` and `main.swift`.
- `Sources/OneUI/Jumper.swift` decides what a click does.
- Views keep local state in `Box` instead of `@State`: the command line tools
  ship without the compiler plugin `@State` needs, and this keeps the project
  buildable without Xcode.
