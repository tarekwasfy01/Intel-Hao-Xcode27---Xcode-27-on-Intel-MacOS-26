import AppKit
import SwiftUI

@MainActor
final class InstallerModel: ObservableObject {
    @Published var output = "Bereit. Der Installer prüft zuerst Mac, Xcode und Hao-Release.\n"
    @Published var status = "Noch nicht gestartet"
    @Published var progress = 0.0
    @Published var running = false
    @Published var releaseReady = false
    @Published var checkpoint = "Kein vorheriger Lauf"

    private var logURL: URL?
    private var monitor: Timer?

    init() {
        let stateURL = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Intel-Hao-Xcode27/install-state")
        if let state = try? String(contentsOf: stateURL, encoding: .utf8),
           let line = state.split(whereSeparator: \.isNewline).first(where: { $0.hasPrefix("phase=") }) {
            let phase = String(line.dropFirst("phase=".count))
            checkpoint = phase == "complete" ? "Letzte Installation abgeschlossen" : "Fortsetzbar ab: \(phase)"
            output = "Letzter Installationscheckpoint: \(checkpoint)\nVorhandene Downloads und geprüfte Zwischenergebnisse werden wiederverwendet.\n"
        }
        guard let manifest = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/releases/prebuilt-tahoe.json"),
              let data = try? Data(contentsOf: manifest),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return }
        releaseReady = object["status"] as? String == "released"
        if !releaseReady {
            status = "Hao-Release noch nicht freigegeben"
            output += "\nDer passende, vorgebaute Hao-Release ist noch nicht veröffentlicht.\n"
            output += "Der Installationslauf bleibt gesperrt, bis Xcode 27.2 auf diesem Tahoe-Build den Continue-Schritt besteht.\n"
        }
    }

    func start() {
        guard releaseReady, !running else { return }
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload"),
              FileManager.default.fileExists(atPath: root.appendingPathComponent("scripts/install.sh").path) else {
            output += "\nFEHLER: Installationsskripte fehlen im App-Bundle.\n"
            status = "Installer-Paket unvollständig"
            return
        }

        let logDirectory = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/Intel-Hao-Xcode27", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: logDirectory, withIntermediateDirectories: true)
        } catch {
            output += "\nFEHLER: Protokollordner kann nicht erstellt werden: \(error.localizedDescription)\n"
            status = "Protokollfehler"
            return
        }
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let log = logDirectory.appendingPathComponent("installer-\(stamp).log")
        logURL = log
        let scriptPath = root.appendingPathComponent("scripts/install.sh").path
        let shell = "set -o pipefail; INTEL_HAO_CONFIRM_INSTALL=YES /bin/bash \(shellQuote(scriptPath)) 2>&1 | /usr/bin/tee -a \(shellQuote(log.path)); result=$?; printf '\\n__INSTALL_EXIT:%s\\n' \"$result\" | /usr/bin/tee -a \(shellQuote(log.path)); exit \"$result\""
        let command = "/bin/bash -c \(shellQuote(shell))"
        let source = "tell application \"Terminal\" to do script \(appleScriptQuote(command))"
        running = true
        status = "Installationsschritte laufen"
        output += "\n--- Terminal-Installationslauf gestartet ---\n"
        output += "Protokoll: \(log.path)\n"
        var error: NSDictionary?
        guard NSAppleScript(source: source)?.executeAndReturnError(&error) != nil else {
            running = false
            status = "Terminal konnte nicht geöffnet werden"
            output += "\nFEHLER: \(error?.description ?? "Unbekannter AppleScript-Fehler")\n"
            return
        }
        monitor = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshLog() }
        }
    }

    private func refreshLog() {
        guard let logURL, let data = try? Data(contentsOf: logURL) else { return }
        let text = String(decoding: data.suffix(120_000), as: UTF8.self)
        output = text
        if output.count > 120_000 { output = String(output.suffix(100_000)) }
        let lower = output.lowercased()
        if lower.contains("architecture") || lower.contains("macos:") { progress = max(progress, 0.1) }
        if lower.contains("downloading xcode") || lower.contains("xcodes") { progress = max(progress, 0.35) }
        if lower.contains("prebuilt") || lower.contains("sha-256") { progress = max(progress, 0.55) }
        if lower.contains("embedded") || lower.contains("embedding") { progress = max(progress, 0.75) }
        if lower.contains("launcher installed") { progress = max(progress, 0.95) }
        if let range = output.range(of: "__INSTALL_EXIT:") {
            let code = output[range.upperBound...].prefix(while: { $0.isNumber })
            monitor?.invalidate()
            monitor = nil
            running = false
            let succeeded = code == "0"
            status = succeeded ? "Abgeschlossen" : "Abgebrochen oder fehlgeschlagen"
            if succeeded { progress = 1 }
            if !succeeded { checkpoint = "Abgebrochen; erneuter Start setzt bei geprüften Dateien fort" }
        }
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptQuote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}

@main
struct IntelHaoInstallerApp: App {
    var body: some Scene {
        WindowGroup("Intel-Hao-Xcode27 Installer") {
            InstallerView()
                .frame(minWidth: 700, minHeight: 560)
        }
        .windowResizability(.contentSize)
    }
}

struct InstallerView: View {
    @StateObject private var model = InstallerModel()

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(systemName: "hammer.circle.fill")
                    .font(.system(size: 42))
                    .foregroundStyle(.blue)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Xcode 27 auf Intel")
                        .font(.title2.bold())
                    Text("macOS Tahoe 26 · experimenteller Hao-Launcher")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(model.status)
                    .font(.callout)
                    .foregroundStyle(model.releaseReady ? Color.secondary : Color.orange)
            }

            ProgressView(value: model.progress)
            Text("Der Installer kann Xcode in-place verändern und das Original ausblenden. Es wird keine Xcode-Sicherung angelegt.")
                .font(.callout)
                .foregroundStyle(.secondary)

            Text(model.checkpoint)
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                Button("Installation starten / fortsetzen") { model.start() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.running || !model.releaseReady)
                Spacer()
                Button("Xcode wieder einblenden") { openUnhideHelper() }
                    .disabled(model.running)
            }

            Text("Protokoll")
                .font(.headline)
            ScrollViewReader { proxy in
                ScrollView {
                    Text(model.output)
                        .font(.system(.caption, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .id("tail")
                }
                .padding(10)
                .background(.black.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
                .onReceive(model.$output) { _ in proxy.scrollTo("tail", anchor: .bottom) }
            }
            .frame(minHeight: 260)

            Text("Für Apple-Anmeldung oder macOS-Adminabfrage öffnet sich Terminal. Gib Zugangsdaten nur dort ein; sie werden nicht in dieses Installer-Protokoll übernommen.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(22)
    }

    private func openUnhideHelper() {
        guard let root = Bundle.main.resourceURL?.appendingPathComponent("InstallerPayload/scripts/unhide-xcode.sh") else { return }
        let command = "/bin/bash \(shellQuote(root.path))"
        let script = "tell application \"Terminal\" to do script \(appleScriptQuote(command))"
        NSAppleScript(source: script)?.executeAndReturnError(nil)
    }

    private func shellQuote(_ value: String) -> String {
        "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private func appleScriptQuote(_ value: String) -> String {
        "\"" + value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }
}
