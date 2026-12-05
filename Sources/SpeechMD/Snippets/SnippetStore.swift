import Foundation
import Observation

struct Snippet: Identifiable, Codable, Equatable {
    var id = UUID()
    var trigger: String
    var expansion: String

    var isValid: Bool {
        !trigger.trimmingCharacters(in: .whitespaces).isEmpty && !expansion.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

@MainActor
@Observable
final class SnippetStore {
    private(set) var snippets: [Snippet] = [] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(snippets), forKey: "snippets") }
    }

    init() {
        snippets = UserDefaults.standard.data(forKey: "snippets")
            .flatMap { try? JSONDecoder().decode([Snippet].self, from: $0) } ?? []
    }

    func save(_ snippet: Snippet) {
        guard snippet.isValid else { return }
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        } else {
            snippets.append(snippet)
        }
    }

    func merge(_ incoming: [Snippet]) -> Int {
        let existing = Set(snippets.map { $0.trigger.lowercased() })
        let fresh = incoming.filter { $0.isValid && !existing.contains($0.trigger.lowercased()) }
        snippets.append(contentsOf: fresh)
        return fresh.count
    }

    func delete(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
    }

    func expand(_ text: String) -> String {
        var result = text
        for snippet in snippets.sorted(by: { $0.trigger.count > $1.trigger.count }) {
            let trigger = snippet.trigger.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols))
            guard !trigger.isEmpty else { continue }
            var start = result.startIndex
            while start < result.endIndex,
                  let range = result.range(of: trigger, options: [.caseInsensitive, .diacriticInsensitive], range: start..<result.endIndex) {
                guard result.isWholeWord(range) else {
                    start = result.index(after: range.lowerBound)
                    continue
                }
                result.replaceSubrange(range, with: snippet.expansion)
                guard let next = result.index(range.lowerBound, offsetBy: snippet.expansion.count, limitedBy: result.endIndex) else { break }
                start = next
            }
        }
        return result
    }
}
