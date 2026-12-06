import Foundation

enum XcodeDownloadProgress {
    case connecting
    case authenticating
    case transferring(Int?)
    case archiveReady
    case expanding
    case checking

    private static let percent = try! NSRegularExpression(
        pattern: #"(?i)(?:\bDownloading\s+Xcode\b[^%]*?|^\s*#+\s*)\b([0-9]{1,3})(?:[.,][0-9]+)?\s*%"#
    )
    private static let ansi = try! NSRegularExpression(pattern: "\u{001B}\\[[0-?]*[ -/]*[@-~]")

    static func latest(in log: String) -> Self? {
        var stage: Self?
        for raw in log.split(whereSeparator: \.isNewline) {
            let line = String(raw)
            if line.hasPrefix("[checkpoint] xcode-source-ready") || line.hasPrefix("__INSTALL_EXIT:") {
                stage = nil
            } else if line.hasPrefix("[xcode-download] connecting") {
                stage = .connecting
            } else if line.hasPrefix("[xcode-download] authenticating") {
                stage = .authenticating
            } else if line.hasPrefix("[xcode-download] archive-ready") {
                stage = .archiveReady
            } else if line.hasPrefix("[xcode-install] expanding") {
                stage = .expanding
            } else if line.hasPrefix("[xcode-install] checking") {
                stage = .checking
            } else {
                let range = NSRange(line.startIndex..<line.endIndex, in: line)
                let clean = ansi.stringByReplacingMatches(in: line, range: range, withTemplate: "")
                let cleanRange = NSRange(clean.startIndex..<clean.endIndex, in: clean)
                if let match = percent.firstMatch(in: clean, range: cleanRange),
                   let digits = Range(match.range(at: 1), in: clean),
                   let value = Int(clean[digits]), (0...100).contains(value) {
                    stage = .transferring(value)
                } else if clean.contains("Downloading with urlSession") {
                    stage = .transferring(nil)
                }
            }
        }
        return stage
    }

    var title: String {
        switch self {
        case .connecting: return "Connecting to Apple Developer Downloads"
        case .authenticating: return "Waiting for Apple Account sign-in"
        case .transferring(let value):
            return value.map { "Downloading Xcode · \($0)%" } ?? "Downloading Xcode · waiting for progress"
        case .archiveReady: return "Xcode archive ready"
        case .expanding: return "Verifying and expanding the Xcode archive"
        case .checking: return "Checking the installed Xcode app"
        }
    }

    var detail: String {
        switch self {
        case .connecting: return "The installer will request Apple Account sign-in if needed."
        case .authenticating: return "Complete the macOS sign-in dialog to continue."
        case .transferring: return "Apple Developer Downloads · Xcode 27.2 archive"
        case .archiveReady: return "The local XIP will be reused."
        case .expanding: return "The download is complete. macOS is preparing the app in Applications."
        case .checking: return "Confirming Xcode 27.2 and the expected build before Hao setup."
        }
    }

    var fraction: Double? {
        if case .transferring(let value) = self { return value.map { Double($0) / 100 } }
        return nil
    }
}
