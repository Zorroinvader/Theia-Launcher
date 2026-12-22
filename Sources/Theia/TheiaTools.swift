import AppKit
import Foundation

/// Ein Treffer der Suche oder eines Werkzeugs. `id` ist je nach Art Projekt-ID, App-Pfad, Route oder Filter.
struct SearchHit: Encodable {
    let kind, id, title: String
    var icon: String?
}

/// Was die Oberfläche nach einem Befehl tun soll. Die KI darf nur diese Felder setzen, nichts Beliebiges starten.
struct AskReply: Encodable {
    var reply: String = ""
    var navigate: String?
    var filter: String?
    var results: [SearchHit] = []
    var reload = false
    var engine: String = "rules"
}

/// Die Funktionen von Theia als Werkzeuge. Suche, lokales Modell und Claude Code rufen dieselben Namen auf.
@MainActor
final class TheiaTools {
    static let pages = ["uebersicht", "themen", "projekte", "planer", "eingang", "apps", "neu", "archiv"]
    static let kinds = ["aufgabe", "idee", "termin", "notiz", "vorschlag"]

    private let store: ProjectStore
    private let index: AppIndex
    private let icon: (String) -> String?
    var inbox: [InboxItem] = []
    var planer: [InboxItem] = []
    var onLaunch: () -> Void = {}
    var onAction: ((AskReply) -> Void)?
    var projectNames: [String] { store.projects.map(\.name) }

    init(store: ProjectStore, index: AppIndex, icon: @escaping (String) -> String?) {
        self.store = store
        self.index = index
        self.icon = icon
        inbox = Inbox.lastInbox()
        planer = Inbox.lastPlaner()
    }

    /// Werkzeugliste im MCP- bzw. Ollama-Format. Dieselben Namen gelten für Claude Code.
    static func schemas() -> [[String: Any]] {
        [
            tool("open_page", "Öffnet eine Seite: uebersicht, themen, projekte, planer, eingang, apps, neu, archiv.",
                 ["page": ["type": "string", "enum": pages]], ["page"]),
            tool("filter_inbox", "Zeigt den Eingang, optional nur eine Art: aufgabe, idee, termin, notiz, vorschlag.",
                 ["kind": ["type": "string", "enum": kinds]], []),
            tool("open_project", "Öffnet die Projektseite eines GitHub-Repos.",
                 ["name": ["type": "string", "description": "Projektname"]], ["name"]),
            tool("launch_project", "Startet ein Projekt. opener: standard, vscode, grok, xcode oder claude.",
                 ["name": ["type": "string"], "opener": ["type": "string", "enum": ["standard", "vscode", "grok", "xcode", "claude"]]], ["name"]),
            tool("open_app", "Startet eine installierte App.",
                 ["name": ["type": "string"]], ["name"]),
            tool("search", "Sucht Projekte, Apps, Seiten und Eingang.",
                 ["query": ["type": "string"]], ["query"]),
            tool("list_projects", "Listet die GitHub-Projekte.", [:], []),
            tool("list_inbox", "Listet offene Eingangs-Einträge, optional gefiltert nach kind.",
                 ["kind": ["type": "string", "enum": kinds]], []),
            tool("list_planer", "Zeigt den Planer: letzte Gedanken, offene Aufgaben zum Abhaken, Notizen und Termine.",
                 ["kind": ["type": "string", "enum": kinds]], []),
            tool("list_todos", "Liest die Todos eines Projekts aus ##todos der README.",
                 ["name": ["type": "string"]], ["name"]),
            tool("web_search", "Sucht den Text im Web.",
                 ["query": ["type": "string"]], ["query"]),
            tool("reload", "Liest Apps, Projekte, Eingang und den Git-Stand neu ein.", [:], []),
            tool("update_all", "Aktualisiert alle lokalen Projekte per Fast-Forward, ohne lokale Arbeit zu überschreiben.", [:], []),
            tool("update_project", "Aktualisiert ein lokales Projekt per Fast-Forward.",
                 ["name": ["type": "string"]], ["name"]),
        ]
    }

