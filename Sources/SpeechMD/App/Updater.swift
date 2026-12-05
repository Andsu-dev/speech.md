import AppKit
import Observation

private struct UpdateError: LocalizedError {
    let errorDescription: String?
}

private struct Release: Decodable {
    struct Asset: Decodable {
        let name: String
        let browserDownloadUrl: URL
    }

    let tagName: String
    let assets: [Asset]
}

@MainActor
@Observable
final class Updater {
    enum State: Equatable {
        case idle, checking, upToDate, installing
        case available(String, URL)
        case failed(String)
    }

    static let shared = Updater()

    private(set) var state = State.idle
    private let latestURL = URL(string: "https://api.github.com/repos/Andsu-dev/speech.md/releases/latest")!
    @ObservationIgnored private var timer: Timer?

    var currentVersion: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    func checkInBackground() {
        check()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 86_400, repeats: true) { _ in
            Task { @MainActor in Updater.shared.check() }
        }
    }

    func check() {
        guard state != .checking, state != .installing else { return }
        state = .checking
        Task {
            do {
                let release = try await fetchLatest()
                let version = String(release.tagName.trimmingPrefix("v"))
                guard version.compare(currentVersion, options: .numeric) == .orderedDescending else {
                    state = .upToDate
                    return
                }
                guard let asset = release.assets.first(where: { $0.name == "speech.md.zip" }) else {
                    throw UpdateError(errorDescription: t("Pacote da versão não encontrado", "Release package not found"))
                }
                state = .available(version, asset.browserDownloadUrl)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    func installAvailable() {
        guard case .available(_, let url) = state else { return }
        state = .installing
        Task {
            do {
                try await install(from: url)
            } catch {
                state = .failed(error.localizedDescription)
            }
        }
    }

    private func fetchLatest() async throws -> Release {
        var request = URLRequest(url: latestURL)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else {
            throw UpdateError(errorDescription: t("Nenhuma versão publicada", "No published release"))
        }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        return try decoder.decode(Release.self, from: data)
    }

    private func install(from url: URL) async throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: "speech.md-update-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let (downloaded, _) = try await URLSession.shared.download(from: url)
        let zip = directory.appending(path: "speech.md.zip")
        try FileManager.default.moveItem(at: downloaded, to: zip)
        try await Self.run("/usr/bin/ditto", ["-x", "-k", zip.path, directory.path])
        let newApp = directory.appending(path: "speech.md.app")
        guard FileManager.default.fileExists(atPath: newApp.path) else {
            throw UpdateError(errorDescription: t("Pacote inválido", "Invalid package"))
        }
        try? await Self.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", newApp.path])

        let script = """
        while kill -0 \(ProcessInfo.processInfo.processIdentifier) 2>/dev/null; do sleep 0.2; done
        rm -rf "$1.new" && ditto "$2" "$1.new" && rm -rf "$1" && mv "$1.new" "$1"
        open "$1"
        """
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", script, "sh", Bundle.main.bundlePath, newApp.path]
        try relaunch.run()

        if let appDelegate = AppDelegate.shared {
            appDelegate.terminateCompletely()
        } else {
            NSApp.terminate(nil)
        }
    }

    nonisolated private static func run(_ tool: String, _ arguments: [String]) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            let process = Process()
            process.executableURL = URL(fileURLWithPath: tool)
            process.arguments = arguments
            process.terminationHandler = { process in
                if process.terminationStatus == 0 {
                    continuation.resume()
                } else {
                    continuation.resume(throwing: UpdateError(errorDescription: "\(tool) exit \(process.terminationStatus)"))
                }
            }
            do {
                try process.run()
            } catch {
                continuation.resume(throwing: error)
            }
        }
    }
}
