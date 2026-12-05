enum Language {
    nonisolated(unsafe) static var isEnglish = false
}

func t(_ portuguese: String, _ english: String) -> String {
    Language.isEnglish ? english : portuguese
}
