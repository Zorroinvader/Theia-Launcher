import Foundation

/// Kurzinfo und Todos aus der README eines Repos. Todos stehen unter `##todos`.
struct RepoNotes: Encodable {
    let about: String
    let todos: [String]

    static func load(for project: Project) async -> RepoNotes {
        if let folder = project.localURL, let text = readLocal(folder) { return parse(text) }
        if let text = await readRemote(project.fullName) { return parse(text) }
        return RepoNotes(about: "", todos: [])
    }

    private static func readLocal(_ folder: URL) -> String? {
        for name in ["README.md", "readme.md", "Readme.md"] {
            let url = folder.appendingPathComponent(name)
            if let text = try? String(contentsOf: url, encoding: .utf8) { return text }
        }
        return nil
    }

    private static func readRemote(_ fullName: String) async -> String? {
        guard let data = try? await Shell.gh(["api", "repos/\(fullName)/readme", "-H", "Accept: application/vnd.github.raw"]) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// Erster Absatz nach der Überschrift ist, was das Projekt ist. Todos sind die Listenpunkte unter `##todos`.
    static func parse(_ text: String) -> RepoNotes {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var aboutLines: [String] = []
        var todos: [String] = []
        var inTodos = false
        var aboutDone = false
        for raw in lines {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.range(of: #"^##\s*todos\s*$"#, options: [.regularExpression, .caseInsensitive]) != nil {
                inTodos = true
                aboutDone = true
                continue
            }
            if inTodos {
                if line.hasPrefix("##") { break }
                if let item = todoItem(line) { todos.append(item) }
                continue
            }
            if aboutDone { continue }
            if line.hasPrefix("#") {
                if !aboutLines.isEmpty { aboutDone = true }
                continue
            }
            if line.isEmpty {
                if !aboutLines.isEmpty { aboutDone = true }
                continue
            }
            if line.hasPrefix("|") || line.hasPrefix("```") || line.hasPrefix("![") { continue }
            aboutLines.append(line)
        }
        return RepoNotes(about: aboutLines.joined(separator: " "), todos: todos)
    }

    private static func todoItem(_ line: String) -> String? {
        let patterns = [#"^[-*]\s+\[[ xX]\]\s+"#, #"^[-*]\s+"#, #"^\d+\.\s+"#]
        for pattern in patterns {
            if let range = line.range(of: pattern, options: .regularExpression) {
                let item = String(line[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                return item.isEmpty ? nil : item
            }
        }
        return nil
    }
}
