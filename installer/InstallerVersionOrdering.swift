import Foundation

enum InstallerVersionOrdering {
    static func runtimeVersion(from tag: String) -> String? {
        guard tag.hasPrefix("hao-"), tag.hasSuffix("-runtime") else { return nil }
        let version = String(tag.dropFirst("hao-".count).dropLast("-runtime".count))
        return components(version) == nil ? nil : version
    }

    private static func components(_ value: String) -> [Int]? {
            // Full grammar: vMAJOR.MINOR.PATCH[-(alpha|beta|rc)N[-previewP|.R...]].
            // A preview sorts before its matching stage release; dotted beta
            // revisions sort after that release (beta3 < beta3.5 < beta3.10).
            let pattern = #"^v?([0-9]+)\.([0-9]+)\.([0-9]+)(?:-(alpha|beta|rc)([0-9]+)(?:-preview([0-9]+)|((?:\.[0-9]+)+))?)?$"#
            let nsValue = value as NSString
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(in: value, range: NSRange(location: 0, length: nsValue.length)),
                  match.range == NSRange(location: 0, length: nsValue.length) else { return nil }
            func integer(_ index: Int) -> Int? {
                guard match.range(at: index).location != NSNotFound else { return nil }
                return Int(nsValue.substring(with: match.range(at: index)))
            }
            guard let major = integer(1), let minor = integer(2), let patch = integer(3) else { return nil }
            guard match.range(at: 4).location != NSNotFound else { return [major, minor, patch, 3, 0, 0] }
            guard let stageNumber = integer(5) else { return nil }
            let stage = ["alpha": 0, "beta": 1, "rc": 2][nsValue.substring(with: match.range(at: 4))]!
            if let preview = integer(6) { return [major, minor, patch, stage, stageNumber, 0, preview] }
            if match.range(at: 7).location != NSNotFound {
                let revisionText = nsValue.substring(with: match.range(at: 7))
                let revision = revisionText.split(separator: ".", omittingEmptySubsequences: true)
                let values = revision.compactMap { Int($0) }
                guard values.count == revision.count else { return nil }
                return [major, minor, patch, stage, stageNumber, 2] + values
            }
            return [major, minor, patch, stage, stageNumber, 1, 0]
    }

    static func isNewer(_ candidate: String, than current: String) -> Bool {
        guard let lhs = components(candidate), let rhs = components(current) else { return false }
        for index in 0..<max(lhs.count, rhs.count) {
            let left = index < lhs.count ? lhs[index] : 0
            let right = index < rhs.count ? rhs[index] : 0
            if left != right { return left > right }
        }
        return false
    }
}
