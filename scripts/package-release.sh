#!/bin/sh
# Build ReFocus and zip it for a GitHub release: build/ReFocus-<version>.zip, its SHA-256
# for the release notes, and build/refocus.rb, the Homebrew cask with that version and
# checksum filled in. The version comes from build-app.sh's Info.plist.
#
# With a "Developer ID Application" certificate in the keychain, the app is signed with
# the hardened runtime, notarised and stapled. Notarisation uses the notarytool keychain
# profile named by NOTARY_PROFILE (default "refocus"), created once with:
#
#     xcrun notarytool store-credentials refocus --apple-id <id> --team-id <team>
#
# Without the certificate the zip is ad-hoc signed, for testing only.
set -eu
cd "$(dirname "$0")/.."

./scripts/build-app.sh >/dev/null

app=build/ReFocus.app
version=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" "$app/Contents/Info.plist")
zip="build/ReFocus-$version.zip"
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)

rm -f "$zip"
if [ -n "$identity" ]; then
	codesign --force --options runtime --timestamp --sign "$identity" "$app"
	# ditto keeps the bundle's signature and extended attributes intact, unlike zip.
	ditto -c -k --keepParent "$app" "$zip"
	xcrun notarytool submit "$zip" --keychain-profile "${NOTARY_PROFILE:-refocus}" --wait
	xcrun stapler staple "$app"
	rm -f "$zip"
	ditto -c -k --keepParent "$app" "$zip"
	spctl --assess --type execute "$app"
else
	echo "warning: no Developer ID Application certificate; $zip is not signed for distribution" >&2
	ditto -c -k --keepParent "$app" "$zip"
fi
codesign --verify --deep --strict "$app"

echo "$zip"
sha=$(shasum -a 256 "$zip" | cut -d' ' -f1)
echo "$sha"

# The Homebrew cask, ready to copy into the tap once the zip is attached to the release.
sed -e "s/^  version \".*\"/  version \"$version\"/" -e "s/^  sha256 \".*\"/  sha256 \"$sha\"/" \
	packaging/homebrew/refocus.rb > build/refocus.rb
echo build/refocus.rb
