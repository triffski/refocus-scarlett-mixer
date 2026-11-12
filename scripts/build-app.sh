#!/bin/sh
# Build ReFocus and wrap it in build/ReFocus.app.
#
# Builds against the macOS 26.5 SDK: the macOS 27 SDK turns SwiftUI's @State into a macro
# whose plugin ships only with Xcode, not the Command Line Tools. The app still gets the
# current system look at runtime.
set -eu

cd "$(dirname "$0")/.."

SDK=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
if [ -d "$SDK" ] && ! xcode-select -p | grep -q Xcode.app; then
	export SDKROOT="$SDK"
fi

swift build -c release --product ReFocusApp

APP="build/ReFocus.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/ReFocusApp "$APP/Contents/MacOS/ReFocus"
# Made from the logo by scripts/make-icon.swift.
cp Resources/AppIcon.icns "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>ReFocus</string>
	<key>CFBundleDisplayName</key>
	<string>ReFocus</string>
	<key>CFBundleIconFile</key>
	<string>AppIcon</string>
	<key>CFBundleIdentifier</key>
	<string>local.refocus.app</string>
	<key>CFBundleExecutable</key>
	<string>ReFocus</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1.0</string>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>LSMinimumSystemVersion</key>
	<string>14.0</string>
	<key>NSHighResolutionCapable</key>
	<true/>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "Built $APP"
