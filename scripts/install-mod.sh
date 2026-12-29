#!/bin/sh
# Adds the Claude add-on in claude-mod to your Claude settings. "remove" as the first word takes it out again.
set -e
cd "$(dirname "$0")/.."
claude=$(command -v claude || true)
if [ -z "$claude" ]; then
  # The desktop app keeps its own copy and adds no command to Terminal.
  app="$HOME/Library/Application Support/Claude"
  for file in "$HOME/.local/bin/claude" "$app"/claude-code-fixed/*/claude.app/Contents/MacOS/claude "$app"/claude-code/*/claude.app/Contents/MacOS/claude; do
    if [ -x "$file" ] && { [ -z "$claude" ] || [ "$file" -nt "$claude" ]; }; then claude=$file; fi
  done
fi
[ -n "$claude" ] || { echo "Claude Code was not found. Open the Code tab in the Claude app once, then try again."; exit 1; }
if [ "$1" = remove ]; then
  "$claude" plugin uninstall agent-status-limits@agent-status
  "$claude" plugin marketplace remove agent-status
  echo "Removed. Restart Claude to finish."
else
  "$claude" plugin marketplace add "$PWD/claude-mod"
  "$claude" plugin install agent-status-limits@agent-status
  echo "Installed. Restart Claude, then send a message: the Claude bars appear after the reply."
fi
