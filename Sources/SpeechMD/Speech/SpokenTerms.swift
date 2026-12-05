import Foundation

enum SpokenTerms {
    static let technical = [
        "briefing", "deadline", "feedback", "meeting", "call", "budget",
        "insight", "kickoff", "follow-up", "onboarding", "review", "sprint",
        "backlog", "roadmap", "milestone", "stakeholder", "board",
        "function", "class", "array", "string", "boolean", "cache", "commit",
        "merge", "branch", "pull request", "deploy", "build", "release",
        "bug", "feature", "refactor", "endpoint", "payload", "token",
        "framework", "library", "package", "runtime", "backend", "frontend",
        "design", "layout", "dashboard", "landing page", "template",
        "workspace", "pipeline", "workflow", "dropdown", "checkbox", "toggle",
        "Claude", "Anthropic", "ChatGPT", "OpenAI", "Gemini", "Copilot",
        "Cursor", "Xcode", "SwiftUI", "TypeScript", "Vercel", "Supabase",
        "prompt", "LLM",
        "API", "REST", "JSON", "SDK", "CLI", "URL", "HTTP", "SQL", "CSS",
        "HTML", "GitHub", "webhook", "query", "schema", "migration"
    ]

    static func all(with custom: [String] = []) -> [String] {
        let extra = custom
            .flatMap { $0.split(separator: " ").map(String.init) }
            .filter { $0.count >= 3 }
        return Array(Set(technical + extra))
    }
}
