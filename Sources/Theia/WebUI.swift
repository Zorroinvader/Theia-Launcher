import AppKit
import Combine
import WebKit

/// Zeigt die Oberfläche (shadcn/ui, Quellcode in `ui/`) und verbindet sie mit Projekten, Git und Programmen.
///
/// JavaScript ruft Swift über `window.webkit.messageHandlers.theia.postMessage({method, …})` und bekommt eine Antwort.
/// Swift schickt den aktuellen Stand über `window.theiaReceive(json)` und meldet `window.theiaShown()` / `theiaHidden()`.
@MainActor
final class WebUI: NSObject, WKScriptMessageHandlerWithReply, WKNavigationDelegate {
    let view: WKWebView
    var onDone: () -> Void = {}

    private let store: ProjectStore
    private let index: AppIndex
    private var tools: TheiaTools!
    private var agent: TheiaAgent!
    private var mcp: TheiaMCP!
    private let page: URL
    private var observer: AnyCancellable?
    private var icons: [String: String] = [:]
    private var decided: [String: InboxItem] = [:]  // Für Rückgängig, der Eingang zeigt nur Offenes
    private var pageReady = false

    init(store: ProjectStore, index: AppIndex) {
        self.store = store
        self.index = index
        page = Self.pageURL
        let configuration = WKWebViewConfiguration()
        view = WKWebView(frame: NSRect(origin: .zero, size: TheiaPanel.size), configuration: configuration)
        super.init()
        tools = TheiaTools(store: store, index: index, icon: { [weak self] path in self?.icon(path) })
        agent = TheiaAgent(tools: tools)
        tools.onLaunch = { [weak self] in self?.onDone() }
        tools.onAction = { [weak self] reply in self?.pushAction(reply) }
        mcp = TheiaMCP(tools: tools)
        mcp.widgetFeed = { [weak self] in await self?.widgetFeed() ?? [:] }
        mcp.start()
        configuration.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: "theia")
        view.navigationDelegate = self
        view.underPageBackgroundColor = .clear
        // WKWebView sonst deckend: ohne das bleibt der schwarze Grund undurchsichtig.
        view.setValue(false, forKey: "drawsBackground")
        // Die WebView schneidet sonst nicht mit der runden Fensterkante, oben bleiben eckige Reste.
        view.wantsLayer = true
        view.layer?.cornerRadius = 14
        view.layer?.cornerCurve = .continuous
        view.layer?.masksToBounds = true
        // `objectWillChange` kommt vor der Änderung, deshalb erst im nächsten Durchlauf und gebündelt senden.
        observer = store.objectWillChange
            .debounce(for: .milliseconds(20), scheduler: RunLoop.main)
            .sink { [weak self] _ in self?.pushState() }
        load()
    }

    /// In der App liegt die Seite in den Ressourcen, bei `swift run` im Build-Ordner der Oberfläche.
    private static var pageURL: URL {
        Bundle.main.url(forResource: "index", withExtension: "html")
            ?? URL(fileURLWithPath: #filePath).deletingLastPathComponent()
                .appendingPathComponent("../../ui/dist/index.html").standardizedFileURL
    }

    private func load() {
        pageReady = false
        if FileManager.default.fileExists(atPath: page.path) {
            view.loadFileURL(page, allowingReadAccessTo: page)
        } else {
            view.loadHTMLString("<body style='background:#111;color:#eee;font:16px system-ui;padding:40px'>"
                + "Die Oberfläche fehlt. Bitte im Ordner <code>ui</code> einmal <code>pnpm build</code> ausführen.", baseURL: nil)
        }
    }

    // MARK: - Swift → Oberfläche

    func didShow() {
        run("window.theiaShown?.()")
        agent.warm()
        // checkAll braucht die Projektliste. refresh() läuft parallel und wäre sonst noch leer.
        Task {
            await store.refreshNow()
            await store.checkAll()
        }
        Task { await tools.refreshInbox() }
        Task { await tools.refreshPlaner() }
    }

    func didHide() { run("window.theiaHidden?.()") }

    /// Öffnet in der Oberfläche eine Seite, etwa wenn im Widget ein Projekt angeklickt wird.
    func open(_ route: String) {
        var reply = AskReply()
        reply.navigate = route
        pushAction(reply)
    }

    private func run(_ script: String) {
        guard pageReady else { return }
        view.evaluateJavaScript(script + "; null")
    }

    private func pushState() {
        guard pageReady else { return }
        view.callAsyncJavaScript("window.theiaReceive(state)", arguments: ["state": stateJSON()],
                                 in: nil, in: .page, completionHandler: nil)
    }

    /// MCP-Aufrufe sollen dieselbe Wirkung haben wie ein Befehl in der Suche.
    private func pushAction(_ reply: AskReply) {
        guard pageReady else { return }
        view.callAsyncJavaScript("window.theiaRemote?.(action)", arguments: ["action": Self.json(reply)],
                                 in: nil, in: .page, completionHandler: nil)
    }

    private struct State: Encodable {
        struct Item: Encodable {
            let id, name, lang, sync: String
            let date: Date?
            let busy: Bool
            let privat: Bool
            let commits: [Commit]
        }
        let projects: [Item]
        let loading: Bool
        let message: String?
    }

    private func stateJSON() -> String {
        let items = store.projects.map { p in
            State.Item(id: p.id, name: p.name, lang: p.language ?? "", sync: syncName(p), date: p.pushedAt,
                       busy: store.cloning.contains(p.id), privat: p.isPrivate, commits: p.commits)
        }
        return Self.json(State(projects: items, loading: store.isLoading, message: store.message))
    }

    private func syncName(_ project: Project) -> String {
        guard project.localURL != nil else { return "remote" }
        switch store.sync[project.id] {
        case nil, .checking: return "checking"
        case .unknown: return "unknown"
        case .known(let status):
            if status.behind == 0 { return "current" }
            return status.canUpdate ? "outdated" : "diverged"
        }
    }

    private static func json(_ value: some Encodable) -> String {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        return (try? encoder.encode(value)).map { String(decoding: $0, as: UTF8.self) } ?? "null"
    }

    // MARK: - Widget

    /// Letztes Projekt, Projekte, nächster Termin und offene Punkte für das Widget. Ohne Gaia bleibt der letzte Stand.
    private func widgetFeed() async -> [String: Any] {
        let iso = ISO8601DateFormatter()
        var gaia = "live"
        if let items = try? await Inbox.load() { tools.inbox = items }
        else {
            gaia = "error"
            if tools.inbox.isEmpty { tools.inbox = Inbox.lastInbox() }
        }
        if let items = try? await Inbox.loadPlaner() { tools.planer = items }
        else {
            if gaia == "live" { gaia = "error" }
            if tools.planer.isEmpty { tools.planer = Inbox.lastPlaner() }
        }
        // Offen sind angenommene Aufgaben und Notizen, wie auf dem iPhone. Der leere Eingang allein wäre „Nichts offen“.
        let open = Self.soonOpen(tools.planer)
        var feed: [String: Any] = [
            "gaia": gaia,
            "count": open.count,
            "points": open.prefix(8).map { item -> [String: Any] in
                ["id": item.id, "title": item.title, "kind": item.kind, "vorhaben": item.category,
                 "start": item.start, "route": "planer-\(item.id)"]
            },
            "themes": Self.themes(inbox: tools.inbox, planer: tools.planer),
        ]
        if let appointment = Self.nextAppointment(tools.planer) {
            feed["appointment"] = [
                "id": appointment.id, "title": appointment.title,
                "start": appointment.start, "end": appointment.end,
                "route": "planer-\(appointment.id)",
            ]
        }
        // Lage zeigt die lokalen Projekte. Das große Widget nimmt dieselben Zeilen, zuletzt benutzte zuerst.
        let local = store.projects.filter { $0.localURL != nil }
        let rows = Array((local.isEmpty ? store.projects : local).prefix(3))
        feed["projects"] = rows.map { Self.projectEntry($0, iso: iso, sync: syncName($0)) }
        if let project = store.projects.first(where: { $0.localURL != nil }) ?? store.projects.first {
            feed["project"] = Self.projectEntry(project, iso: iso, sync: syncName(project))
        }
        return feed
    }

    /// Eine Projektzeile fürs Widget, mit denselben Feldern wie die Theia-Liste.
    private static func projectEntry(_ project: Project, iso: ISO8601DateFormatter, sync: String) -> [String: Any] {
        var entry: [String: Any] = [
            "id": project.id, "name": project.name,
            "lang": project.language ?? "", "sync": sync,
        ]
        if let commit = project.commits.first {
            entry["commit"] = commit.text
            entry["date"] = iso.string(from: commit.date)
        }
        return entry
    }

    /// Frühester Termin, der noch läuft oder noch kommt. Ohne Datum bleibt die Gaia-Reihenfolge.
    private static func nextAppointment(_ items: [InboxItem], now: Date = .now) -> InboxItem? {
        let dates = items.filter { $0.kind == "termin" || $0.kind == "kalender" }
        let start = Calendar.current.startOfDay(for: now)
        let upcoming = dates.filter { item in
            guard let last = day(item.end.isEmpty ? item.start : item.end) ?? day(item.start) else { return false }
            return last >= start
        }.sorted { (day($0.start) ?? .distantFuture) < (day($1.start) ?? .distantFuture) }
        return upcoming.first ?? dates.first
    }

    /// Offene Aufgaben und Notizen, zeitnahe zuerst. Termine stehen im Kalender, nicht hier.
    private static func soonOpen(_ items: [InboxItem], now: Date = .now) -> [InboxItem] {
        items.filter { $0.kind == "aufgabe" || $0.kind == "notiz" }
            .sorted { rank($0, now: now) < rank($1, now: now) }
    }

    /// 0 bald fällig, 1 ohne Datum, 2 später. Gleichstand behält die Gaia-Reihenfolge.
    private static func rank(_ item: InboxItem, now: Date) -> (Int, String) {
        let horizon = Calendar.current.date(byAdding: .day, value: 45, to: Calendar.current.startOfDay(for: now)) ?? now
        if let day = day(item.start) ?? day(item.end) {
            return (day <= horizon ? 0 : 2, item.start.isEmpty ? item.end : item.start)
        }
        let title = item.title.localizedLowercase
        let later = title.contains("2027") || title.contains("frühjahr") || title.contains("fruehjahr")
        return (later ? 2 : 1, "")
    }

    private static func day(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// Oberkategorien, angenommene Punkte zuerst.
    private static func themes(inbox: [InboxItem], planer: [InboxItem]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for item in planer + inbox {
            let name = item.category.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            names.append(name)
        }
        return names
    }

    // MARK: - Oberfläche → Swift

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, let body = message.body as? [String: Any],
              let method = body["method"] as? String else { return replyHandler(nil, "Ungültige Anfrage") }
        let value = body["value"] as? String ?? ""
        Task {
            do { replyHandler(try await handle(method, value, body), nil) }
            catch { replyHandler(nil, error.localizedDescription) }
        }
    }

    /// `value` ist je nach Methode eine Projekt-ID, ein App-Pfad oder ein Suchtext. IDs und Pfade gelten nur,
    /// wenn Theia sie selbst kennt, die Seite kann also nichts Beliebiges starten.
    private func handle(_ method: String, _ value: String, _ body: [String: Any]) async throws -> Any? {
        switch method {
        case "ready":
            pageReady = true
            return stateJSON()
        case "search":
            await tools.refreshInbox()
            await tools.refreshPlaner()
            return Self.json(tools.hits(for: value))
        case "ask":
            return Self.json(try await agent.ask(value))
        case "quip":
            return await agent.quip(value)
        case "tools":
            return Self.json(TheiaTools.schemas().compactMap { ($0["function"] as? [String: Any])?["name"] as? String })
        case "apps":
            return Self.json(index.apps.sorted { $0.lowerName < $1.lowerName }.prefix(40).map {
                SearchHit(kind: "app", id: $0.url.path, title: $0.name, icon: icon($0.url.path))
            })
        case "create":
            return try await store.create(value, isPrivate: body["private"] as? Bool ?? true)
        case "history":
            let project = try project(value)
            guard let folder = project.localURL else { return nil }
            return Self.json(try await GitRepo.history(folder))
        case "about":
            return Self.json(await RepoNotes.load(for: try project(value)))
        case "check":
            await store.checkSync(try project(value))
        case "launch":
            let openers: [String: Opener] = ["standard": .standard, "vscode": .editor(.vscode), "grok": .editor(.grokBuild), "xcode": .editor(.xcode), "claude": .claudeCode]
            guard let opener = openers[body["opener"] as? String ?? "standard"] else { throw ShellError("Unbekannte Startoption") }
            try await store.open(try project(value), with: opener, updating: body["update"] as? Bool ?? false)
            onDone()
        case "finder":
            guard let folder = try project(value).localURL else { throw ShellError("Noch nicht auf dem Mac") }
            NSWorkspace.shared.activateFileViewerSelecting([folder])
            onDone()
        case "github":
            if let url = try project(value).webURL { NSWorkspace.shared.open(url) }
            onDone()
        case "app":
            guard let app = index.apps.first(where: { $0.url.path == value }) else { throw ShellError("App nicht gefunden") }
            onDone()
            _ = try await NSWorkspace.shared.openApplication(at: app.url, configuration: NSWorkspace.OpenConfiguration())
        case "web":
            var components = URLComponents(string: "https://www.google.com/search")!
            components.queryItems = [URLQueryItem(name: "q", value: value)]
            if let url = components.url { NSWorkspace.shared.open(url) }
            onDone()
        case "repos":
            // GitHub-Liste und lokaler Abgleich, ohne Fast-Forward. Update bleibt ein eigener Schritt.
            await store.refreshNow(force: true)
            await store.checkAll(force: true)
        case "inbox":
            let items = try await Inbox.load()
            tools.inbox = items
            return Self.json(items)
        case "inboxCache":
            return Self.json(Inbox.lastInbox())
        case "planer":
            let items = try await Inbox.loadPlaner()
            tools.planer = items
            return Self.json(items)
        case "planerCache":
            return Self.json(Inbox.lastPlaner())
        case "decide":
            let items = try await Inbox.load()
            let accepted = try await Inbox.loadPlaner()
            guard let item = items.first(where: { $0.id == value })
                    ?? accepted.first(where: { $0.id == value })
                    ?? decided[value] else {
                throw ShellError("Vorschlag nicht gefunden")
            }
            let state = body["state"] as? String ?? ""
            try await Inbox.decide(item, state: state)
            if state == "open" { decided[value] = nil } else { decided[value] = item }
            await tools.refreshInbox()
            await tools.refreshPlaner()
        case "hide":
            onDone()
        default:
            throw ShellError("Unbekannte Anfrage: \(method)")
        }
        return nil
    }

    private func project(_ id: String) throws -> Project {
        guard let project = store.projects.first(where: { $0.id == id }) else { throw ShellError("Projekt nicht gefunden") }
        return project
    }

    /// App-Symbol als kleine PNG-Data-URL, gemerkt, weil das Umwandeln bei jedem Tastendruck zu langsam wäre.
    private func icon(_ path: String) -> String? {
        if let known = icons[path] { return known }
        let side = 48
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8,
                                            samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: bitmap)
        NSWorkspace.shared.icon(forFile: path).draw(in: NSRect(x: 0, y: 0, width: side, height: side))
        NSGraphicsContext.restoreGraphicsState()
        guard let png = bitmap.representation(using: .png, properties: [:]) else { return nil }
        let url = "data:image/png;base64," + png.base64EncodedString()
        icons[path] = url
        return url
    }

    // MARK: - Navigation

    /// Nur die eigene Seite darf im Fenster laufen.
    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        let url = action.request.url
        let own = url?.isFileURL == true && url?.standardizedFileURL.path == page.path
        decisionHandler(own || url?.absoluteString == "about:blank" ? .allow : .cancel)
    }

    /// macOS beendet den Seitenprozess bei Speichermangel, dann einfach neu laden.
    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { load() }
}
