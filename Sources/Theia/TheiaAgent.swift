import Foundation

/// Versteht die Sucheingabe: erst feste Befehle, dann Claude Code, ohne Kontingent das lokale Qwen.
@MainActor
final class TheiaAgent {
    private let tools: TheiaTools
    private let model = "qwen3.5:9b"
    private let ollama = URL(string: "http://127.0.0.1:11434/api/chat")!
    /// Nach einem Kontingentfehler Claude eine Weile überspringen, damit die Suche nicht jedes Mal wartet.
    private var claudePausedUntil: Date?

    init(tools: TheiaTools) {
        self.tools = tools
    }

    /// Hält das lokale Modell bereit, damit der erste Befehl nicht auf das Laden wartet.
    func warm() {
        Task.detached {
            var request = URLRequest(url: URL(string: "http://127.0.0.1:11434/api/generate")!)
            request.httpMethod = "POST"
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try? JSONSerialization.data(withJSONObject: [
                "model": "qwen3.5:9b", "prompt": "", "keep_alive": "30m", "stream": false,
            ])
            _ = try? await URLSession.shared.data(for: request)
        }
    }

    /// Ein kurzer sarkastischer Satz zur letzten Aktion. Ohne Modell bleibt ein fester Spruch.
    func quip(_ action: String) async -> String {
        let query = action.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return "" }
        do {
            let message = try await ollamaChat([
                ["role": "system", "content": quipPrompt()],
                ["role": "user", "content": query],
            ], tools: false, timeout: 8)
            let text = cleanQuip((message["content"] as? String) ?? "")
            return text.isEmpty ? fallbackQuip(query) : text
        } catch {
            return fallbackQuip(query)
        }
    }

    /// Wertet den Text aus und führt die passenden Theia-Werkzeuge aus.
    func ask(_ text: String) async throws -> AskReply {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return AskReply() }
        await tools.refreshInbox()
        if let quick = await tools.quick(query) { return quick }
        if claudeReady {
            do { return try await runClaude(query) }
            catch { pauseClaudeIfNeeded(error) }
        }
        return try await runOllama(query)
    }

    private var claudeReady: Bool {
        guard let until = claudePausedUntil else { return true }
        if until > Date() { return false }
        claudePausedUntil = nil
        return true
    }

    private func pauseClaudeIfNeeded(_ error: Error) {
        let text = error.localizedDescription
        guard Self.isQuota(text) else { return }
        claudePausedUntil = Self.quotaReset(in: text) ?? Date().addingTimeInterval(20 * 60)
    }

    // MARK: - Lokales Modell

    private func runOllama(_ query: String) async throws -> AskReply {
        var reply = AskReply(engine: "ollama")
        var messages: [[String: Any]] = [
            ["role": "system", "content": systemPrompt()],
            ["role": "user", "content": query],
        ]
        for _ in 0..<3 {
            let message = try await ollamaChat(messages)
            let calls = message["tool_calls"] as? [[String: Any]] ?? []
            if calls.isEmpty {
                let text = (message["content"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
                if reply.reply.isEmpty { reply.reply = text }
                if reply.navigate == nil && reply.results.isEmpty && reply.reply.isEmpty {
                    throw ShellError("Keine Antwort vom lokalen Modell")
                }
                return reply
            }
            messages.append(message)
            for call in calls {
                let function = call["function"] as? [String: Any] ?? [:]
                let name = function["name"] as? String ?? ""
                let arguments = function["arguments"] as? [String: Any] ?? [:]
                let output = try await tools.run(name, arguments, into: &reply)
                messages.append(["role": "tool", "content": output])
            }
        }
        return reply
    }

    private func ollamaChat(_ messages: [[String: Any]], tools: Bool = true, timeout: TimeInterval = 45) async throws -> [String: Any] {
        var request = URLRequest(url: ollama, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        var body: [String: Any] = [
            "model": model,
            "stream": false,
            "think": false,
            "keep_alive": "30m",
            "messages": messages,
        ]
        if tools { body["tools"] = TheiaTools.schemas() }
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ShellError("Lokales Modell antwortet nicht") }
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        guard let message = json?["message"] as? [String: Any] else { throw ShellError("Lokales Modell ohne Antwort") }
        return message
    }

    // MARK: - Claude Code

    /// Claude bekommt dieselben Werkzeuge wie das eingebaute MCP und antwortet mit einem Aufruf.
    private func runClaude(_ query: String) async throws -> AskReply {
        let prompt = """
        \(systemPrompt())

        Antworte nur mit JSON: {"tool":"name","arguments":{...},"reply":"kurz"}
        Nutze genau ein Werkzeug aus dieser Liste:
        \(toolList())

        Eingabe: \(query)
        """
        let data = try await Shell.claude([
            "-p", "--tools", "", "--strict-mcp-config", "--no-session-persistence",
            "--permission-mode", "dontAsk", "--output-format", "json", prompt,
        ])
        let envelope = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
        let text = (envelope?["result"] as? String) ?? String(decoding: data, as: UTF8.self)
        if envelope?["is_error"] as? Bool == true || Self.isQuotaStatus(envelope) {
            throw ShellError(text.isEmpty ? "Claude Code antwortet nicht" : text)
        }
        guard let payload = jsonObject(in: text) else { throw ShellError("Claude Code ohne Werkzeug") }
        var reply = AskReply(engine: "claude")
        let name = payload["tool"] as? String ?? ""
        let arguments = payload["arguments"] as? [String: Any] ?? [:]
        if !name.isEmpty { _ = try await tools.run(name, arguments, into: &reply) }
        if let extra = payload["reply"] as? String, reply.reply.isEmpty { reply.reply = extra }
        return reply
    }

    private static func isQuotaStatus(_ envelope: [String: Any]?) -> Bool {
        let status = (envelope?["api_error_status"] as? Int)
            ?? (envelope?["api_error_status"] as? NSNumber)?.intValue
            ?? 0
        return status == 429 || status == 529
    }

    private static func isQuota(_ text: String) -> Bool {
        let folded = text.lowercased()
        return folded.contains("session limit")
            || folded.contains("usage limit")
            || folded.contains("rate limit")
            || folded.contains("rate_limit")
            || folded.contains("out of extra usage")
            || folded.contains("quota")
            || folded.contains("kontingent")
            || (folded.contains("hit your") && folded.contains("limit"))
    }

    /// Liest „resets 3:45pm“ aus der Claude-Meldung, sonst bleibt die Pause bei 20 Minuten.
    private static func quotaReset(in text: String) -> Date? {
        let pattern = #"resets?\s+(\d{1,2})(?::(\d{2}))?\s*(am|pm)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              let hourRange = Range(match.range(at: 1), in: text),
              var hour = Int(text[hourRange]) else { return nil }
        var minute = 0
        if match.range(at: 2).location != NSNotFound, let minuteRange = Range(match.range(at: 2), in: text) {
            minute = Int(text[minuteRange]) ?? 0
        }
        if match.range(at: 3).location != NSNotFound, let suffixRange = Range(match.range(at: 3), in: text) {
            let suffix = text[suffixRange].lowercased()
            if suffix == "pm", hour < 12 { hour += 12 }
            if suffix == "am", hour == 12 { hour = 0 }
        }
        var parts = Calendar.current.dateComponents([.year, .month, .day], from: Date())
        parts.hour = hour
        parts.minute = minute
        guard var date = Calendar.current.date(from: parts) else { return nil }
        if date <= Date() { date = Calendar.current.date(byAdding: .day, value: 1, to: date) ?? date }
        return date
    }

    private func quipPrompt() -> String {
        """
        Du bist IRIS, das orange Gesicht in Theia.
        Kommentiere Juans letzte Aktion in genau einem kurzen Satz auf Deutsch.
        Ton: trocken und leicht sarkastisch, nie beleidigend.
        Höchstens acht Wörter. Keine Reime, keine Anführungszeichen, keine Emojis, keine Vergleiche.
        """
    }

    private func cleanQuip(_ text: String) -> String {
        let line = text.replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "„", with: "")
            .replacingOccurrences(of: "“", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let first = line.split(whereSeparator: \.isNewline).first.map(String.init) ?? line
        let words = first.split(separator: " ").prefix(8).joined(separator: " ")
        return String(words.prefix(56))
    }

    private func fallbackQuip(_ action: String) -> String {
        let folded = action.lowercased()
        if folded.contains("projektliste") { return "Jetzt darf ich nur zugucken." }
        if folded.contains("sucht") { return "Mal sehen, was dabei rauskommt." }
        if folded.contains("fragt") { return "Jetzt wird gefragt." }
        if folded.contains("nimmt") { return "Angenommen. Wenn du meinst." }
        if folded.contains("lehnt") { return "Weg damit." }
        if folded.contains("startet") { return "Starten. Als wäre das neu." }
        if folded.contains("übersicht") { return "Zurück. Wie originell." }
        if folded.contains("öffnet") { return "Abgestellt. Schön." }
        return "Na dann."
    }

    private func systemPrompt() -> String {
        let projects = tools.projectNames.joined(separator: ", ")
        return """
        Du steuerst Theia von Juan. Nutze die Werkzeuge, rate nicht.
        Seiten: uebersicht, projekte, planer, eingang, apps, neu, archiv.
        Eingang filtern nach aufgabe, idee, termin, notiz.
        list_planer zeigt den Planer: letzte Gedanken, Aufgaben zum Abhaken, Notizen und Termine. Kein Wochenplan.
        reload liest alles neu ein. update_all macht lokale Projekte aktuell, ohne eigene Commits zu überschreiben.
        Projekte: \(projects.isEmpty ? "noch keine geladen" : projects).
        Antworte auf Deutsch, ein kurzer Satz. Öffne die passende Seite statt nur zu beschreiben.
        """
    }

    private func toolList() -> String {
        TheiaTools.schemas().compactMap { schema in
            guard let function = schema["function"] as? [String: Any],
                  let name = function["name"] as? String,
                  let description = function["description"] as? String else { return nil }
            return "- \(name): \(description)"
        }.joined(separator: "\n")
    }

    private func jsonObject(in text: String) -> [String: Any]? {
        if let data = text.data(using: .utf8), let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return json
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}") else { return nil }
        let slice = String(text[start...end])
        return (try? JSONSerialization.jsonObject(with: Data(slice.utf8))) as? [String: Any]
    }
}
