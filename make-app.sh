#!/bin/sh
# Builds .build/Hbar.app: the menu bar app as a normal macOS app, with its Dock icon.
# The Homebrew formula runs it too. Extra arguments go to `swift build`.
set -eu
cd "$(dirname "$0")"
# Brew's sandbox makes SwiftPM's folders in ~/Library read-only (a warning each). With no
# dependencies there is nothing to share: keep them in .build.
spm="--cache-path .build/swiftpm/cache --config-path .build/swiftpm/config --security-path .build/swiftpm/security --manifest-cache local"
# Swift Build (swift build's default since Xcode 27) links without SDKROOT, and swiftc gives
# clang the SDK as --sysroot, from which clang reads no SDK version: the binary then records
# the deployment target (14.0) as its SDK, and AppKit draws macOS 14's controls, no Liquid
# Glass. -isysroot makes clang read the real version.
sdk=$(xcrun --show-sdk-path)
set -- -Xswiftc -Xclang-linker -Xswiftc -isysroot -Xswiftc -Xclang-linker -Xswiftc "$sdk" "$@"
# Swift 6.4 on a Command Line Tools Mac links everything with Xcode-only test search paths:
# five harmless "ld: warning: search path '.../CommandLineTools/Developer/...' not found"
# (swiftlang/swift-package-manager#10557, fixed in swift-build #1890, not yet released).
# Drop exactly those lines, keep swift build's exit status; remove once Swift ships the fix.
exec 4>&1
# shellcheck disable=SC2086
status=$({ { s=0; swift build --configuration release $spm "$@" 2>&1 || s=$?; echo "$s" >&3; } |
	grep --line-buffered -v "ld: warning: search path '[^']*/CommandLineTools/Developer/[^']*' not found" >&4; } 3>&1) || :
exec 4>&-
[ "$status" = 0 ] || exit "$status"
# shellcheck disable=SC2086
bin=$(swift build --configuration release $spm --show-bin-path "$@")
want=$(xcrun --show-sdk-version)
got=$(otool -l "$bin/HbarApp" | sed -n 's/^ *sdk \([0-9.]*\)$/\1/p' | head -n 1)
[ "${got%%.*}" = "${want%%.*}" ] || { echo "HbarApp records SDK $got, built with $want: no Liquid Glass" >&2; exit 1; }
version=$(sed -n 's/^public let version = "\(.*\)"$/\1/p' Sources/HbarCore/Version.swift)
[ -n "$version" ] || { echo "no version in Sources/HbarCore/Version.swift" >&2; exit 1; }

app=.build/Hbar.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X "$bin/HbarApp" "$app/Contents/MacOS/Hbar"
# Bundle.module finds the icon in Contents/Resources (and stops the app without it).
# Built files carry no quarantine (a download's: Homebrew flags the sources before this runs).
cp -R -X "$bin/hbar_HbarApp.bundle" "$app/Contents/Resources/"
# Finder, Spotlight and the Dock read the app's icon from here: Assets.car (CFBundleIconName),
# else AppIcon.icns (CFBundleIconFile). Compiled by scripts/icon.sh, which needs Xcode.
# Written, not copied: cp (even -X) puts a source's quarantine back on the copy.
for f in Assets.car AppIcon.icns; do cat "Sources/HbarApp/AppIcon/$f" >"$app/Contents/Resources/$f"; done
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
	<key>CFBundleIconName</key><string>AppIcon</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$version</string>
	<key>CFBundleVersion</key><string>$version</string>
	<key>LSMinimumSystemVersion</key><string>14.0</string>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
# Ad hoc: seals the bundle for this Mac; distribution would need a Developer ID.
# Nested code first: the bundle's seal covers the helper's signature.
# codesign says "replacing existing signature" (the linker's) on success: show it on failure only.
sign() { out=$(codesign --force --sign - "$1" 2>&1) || { printf '%s\n' "$out" >&2; exit 1; }; }
sign "$app/Contents/Helpers/hbar"
sign "$app"
echo "$app"
