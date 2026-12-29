#!/bin/sh
# Compiles the app icon, Sources/HbarApp/AppIcon/AppIcon.icon (an Icon Composer document: edit it
# there), into what make-app.sh copies next to it: Assets.car (the layered icon of macOS 26, its
# dark, clear and tinted looks, and flat sizes up to 1024 px that macOS 14 and 15 read) and
# AppIcon.icns (the last fallback, 256 px at most). Needs Xcode's actool, which the Command Line
# Tools lack: the outputs are committed, and the Homebrew build only copies them.
# --check (no Xcode needed, check.sh runs it): fails when the document changed since the outputs.
set -eu
cd "$(dirname "$0")/.."
# absolute: actool hands the path to an agent that resolves it from its own working directory
dir=$PWD/Sources/HbarApp/AppIcon

# The document's files, Finder's dot files left out (Assets.car embeds a time: not comparable).
digest() {
	(cd "$dir" && find AppIcon.icon -type f ! -name '.*' -print0 | sort -z | xargs -0 shasum -a 256 | shasum -a 256 | cut -d ' ' -f 1)
}

if [ "${1-}" = --check ]; then
	[ "$(digest)" = "$(cat "$dir/AppIcon.sha256" 2>/dev/null)" ] ||
		{ echo "icon.sh: $dir/AppIcon.icon changed since it was compiled; run scripts/icon.sh (needs Xcode)" >&2; exit 1; }
	exit 0
fi

xcrun --find actool >/dev/null 2>&1 || { echo "icon.sh: no actool; it comes with Xcode, not the Command Line Tools" >&2; exit 1; }
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun actool "$dir/AppIcon.icon" --compile "$out" --app-icon AppIcon --platform macosx --target-device mac \
	--minimum-deployment-target 14.0 --output-partial-info-plist "$out/partial.plist" \
	--errors --warnings --output-format human-readable-text
[ -s "$out/Assets.car" ] && [ -s "$out/AppIcon.icns" ] || { echo "icon.sh: actool wrote no Assets.car or AppIcon.icns" >&2; exit 1; }
cp "$out/Assets.car" "$out/AppIcon.icns" "$dir/"
digest > "$dir/AppIcon.sha256"
echo "icon.sh: $dir/Assets.car and AppIcon.icns written"
