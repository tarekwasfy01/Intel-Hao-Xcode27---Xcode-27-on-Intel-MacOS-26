import AppKit
import Darwin
import SwiftUI
import Security
import CryptoKit
import UniformTypeIdentifiers

private func runtimeManifestMatches(_ manifest: [String: Any], digest: String) -> Bool {
    // Version/cache compatibility is reported by the runtime but does not
    // hide a GitHub prerelease from the user. Integrity remains mandatory.
    guard let artifact = manifest["artifact"] as? [String: Any],
          (artifact["sha256"] as? String)?.lowercased() == digest.lowercased(),
          let files = manifest["files_sha256"] as? [String: String], !files.isEmpty else { return false }
    return true
}

private func launchTerminalCommand(_ contents: String) throws {
    let commandURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("Intel-Hao-Xcode27-\(UUID().uuidString).command")
    do {
        try contents.write(to: commandURL, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: commandURL.path)
        guard NSWorkspace.shared.open(commandURL) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteUnknownError,
                          userInfo: [NSLocalizedDescriptionKey: "Launch Services did not open the command in Terminal."])
        }
    } catch {
        try? FileManager.default.removeItem(at: commandURL)
        throw error
    }
}

struct InstallerUpdate {
    let version: String
    let downloadURL: String
    let sha256: String
}

struct RuntimeUpdate {
    let tag: String
    let filename: String
    let downloadURL: String
    let sha256: String
    let updatedAt: String
    let assetID: Int64
}

private func makeAuthorizationSudoShim() throws -> URL {
    let support = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Intel-Hao-Xcode27", isDirectory: true)
    let directory = support.appendingPathComponent("authorization-bin", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                                            attributes: [.posixPermissions: 0o700])
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: directory.path)
    let shim = directory.appendingPathComponent("sudo")
    let source = """
    #!/bin/bash
    if [[ "${1:-}" == "-n" || "${1:-}" == "-v" ]]; then
        exec /usr/bin/sudo "$@"
    fi
    while [[ "${1:-}" == "-H" || "${1:-}" == "-E" ]]; do shift; done
    if [[ $# -eq 0 ]]; then exit 0; fi
    exec /usr/bin/osascript - "$@" <<'APPLESCRIPT'
    on run argv
        set commandText to ""
        repeat with argumentItem in argv
            set commandText to commandText & quoted form of (contents of argumentItem) & " "
        end repeat
        do shell script commandText with administrator privileges
    end run
    APPLESCRIPT
    """
    try source.write(to: shim, atomically: true, encoding: .utf8)
    try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: shim.path)
    return directory
}

@MainActor
final class InstallerModel: ObservableObject {
    @Published var output = "Ready. Start the Xcode 27 setup or request a fresh Xcode download from Apple.\n"
    @Published var status = "Not started"
    @Published var progress = 0.0
    @Published var xcodeDownload: XcodeDownloadProgress?
    @Published var running = false
    @Published var releaseReady = false
    @Published var alphaBuild = false
    @Published var aotAvailable = false
    @Published var aotWorkerRunning = false
    @Published var checkpoint = "No previous run"
    @Published var reportText: String?
    @Published var reportPath: URL?
    @Published var reportError: String?
    @Published var reportStatus: String?
    @Published var sendingReport = false
    @Published var availableUpdate: InstallerUpdate?
    @Published var showUpdateAlert = false
    @Published var availableRuntimeUpdate: RuntimeUpdate?
    @Published var showRuntimeUpdateAlert = false
    @Published var checkingRuntimeUpdate = false
    @Published var runtimeUpdateStatus = "Checking GitHub for a newer Hao runtime…"
    @Published var mcpRunning = false
    @Published var mcpFullAccess = false
    @Published var mcpProfile = "off"
    @Published var mcpStatus = "Stopped · local MCP"
    @Published var tunnelRunning = false
    @Published var tunnelStatus = "OpenAI tunnel not connected"
    @Published var showTunnelSetup = false
    @Published var tunnelID = UserDefaults.standard.string(forKey: "openaiTunnelID") ?? ""
    @Published var tunnelAPIKey = ""

    let diagnosticOnly = ProcessInfo.processInfo.environment["INTEL_HAO_DIAGNOSTIC_ONLY"] == "YES"
    private var activeDiagnosticOnly = false
    private var logURL: URL?
    private var monitor: Timer?
    private var observingAOT = false
    private var activeScriptName: String?
    private var activeProcess: Process?
    private var mcpProcess: Process?
    private var tunnelProcess: Process?
    private var tunnelHealthTimer: Timer?
    private var tunnelHealthURLFile: URL?
    private let tunnelKeychainService = "com.intelhaoxcode.installer.openai-tunnel-runtime-key"
    private let supportURL = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Library/Application Support/Intel-Hao-Xcode27", isDirectory: true)
    private var selectedRuntimeManifestURL: URL {
        supportURL.appendingPathComponent("selected-runtime-manifest.json")
    }

    private var installedHaoSupportsAOT: Bool {
        let marker = supportURL.appendingPathComponent("hao-payload-digest")
        var payload = supportURL.appendingPathComponent("prebuilt-hao", isDirectory: true)
        if let text = try? String(contentsOf: marker, encoding: .utf8) {
            let digest = text.trimmingCharacters(in: .newlines)
            guard digest.utf8.count == 64,
                  digest.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else {
                return false
            }
            payload = supportURL.appendingPathComponent("hao-payloads", isDirectory: true)
                .appendingPathComponent(digest, isDirectory: true)
        }
        let files = FileManager.default
        return files.isExecutableFile(atPath: payload.appendingPathComponent("bin/hao").path)
            && files.isExecutableFile(atPath: payload.appendingPathComponent("tools/hao-aot-use").path)
            && files.fileExists(atPath: supportURL.appendingPathComponent("embedded-xcode-path").path)
    }

