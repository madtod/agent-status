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
[ ! -e "$target" ] || rm -r "$target"
# Moved, not copied, so Spotlight finds only one.
mv "build/Agent Status.app" "$target"
open "$target"
echo "Installed $target"
