import AppKit
import Foundation
import Observation

struct Snippet: Identifiable, Codable, Equatable {
    var id = UUID()
    var trigger: String
    var expansion: String
    var isLearned = false

    var isValid: Bool {
        !trigger.trimmingCharacters(in: .whitespaces).isEmpty
            && !expansion.trimmingCharacters(in: .whitespaces).isEmpty
    }
}

extension Snippet {
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        trigger = try container.decode(String.self, forKey: .trigger)
        expansion = try container.decode(String.self, forKey: .expansion)
        isLearned = try container.decodeIfPresent(Bool.self, forKey: .isLearned) ?? false
    }
}

@MainActor
@Observable
final class SnippetStore {
    private(set) var snippets: [Snippet] = []

    private let defaults = UserDefaults.standard
    private let key = "snippets"
    private let ignoredKey = "learnedVocabularyIgnored"
    private let correctionCountsKey = "learnedCorrectionCounts"
    private let wordCountsKey = "learnedWordCounts"

    init() {
        guard let data = defaults.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Snippet].self, from: data) else {
            return
        }
        snippets = decoded
    }

    func save(_ snippet: Snippet) {
        guard snippet.isValid else { return }
        if let index = snippets.firstIndex(where: { $0.id == snippet.id }) {
            snippets[index] = snippet
        } else {
            snippets.append(snippet)
        }
        persist()
    }

    /// Junta uma leva de fora, pulando gatilho que já existe: importar duas
    /// vezes não pode duplicar a lista. Devolve quantos entraram.
    @discardableResult
    func merge(_ incoming: [Snippet]) -> Int {
        let existing = Set(snippets.map { $0.trigger.lowercased() })
        let fresh = incoming.filter {
            $0.isValid && !existing.contains($0.trigger.lowercased())
        }
        guard !fresh.isEmpty else { return 0 }
        snippets.append(contentsOf: fresh)
        persist()
        return fresh.count
    }

    func delete(_ snippet: Snippet) {
        snippets.removeAll { $0.id == snippet.id }
        persist()
        guard snippet.isLearned else { return }
        var ignored = defaults.stringArray(forKey: ignoredKey) ?? []
        ignored.append(snippet.trigger.lowercased())
        defaults.set(ignored, forKey: ignoredKey)
    }

    func recordCorrection(wrong: String, right: String) {
        let key = "\(wrong.lowercased())\u{1F}\(right)"
        guard bump(key, in: correctionCountsKey) >= 2 else { return }
        learn(Snippet(trigger: wrong, expansion: right, isLearned: true))
    }

    func recordDictation(_ text: String) {
        var seen = Set<String>()
        for line in text.split(whereSeparator: \.isNewline) {
            var previous: Character?
            for token in line.split(whereSeparator: \.isWhitespace) {
                let sentenceStart = previous.map { ".!?:-#*>".contains($0) } ?? true
                previous = token.last
                let word = token.trimmingCharacters(in: .punctuationCharacters.union(.symbols))
                guard word.count >= 3, word.allSatisfy(\.isLetter),
                      seen.insert(word.lowercased()).inserted else { continue }
                let capitalizedMidSentence = !sentenceStart && word.first?.isUppercase == true
                guard capitalizedMidSentence || !Self.isKnownWord(word) else { continue }
                guard bump(word.lowercased(), in: wordCountsKey) >= 3 else { continue }
                learn(Snippet(trigger: word, expansion: word, isLearned: true))
            }
        }
    }

    private func learn(_ snippet: Snippet) {
        let trigger = snippet.trigger.lowercased()
        let ignored = Set(defaults.stringArray(forKey: ignoredKey) ?? [])
        let fixed = Set(SpokenTerms.technical.map { $0.lowercased() })
        guard !ignored.contains(trigger), !fixed.contains(trigger),
              !snippets.contains(where: { $0.trigger.lowercased() == trigger || $0.expansion.lowercased() == trigger })
        else { return }
        save(snippet)
    }

    private func bump(_ key: String, in storeKey: String) -> Int {
        var counts = defaults.dictionary(forKey: storeKey) as? [String: Int] ?? [:]
        let count = (counts[key] ?? 0) + 1
        counts[key] = count
        defaults.set(counts, forKey: storeKey)
        return count
    }

    private static func isKnownWord(_ word: String) -> Bool {
        let checker = NSSpellChecker.shared
        let languages = ["pt_BR", "pt", "en"].filter(checker.availableLanguages.contains)
        return (languages.isEmpty ? [nil] : languages.map(Optional.some)).contains { language in
            checker.checkSpelling(
                of: word, startingAt: 0, language: language, wrap: false,
                inSpellDocumentWithTag: 0, wordCount: nil
            ).location == NSNotFound
        }
    }

    /// Troca os gatilhos falados pelo texto salvo.
    ///
    /// Gatilhos mais longos primeiro: senão "meu email" consumiria o começo de
    /// "meu email pessoal" e o atalho mais específico nunca casaria.
    func expand(_ text: String) -> String {
        var result = text
        for snippet in snippets.sorted(by: { $0.trigger.count > $1.trigger.count }) {
            let trigger = snippet.trigger.trimmingCharacters(
                in: .whitespacesAndNewlines.union(.punctuationCharacters).union(.symbols)
            )
            guard !trigger.isEmpty else { continue }

            // Busca a partir de um índice que avança: reescanear do início
            // faria loop infinito quando a expansão contém o próprio gatilho.
            var searchStart = result.startIndex
            while searchStart < result.endIndex,
                  let range = result.range(
                      of: trigger,
                      options: [.caseInsensitive, .diacriticInsensitive],
                      range: searchStart..<result.endIndex
                  ) {
                // "conte" não pode casar dentro de "acontece": o gatilho tem
                // que ser a palavra inteira, não um pedaço dela.
                guard Self.isWholeWord(range, in: result) else {
                    searchStart = result.index(after: range.lowerBound)
                    continue
                }
                result.replaceSubrange(range, with: snippet.expansion)
                guard let next = result.index(
                    range.lowerBound,
                    offsetBy: snippet.expansion.count,
                    limitedBy: result.endIndex
                ) else { break }
                searchStart = next
            }
        }
        return result
    }

    static func isWholeWord(_ range: Range<String.Index>, in text: String) -> Bool {
        let before = range.lowerBound > text.startIndex
            ? text[text.index(before: range.lowerBound)]
            : nil
        let after = range.upperBound < text.endIndex ? text[range.upperBound] : nil
        return !isWordCharacter(before) && !isWordCharacter(after)
    }

    private static func isWordCharacter(_ character: Character?) -> Bool {
        guard let character else { return false }
        return character.isLetter || character.isNumber
    }

    private func persist() {
        guard let data = try? JSONEncoder().encode(snippets) else { return }
        defaults.set(data, forKey: key)
    }
}
