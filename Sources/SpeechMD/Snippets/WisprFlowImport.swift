import Foundation

enum WisprFlowImport {
    static var databaseURL: URL {
        URL.applicationSupportDirectory.appending(path: "Wispr Flow/flow.sqlite", directoryHint: .notDirectory)
    }

    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: databaseURL.path(percentEncoded: false))
    }

    static func read(from url: URL? = nil) throws -> [Snippet] {
        let source = url ?? databaseURL
        switch source.pathExtension.lowercased() {
        case "json":
            return try rows(Data(contentsOf: source)).compactMap { row in
                snippet(
                    trigger: ["trigger", "phrase", "word", "key", "from"].lazy.compactMap { row[$0] as? String }.first,
                    expansion: ["expansion", "replacement", "value", "to"].lazy.compactMap { row[$0] as? String }.first
                )
            }
        case "csv", "tsv", "txt":
            return try String(contentsOf: source, encoding: .utf8).split(separator: "\n").compactMap { line in
                let columns = line.split(separator: line.contains("\t") ? "\t" : ",", maxSplits: 1).map {
                    $0.trimmingCharacters(in: .whitespacesAndNewlines).trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                }
                return snippet(trigger: columns.first, expansion: columns.count > 1 ? columns[1] : nil)
            }
        default:
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/sqlite3")
            process.arguments = [
                "-json", "-readonly", source.path(percentEncoded: false),
                "select phrase, replacement from Dictionary where isDeleted = 0 and phrase is not null and trim(phrase) <> ''"
            ]
            let output = Pipe()
            process.standardOutput = output
            process.standardError = Pipe()
            try process.run()
            let data = output.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else { throw ImportError.unreadable }
            return try rows(data).compactMap { snippet(trigger: $0["phrase"] as? String, expansion: $0["replacement"] as? String) }
        }
    }

    private static func rows(_ data: Data) throws -> [[String: Any]] {
        guard let rows = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] else { throw ImportError.unreadable }
        return rows
    }

    private static func snippet(trigger: String?, expansion: String?) -> Snippet? {
        guard let trigger = trigger?.trimmingCharacters(in: .whitespacesAndNewlines), !trigger.isEmpty else { return nil }
        let expansion = expansion?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return Snippet(trigger: trigger, expansion: expansion.isEmpty ? trigger : expansion)
    }

    enum ImportError: LocalizedError {
        case unreadable

        var errorDescription: String? {
            t("Não deu pra ler o dicionário do Wispr Flow.", "Could not read the Wispr Flow dictionary.")
        }
    }
}
