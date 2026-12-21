/// The release, as tagged (vX.Y.Z): `hbar --version`, and the `version` key of every
/// equation's tag. The Homebrew tap's bump.sh checks it against the tag.
public let version = "0.4.1"

/// "v0.3.2" or "0.3.2" as numbers, nil for anything else (release tags come from the network).
public func versionNumbers(_ s: String) -> [Int]? {
    let parts = (s.hasPrefix("v") ? s.dropFirst() : s[...]).split(separator: ".", omittingEmptySubsequences: false)
    guard parts.count <= 4 else { return nil }
    let numbers = parts.map { part in part.count <= 6 && part.allSatisfy { $0.isASCII && $0.isNumber } ? Int(part) : nil }
    return numbers.contains(nil) ? nil : numbers.map { $0! }
}

/// Whether `tag` is a later release than `current`, number by number (0.10 comes after 0.9;
/// a missing number counts as 0). Nil when either is not a version.
public func isNewer(_ tag: String, than current: String = version) -> Bool? {
    guard let a = versionNumbers(tag), let b = versionNumbers(current) else { return nil }
    for i in 0..<max(a.count, b.count) {
        let (x, y) = (i < a.count ? a[i] : 0, i < b.count ? b[i] : 0)
        if x != y { return x > y }
    }
    return false
}
