#!/bin/sh
# Builds .build/Hbar.app: the menu bar app as a normal macOS app (no Dock icon).
# The Homebrew formula runs it too. Extra arguments go to `swift build`.
set -eu
cd "$(dirname "$0")"
swift build --configuration release "$@"
bin=$(swift build --configuration release --show-bin-path "$@")
version=$(sed -n 's/^public let version = "\(.*\)"$/\1/p' Sources/HbarCore/Version.swift)
[ -n "$version" ] || { echo "no version in Sources/HbarCore/Version.swift" >&2; exit 1; }

app=.build/Hbar.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X "$bin/HbarApp" "$app/Contents/MacOS/Hbar"
# Bundle.module finds the icon in Contents/Resources (and stops the app without it).
# -X: no extended attributes, so nothing from the sources (a download's quarantine) reaches the app.
cp -R -X "$bin/hbar_HbarApp.bundle" "$app/Contents/Resources/"
# Finder, Spotlight and the Dock read the app's icon from here (CFBundleIconFile below).
cp -X Sources/HbarApp/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
# The command line tool rides along (Homebrew links it from here). Helpers, not MacOS: on a
# case-insensitive volume hbar and Hbar would be the same file.
mkdir -p "$app/Contents/Helpers"
cp -X "$bin/hbar" "$app/Contents/Helpers/hbar"
cat > "$app/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleIdentifier</key><string>io.github.antoinedelagrave.hbar</string>
	<key>CFBundleName</key><string>Hbar</string>
	<key>CFBundleDisplayName</key><string>Hbar</string>
	<key>CFBundleExecutable</key><string>Hbar</string>
	<key>CFBundleIconFile</key><string>AppIcon</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$version</string>
	<key>CFBundleVersion</key><string>$version</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>LSUIElement</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
# Ad hoc: seals the bundle for this Mac; distribution would need a Developer ID.
# Nested code first: the bundle's seal covers the helper's signature.
codesign --force --sign - "$app/Contents/Helpers/hbar"
codesign --force --sign - "$app"
echo "$app"