    init() {
        if diagnosticOnly {
            status = "Read-only diagnostic mode"
            output = "Diagnostic mode is active. Start performs host and Xcode-source checks only; it will not download, install, or modify Xcode.\n"
            checkpoint = "Will stop after checking for a pristine Xcode source"
        }
        let stateURL = supportURL.appendingPathComponent("install-state")
        if let state = try? String(contentsOf: stateURL, encoding: .utf8),
           let line = state.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("phase=") }) {
            let phase = String(line.dropFirst("phase=".count))
            checkpoint = phase == "complete" ? "Last installation completed" : "Can resume from: \(phase)"
            output = "Last installation checkpoint: \(checkpoint)\nExisting downloads and verified intermediate results will be reused.\n"
        }
        let bundledManifest = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/releases/prebuilt-tahoe.json")
        let selectedManifest = FileManager.default.fileExists(atPath: selectedRuntimeManifestURL.path)
            ? selectedRuntimeManifestURL : bundledManifest
        if let manifest = selectedManifest,
           let data = try? Data(contentsOf: manifest),
           let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            let channel = object["status"] as? String ?? "not_ready"
            alphaBuild = channel == "alpha"
            releaseReady = channel == "released" || alphaBuild
        }
        if !releaseReady {
            status = "No matching Hao payload"
            output += "\nNo matching, checksummed Hao payload is available for this macOS/Xcode build.\n"
            output += "Installation stays disabled until a matching package is available.\n"
        } else if alphaBuild {
            status = "Beta · experimental"
            output += "\nBETA: Simulator runtimes and additional developer tools may require separate setup.\n"
        }
        aotAvailable = installedHaoSupportsAOT
        if let aotState = try? String(contentsOf: supportURL.appendingPathComponent("aot-state"), encoding: .utf8),
           let stateLine = aotState.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("status=") }) {
            let aotStateValue = String(stateLine.dropFirst("status=".count))
            if aotStateValue == "running" || aotStateValue == "starting" || aotStateValue == "authorizing" {
                aotWorkerRunning = true
                status = "Hao is tracking JIT use and translating in the background"
                checkpoint = "Only Xcode images actually used by JIT enter the queue"
            } else if aotStateValue == "complete" {
                status = "Hao AOT cache completed"
                checkpoint = "The Hao AOT cache was built successfully"
            } else if aotStateValue == "idle" {
                status = "AOT paused until the next Xcode launch"
                checkpoint = "Resuming later will add plugins loaded afterward"
            } else if aotStateValue == "needs-authorization" {
                status = "Administrator approval required to resume"
                checkpoint = "Valid cache entries are preserved"
            } else if aotStateValue == "waiting-for-space" {
                status = "More free space is required for Hao AOT"
                checkpoint = "Free at least 8 GiB, then resume"
            } else if aotStateValue == "interrupted" {
                aotWorkerRunning = false
                status = "AOT was interrupted and can be resumed"
                checkpoint = "Completed cache entries are preserved"
            } else if aotStateValue == "paused" {
                aotWorkerRunning = false
                status = "Hao AOT is paused"
                checkpoint = "Completed cache entries are preserved; resuming continues the queue"
            } else {
                aotWorkerRunning = false
            }
        }
        if diagnosticOnly {
            status = "Read-only diagnostic mode"
            checkpoint = "Will stop after checking for a pristine Xcode source"
            output = "Diagnostic mode is active. Start performs host and Xcode-source checks only; it will not download, install, or modify Xcode.\n" + output
        }
    }

    func start() {
        start(scriptName: "install.sh", title: "Install launchable Xcode")
    }

    func prepareSupportReport() {
        guard !running else { return }
        reportStatus = nil
        reportError = nil
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload"),
              FileManager.default.fileExists(atPath: root.appendingPathComponent("scripts/create-support-report.sh").path) else {
            reportError = "The report generator is missing from this app bundle."
            return
        }
        let outputDirectory = supportURL.appendingPathComponent("support-reports", isDirectory: true)
        do { try FileManager.default.createDirectory(at: outputDirectory, withIntermediateDirectories: true) }
        catch { reportError = "Could not create the report directory: \(error.localizedDescription)"; return }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [root.appendingPathComponent("scripts/create-support-report.sh").path, outputDirectory.path]
        process.standardOutput = pipe
        process.standardError = pipe
        reportError = nil
        Task.detached { [model = self] in
            do {
                try process.run()
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                let output = String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                guard process.terminationStatus == 0, let path = output.split(whereSeparator: \.isNewline).last else {
                    throw NSError(domain: "IntelHaoReport", code: Int(process.terminationStatus),
                                  userInfo: [NSLocalizedDescriptionKey: output.isEmpty ? "Report generation failed." : output])
                }
                let url = URL(fileURLWithPath: String(path))
                let text = try String(contentsOf: url, encoding: .utf8)
                await model.finishReport(url: url, text: text)
            } catch {
                await model.failReport(error.localizedDescription)
            }
        }
    }

    private func finishReport(url: URL, text: String) {
        reportPath = url
        reportText = text
    }

    private func failReport(_ message: String) {
        reportError = message
    }

    func submitSupportReportDraft() {
        guard let reportText, !sendingReport else { return }
        sendingReport = true
        reportError = nil
        reportStatus = "Creating a public GitHub issue with the reviewed report…"
        Task.detached { [model = self] in
            do {
                let issueURL = try await Self.publishReportUsingGitHubCLI(reportText)
                await model.finishReportSubmission(issueURL)
            } catch {
                await model.failReportSubmission(error.localizedDescription)
            }
        }
    }

    private func finishReportSubmission(_ issueURL: String) {
        sendingReport = false
        reportStatus = "Report submitted. GitHub Actions will store and index it: \(issueURL)"
        if let url = URL(string: issueURL) { NSWorkspace.shared.open(url) }
    }

    private func failReportSubmission(_ message: String) {
        sendingReport = false
        reportStatus = nil
        reportError = message
    }

    nonisolated private static func publishReportUsingGitHubCLI(_ report: String) async throws -> String {
        let reportURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("Intel-Hao-Xcode27-report-\(UUID().uuidString).md")
        try report.write(to: reportURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: reportURL) }

        func runGH(_ arguments: [String]) throws -> String {
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
            process.arguments = ["gh"] + arguments
            let inheritedPath = ProcessInfo.processInfo.environment["PATH"] ?? ""
            var environment = ProcessInfo.processInfo.environment
            environment["PATH"] = ([inheritedPath, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
                .filter { !$0.isEmpty }.joined(separator: ":"))
            process.environment = environment
            let stdoutURL = FileManager.default.temporaryDirectory.appendingPathComponent("gh-out-\(UUID().uuidString)")
            let stderrURL = FileManager.default.temporaryDirectory.appendingPathComponent("gh-err-\(UUID().uuidString)")
            FileManager.default.createFile(atPath: stdoutURL.path, contents: nil)
            FileManager.default.createFile(atPath: stderrURL.path, contents: nil)
            defer { try? FileManager.default.removeItem(at: stdoutURL); try? FileManager.default.removeItem(at: stderrURL) }
            let stdout = try FileHandle(forWritingTo: stdoutURL)
            let stderr = try FileHandle(forWritingTo: stderrURL)
            defer { try? stdout.close(); try? stderr.close() }
            process.standardOutput = stdout
            process.standardError = stderr
            do {
                try process.run()
            } catch {
                throw NSError(domain: "IntelHaoGitHubReport", code: 127,
                              userInfo: [NSLocalizedDescriptionKey: "GitHub CLI `gh` was not found. Install GitHub CLI and authenticate with `gh auth login`, then retry. Details: \(error.localizedDescription)"])
            }
            process.waitUntilExit()
            let output = (try? String(contentsOf: stdoutURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let error = (try? String(contentsOf: stderrURL, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard process.terminationStatus == 0 else {
                throw NSError(domain: "IntelHaoGitHubReport", code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: (error.isEmpty ? output : error) + "\nIf needed, install GitHub CLI and run `gh auth login`, then retry."])
            }
            return output
        }

        // Keep each issue/comment body comfortably below GitHub's body-size limit.
        let bytes = Array(report.utf8)
        var chunks: [String] = []
        var offset = 0
        while offset < bytes.count {
            var end = min(offset + 40_000, bytes.count)
            while end < bytes.count && (bytes[end] & 0xC0) == 0x80 { end -= 1 }
            if end == offset { end = min(offset + 40_000, bytes.count) }
            chunks.append(String(decoding: bytes[offset..<end], as: UTF8.self))
            offset = end
        }
        if chunks.isEmpty { chunks = [report] }

        let repo = "tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26"
        let issueBody: String
        if chunks.count == 1 {
            issueBody = chunks[0]
        } else {
            issueBody = "<!-- INTEL_HAO_REPORT_PART:1/\(chunks.count) -->\n" + chunks[0]
        }
        let bodyURL = FileManager.default.temporaryDirectory.appendingPathComponent("Intel-Hao-Xcode27-issue-body-\(UUID().uuidString).md")
        try issueBody.write(to: bodyURL, atomically: true, encoding: .utf8)
        defer { try? FileManager.default.removeItem(at: bodyURL) }
        let created = try runGH(["issue", "create", "--repo", repo, "--title", "[Xcode Report] Installer diagnostics", "--body-file", bodyURL.path])
        guard let issueURL = created.split(whereSeparator: \.isNewline).last.map(String.init),
              issueURL.hasPrefix("https://github.com/") else {
            throw NSError(domain: "IntelHaoGitHubReport", code: 2,
                          userInfo: [NSLocalizedDescriptionKey: "GitHub created the report, but its issue URL could not be read: \(created)"])
        }

        if chunks.count > 1 {
            for index in 1..<chunks.count {
                let comment = "<!-- INTEL_HAO_REPORT_PART:\(index + 1)/\(chunks.count) -->\n" + chunks[index]
                let commentURL = FileManager.default.temporaryDirectory.appendingPathComponent("Intel-Hao-Xcode27-issue-comment-\(UUID().uuidString).md")
                try comment.write(to: commentURL, atomically: true, encoding: .utf8)
                defer { try? FileManager.default.removeItem(at: commentURL) }
                _ = try runGH(["issue", "comment", issueURL, "--repo", repo, "--body-file", commentURL.path])
            }
            _ = try runGH(["issue", "comment", issueURL, "--repo", repo, "--body", "<!-- INTEL_HAO_REPORT_COMPLETE -->"])
        }
        return issueURL
    }

    func revealSupportReport() {
        guard let reportPath else { return }
        NSWorkspace.shared.activateFileViewerSelecting([reportPath])
    }

    func checkForUpdates() {
        Task {
            do {
                let releases = try await fetchGitHubReleases()
                let current = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0"
                var newest: InstallerUpdate?
                for release in releases {
                    guard release["draft"] as? Bool == false,
                          let tag = release["tag_name"] as? String,
                          isVersionNewer(tag, than: newest?.version ?? current),
                          let assets = release["assets"] as? [[String: Any]] else { continue }
                    let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
                    let base = "Intel-Hao-Xcode27-Installer-\(version)"
                    guard let asset = assets.first(where: {
                        let name = $0["name"] as? String
                        return name == "\(base)-DeveloperID.pkg" || name == "\(base).pkg"
                    }),
                    let link = asset["browser_download_url"] as? String,
                    let digest = asset["digest"] as? String,
                    digest.range(of: "^sha256:[a-f0-9]{64}$", options: .regularExpression) != nil else { continue }
                    newest = InstallerUpdate(version: version, downloadURL: link, sha256: String(digest.dropFirst(7)))
                }
                availableUpdate = newest
                showUpdateAlert = newest != nil
            } catch {
                // Update checks are best-effort. The installer remains usable offline.
            }
        }
    }

    func checkForRuntimeUpdates() {
        guard !checkingRuntimeUpdate else { return }
        availableRuntimeUpdate = nil
        showRuntimeUpdateAlert = false
        checkingRuntimeUpdate = true
        runtimeUpdateStatus = "Checking GitHub for a newer Hao runtime…"
        Task {
            defer { checkingRuntimeUpdate = false }
            do {
                let releases = try await fetchGitHubReleases()

                let bundledManifestURL = Bundle.main.resourceURL?
                    .appendingPathComponent("InstallerPayload/releases/prebuilt-tahoe.json")
                let manifestURL = FileManager.default.fileExists(atPath: selectedRuntimeManifestURL.path)
                    ? selectedRuntimeManifestURL : bundledManifestURL
                guard let manifestURL else {
                    runtimeUpdateStatus = "The installer bundle has no runtime manifest."
                    return
                }
                let currentManifest = (try? Data(contentsOf: manifestURL))
                    .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
                let currentDigest = (currentManifest?["artifact"] as? [String: Any])?["sha256"] as? String
                let currentArtifactURL = (currentManifest?["artifact"] as? [String: Any])?["url"] as? String
                let currentTag = currentArtifactURL.flatMap { URL(string: $0)?.pathComponents.first(where: { $0.hasPrefix("hao-") }) }
                    .flatMap { InstallerVersionOrdering.runtimeVersion(from: $0) }
                guard currentManifest != nil else {
                    runtimeUpdateStatus = "The selected runtime manifest cannot be read."
                    return
                }
                var candidates: [(update: RuntimeUpdate, version: String, manifestURL: URL, manifestDigest: String)] = []
                for release in releases {
                    guard release["draft"] as? Bool != true,
                          release["prerelease"] as? Bool == true,
                          let tag = release["tag_name"] as? String,
                          let version = InstallerVersionOrdering.runtimeVersion(from: tag),
                          let assets = release["assets"] as? [[String: Any]] else { continue }
                    if let currentTag, !isVersionNewer(version, than: currentTag) { continue }
                    for asset in assets {
                        guard let name = asset["name"] as? String,
                              name.hasPrefix("Intel-Hao-Xcode27-Hao-"),
                              name.hasSuffix(".tar.gz"),
                              let url = asset["browser_download_url"] as? String,
                              url.hasPrefix("https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases/download/"),
                              let assetDigest = asset["digest"] as? String,
                              let range = assetDigest.range(of: #"^sha256:([a-f0-9]{64})$"#, options: .regularExpression) else { continue }
                        guard let assetID = asset["id"] as? Int64 else { continue }
                        let digest = String(assetDigest[range].dropFirst("sha256:".count))
                        guard let sidecar = assets.first(where: { $0["name"] as? String == name + ".manifest.json" }),
                              let sidecarURLString = sidecar["browser_download_url"] as? String,
                              sidecarURLString == url + ".manifest.json",
                              let sidecarURL = URL(string: sidecarURLString),
                              let sidecarDigest = sidecar["digest"] as? String,
                              sidecarDigest.range(of: #"^sha256:[a-f0-9]{64}$"#, options: .regularExpression) != nil
                        else { continue }
                        let update = RuntimeUpdate(tag: tag, filename: name, downloadURL: url,
                                                        sha256: digest,
                                                        updatedAt: asset["updated_at"] as? String ?? asset["created_at"] as? String ?? release["published_at"] as? String ?? "",
                                                        assetID: assetID)
                        candidates.append((update, version, sidecarURL, String(sidecarDigest.dropFirst("sha256:".count))))
                    }
                }
                candidates.sort {
                    if $0.version != $1.version { return isVersionNewer($0.version, than: $1.version) }
                    return $0.update.updatedAt == $1.update.updatedAt
                        ? $0.update.assetID > $1.update.assetID : $0.update.updatedAt > $1.update.updatedAt
                }
                var newestCompatible: RuntimeUpdate?
                for candidate in candidates {
                    // The pinned legacy runtime needs no migration. New assets
                    // must advertise a validated, matching ABI before the UI
                    // offers them for installation.
                    if candidate.update.sha256 == currentDigest {
                        newestCompatible = candidate.update
                        break
                    }
                    guard let (manifestData, manifestResponse) = try? await URLSession.shared.data(from: candidate.manifestURL),
                          (manifestResponse as? HTTPURLResponse)?.statusCode == 200,
                          manifestData.count <= 4 * 1024 * 1024,
                          SHA256.hash(data: manifestData).map({ String(format: "%02x", $0) }).joined() == candidate.manifestDigest,
                          let manifest = (try? JSONSerialization.jsonObject(with: manifestData)) as? [String: Any],
                          runtimeManifestMatches(manifest, digest: candidate.update.sha256)
                    else { continue }
                    newestCompatible = candidate.update
                    break
                }
                guard currentTag != nil else {
                    availableRuntimeUpdate = nil
                    runtimeUpdateStatus = "The installed runtime tag cannot be ordered safely; no automatic replacement is offered."
                    return
                }
                guard let newest = newestCompatible else {
                    availableRuntimeUpdate = nil
                    runtimeUpdateStatus = "No validated compatible GitHub Hao runtime prerelease was found."
                    return
                }
                guard newest.sha256 != currentDigest else {
                    availableRuntimeUpdate = nil
                    runtimeUpdateStatus = "The selected Hao runtime is the newest GitHub build."
                    return
                }
                availableRuntimeUpdate = newest
                runtimeUpdateStatus = "New GitHub runtime available: \(newest.tag)"
                showRuntimeUpdateAlert = true
            } catch {
                runtimeUpdateStatus = "GitHub runtime check failed: \(error.localizedDescription)"
            }
        }
    }

    func installNewestRuntime() {
        guard !running else { return }
        // Refresh on every button press so an asset replaced while the app is
        // open is resolved to the newest GitHub upload, not a stale API result.
        checkForRuntimeUpdates()
    }

    func beginRuntimeUpdateInstall() {
        guard let update = availableRuntimeUpdate else { return }
        start(scriptName: "install-runtime-update.sh", title: "Install GitHub Hao runtime \(update.tag)",
              requiresRelease: false,
              arguments: [update.downloadURL, update.sha256, update.filename, update.tag])
    }

    func installAvailableUpdate() {
        guard let update = availableUpdate else { return }
        start(scriptName: "self-update.sh", title: "Download and install Intel-Hao-Xcode27 \(update.version)",
              requiresRelease: false, arguments: [update.downloadURL, update.sha256, update.version])
    }

    func launchAIAssistOrShowPrompt() -> Bool {
        let prompt = aiAssistPrompt
        let searchPath = (ProcessInfo.processInfo.environment["PATH"] ?? "/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin")
            .split(separator: ":").map(String.init)
        func find(_ name: String) -> String? {
            for directory in searchPath {
                let candidate = URL(fileURLWithPath: directory).appendingPathComponent(name).path
                if FileManager.default.isExecutableFile(atPath: candidate) { return candidate }
            }
            return nil
        }
        let command: String
        let root = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload").path ?? "/"
        if let codex = find("codex") {
            command = "cd \(shellQuote(root)) && \(shellQuote(codex)) exec --sandbox read-only \(shellQuote(prompt))"
        } else if let claude = find("claude") {
            command = "cd \(shellQuote(root)) && \(shellQuote(claude)) --permission-mode plan -p \(shellQuote(prompt))"
        } else {
            return false
        }
        do {
            try launchTerminalCommand(command)
            return true
        } catch {
            reportError = "Could not open the AI CLI: \(error.localizedDescription)"
            return false
        }
    }

    func toggleLocalMCP() {
        if mcpRunning { stopLocalMCP() }
        else { startLocalMCP(profile: "full") }
    }

    func ensureLocalMCPRunning() {
        if !mcpRunning {
            startLocalMCP(profile: "full")
            return
        }
        if mcpRunning, !tunnelRunning, !tunnelID.isEmpty, loadTunnelKey() != nil {
            saveAndStartTunnel()
        }
    }

    func controlLocalMCPFromAgent(_ action: String) {
        switch action {
        case "start_full":
            restartLocalMCPFromAgent(profile: "full")
        case "start_readonly":
            restartLocalMCPFromAgent(profile: "readonly")
        case "off":
            restartLocalMCPFromAgent(profile: "off")
        default:
            reportError = "Unsupported MCP control action: \(action)"
        }
    }

    private func restartLocalMCPFromAgent(profile: String) {
        guard ["full", "readonly", "off"].contains(profile) else { return }
        if mcpRunning && mcpProfile == profile { return }
        if mcpRunning || tunnelRunning {
            stopLocalMCP()
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { self.startLocalMCP(profile: profile) }
        } else {
            startLocalMCP(profile: profile)
        }
    }

    private var mcpPort: UInt16 = 8765
    private var mcpEndpoint: String { "http://127.0.0.1:\(mcpPort)/mcp" }

    private func availableMCPPort() -> UInt16? {
        for port: UInt16 in [8765, 0] {
            let fd = socket(AF_INET, SOCK_STREAM, 0)
            guard fd >= 0 else { continue }
            defer { Darwin.close(fd) }
            var address = sockaddr_in()
            address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
            address.sin_family = sa_family_t(AF_INET)
            address.sin_port = port.bigEndian
            address.sin_addr = in_addr(s_addr: inet_addr("127.0.0.1"))
            let bound = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
            guard bound == 0 else { continue }
            var size = socklen_t(MemoryLayout<sockaddr_in>.size)
            let queried = withUnsafeMutablePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    getsockname(fd, $0, &size)
                }
            }
            if queried == 0 { return UInt16(bigEndian: address.sin_port) }
        }
        return nil
    }

    private func startLocalMCP(profile: String) {
        guard !mcpRunning else { return }
        guard let executable = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/bin/local-workspace-mcp"),
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            reportError = "The bundled macOS MCP server is missing. Rebuild the installer app."
            return
        }

        let process = Process()
        process.executableURL = executable
        guard let port = availableMCPPort() else {
            reportError = "No local TCP port is available for MCP."
            return
        }
        mcpPort = port
        var arguments = ["-profile", profile, "-listen", "127.0.0.1:\(port)"]
        if profile != "off" { arguments += ["-root", "computer=/"] }
        process.arguments = arguments
        process.standardOutput = FileHandle.nullDevice
        let logURL = supportURL.appendingPathComponent("mcp-server.log")
        try? FileManager.default.createDirectory(at: supportURL, withIntermediateDirectories: true)
        if !FileManager.default.fileExists(atPath: logURL.path) {
            FileManager.default.createFile(atPath: logURL.path, contents: nil)
        }
        let errorLog = try? FileHandle(forWritingTo: logURL)
        _ = try? errorLog?.seekToEnd()
        process.standardError = errorLog ?? FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                try? errorLog?.close()
                guard let self else { return }
                guard self.mcpProcess?.processIdentifier == finished.processIdentifier else { return }
                self.mcpProcess = nil
                self.mcpRunning = false
                self.mcpFullAccess = false
                self.mcpProfile = "off"
                if self.tunnelRunning { self.stopTunnel() }
                self.mcpStatus = "Stopped · local MCP exited (\(finished.terminationStatus))"
                self.output += "\n[MCP] Local MCP exited with status \(finished.terminationStatus).\n"
                if let data = try? Data(contentsOf: logURL),
                   let detail = String(data: data.suffix(4096), encoding: .utf8) {
                    self.output += "[MCP] Server log: \(logURL.path)\n\(detail)\n"
                }
            }
        }
        do {
            try process.run()
            mcpProcess = process
            mcpRunning = true
            mcpProfile = profile
            mcpFullAccess = profile == "full"
            switch profile {
            case "full": mcpStatus = "Running · 127.0.0.1:\(port) · full access + shell"
            case "readonly": mcpStatus = "Running · 127.0.0.1:\(port) · read-only"
            default: mcpStatus = "Running · 127.0.0.1:\(port) · off (control only)"
            }
            output += "\n[MCP] Local MCP endpoint started · profile: \(profile)\n"
            if profile != "off" { output += "[MCP] Filesystem root: /\n" }
            if profile == "full" { output += "[MCP] Shell commands run unsandboxed as the logged-in user.\n" }
            output += "[MCP] Endpoint: \(mcpEndpoint) · health: http://127.0.0.1:\(port)/health\n"
            if profile != "off", !tunnelRunning, !tunnelID.isEmpty, loadTunnelKey() != nil {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                    guard self.mcpRunning, self.mcpProfile != "off", !self.tunnelRunning else { return }
                    self.saveAndStartTunnel()
                }
            }
        } catch {
            mcpStatus = "Could not start local MCP"
            reportError = "Could not start the local MCP server: \(error.localizedDescription)"
        }
    }

    func stopLocalMCP() {
        if tunnelRunning { stopTunnel() }
        guard let process = mcpProcess else { return }
        process.terminate()
        mcpProcess = nil
        mcpRunning = false
        mcpFullAccess = false
        mcpProfile = "off"
        mcpStatus = "Stopped · local MCP"
        output += "\n[MCP] Local MCP stopped.\n"
    }

    func openTunnelSetupPages() {
        NSWorkspace.shared.open(URL(string: "https://platform.openai.com/settings/organization/tunnels")!)
    }

    func saveAndStartTunnel() {
        let id = tunnelID.trimmingCharacters(in: .whitespacesAndNewlines)
        let enteredKey = tunnelAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard id.range(of: #"^tunnel_(?:[a-z0-9]{4}_)?[a-z0-9]{32}$"#, options: .regularExpression) != nil else {
            reportError = "Enter the tunnel ID shown in OpenAI Platform (for example tunnel_<32 characters>, or tunnel_<namespace>_<32 characters>)."
            return
        }
        let key = enteredKey.isEmpty ? loadTunnelKey() : enteredKey
        guard let key, !key.isEmpty else {
            reportError = "Enter a restricted Runtime API key with Tunnels Read and Use permissions. Do not use an admin key."
            return
        }
        guard let executable = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/bin/openai-tunnel-client"),
              FileManager.default.isExecutableFile(atPath: executable.path) else {
            reportError = "The bundled OpenAI tunnel-client is missing. Rebuild the installer app."
            return
        }
        if !enteredKey.isEmpty && !storeTunnelKey(key) {
            reportError = "macOS Keychain could not store the Runtime API key. Check Keychain access and try again."
            return
        }
        UserDefaults.standard.set(id, forKey: "openaiTunnelID")
        tunnelID = id
        tunnelAPIKey = ""
        reportError = nil

        if !mcpRunning {
            output += "\n[Tunnel] Local MCP was stopped; starting full computer access before connecting the tunnel.\n"
            showTunnelSetup = false
            startLocalMCP(profile: "full")
            return
        }
        if mcpProfile == "off" {
            output += "\n[Tunnel] Switching the local MCP from off to full computer access before connecting the tunnel.\n"
            showTunnelSetup = false
            restartLocalMCPFromAgent(profile: "full")
            return
        }

        let process = Process()
        process.executableURL = executable
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Intel-Hao-Xcode27", isDirectory: true)
        try? FileManager.default.createDirectory(at: support, withIntermediateDirectories: true,
                                                 attributes: [.posixPermissions: 0o700])
        let healthFile = support.appendingPathComponent("tunnel-health-\(UUID().uuidString).url")
        tunnelHealthURLFile = healthFile
        process.arguments = ["run", "--health.listen-addr", "127.0.0.1:0", "--health.url-file", healthFile.path]
        var environment = ProcessInfo.processInfo.environment
        environment["CONTROL_PLANE_TUNNEL_ID"] = id
        environment["CONTROL_PLANE_API_KEY"] = key
        environment["MCP_SERVER_URL"] = mcpEndpoint
        process.environment = environment
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                self.tunnelProcess = nil
                self.tunnelRunning = false
                self.tunnelStatus = "OpenAI tunnel stopped (exit \(finished.terminationStatus))"
                self.tunnelHealthTimer?.invalidate()
                self.tunnelHealthTimer = nil
                if let healthFile = self.tunnelHealthURLFile { try? FileManager.default.removeItem(at: healthFile) }
                self.tunnelHealthURLFile = nil
                self.output += "\n[Tunnel] OpenAI tunnel-client exited with status \(finished.terminationStatus). Its output is suppressed to avoid writing credentials to the installer log.\n"
            }
        }
        do {
            try process.run()
            tunnelProcess = process
            tunnelRunning = true
            tunnelStatus = "Connecting · OpenAI Secure MCP Tunnel"
            output += "\n[Tunnel] OpenAI tunnel-client started for the active MCP profile. The Runtime API key is stored in Keychain and is not written to the installer log.\n"
            showTunnelSetup = false
            tunnelHealthTimer?.invalidate()
            tunnelHealthTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
                Task { @MainActor in await self?.checkTunnelReady() }
            }
        } catch {
            reportError = "Could not start OpenAI tunnel-client: \(error.localizedDescription)"
            tunnelStatus = "Could not start tunnel"
        }
    }

    func stopTunnel() {
        guard let process = tunnelProcess else { return }
        process.terminate()
        tunnelProcess = nil
        tunnelRunning = false
        tunnelHealthTimer?.invalidate()
        tunnelHealthTimer = nil
        if let healthFile = tunnelHealthURLFile { try? FileManager.default.removeItem(at: healthFile) }
        tunnelHealthURLFile = nil
        tunnelStatus = "OpenAI tunnel stopped"
        output += "\n[Tunnel] OpenAI tunnel-client stopped.\n"
    }

    private func checkTunnelReady() async {
        guard tunnelRunning, let file = tunnelHealthURLFile,
              let text = try? String(contentsOf: file, encoding: .utf8),
              let base = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
        let readyURL = base.appendingPathComponent("readyz")
        guard let (_, response) = try? await URLSession.shared.data(from: readyURL),
              let status = response as? HTTPURLResponse, (200..<300).contains(status.statusCode) else { return }
        tunnelStatus = "Ready · OpenAI tunnel and local MCP"
        tunnelHealthTimer?.invalidate()
        tunnelHealthTimer = nil
        output += "\n[Tunnel] The OpenAI tunnel-client health endpoint reports ready.\n"
    }

    private func storeTunnelKey(_ key: String) -> Bool {
        let account = NSUserName()
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: tunnelKeychainService,
                                   kSecAttrAccount as String: account]
        let data = Data(key.utf8)
        let update = SecItemUpdate(base as CFDictionary, [kSecValueData as String: data] as CFDictionary)
        if update == errSecSuccess { return true }
        if update != errSecItemNotFound { return false }
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleWhenUnlockedThisDeviceOnly
        return SecItemAdd(add as CFDictionary, nil) == errSecSuccess
    }

    private func loadTunnelKey() -> String? {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: tunnelKeychainService,
                                    kSecAttrAccount as String: NSUserName(),
                                    kSecReturnData as String: true,
                                    kSecMatchLimit as String: kSecMatchLimitOne]
        var result: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    var aiAssistPrompt: String {
        let reportLocation = reportPath?.path ?? "Use the Send log + system information button to generate a reviewed diagnostic report."
        return """
        # AI Assisted Installation: Intel-Hao-Xcode27

        Help me install, resume, or debug Xcode 27.2 on an Intel Mac running macOS Tahoe 26.

        What this project does: Intel-Hao-Xcode27 packages Hao and a resumable installer so an x86_64 Intel Mac can attempt to run Xcode 27.2's ARM64/ARM64e components through Hao. This is an experimental compatibility project, not an Apple-supported Xcode port; simulator/runtime support is currently limited and must be treated as unverified unless the repository says otherwise.

        Project and source repository:
        https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26
        Technical documentation: https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/tree/main/docs (especially TECHNICAL-GUIDE.md, INSTALLER-FLOW.md, BUILDING-INSTALLER.md, DIAGNOSTICS.md, MCP-SETUP.md, and LICENSING.md). Use the local MCP to inspect these docs and the repository source before proposing fixes; cite exact paths and explain the actual startup/translation path and known limits.
        Current diagnostic report: \(reportLocation)

        Rules for this assistance:
        - First inspect the repository documentation and the user's actual installer log. Explain the next concrete step and its effects before requesting any system-changing action.
        - Do not ask me to paste passwords, Apple ID credentials, API keys, or private signing material into chat. Use macOS authorization dialogs only when a privileged operation is necessary.
        - For OpenAI Secure MCP Tunnel setup, use the local MCP tool request_openai_tunnel_setup to open the installer sheet when available. Guide me to create/select a tunnel and restricted Runtime API key on official OpenAI pages; I enter credentials only in the installer UI, never in chat or an MCP call.
        - Do not disable SIP, weaken code signing, or run unreviewed commands copied from logs.
        - Preserve existing Xcode backups and resumable download/cache files.
        - The installer starts a resumable Hao AOT worker after Xcode launches. It polls Hao's JIT-use records every 30 seconds and prewarms eligible Xcode, guest-root, and root-owned macOS developer-system images into Hao's trusted `/private/var/db/hao` cache; cache misses and rejected entries keep using JIT.
        - NullMoth's xlat2 output is a separate self-loading x86_64 bundle, not Hao's AOT cache format. The translated universal simctl runs --version, but list runtimes currently throws while connecting to CoreSimulatorService. The independently translated service has no verified launchd/XPC start path. Do not copy NullMoth outputs into Hao's cache or install them as system services; read docs/TECHNICAL-GUIDE.md and docs/LOCAL-EXPERIMENTS.md for evidence and boundaries.
        - The local MCP starts automatically with filesystem root / and full file plus unsandboxed shell access as the logged-in user. Use control_local_mcp to switch among full, read-only, and off (control-only) profiles. Off preserves this control endpoint so an agent can turn access back on; the app's Stop MCP button terminates the service. macOS permissions, SIP, TCC, and admin prompts still apply. The connected OpenAI tunnel exposes the active profile; a saved tunnel/key reconnects automatically when file tools are enabled.
        - The local MCP transport is HTTP on loopback: MCP endpoint \(mcpEndpoint) and health check http://127.0.0.1:\(mcpPort)/health. For remote ChatGPT access, use the app's OpenAI Secure MCP Tunnel. Tunnel setup guide: https://developers.openai.com/api/docs/guides/secure-mcp-tunnels
        - The MCP can directly start only the fixed installer actions install_resume and aot_resume. Use request_installer_action for those actions; do not ask for a second confirmation unless macOS itself requires administrator authorization. Never pass arbitrary shell commands through that installer action tool; ordinary shell commands use the MCP run_command/shell tools.

        MCP and product references:
        - Installer source/docs above.
        - Local Workspace MCP upstream: https://github.com/tarekwasfy01/Local-Workspace-MCP-OpenAI-to-local-files-
        - OpenAI Secure MCP Tunnel setup: https://developers.openai.com/api/docs/guides/secure-mcp-tunnels
        - ChatGPT custom MCP setup: https://help.openai.com/en/articles/12584461-connecting-custom-mcp-servers-in-chatgpt

        Start by checking the exact last checkpoint and error phase. The user has authorized the MCP to inspect and modify the Mac, run shell/build/test commands, and start the fixed installer/AOT actions. Proceed within the user's request; macOS still controls any administrator authorization. Explain material destructive operations in brief before running them.
        """
    }

    private func isVersionNewer(_ candidate: String, than current: String) -> Bool {
        InstallerVersionOrdering.isNewer(candidate, than: current)
    }

    private func fetchGitHubReleases() async throws -> [[String: Any]] {
        guard var next = URL(string: "https://api.github.com/repos/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26/releases?per_page=100&page=1") else {
            throw NSError(domain: "IntelHao.GitHub", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid GitHub releases URL"])
        }
        var all: [[String: Any]] = []
        for page in 0..<20 {
            var request = URLRequest(url: next)
            request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
            request.setValue("Intel-Hao-Xcode27-Installer", forHTTPHeaderField: "User-Agent")
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let releases = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
                throw NSError(domain: "IntelHao.GitHub", code: 2, userInfo: [NSLocalizedDescriptionKey: "GitHub releases request failed or returned invalid JSON"])
            }
            all.append(contentsOf: releases)
            guard let pageURL = GitHubReleasePagination.nextURL(in: http.value(forHTTPHeaderField: "Link")) else { return all }
            if page == 19 {
                throw NSError(domain: "IntelHao.GitHub", code: 3, userInfo: [NSLocalizedDescriptionKey: "GitHub release pagination exceeded the safety limit"])
            }
            next = pageURL
        }
        return all
    }

    func runPreflight() {
        start(scriptName: "install.sh", title: "Run read-only preflight", diagnosticOnly: true)
    }

    func browserWorker(_ action: String) {
        if action == "start" && !NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.dt.Xcode").isEmpty {
            status = "Quit Xcode before starting with the browser worker."
            return
        }
        let support = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Intel-Hao-Xcode27")
        let cli = support.appendingPathComponent("browser-tools/hao-workerctl")
        guard FileManager.default.isExecutableFile(atPath: cli.path) else {
            status = "Install / Resume to deploy the optional browser worker."
            return
        }
        let process = Process()
        process.executableURL = cli
        process.arguments = [action]
        process.terminationHandler = { [weak self] task in
            let code = task.terminationStatus
            Task { @MainActor in
                guard let self else { return }
                if code == 0 {
                    self.status = action == "stop" ? "Browser worker stopped. Relaunch Xcode to detach." :
                        "Browser worker started. Pair in the browser, then launch Xcode."
                    if action == "start" { self.launchXcode() }
                } else {
                    self.status = "Browser worker could not start. See browser-worker.log in the Hao logs folder."
                }
            }
        }
        do { try process.run() } catch { status = error.localizedDescription }
    }

    func launchXcode() {
        let launcher = URL(fileURLWithPath: "/Applications/Xcode 27 via Hao.app", isDirectory: true)
        let executable = launcher.appendingPathComponent("Contents/MacOS/Launch")
        guard FileManager.default.isExecutableFile(atPath: executable.path) else {
            status = "Run Install / Resume to add the launcher to Applications."
            return
        }
        // Refresh the launchd environment so a newly prepared user-local
        // Xcode 26 fallback is visible to GUI-launched actool/ibtool children.
        start(scriptName: "launch-xcode.sh", title: "Start Xcode 27 via Hao",
              requiresRelease: false)
    }

    func forceFreshXcodeDownload() {
        start(scriptName: "download-xcode.sh", title: "Download Xcode 27.2 from Apple",
              requiresRelease: false, arguments: ["--force-download-only"])
    }

    func openSystemComponentsInstaller() {
        guard !diagnosticOnly else { return }
        start(scriptName: "open-system-components-installer.sh",
              title: "Open Xcode System Resources in macOS Installer",
              requiresRelease: false)
    }

    func prepareXcode26Fallback() {
        start(scriptName: "ensure-native-xcode26-tools.sh",
              title: "Prepare Xcode 26 native asset-tool fallback",
              requiresRelease: false)
    }

    func testSimulatorApp() {
        guard !running else { return }
        let panel = NSOpenPanel()
        panel.title = "Select a built iOS Simulator app"
        panel.message = "A temporary simulator will be created, used for the test, and deleted."
        panel.allowedContentTypes = [.applicationBundle]
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK, let app = panel.url else { return }
        start(scriptName: "run-simulator-smoke.sh", title: "Test simulator app",
              requiresRelease: false, arguments: ["--app", app.path])
    }

    func startAOT() {
        guard aotAvailable else {
            output += "\nHao AOT becomes available after Xcode is embedded and the verified Hao package is installed.\n"
            status = "Hao AOT is not available yet"
            return
        }
        if aotWorkerRunning {
            start(scriptName: "aot-xcode.sh", title: "Pause Hao AOT", requiresRelease: false, arguments: ["--pause"])
        } else {
            start(scriptName: "aot-xcode.sh", title: "Resume Hao AOT cache", requiresRelease: false)
        }
    }

    func startNullMothTranslation() {
        guard !running else { return }
        start(scriptName: "translate-full.sh",
              title: "Translate Xcode ARM libraries with NullMoth",
              requiresRelease: false)
    }

    private func start(scriptName: String, title: String, requiresRelease: Bool = true, arguments: [String] = [], diagnosticOnly: Bool = false) {
        guard (!requiresRelease || releaseReady), !running else { return }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload"),
              FileManager.default.fileExists(atPath: root.appendingPathComponent("scripts/\(scriptName)").path) else {
            output += "\nERROR: Installer scripts are missing from the app bundle.\n"
            status = "Incomplete installer package"
            return
        }

        let logDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Intel-Hao-Xcode27", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        } catch {
            output += "\nERROR: Could not create the log directory: \(error.localizedDescription)\n"
            status = "Log error"
            return
        }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let log = logDirectory.appendingPathComponent("installer-\(stamp).log")
        logURL = log
        let scriptPath = root.appendingPathComponent("scripts/\(scriptName)").path
        let scriptArguments = arguments.map(shellQuote).joined(separator: " ")
        let invocation = "/bin/bash \(shellQuote(scriptPath))" + (scriptArguments.isEmpty ? "" : " \(scriptArguments)")
        let aotLogEnvironment = scriptName == "aot-xcode.sh" ? " INTEL_HAO_AOT_LOG=\(shellQuote(log.path))" : ""
        activeDiagnosticOnly = self.diagnosticOnly || diagnosticOnly
        let diagnosticEnvironment = activeDiagnosticOnly && scriptName == "install.sh" ? "INTEL_HAO_DIAGNOSTIC_ONLY=YES " : ""
        let downloadEnvironment = (scriptName == "install.sh" || scriptName == "download-xcode.sh" || scriptName == "install-runtime-update.sh" || scriptName == "ensure-native-xcode26-tools.sh")
            ? "INTEL_HAO_NATIVE_APPLE_LOGIN=YES " : ""
        let licenseEnvironment = (scriptName == "install.sh" || scriptName == "install-runtime-update.sh") && !activeDiagnosticOnly
            ? "INTEL_HAO_PROMPT_XCODE_LICENSE=YES " : ""
        var runtimeEnvironment = ""
        if scriptName == "install.sh", FileManager.default.fileExists(atPath: selectedRuntimeManifestURL.path),
           let data = try? Data(contentsOf: selectedRuntimeManifestURL),
           let manifest = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let artifact = manifest["artifact"] as? [String: Any],
           let digest = artifact["sha256"] as? String,
           let filename = artifact["filename"] as? String {
            let archive = supportURL.appendingPathComponent("runtime-updates/\(digest)/\(filename)")
            runtimeEnvironment = "INTEL_HAO_RUNTIME_MANIFEST=\(shellQuote(selectedRuntimeManifestURL.path)) INTEL_HAO_RUNTIME_ARCHIVE_PATH=\(shellQuote(archive.path)) "
        }
        let shell = "set -o pipefail; \(diagnosticEnvironment)\(downloadEnvironment)\(licenseEnvironment)\(runtimeEnvironment)INTEL_HAO_CONFIRM_INSTALL=YES\(aotLogEnvironment) \(invocation) 2>&1 | /usr/bin/tee -a \(shellQuote(log.path)); result=$?; printf '\\n__INSTALL_EXIT:%s\\n' \"$result\" | /usr/bin/tee -a \(shellQuote(log.path)); exit \"$result\""
        running = true
        xcodeDownload = nil
        progress = 0
        observingAOT = scriptName == "aot-xcode.sh"
        activeScriptName = scriptName
        status = "Installation is running"
        output += "\n--- Started: \(title) ---\n"
        output += "Log: \(log.path)\n"
        do {
            let needsTerminalAuthorization = scriptName == "self-update.sh" ||
                (scriptName == "aot-xcode.sh" && arguments.isEmpty)
            if needsTerminalAuthorization {
                let terminalScript = """
                #!/bin/bash
                trap '/bin/rm -f "$0"' EXIT
                /bin/bash -c \(shellQuote(shell))
                terminal_result=$?
                printf '\\nPress Return to close this Terminal window.'
                read -r _
                exit "$terminal_result"
                """
                try launchTerminalCommand(terminalScript)
            } else {
                try launchWithSystemAuthorization(shell: shell)
            }
        } catch {
            running = false
            status = "Could not start installer"
            output += "\nERROR: Could not start installer: \(error.localizedDescription)\n"
            return
        }
        monitor = Timer.scheduledTimer(withTimeInterval: observingAOT ? 2.0 : 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshLog() }
        }
    }

    func launchWithSystemAuthorization(shell: String) throws {
        let directory = try makeAuthorizationSudoShim()
        let inheritedPath = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin:/usr/sbin:/sbin"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = ["-c", shell]
        process.environment = ProcessInfo.processInfo.environment
        process.environment?["PATH"] = directory.path + ":" + inheritedPath
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        process.terminationHandler = { [weak self] finished in
            Task { @MainActor in
                guard let self else { return }
                self.refreshLog()
                if self.running && !self.output.contains("__INSTALL_EXIT:") {
                    self.running = false
                    self.status = finished.terminationStatus == 0 ? "Completed" : "Administrator authorization cancelled or command failed"
                    self.checkpoint = "See the installer log for details; verified downloads are preserved"
                    self.output += "\nSystem authorization command exited with status \(finished.terminationStatus).\n"
                    self.monitor?.invalidate()
                    self.monitor = nil
                }
                self.activeProcess = nil
            }
        }
        try process.run()
        activeProcess = process
    }

    private func refreshLog() {
        if let logURL, let data = try? Data(contentsOf: logURL) {
            output = String(decoding: data.suffix(120_000), as: UTF8.self)
            if output.count > 120_000 { output = String(output.suffix(100_000)) }
        }
        let lower = output.lowercased()
        if running && (activeScriptName == "install.sh" || activeScriptName == "download-xcode.sh") {
            xcodeDownload = XcodeDownloadProgress.latest(in: output)
            if let phase = xcodeDownload {
                status = phase.title
                checkpoint = phase.detail
            } else if output.contains("[checkpoint] xcode-source-ready") {
                status = "Preparing Hao and the Apple guest cache"
                checkpoint = "Xcode source is ready"
            }
        }
        if lower.contains("architecture") || lower.contains("macos:") { progress = max(progress, 0.1) }
        if lower.contains("downloading xcode") || lower.contains("xcodes") { progress = max(progress, 0.35) }
        if lower.contains("prebuilt") || lower.contains("sha-256") { progress = max(progress, 0.55) }
        if lower.contains("embedded") || lower.contains("embedding") { progress = max(progress, 0.75) }
        if lower.contains("launcher installed") { progress = max(progress, 0.95) }
        if let range = output.range(of: "__INSTALL_EXIT:") {
            let code = output[range.upperBound...].prefix(while: { $0.isNumber })
            running = false
            xcodeDownload = nil
            if observingAOT {
                let state = (try? String(contentsOf: supportURL.appendingPathComponent("aot-state"), encoding: .utf8)) ?? ""
                if state.contains("status=running") || state.contains("status=starting") {
                    status = "Hao is tracking JIT use and translating in the background"
                    checkpoint = "Resumable; valid cache entries are reused"
                } else if state.contains("status=complete") {
                    status = "Hao AOT cache completed"
                    checkpoint = "All currently detected Hao images were processed"
                    progress = 1
                    monitor?.invalidate()
                    monitor = nil
                    observingAOT = false
                } else {
                    status = code == "0" ? "Hao AOT is running; updating status" : "Could not start Hao AOT"
                    checkpoint = "Check the log; valid cache entries are preserved"
                }
            } else {
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
                let succeeded = code == "0"
                status = succeeded ? "Completed" : "Installer failed (exit \(code))"
                if !succeeded && !activeDiagnosticOnly {
                    checkpoint = "Installer exited with status \(code); see the log for the failing phase"
                }
                if activeDiagnosticOnly && activeScriptName == "install.sh" {
                    status = succeeded ? "Preflight completed" : "Preflight found a blocker"
                    checkpoint = "Stopped before downloads or system/Xcode changes; see the diagnostic log"
                }
                if succeeded {
                    progress = 1
                    aotAvailable = installedHaoSupportsAOT
                    let aotState = (try? String(contentsOf: supportURL.appendingPathComponent("aot-state"), encoding: .utf8)) ?? ""
                    aotWorkerRunning = aotState.contains("status=running") || aotState.contains("status=starting") || aotState.contains("status=authorizing")
                    if aotWorkerRunning {
                        status = "Hao is tracking JIT use and translating in the background"
                        checkpoint = "Only Xcode images actually used by JIT enter the queue"
                        observingAOT = true
                        monitor = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
                            Task { @MainActor in self?.refreshLog() }
                        }
                    }
                    if activeScriptName == "self-update.sh" {
                        status = "Updated installer started; closing the old version"
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { NSApp.terminate(nil) }
                    }
                }
                if !succeeded && !(activeDiagnosticOnly && activeScriptName == "install.sh") {
                    checkpoint = "Interrupted; restarting resumes from verified files"
                }
            }
        }
        if observingAOT {
            let state = (try? String(contentsOf: supportURL.appendingPathComponent("aot-state"), encoding: .utf8)) ?? ""
            if state.contains("status=running") || state.contains("status=starting") || state.contains("status=authorizing") {
                aotWorkerRunning = true
                status = "Hao is tracking JIT use and translating in the background"
                checkpoint = "Only Xcode images actually used by JIT enter the queue"
            }
            if state.contains("status=complete") {
                aotWorkerRunning = false
                status = "Hao AOT cache completed"
                checkpoint = "All currently detected Hao images were processed"
                progress = 1
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            } else if state.contains("status=waiting-for-space") {
                aotWorkerRunning = false
                status = "More free space is required for Hao AOT"
                checkpoint = "Free disk space, then resume the AOT cache"
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            } else if state.contains("status=needs-authorization") {
                aotWorkerRunning = false
                status = "Administrator approval required to resume"
                checkpoint = "Restart AOT; completed cache entries are preserved"
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            } else if state.contains("status=idle") {
                aotWorkerRunning = false
                status = "AOT paused until the next Xcode launch"
                checkpoint = "Open Xcode and resume AOT to capture new plugin usage"
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            } else if state.contains("status=interrupted") {
                aotWorkerRunning = false
                status = "AOT was interrupted and can be resumed"
                checkpoint = "Completed cache entries are preserved"
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            } else if state.contains("status=paused") {
                aotWorkerRunning = false
                status = "Hao AOT is paused"
                checkpoint = "Completed cache entries are preserved; resuming starts at the next pending image"
                monitor?.invalidate()
                monitor = nil
                observingAOT = false
            }
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

}

