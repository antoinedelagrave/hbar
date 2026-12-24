#!/bin/sh
# The local gate (docs/REVIEW.md): what CI checks, plus the build the Homebrew cask runs on a
# Mac with only the Command Line Tools. The tests run TeX for real (see ci.yml for what they need).
set -eu
cd "$(dirname "$0")/.."

swift build --build-tests -Xswiftc -warnings-as-errors
swift test -Xswiftc -warnings-as-errors
# TeX killed by a lower inherited CPU limit names that limit (only a shell can set one up)
( ulimit -t 2; .build/debug/hbar render -o /dev/null '\loop\iftrue\repeat' 2>&1 ) | grep -q 'after 2 s of CPU time' ||
	{ echo "check.sh: a CPU-limit kill is not reported as such" >&2; exit 1; }

# The app is built from a copy of the tree, outside it: a synced folder (iCloud Desktop) flags
# files under .build as hidden, and codesign refuses that Finder information.
copy=$(mktemp -d)
trap 'rm -rf "$copy"' EXIT
rsync -a --exclude=/.build --exclude=/.git ./ "$copy/"
clt=/Library/Developer/CommandLineTools
if [ -x "$clt/usr/bin/swift" ]; then
	DEVELOPER_DIR=$clt "$copy/make-app.sh"
else
	echo "check.sh: no Command Line Tools, the app is built with $(xcode-select -p) only" >&2
	"$copy/make-app.sh"
fi
codesign --verify --strict --deep "$copy/.build/Hbar.app"
version=$(sed -n 's/^public let version = "\(.*\)"$/\1/p' Sources/HbarCore/Version.swift)
"$copy/.build/Hbar.app/Contents/Helpers/hbar" --version | grep -qF "$version" ||
	{ echo "check.sh: hbar --version does not print $version" >&2; exit 1; }
echo "check.sh: all passed ($version)"
