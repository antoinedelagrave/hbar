#!/bin/sh
# The local gate (docs/REVIEW.md): what CI checks, plus the build the Homebrew cask runs on a
# Mac with only the Command Line Tools. The tests run TeX for real (see ci.yml for what they need).
set -eu
cd "$(dirname "$0")/.."

# Every public HbarCore func or init taking text or bytes has an entry in untrustedScansAreLinear
# (REVIEW.md), or a reason here. Signatures are joined up to their body and cut after their
# parameters; entries are read inside the entries array, comments and labels dropped, and a
# public extension is refused (its members carry no public to read). Not seen: internal scanners,
# entries behind an Equation (render), a second overload with the same first label, URL or
# Sequence readers, a closure default before the text, public alone on its line, members of an
# extension of String, Substring or Data (the text is self), subscripts, bare Character or UInt8
# parameters, an escaped quote in an entry label, borrowing/sending parameters, nested arrays,
# Set<String>, [UInt16], ArraySlice<UInt8>, tuples, NSMutableString, NS/AttributedString. Exempt:
# equation(inPDF:) is timed by readerScansAreLinear; mathPartner and indexFonts take system font
# names and TeX's folder; withoutReferences runs TeX on removingReferences' output (an entry);
# Equation's init stores.
entries=$(awk '
	/let entries:/ { on = 1 }
	!on { next }
	{
		# comments and the entry label dropped: a name there is no call
		line = $0; out = ""
		while (line != "") {
			if (block) { i = index(line, "*/"); if (!i) break; line = substr(line, i + 2); block = 0; continue }
			i = index(line, "/*"); j = index(line, "//")
			if (j && (!i || j < i)) { out = out substr(line, 1, j - 1); break }
			if (i) { out = out substr(line, 1, i - 1); line = substr(line, i + 2); block = 1; continue }
			out = out line; break
		}
		sub(/^[[:space:]]*\("[^"]*"/, "", out)
		print out
	}
	/^    \]/ { exit }
' Tests/HbarCoreTests/ScanTests.swift)
[ -n "$entries" ] || { echo "check.sh: no entries array (let entries:) in ScanTests.swift" >&2; exit 1; }
# members of a public extension are public without the word: not read below
! grep -rlE '(^|[^A-Za-z0-9_])public[[:space:]]+extension' Sources/HbarCore >/dev/null ||
	{ echo "check.sh: a public extension in HbarCore; mark its members public instead (the scan-entry check reads the word)" >&2; exit 1; }
signatures=$(awk '
	function params(s,   i, c, d) {
		for (i = index(s, "("); i <= length(s); i++) {
			c = substr(s, i, 1)
			if (c == "(") d++
			else if (c == ")" && --d == 0) return substr(s, 1, i)
		}
		return s
	}
	/^[[:space:]]*\/\// { next }
	/(^|[^A-Za-z0-9_])public[[:space:]][^"]*(func[[:space:]]|init[(?<])/ { s = $0; sub(/^.*public[[:space:]]/, "public ", s); sig = ""; on = 1 }
	on { sig = sig " " (s != "" ? s : $0); s = ""; if (sig ~ /\{/) { sub(/\{.*/, "", sig); print params(sig); on = 0 } }
' Sources/HbarCore/*.swift | grep -E ': *(inout +)?((String|Substring|Data|NSString)|\[(String|Substring|Character|Data|UInt8|NSString))|StringProtocol' |
	sed -E 's/.*(func[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)|(init))[^(]*\([[:space:]]*([A-Za-z_][A-Za-z0-9_]*).*/\2\3(\4:/' | sort -u)
missing=
for key in $signatures; do
	case $key in 'equation(inPDF:' | 'mathPartner(of:' | 'indexFonts(texBin:' | 'withoutReferences(_:' | 'init(source:') continue ;; esac
	name=${key%%\(*} label=${key#*\(}
	[ "$label" = _: ] && call="$name\(" || call="$name\($label"
	[ "$name" != init ] && printf '%s\n' "$entries" | grep -qE "(^|[^A-Za-z0-9_])$call" || missing="$missing $key"
done
[ -z "$missing" ] || { echo "check.sh: no entry in untrustedScansAreLinear (ScanTests.swift) for:$missing" >&2; exit 1; }
scripts/icon.sh --check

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
# Homebrew quarantines the sources before make-app.sh runs: nothing in the app may carry it
# (cp puts a source's quarantine back on its copy, even with -X)
find "$copy/Sources" -type f -exec xattr -w com.apple.quarantine "0083;00000000;check.sh;" {} \;
clt=/Library/Developer/CommandLineTools
if [ -x "$clt/usr/bin/swift" ]; then
	DEVELOPER_DIR=$clt "$copy/make-app.sh"
else
	echo "check.sh: no Command Line Tools, the app is built with $(xcode-select -p) only" >&2
	"$copy/make-app.sh"
fi
codesign --verify --strict --deep "$copy/.build/Hbar.app"
! xattr -r "$copy/.build/Hbar.app" 2>/dev/null | grep quarantine ||
	{ echo "check.sh: quarantined files in the app (above): write them, do not cp them" >&2; exit 1; }
version=$(sed -n 's/^public let version = "\(.*\)"$/\1/p' Sources/HbarCore/Version.swift)
"$copy/.build/Hbar.app/Contents/Helpers/hbar" --version | grep -qF "$version" ||
	{ echo "check.sh: hbar --version does not print $version" >&2; exit 1; }
echo "check.sh: all passed ($version)"