    /// Führt ein Werkzeug aus und schreibt die Wirkung in `reply`. Unbekannte Namen und fremde IDs werden abgelehnt.
    func run(_ name: String, _ arguments: [String: Any], into reply: inout AskReply) async throws -> String {
        switch name {
        case "open_page":
            let page = normalizePage(string(arguments["page"]))
            guard Self.pages.contains(page) else { throw ShellError("Unbekannte Seite") }
            reply.navigate = page
            reply.reply = pageTitle(page)
            return reply.reply
        case "filter_inbox":
            let kind = normalizeKind(string(arguments["kind"]))
            reply.navigate = "uebersicht"
            reply.filter = kind
            reply.results = inboxHits(kind: kind, query: "")
            reply.reply = kind.isEmpty ? "Eingang" : kindTitle(kind)
            return listed(reply.results, fallback: "Nichts im Eingang.")
        case "open_project":
            let project = try project(named: string(arguments["name"]))
            reply.navigate = "projekt-\(project.id)"
            reply.reply = project.name
            return project.name
        case "launch_project":
            let project = try project(named: string(arguments["name"]))
            let opener = opener(string(arguments["opener"]))
            try await store.open(project, with: opener, updating: false)
            onLaunch()
            reply.reply = project.name
            return "Gestartet: \(project.name)"
        case "open_app":
            let app = try app(named: string(arguments["name"]))
            onLaunch()
            _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
            reply.reply = app.name
            return "Gestartet: \(app.name)"
        case "search":
            reply.results = hits(for: string(arguments["query"]))
            reply.reply = reply.results.isEmpty ? "Nichts gefunden." : "Treffer"
            return listed(reply.results, fallback: "Nichts gefunden.")
        case "list_projects":
            reply.results = store.projects.prefix(12).map { SearchHit(kind: "project", id: $0.id, title: $0.name) }
            reply.navigate = reply.navigate ?? "projekte"
            return listed(reply.results, fallback: "Keine Projekte.")
        case "list_inbox":
            let kind = normalizeKind(string(arguments["kind"]))
            reply.results = inboxHits(kind: kind, query: "")
            reply.filter = kind.isEmpty ? reply.filter : kind
            return listed(reply.results, fallback: "Nichts im Eingang.")
        case "list_planer":
            await refreshPlaner()
            let kind = normalizeKind(string(arguments["kind"]))
            reply.navigate = "planer"
            reply.results = planerHits(kind: kind, query: "")
            reply.reply = "Planer"
            return planerOverview(kind: kind)
        case "list_todos":
            let project = try project(named: string(arguments["name"]))
            let notes = await RepoNotes.load(for: project)
            reply.navigate = "projekt-\(project.id)"
            reply.reply = notes.todos.isEmpty ? "Keine Todos in \(project.name)." : notes.todos.joined(separator: "\n")
            return reply.reply
        case "web_search":
            let query = string(arguments["query"])
            guard !query.isEmpty else { throw ShellError("Suchtext fehlt") }
            var components = URLComponents(string: "https://www.google.com/search")!
            components.queryItems = [URLQueryItem(name: "q", value: query)]
            if let url = components.url { NSWorkspace.shared.open(url) }
            onLaunch()
            reply.reply = query
            return "Web: \(query)"
        case "reload":
            try await reloadAll()
            reply.reload = true
            reply.reply = "Alles neu geladen."
            return reply.reply
        case "update_all":
            let result = await store.updateAll()
            reply.reload = true
            reply.reply = result.updated == 0 ? "Nichts zu aktualisieren." : "Projekte aktualisiert."
            if result.skipped > 0 { reply.reply += " Einige Stände bleiben abweichend." }
            return reply.reply
        case "update_project":
            let project = try project(named: string(arguments["name"]))
            await store.checkSync(project)
            try await store.updateLocal(project)
            reply.reload = true
            reply.reply = "\(project.name) ist aktuell."
            return reply.reply
        default:
            throw ShellError("Unbekanntes Werkzeug: \(name)")
        }
    }

    /// Apps, GitHub-Liste, Eingang und Abgleich der lokalen Klone.
    func reloadAll() async throws {
        index.reload()
        await store.refreshNow(force: true)
        await store.checkAll()
        await refreshInbox()
        await refreshPlaner()
    }

