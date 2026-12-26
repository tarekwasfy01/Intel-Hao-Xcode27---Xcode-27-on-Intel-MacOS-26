import Foundation

enum GitHubReleasePagination {
    static func nextURL(in linkHeader: String?) -> URL? {
        guard let linkHeader else { return nil }
        let pattern = #"<([^>]+)>\s*;\s*rel\s*=\s*"?next"?(?:\s*;|\s*,|$)"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { return nil }
        let value = linkHeader as NSString
        guard let match = regex.firstMatch(in: linkHeader, range: NSRange(location: 0, length: value.length)),
              let range = Range(match.range(at: 1), in: linkHeader) else { return nil }
        return URL(string: String(linkHeader[range]))
    }
}
