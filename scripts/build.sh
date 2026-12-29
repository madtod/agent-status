#!/bin/sh
# Builds "build/Agent Status.app". Needs only Apple's Command Line Tools.
set -e
cd "$(dirname "$0")/.."
app="build/Agent Status.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
swiftc -O -parse-as-library -target "$(uname -m)-apple-macos14.0" -o "$app/Contents/MacOS/AgentStatus" Sources/Core/*.swift Sources/App/*.swift
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>AgentStatus</string>
<key>CFBundleIdentifier</key><string>local.agent-status</string>
<key>CFBundleIconFile</key><string>AppIcon</string>
<key>CFBundleName</key><string>Agent Status</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.7.6</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST
codesign --force --sign - "$app" 2>/dev/null
echo "Built $app"