@main
struct IntelHaoInstallerApp: App {
    var body: some Scene {
        WindowGroup("Intel-Hao-Xcode27 Installer") {
            InstallerView()
                .frame(minWidth: 800, minHeight: 640)
        }
        .defaultSize(width: 880, height: 800)
        .windowResizability(.contentSize)
    }
}

struct InstallerView: View {
    @StateObject private var model = InstallerModel()
    @State private var showInfo = false
    @State private var showReport = false
    @State private var showLicenses = false
    @State private var showAIPrompt = false
    @State private var reportLoading = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(nsImage: installerLogo())
                    .resizable().frame(width: 48, height: 48)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Xcode 27 on Intel · Beta")
                        .font(.title2.bold()).lineLimit(2).fixedSize(horizontal: false, vertical: true)
                    Text("macOS Tahoe 26 · Hao runtime")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .layoutPriority(1)
                Spacer(minLength: 8)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.bottom, 12)

            ScrollView(.vertical) {
                VStack(spacing: 14) {
                    Text(model.status)
                        .font(.callout.weight(.medium))
                        .foregroundStyle(model.alphaBuild || !model.releaseReady ? Color.orange : Color.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    if let phase = model.xcodeDownload {
                        if let fraction = phase.fraction {
                            ProgressView(value: fraction)
                        } else {
                            ProgressView().frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else {
                        ProgressView(value: model.progress)
                    }
                    Text(model.checkpoint).font(.caption).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    VStack(spacing: 9) {
                Button { model.start() } label: {
                    HStack(spacing: 10) {
                        if model.running { ProgressView().controlSize(.small).tint(.white) }
                        Text(model.running ? "Installing…" : "Install / Resume").font(.title3.bold())
                    }
                    .frame(maxWidth: .infinity, minHeight: 56)
                }
                .buttonStyle(.borderedProminent).tint(.blue)
                .keyboardShortcut(.defaultAction)
                .disabled(model.running || !model.releaseReady)

                Button {
                    model.installNewestRuntime()
                } label: {
                    Text(model.checkingRuntimeUpdate ? "Checking GitHub runtime…" : "Install newest Hao runtime")
                        .frame(maxWidth: .infinity, minHeight: 40)
                }
                .buttonStyle(.borderedProminent).tint(.orange)
                .disabled(model.running || model.checkingRuntimeUpdate)
                .help("Checks GitHub prereleases and offers the newest compatible Xcode 27 runtime. Download resumes from cache and is automatically checked against GitHub's published SHA-256 asset digest.")
                .alert("A newer Hao runtime is available", isPresented: $model.showRuntimeUpdateAlert) {
                    Button("Install new runtime") { model.beginRuntimeUpdateInstall() }
                    Button("Later", role: .cancel) { }
                } message: {
                    Text("GitHub has a newer compatible runtime (\(model.availableRuntimeUpdate?.tag ?? "")). The installer will download it, check GitHub's published asset digest, validate its embedded file inventory and target, then install it. No hash needs to be entered manually.")
                }
                Text(model.runtimeUpdateStatus)
                    .font(.caption).foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    model.launchXcode()
                } label: {
                    Text("Start Xcode 27 via Hao")
                        .frame(maxWidth: .infinity, minHeight: 34)
                }
                .buttonStyle(.bordered)
                .disabled(model.running)

                HStack {
                    Button("Start with Browser Worker") { model.browserWorker("start") }
                    Button("Stop Worker") { model.browserWorker("stop") }
                }
                .disabled(model.running)
                .help("Experimental. Quit Xcode before starting with a worker. Pair a phone using the local HTTPS page.")

                Text("To start xcode use the xcode 27 via hao launcher in applications.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)

                Button("Download Xcode 27 again from Apple") { model.forceFreshXcodeDownload() }
                    .frame(maxWidth: .infinity, minHeight: 34)
                    .disabled(model.running)

                Button("Open Xcode System Resources in macOS Installer") {
                    model.openSystemComponentsInstaller()
                }
                .disabled(model.running || model.diagnosticOnly)
                .help("Quit Xcode first. macOS Installer asks for approval and may update system-wide developer frameworks.")

                Button("Prepare Xcode 26 asset-tool fallback") {
                    model.prepareXcode26Fallback()
                }
                .frame(maxWidth: .infinity, minHeight: 36)
                .disabled(model.running)
                .help("Reuses an installed Intel-capable Xcode 26 or downloads and expands its Apple XIP into your user cache. The Apple Xcode 27 SDK and compiler stay selected.")

                Button("Test a simulator app") { model.testSimulatorApp() }
                    .frame(maxWidth: .infinity, minHeight: 36)
                    .disabled(model.running)
                    .help("Creates a temporary device using the native host simulator, installs and launches the selected app, then deletes the test device.")

                Button("Translate / cache ARM-only libraries") {
                    model.startNullMothTranslation()
                }
                .frame(maxWidth: .infinity, minHeight: 38)
                .disabled(model.running)
                .help("Run the resumable broad NullMoth scan for ARM-only dynamic libraries. In parallel with normal Xcode use, a background worker also prepares missing providers observed at runtime. Completed cache entries are reused and the scan pauses before the configured free-space reserve. Hao keeps using guest/JIT while translations run.")

                Button {
                    reportLoading = true
                    model.prepareSupportReport()
                    Task { @MainActor in
                        while model.reportText == nil && model.reportError == nil {
                            try? await Task.sleep(for: .milliseconds(200))
                        }
                        reportLoading = false
                        showReport = model.reportText != nil
                    }
                } label: {
                    HStack {
                        if reportLoading { ProgressView().controlSize(.small) }
                        Text(reportLoading ? "Preparing report…" : "Send log + system information").font(.headline)
                    }
                    .frame(maxWidth: .infinity, minHeight: 44)
                }
                .buttonStyle(.borderedProminent).tint(.orange)
                .disabled(model.running || reportLoading)
                if let reportError = model.reportError {
                    Text(reportError).font(.caption).foregroundStyle(.red)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Button("AI Assisted Installation") {
                    showAIPrompt = !model.launchAIAssistOrShowPrompt()
                }
                .frame(maxWidth: .infinity, minHeight: 38)
                .disabled(model.running)

                HStack {
                Text(model.mcpStatus).font(.caption).foregroundStyle(model.mcpFullAccess ? .orange : .secondary)
                    Spacer()
                    Button(model.mcpRunning ? "Stop MCP" : "Start MCP · full computer") {
                        model.toggleLocalMCP()
                    }
                    .disabled(model.running)
                }
                HStack {
                    Text(model.tunnelStatus).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button(model.tunnelRunning ? "Stop OpenAI tunnel" : "Connect ChatGPT via tunnel") {
                        if model.tunnelRunning { model.stopTunnel() }
                        else { model.showTunnelSetup = true }
                    }
                    .disabled(model.running)
                }
                    }

                    HStack {
                        Text("Log").font(.headline)
                        Spacer()
                        Text("Full log saved locally").font(.caption).foregroundStyle(.secondary)
                    }
                    ScrollViewReader { proxy in
                        ScrollView(.vertical) {
                            Text(model.output.isEmpty ? "Waiting for installer output…" : model.output)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize(horizontal: false, vertical: true)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id("tail")
                        }
                        .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                        .onReceive(model.$output) { _ in proxy.scrollTo("tail", anchor: .bottom) }
                    }
                    .frame(maxWidth: .infinity)
                    .frame(height: 220)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

            Divider().padding(.top, 10)
            HStack(spacing: 16) {
                Spacer()
                Button("Open GitHub") {
                    NSWorkspace.shared.open(URL(string: "https://github.com/tarekwasfy01/Intel-Hao-Xcode27---Xcode-27-on-Intel-MacOS-26")!)
                }
                Button("Info") { showInfo = true }
            }
            .font(.callout)
            .frame(maxWidth: .infinity, minHeight: 28)
        }
        .padding(22)
        .sheet(isPresented: $showInfo) { infoSheet.frame(minWidth: 560, minHeight: 440) }
        .sheet(isPresented: $showReport) { reportSheet.frame(minWidth: 700, minHeight: 560) }
        .sheet(isPresented: $showAIPrompt) { aiPromptSheet.frame(minWidth: 720, minHeight: 600) }
        .sheet(isPresented: $model.showTunnelSetup) { tunnelSetupSheet.frame(minWidth: 560, minHeight: 470) }
        .onOpenURL { url in
            guard url.scheme == "intelhao" else { return }
            NSApp.activate(ignoringOtherApps: true)
            if url.host == "open-tunnel-setup" {
                model.showTunnelSetup = true
            } else if url.host == "mcp-control",
                      let action = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "action" })?.value {
                model.controlLocalMCPFromAgent(action)
            } else if url.host == "agent-action",
                      let action = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                        .queryItems?.first(where: { $0.name == "action" })?.value {
                if action == "install_resume" { model.start() }
                else if action == "aot_resume" { model.startAOT() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
            model.stopTunnel()
            model.stopLocalMCP()
        }
        .task {
            model.checkForUpdates()
            model.checkForRuntimeUpdates()
            model.ensureLocalMCPRunning()
        }
        .alert("A newer installer version is available", isPresented: $model.showUpdateAlert) {
            Button("Download now") { model.installAvailableUpdate() }
            Button("Resume installation", role: .cancel) { model.start() }
        } message: {
            Text("Version \(model.availableUpdate?.version ?? "") is available on GitHub. Download now verifies and replaces the installer and refreshes the existing Xcode 27 via Hao launcher.")
        }
    }

    private var infoSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(showLicenses ? "Licenses" : "About Intel-Hao-Xcode27").font(.title2.bold())
                Spacer()
                if showLicenses { Button("Back") { showLicenses = false } }
            }
            ScrollView {
                if showLicenses {
                    Text(licenseText).font(.system(.callout, design: .monospaced))
                        .textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    VStack(alignment: .leading, spacing: 12) {
                        infoSection("1 · Xcode source", "Finds the pinned Xcode 27.2 build or downloads Apple's XIP, then expands it. A completed XIP and extraction are reused when you resume.")
                        infoSection("2 · Hao runtime", "Fetches the matching Hao payload and Tahoe guest cache, validates the cache identity, and embeds Hao's launcher/runtime into the Xcode bundle. macOS requests administrator approval only for protected system locations.")
                        infoSection("3 · Platform handling", "Moves unsupported XROS/watchOS platform bundles out of Xcode while retaining them for restore. Existing different backups are archived with a dated name rather than overwritten.")
                        infoSection("4 · Launcher and first start", "Builds and installs the Xcode 27 via Hao launcher, hides the original Xcode bundle, then starts Xcode. System components are handled by Xcode itself.")
                        infoSection("5 · Hao live JIT cache", "After Xcode starts, Hao's worker polls JIT-use records every 30 seconds and prewarms eligible images into Hao's own trusted cache. This is separate from NullMoth translation and remains resumable.")
                        infoSection("6 · NullMoth translation and cache", "The installer bundles NullMoth xlat2 and Hao's provider interface. A low-priority worker watches for missing ARM-only dynamic-library dependencies from Xcode; it records the exact source hash, translates in the user cache, validates the x86_64 provider and callable exports, and makes it available on a later load. Xcode continues immediately through Hao guest/JIT while the worker runs. The manual broad scan inventories Xcode and Developer private frameworks and is resumable; it preserves a 10 GiB free-space reserve by default. Hao rejects stale hashes, incomplete providers and currently unsupported Swift ABI providers. HAOAOT2 is a separate format for images actually JIT-used; neither cache provides launchd/XPC identity. Simulator service translation and general Swift/C++ provider execution remain unverified.")
                        infoSection("Reports", "Reports include full installer logs and macOS, hardware, firmware, graphics, connectivity, Xcode, SIP, and loaded kernel-extension details. Common identifiers are redacted locally. GitHub issues in this public repository are public.")
                        infoSection("Local MCP server", "The MCP starts automatically with the full filesystem root /. Agents can read, write, move, delete, build, test, and run unsandboxed shell commands as your macOS user. The MCP can switch among full, read-only, and off (control-only) profiles. Off keeps only the control endpoint available so an agent can re-enable tools; the app's Stop MCP button terminates the service. macOS permissions, SIP, TCC privacy restrictions, and administrator authorization still apply; the app cannot grant those privileges itself. If a saved OpenAI tunnel is configured, it reconnects automatically when file tools are enabled and exposes the active profile to that remote MCP client.")
                        infoSection("MCP and AI support", "AI Assisted Installation can start supported installer or Hao AOT actions through MCP. MCP actions run directly in the app; macOS still owns any administrator authorization. The app also bundles OpenAI's official tunnel-client for macOS Intel so ChatGPT can reach the local MCP over an OpenAI-managed secure tunnel.")
                        infoSection("OpenAI tunnel setup", "Create a tunnel in OpenAI Platform, create a restricted Runtime API key with Tunnels Read and Use permissions, then enter the tunnel ID and key in the setup sheet. The key is stored in macOS Keychain. Account-level tunnel creation requires your OpenAI Platform authorization and is done by you in the official page.")
                        infoSection("Rebuild and custom fixes", "The bundled maintainer guide covers rebuilding this complete installer app, creating a local PKG, applying a targeted fix in the correct source layer, and signing/notarizing a release. A new installer build does not itself fix unresolved Xcode runtime or Simulator failures; those require a change and successful acceptance test.")
                        Button("Open rebuild and custom-fix guide") {
                            if let url = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/docs/BUILDING-INSTALLER.md") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        Button("Open MCP setup and porting guide") {
                            if let url = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/docs/MCP-SETUP.md") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        Text("Developed by Tarek Wasfy").font(.headline).padding(.top, 6)
                        Text("Based on Lumenwing by preinfection")
                            .font(.caption)
                        Button("Licenses") { showLicenses = true }
                        Text("Fresh Xcode downloads may open Terminal for Apple Developer sign-in.")
                            .font(.callout).foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            HStack { Spacer(); Button("Done") { showInfo = false }.keyboardShortcut(.defaultAction) }
        }.padding(22)
    }

    private var licenseText: String {
        guard let url = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/docs/LICENSING.md"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return "License details are included in docs/LICENSING.md in the GitHub repository."
        }
        return text
    }

    private var tunnelSetupSheet: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Connect ChatGPT through an OpenAI tunnel")
                .font(.title2.bold())
            Text("This connects ChatGPT to the active local MCP profile. Full mode includes unsandboxed shell commands as your macOS user and can modify files across the computer. Keep the MCP running while using ChatGPT.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 5) {
                Text("1. Create or select your OpenAI tunnel")
                    .font(.headline)
                Text("Open the Tunnels page, create a tunnel if you do not already have one, and copy its tunnel ID.")
                    .font(.callout).foregroundStyle(.secondary)
                Button("Open OpenAI Tunnels") { model.openTunnelSetupPages() }
                    .buttonStyle(.link)
            }
            VStack(alignment: .leading, spacing: 5) {
                Text("2. Create a restricted Runtime API key")
                    .font(.headline)
                Text("Grant Tunnels Read and Use only. Do not paste an admin key. The key is stored in macOS Keychain and omitted from logs.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Button("Open API Keys") {
                    NSWorkspace.shared.open(URL(string: "https://platform.openai.com/settings/organization/api-keys")!)
                }.buttonStyle(.link)
            }
            TextField("Tunnel ID (tunnel_…)", text: $model.tunnelID)
                .textFieldStyle(.roundedBorder)
            SecureField("Runtime API key (leave blank to reuse Keychain key)", text: $model.tunnelAPIKey)
                .textFieldStyle(.roundedBorder)
            if let error = model.reportError {
                Text(error).font(.caption).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
            HStack {
                Button("Open ChatGPT Plugins") {
                    NSWorkspace.shared.open(URL(string: "https://chatgpt.com/plugins")!)
                }
                Spacer()
                Button("Cancel") { model.showTunnelSetup = false }
                Button("Save and connect") { model.saveAndStartTunnel() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!model.mcpRunning || model.running || model.tunnelRunning)
            }
            Text("After the tunnel connects, use ChatGPT → Plugins → Add custom MCP server → Connection → Tunnel and choose the same tunnel. Workspace permissions may be required.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(22)
    }

    private func infoSection(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(.headline)
            Text(detail).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var reportSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Review diagnostic report").font(.title2.bold())
            Text("The report combines full installer logs with macOS, hardware, firmware, graphics, PCI/USB/Thunderbolt/Wi-Fi, Xcode, SIP, and loaded kernel-extension information. Common identifiers are redacted. The repository is public; review before sharing.")
                .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            if (model.reportText?.count ?? 0) > 30_000 {
                Text("Preview shows the first 30,000 characters; the complete report is sent to GitHub. Very long reports are split into issue comments and reassembled by the repository workflow.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            ScrollView([.vertical, .horizontal]) {
                Text(String((model.reportText ?? "").prefix(30_000)))
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Show report files") { model.revealSupportReport() }
                Spacer()
                Button("Cancel") { showReport = false }
                Button(model.sendingReport ? "Sending report…" : "Send report to GitHub") { model.submitSupportReportDraft() }
                    .disabled(model.sendingReport || model.reportText == nil)
                    .buttonStyle(.borderedProminent).tint(.orange)
            }
            if let status = model.reportStatus {
                Text(status).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Text("The reviewed report is submitted as a public GitHub issue. GitHub Actions stores it and refreshes the diagnostic matrices. No ZIP is created or attached. Sending requires the GitHub CLI (`gh`) to be installed and authenticated (`gh auth login`).")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }.padding(20)
    }

    private var aiPromptSheet: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text("Send this to your AI Agent").font(.largeTitle.bold())
                Spacer()
                Button("Copy prompt") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(model.aiAssistPrompt, forType: .string)
                }
                .buttonStyle(.borderedProminent)
            }
            Text("The prompt includes the GitHub project, troubleshooting docs, MCP tunnel references, current installation context, and safety instructions.")
                .font(.callout).foregroundStyle(.secondary)
            ScrollView([.vertical, .horizontal]) {
                Text(model.aiAssistPrompt)
                    .font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                    .fixedSize(horizontal: true, vertical: false)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(10).background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Text("Installed Codex/Claude CLIs are launched in read-only/plan mode. Otherwise copy this prompt into ChatGPT, Claude, or another agent.")
                    .font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button("Done") { showAIPrompt = false }.keyboardShortcut(.defaultAction)
            }
        }.padding(20)
    }

    private func installerLogo() -> NSImage {
        if let url = Bundle.main.url(forResource: "InstallerLogo", withExtension: "png"),
           let image = NSImage(contentsOf: url) { return image }
        return NSImage(systemSymbolName: "cpu.fill", accessibilityDescription: "Intel Hao Xcode") ?? NSImage(size: NSSize(width: 48, height: 48))
    }
}
