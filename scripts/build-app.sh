#!/bin/sh
# Build ScarlettMixer and wrap it in build/Scarlett Mixer.app.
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

swift build -c release --product ScarlettMixer

APP="build/Scarlett Mixer.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp .build/release/ScarlettMixer "$APP/Contents/MacOS/ScarlettMixer"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key>
	<string>Scarlett Mixer</string>
	<key>CFBundleDisplayName</key>
	<string>Scarlett Mixer</string>
	<key>CFBundleIdentifier</key>
	<string>local.scarlett-6i6-control.mixer</string>
	<key>CFBundleExecutable</key>
	<string>ScarlettMixer</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.1</string>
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
