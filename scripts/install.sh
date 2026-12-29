#!/bin/sh
# Builds the app, puts it in Applications and opens it. Run again to update.
set -e
cd "$(dirname "$0")/.."
sh scripts/build.sh
target="/Applications/Agent Status.app"
if [ -e "$target" ]; then
  id=$(/usr/libexec/PlistBuddy -c "Print :CFBundleIdentifier" "$target/Contents/Info.plist" 2>/dev/null || true)
  [ "$id" = "local.agent-status" ] || { echo "Another app is already at $target; nothing was changed."; exit 1; }
fi
pkill -x AgentStatus || true
for _ in 1 2 3 4 5 6 7 8 9 10; do pgrep -x AgentStatus >/dev/null || break; sleep 0.3; done
if pgrep -x AgentStatus >/dev/null; then
  # It did not quit when asked. The app keeps nothing unsaved, so it is ended outright.
  pkill -9 -x AgentStatus || true
  sleep 1
  if pgrep -x AgentStatus >/dev/null; then
    echo "Agent Status is still running and could not be closed, so Applications was left as it is. Quit it, then run this again."
    exit 1
  fi
fi
# The app in use is set aside, not deleted, until the new one is in place.
old="build/Agent Status (previous).app"
rm -rf "$old"
[ ! -e "$target" ] || mv "$target" "$old"
# Moved, not copied, so Spotlight finds only one.
if ! mv "build/Agent Status.app" "$target"; then
  [ ! -e "$old" ] || { mv "$old" "$target"; open "$target"; }
  echo "The new app could not be put in Applications; the one you had is still there."
  exit 1
fi
rm -rf "$old"
open "$target"
echo "Installed $target"
