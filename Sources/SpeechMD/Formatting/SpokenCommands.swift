import Foundation

enum SpokenCommands {
    static func apply(_ text: String) -> String {
        var result = text
        result = joinAddresses(result)
        result = replace(fillers, in: result, with: "")
        for (pattern, symbol) in marks {
            result = replace("[\\s,.]*\\b(?:\(pattern))\\b[\\s,.]*", in: result, with: " \(symbol) ")
        }
        return tidy(result)
    }

    private static let fillers = "(?<![\\w])(?:ahn+|hã+|hum+|uhm*|erm|éé+)(?![\\w])[,.]?\\s*"

    private static let marks: [(String, String)] = [
        ("novo par[áa]grafo|new paragraph", "\n\n"),
        ("nova linha|new line|pula linha", "\n"),
        ("ponto de interroga[çc][ãa]o|interroga[çc][ãa]o|question mark", "?"),
        ("ponto de exclama[çc][ãa]o|exclama[çc][ãa]o|exclamation mark", "!"),
        ("ponto e v[íi]rgula|semicolon", ";"),
        ("dois pontos", ":"),
        ("v[íi]rgula|comma", ","),
        ("ponto final|full stop", "."),
        ("retic[êe]ncias", "…"),
        ("abre par[êe]nteses?|open parenthes[ie]s", "("),
        ("fecha par[êe]nteses?|close parenthes[ie]s", ")"),
        ("travess[ãa]o", "—")
    ]

    private static func joinAddresses(_ text: String) -> String {
        var result = text
        result = replace(
            "\\b([\\w.+-]+)\\s+arroba\\s+([\\w-]+)",
            in: result,
            with: "$1@$2"
        )
        result = replace(
            "(?<=[\\w@-])\\s+(?:ponto|dot)\\s+(com|br|net|org|io|dev|ai|app|me|co)\\b",
            in: result,
            with: ".$1"
        )
        result = replace(
            "(\\S+@\\S+)",
            in: result,
            transform: { $0.lowercased() }
        )
        return result
    }

    private static func tidy(_ text: String) -> String {
        var result = text
        result = replace("[ \\t]+", in: result, with: " ")
        result = replace(" *\\n *", in: result, with: "\n")
        result = replace(" +([,.;:?!…)])", in: result, with: "$1")
        result = replace("\\( +", in: result, with: "(")
        result = replace("([,;:?!…])(?=[^\\s\\d,.;:?!…)\"/])", in: result, with: "$1 ")
        result = replace("([,;:])[,.;:]+", in: result, with: "$1")
        result = replace("(^|[.?!…]\\s+|\\n)(\\p{Ll})", in: result, transform: { match in
            String(match.dropLast()) + match.suffix(1).uppercased()
        })
        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func replace(_ pattern: String, in text: String, with template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return text }
        return regex.stringByReplacingMatches(
            in: text,
            range: NSRange(text.startIndex..., in: text),
            withTemplate: template
        )
    }

    private static func replace(_ pattern: String, in text: String, transform: (String) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: result) else { continue }
            result.replaceSubrange(range, with: transform(String(result[range])))
        }
        return result
    }
}