    /// Apps, Projekte, Seiten und Eingang. Die Websuche bleibt der letzte Eintrag.
    func hits(for text: String) -> [SearchHit] {
        let query = text.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return [] }
        let lower = query.lowercased()
        let apps = index.search(query).map { app in
            (SearchHit(kind: "app", id: app.url.path, title: app.name, icon: icon(app.url.path)),
             AppIndex.score(name: app.lowerName, query: lower) ?? 0)
        }
        let projects = store.projects.compactMap { p in
            AppIndex.score(name: p.name.lowercased(), query: lower).map { (SearchHit(kind: "project", id: p.id, title: p.name), $0) }
        }
        let ranked = (apps + projects).enumerated()
            .sorted { $0.element.1 != $1.element.1 ? $0.element.1 > $1.element.1 : $0.offset < $1.offset }
        return ranked.prefix(8).map(\.element.0) + pageHits(lower) + inboxHits(kind: "", query: lower).prefix(4)
            + planerHits(kind: "", query: lower).prefix(4)
            + [SearchHit(kind: "web", id: query, title: "Im Web suchen: „\(query)“")]
    }

    /// Kurze deutsche Befehle, ohne auf ein Modell zu warten.
    func quick(_ text: String) async -> AskReply? {
        let raw = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !raw.isEmpty else { return nil }
        let folded = fold(raw)
        var reply = AskReply(engine: "rules")

        if wantsReload(folded) {
            _ = try? await run("reload", [:], into: &reply)
            return reply
        }
        if wantsUpdate(folded) {
            if let project = projectMentioned(in: folded) {
                _ = try? await run("update_project", ["name": project.name], into: &reply)
            } else {
                _ = try? await run("update_all", [:], into: &reply)
            }
            return reply
        }
        if let kind = kind(in: folded), wantsFilter(folded) || isBareKind(folded) {
            _ = try? await run("filter_inbox", ["kind": kind], into: &reply)
            return reply
        }
        if folded.contains("planer") || folded.contains("gedank") || folded.contains("erinner")
            || (folded.contains("offen") && (folded.contains("gedank") || folded.contains("was"))) {
            _ = try? await run("list_planer", [:], into: &reply)
            return reply
        }
        if wantsOpen(folded) || isBarePage(folded) {
            if folded.contains("projekt") && !folded.contains("neu") {
                _ = try? await run("open_page", ["page": "projekte"], into: &reply)
                return reply
            }
            if let page = page(in: folded) {
                _ = try? await run("open_page", ["page": page], into: &reply)
                return reply
            }
        }
        if folded.hasPrefix("starte ") || folded.hasPrefix("launch ") || folded.hasPrefix("öffne ") || folded.hasPrefix("oeffne ") {
            let name = raw.split(separator: " ", maxSplits: 1).last.map(String.init) ?? ""
            if let project = findProject(name) {
                if folded.hasPrefix("starte ") || folded.hasPrefix("launch ") {
                    _ = try? await run("launch_project", ["name": project.name], into: &reply)
                } else {
                    _ = try? await run("open_project", ["name": project.name], into: &reply)
                }
                return reply
            }
            if let app = index.search(name, limit: 1).first, wantsOpen(folded) || folded.hasPrefix("starte ") {
                _ = try? await run("open_app", ["name": app.name], into: &reply)
                return reply
            }
        }
        if folded.contains("todo"), let project = projectMentioned(in: folded) {
            _ = try? await run("list_todos", ["name": project.name], into: &reply)
            return reply
        }
        return nil
    }

    func refreshInbox() async {
        if let items = try? await Inbox.load() { inbox = items }
        else if inbox.isEmpty { inbox = Inbox.lastInbox() }
    }

    func refreshPlaner() async {
        if let items = try? await Inbox.loadPlaner() { planer = items }
        else if planer.isEmpty { planer = Inbox.lastPlaner() }
    }

    // MARK: - Suche nach Seiten und Eingang

    private func pageHits(_ lower: String) -> [SearchHit] {
        let items: [(String, String, [String])] = [
            ("projekte", "Projekte", ["projekte", "projekt"]),
            ("themen", "Aktuelle Themen", ["themen", "eingang", "inbox", "planer", "gedanken", "erinnern"]),
            ("filter:aufgabe", "Aufgaben", ["aufgaben", "aufgabe", "task"]),
            ("filter:idee", "Ideen", ["ideen", "idee"]),
            ("filter:termin", "Termine", ["termine", "termin"]),
            ("filter:notiz", "Notizen", ["notizen", "notiz"]),
            ("apps", "Apps", ["apps", "app"]),
            ("neu", "Neues Projekt", ["neues projekt"]),
            ("archiv", "Archiv", ["archiv"]),
        ]
        return items.compactMap { id, title, keys in
            keys.contains(where: { lower.contains($0) || $0.contains(lower) && lower.count >= 3 })
                ? SearchHit(kind: "page", id: id, title: title) : nil
        }
    }

    private func inboxHits(kind: String, query: String) -> [SearchHit] {
        inbox.filter { item in
            (kind.isEmpty || normalizeKind(item.kind) == kind)
                && (query.isEmpty || item.title.lowercased().contains(query) || item.from.lowercased().contains(query)
                    || item.category.lowercased().contains(query))
        }.map { SearchHit(kind: "inbox", id: $0.id, title: $0.category.isEmpty ? $0.title : "\($0.title) · \($0.category)") }
    }

    private func planerHits(kind: String, query: String) -> [SearchHit] {
        planer.filter { item in
            (kind.isEmpty || normalizeKind(item.kind) == kind)
                && (query.isEmpty || item.title.lowercased().contains(query) || item.from.lowercased().contains(query)
                    || item.category.lowercased().contains(query))
        }.map { SearchHit(kind: "planer", id: $0.id, title: $0.category.isEmpty ? $0.title : "\($0.title) · \($0.category)") }
    }

    /// Kurze Übersicht für Suche und MCP: offene Aufgaben und Gedanken zuerst.
    private func planerOverview(kind: String) -> String {
        let items = kind.isEmpty ? planer : planer.filter { normalizeKind($0.kind) == kind }
        if items.isEmpty { return "Noch nichts angenommen." }
        let groups: [(String, String)] = [
            ("aufgabe", "Offen"), ("idee", "Gedanken"), ("notiz", "Notizen"),
            ("termin", "Termine"), ("vorschlag", "Gemerkt"),
        ]
        return groups.compactMap { key, title in
            let rows = items.filter { normalizeKind($0.kind) == key }
            return rows.isEmpty ? nil : title + "\n" + rows.map { $0.category.isEmpty ? $0.title : "\($0.title) · \($0.category)" }.joined(separator: "\n")
        }.joined(separator: "\n\n")
    }

    // MARK: - Namen auflösen

    private func project(named name: String) throws -> Project {
        guard let project = findProject(name) else { throw ShellError("Projekt nicht gefunden") }
        return project
    }

    private func findProject(_ name: String) -> Project? {
        let q = name.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return nil }
        return store.projects.first { $0.id == q || $0.name.lowercased() == q }
            ?? store.projects.first { $0.name.lowercased().contains(q) }
    }

    private func projectMentioned(in folded: String) -> Project? {
        store.projects.first { folded.contains($0.name.lowercased()) }
    }

    private func app(named name: String) throws -> AppItem {
        let q = name.trimmingCharacters(in: .whitespaces)
        if let exact = index.apps.first(where: { $0.name.lowercased() == q.lowercased() }) { return exact }
        guard let hit = index.search(q, limit: 1).first else { throw ShellError("App nicht gefunden") }
        return hit
    }

    private func opener(_ value: String) -> Opener {
        switch value {
        case "vscode": return .editor(.vscode)
        case "grok": return .editor(.grokBuild)
        case "xcode": return .editor(.xcode)
        case "claude": return .claudeCode
        default: return .standard
        }
    }

    // MARK: - Sprache

    private func fold(_ text: String) -> String {
        text.lowercased()
            .replacingOccurrences(of: "ö", with: "oe")
            .replacingOccurrences(of: "ä", with: "ae")
            .replacingOccurrences(of: "ü", with: "ue")
            .replacingOccurrences(of: "ß", with: "ss")
    }

    private func wantsOpen(_ folded: String) -> Bool {
        ["oeffne", "offne", "zeig", "zeige", "open", "show", "geh zu", "gehe zu"].contains { folded.contains($0) }
    }

    private func wantsReload(_ folded: String) -> Bool {
        ["neu laden", "lade alles neu", "lade alle", "reload", "refresh", "neu einlesen", "infos neu"].contains { folded.contains($0) }
            || (folded.contains("lade") && folded.contains("neu"))
    }

    private func wantsUpdate(_ folded: String) -> Bool {
        ["aktualis", "alles aktuell", "update all", "auf den neuesten"].contains { folded.contains($0) }
    }

    private func wantsFilter(_ folded: String) -> Bool {
        wantsOpen(folded) || ["nur", "filter", "zeig", "zeige", "welche"].contains { folded.contains($0) }
    }

    private func isBarePage(_ folded: String) -> Bool {
        ["projekte", "planer", "eingang", "themen", "apps", "archiv", "neues projekt"].contains(folded)
    }

    private func isBareKind(_ folded: String) -> Bool {
        ["aufgaben", "aufgabe", "ideen", "idee", "termine", "termin", "notizen", "notiz"].contains(folded)
    }

    private func page(in folded: String) -> String? {
        if folded.contains("eingang") || folded.contains("inbox") || folded.contains("themen") { return "themen" }
        if folded.contains("planer") || folded.contains("gedank") { return "themen" }
        if folded.contains("archiv") { return "archiv" }
        if folded.contains("apps") { return "apps" }
        if folded.contains("neu") { return "neu" }
        if folded.contains("start") || folded.contains("uebersicht") || folded.contains("home") { return "uebersicht" }
        if folded.contains("projekt") { return "projekte" }
        return nil
    }

    private func kind(in folded: String) -> String? {
        if folded.contains("aufgab") || folded.contains("task") { return "aufgabe" }
        if folded.contains("idee") { return "idee" }
        if folded.contains("termin") { return "termin" }
        if folded.contains("notiz") { return "notiz" }
        if folded.contains("vorschlag") { return "vorschlag" }
        return nil
    }

    private func normalizePage(_ value: String) -> String {
        let folded = fold(value)
        if folded == "aufgaben" || folded == "eingang" || folded == "planer" { return "themen" }
        if folded == "projekte" || folded == "projekt" { return "projekte" }
        if folded == "home" || folded == "start" { return "uebersicht" }
        return Self.pages.contains(folded) ? folded : value
    }

    private func normalizeKind(_ value: String) -> String {
        kind(in: fold(value)) ?? (Self.kinds.contains(value) ? value : "")
    }

    private func pageTitle(_ page: String) -> String {
        ["uebersicht": "Theia", "themen": "Aktuelle Themen", "projekte": "Projekte", "planer": "Aktuelle Themen", "eingang": "Aktuelle Themen", "apps": "Apps", "neu": "Neues Projekt", "archiv": "Archiv"][page] ?? page
    }

    private func kindTitle(_ kind: String) -> String {
        ["aufgabe": "Aufgaben", "idee": "Ideen", "termin": "Termine", "notiz": "Notizen", "vorschlag": "Vorschläge von Claude"][kind] ?? kind
    }

    private func listed(_ hits: [SearchHit], fallback: String) -> String {
        hits.isEmpty ? fallback : hits.map(\.title).joined(separator: "\n")
    }

    private func string(_ value: Any?) -> String {
        if let text = value as? String { return text }
        if let number = value as? NSNumber { return number.stringValue }
        return ""
    }

    private static func tool(_ name: String, _ description: String, _ properties: [String: Any], _ required: [String]) -> [String: Any] {
        [
            "type": "function",
            "function": [
                "name": name,
                "description": description,
                "parameters": [
                    "type": "object",
                    "properties": properties,
                    "required": required,
                ],
            ],
        ]
    }
}
