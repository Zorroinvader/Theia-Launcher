import AppKit

/// Ein GitHub-Repo, mit Pfad, falls es schon auf dem Mac liegt.
struct Project: Hashable, Identifiable {
    let fullName: String        // "owner/name"
    let language: String?
    let pushedAt: Date?
    let isPrivate: Bool
    var localURL: URL?
    /// Letzte Commits auf GitHub, neueste zuerst
    var commits: [Commit] = []

    var id: String { fullName.lowercased() }
    var name: String { fullName.split(separator: "/").last.map(String.init) ?? fullName }
    var owner: String { fullName.split(separator: "/").first.map(String.init) ?? "" }
    var webURL: URL? { URL(string: "https://github.com/" + fullName) }
}

enum Editor: String {
    case vscode = "com.microsoft.VSCode"
    case xcode = "com.apple.dt.Xcode"
    /// Grok Build trägt noch die Bundle-ID von Cursor.
    case grokBuild = "com.todesktop.230313mzl4w4u92"

    var title: String {
        switch self {
        case .vscode: "VS Code"
        case .xcode: "Xcode"
        case .grokBuild: "Grok Build"
        }
    }

    var appURL: URL? {
        if self == .grokBuild {
            let home = FileManager.default.homeDirectoryForCurrentUser
            for path in ["/Applications/Grok Build.app", home.appendingPathComponent("Applications/Grok Build.app").path] {
                if FileManager.default.fileExists(atPath: path) { return URL(fileURLWithPath: path) }
            }
        }
        return NSWorkspace.shared.urlForApplication(withBundleIdentifier: rawValue)
    }
}

/// Womit ein Projekt geöffnet wird. `.standard`: Xcode bei einem Xcode-Projekt, sonst VS Code.
enum Opener {
    case standard
    case editor(Editor)
    case claudeCode
}

/// Holt die GitHub-Repos über die CLI (`gh`): eigene, Collaborator und Organisationen. Klont bei Bedarf und öffnet sie im Editor.
/// Warum `gh`: Die Anmeldung liegt dort schon sicher im Schlüsselbund, Theia braucht kein eigenes Token.
@MainActor
final class ProjectStore: ObservableObject {
    @Published private(set) var projects: [Project] = []
    /// Projekte, die gerade geklont oder aktualisiert werden
    @Published private(set) var cloning: Set<String> = []
    /// Abgleich lokaler Klone mit dem Server, wird erst beim Auswählen eines Projekts gefüllt
    @Published private(set) var sync: [String: SyncState] = [:]
    @Published private(set) var isLoading = false
    @Published var message: String?

    /// Ablage nach dem Schema ~/Projects/repos/<owner>/<repo>
    nonisolated static let root = FileManager.default.homeDirectoryForCurrentUser
        .appendingPathComponent("Projects/repos", isDirectory: true)

    private static let openedKey = "projectLastOpened"
    private var remote: [RemoteRepo] = []
    private var lastFetch = Date.distantPast
    private var lastSync: [String: Date] = [:]
    private var checks: [String: Task<Void, Never>] = [:]

    // MARK: - Laden

    /// Alles in einer Abfrage, weil `gh repo list` keine Commits kennt. `gh --paginate` blättert über `$endCursor` weiter.
    /// Neben den eigenen Repos kommen Collaborator- und Organisations-Repos mit, damit sie unter „andere“ stehen, solange sie fehlen.
    private static let query = """
        query($endCursor: String) { viewer { repositories(first: 100, after: $endCursor, \
        ownerAffiliations: [OWNER, COLLABORATOR, ORGANIZATION_MEMBER], \
        isArchived: false, orderBy: {field: PUSHED_AT, direction: DESC}) { pageInfo { hasNextPage endCursor } nodes { \
        nameWithOwner isPrivate pushedAt primaryLanguage { name } defaultBranchRef { target { ... on Commit { \
        history(first: 15) { nodes { sha: oid text: messageHeadline date: committedDate } } } } } } } } }
        """

    /// Zeigt sofort den letzten Stand und fragt GitHub höchstens einmal pro Minute im Hintergrund.
    func refresh(force: Bool = false) {
        Task { await refreshNow(force: force) }
    }

    /// Wie `refresh`, wartet aber bis GitHub und die lokalen Klone eingelesen sind.
    func refreshNow(force: Bool = false) async {
        if isLoading {
            while isLoading { await Task.yield() }
            if !force { return }
        }
        isLoading = true
        defer { isLoading = false }
        if remote.isEmpty { remote = await Task.detached { RepoCache.load() }.value }
        await rebuild()

        guard force || Date().timeIntervalSince(lastFetch) > 60 else { return }
        do {
            let lines = try await Shell.gh(["api", "graphql", "--paginate", "-f", "query=" + Self.query,
                                            "--jq", ".data.viewer.repositories.nodes[]"])
            // `gh --jq` liefert ein JSON-Objekt pro Zeile, gespeichert wird eine normale Liste.
            let json = Data("[".utf8) + Data(lines.split(separator: UInt8(ascii: "\n")).joined(separator: Data(",".utf8)))
                + Data("]".utf8)
            remote = try RepoCache.decode(json)
            lastFetch = Date()
            message = nil
            RepoCache.save(json)
            await rebuild()
        } catch {
            message = "GitHub nicht erreichbar: \(error.localizedDescription)"
        }
    }

    /// Holt fehlende Commits per Fast-Forward. Abweichende Stände bleiben unangetastet.
    func updateAll() async -> (updated: Int, skipped: Int) {
        var updated = 0, skipped = 0
        for project in projects where project.localURL != nil {
            await checkSync(project)
            guard case .known(let status) = sync[project.id] else { skipped += 1; continue }
            guard status.behind > 0 else { continue }
            guard status.canUpdate, let folder = project.localURL else { skipped += 1; continue }
            do {
                try await update(project, in: folder)
                updated += 1
            } catch {
                skipped += 1
            }
        }
        return (updated, skipped)
    }

    /// Führt GitHub-Liste und lokale Klone zusammen, zuletzt benutzte zuerst.
    private func rebuild() async {
        let local = await Task.detached { LocalRepos.scan(root: Self.root) }.value
        var byID: [String: Project] = [:]
        for repo in remote {
            let p = Project(fullName: repo.nameWithOwner, language: repo.primaryLanguage?.name,
                            pushedAt: repo.pushedAt, isPrivate: repo.isPrivate,
                            localURL: local[repo.nameWithOwner.lowercased()]?.url,
                            commits: repo.defaultBranchRef?.target?.history?.nodes ?? [])
            byID[p.id] = p
        }
        // Lokale Klone, die nicht in der eigenen GitHub-Liste stehen
        for (id, clone) in local where byID[id] == nil {
            byID[id] = Project(fullName: clone.fullName, language: nil, pushedAt: clone.modified,
                               isPrivate: false, localURL: clone.url)
        }

        let opened = UserDefaults.standard.dictionary(forKey: Self.openedKey) as? [String: Date] ?? [:]
        func lastUsed(_ p: Project) -> Date {
            max(opened[p.id] ?? .distantPast, p.pushedAt ?? .distantPast)
        }
        let sorted = byID.values.sorted {
            let (a, b) = (lastUsed($0), lastUsed($1))
            return a != b ? a > b : $0.id < $1.id
        }
        if sorted != projects { projects = sorted }
    }

    // MARK: - Abgleich mit dem Server

    /// Prüft, ob es auf dem Server neuere Commits gibt. Den Server fragt es höchstens einmal pro Minute und Projekt.
    /// Läuft für das Projekt schon eine Prüfung (Übersicht und Projektseite fragen beide), wird auf diese gewartet:
    /// Zwei gleichzeitige `git fetch` im selben Ordner sperren sich gegenseitig aus.
    /// `force` umgeht die Minute, wenn Juan die Infos selbst neu anfragt.
    func checkSync(_ project: Project, force: Bool = false) async {
        if let running = checks[project.id] { return await running.value }
        guard let folder = project.localURL, !cloning.contains(project.id) else { return }
        let check = Task {
            if sync[project.id] == nil || sync[project.id] == .unknown { sync[project.id] = .checking }
            do {
                if force || Date().timeIntervalSince(lastSync[project.id] ?? .distantPast) > 60 {
                    try await GitRepo.fetch(folder)
                    lastSync[project.id] = Date()
                }
                sync[project.id] = try await GitRepo.status(folder).map { .known($0) } ?? .unknown
            } catch {
                sync[project.id] = .unknown
            }
            checks[project.id] = nil
        }
        checks[project.id] = check
        await check.value
    }

    /// Prüft alle lokalen Klone nacheinander, damit die Übersicht veraltete Projekte kennzeichnen kann.
    func checkAll(force: Bool = false) async {
        for project in projects where project.localURL != nil { await checkSync(project, force: force) }
    }

    // MARK: - Anlegen

    /// Legt ein eigenes GitHub-Repo an und klont es nach ~/Projects/repos/<owner>/<name>.
    func create(_ raw: String, isPrivate: Bool) async throws -> String {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard name.range(of: "^[A-Za-z0-9._-]+$", options: .regularExpression) != nil else {
            throw ShellError("Name darf nur Buchstaben, Zahlen, Punkt, Strich und Unterstrich enthalten")
        }
        let login = String(decoding: try await Shell.gh(["api", "user", "--jq", ".login"]), as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !login.isEmpty else { throw ShellError("GitHub-Benutzer unbekannt") }
        _ = try await Shell.gh(["repo", "create", name, isPrivate ? "--private" : "--public"])
        let ownerDir = Self.root.appendingPathComponent(login, isDirectory: true)
        let target = ownerDir.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: ownerDir, withIntermediateDirectories: true)
        _ = try await Shell.gh(["repo", "clone", "\(login)/\(name)", target.path])
        lastFetch = .distantPast
        await rebuild()
        refresh(force: true)
        return "\(login)/\(name)".lowercased()
    }

    // MARK: - Öffnen

    /// Holt fehlende Commits eines lokalen Klons, ohne das Projekt zu starten.
    func updateLocal(_ project: Project) async throws {
        guard let folder = project.localURL else { throw ShellError("Noch nicht auf dem Mac") }
        try await update(project, in: folder)
    }

    /// Öffnet das Projekt und klont es vorher, falls es noch nicht auf dem Mac liegt.
    func open(_ project: Project, with opener: Opener = .standard, updating: Bool = false) async throws {
        guard !cloning.contains(project.id) else { throw ShellError("\(project.name) wird gerade geladen") }
        let folder = try await localFolder(for: project)
        if updating { try await update(project, in: folder) }
        try await launch(folder, with: opener)
        var opened = UserDefaults.standard.dictionary(forKey: Self.openedKey) ?? [:]
        opened[project.id] = Date()
        UserDefaults.standard.set(opened, forKey: Self.openedKey)
        await rebuild()
    }

    private func update(_ project: Project, in folder: URL) async throws {
        await checks[project.id]?.value      // nicht gleichzeitig mit einer laufenden Prüfung
        cloning.insert(project.id)
        defer { cloning.remove(project.id) }
        try await GitRepo.update(folder)
        if let status = try await GitRepo.status(folder) { sync[project.id] = .known(status) }
    }

    private func localFolder(for project: Project) async throws -> URL {
        if let url = project.localURL, FileManager.default.fileExists(atPath: url.path) { return url }

        cloning.insert(project.id)
        defer { cloning.remove(project.id) }
        let ownerDir = Self.root.appendingPathComponent(project.owner, isDirectory: true)
        let target = ownerDir.appendingPathComponent(project.name, isDirectory: true)
        try FileManager.default.createDirectory(at: ownerDir, withIntermediateDirectories: true)
        _ = try await Shell.gh(["repo", "clone", project.fullName, target.path])
        return target
    }

    /// Xcode nur, wenn es installiert ist und der Ordner ein Xcode-Projekt enthält.
    static func standardEditor(for folder: URL) -> Editor {
        Editor.xcode.appURL != nil && LocalRepos.xcodeFile(in: folder) != nil ? .xcode : .vscode
    }

    private func launch(_ folder: URL, with opener: Opener) async throws {
        let chosen: Editor
        switch opener {
        case .standard: chosen = Self.standardEditor(for: folder)
        case .editor(let editor): chosen = editor
        case .claudeCode: return try await launchClaudeCode(in: folder)
        }
        let xcodeFile = LocalRepos.xcodeFile(in: folder)
        guard let app = chosen.appURL else { throw ShellError("\(chosen.title) ist nicht installiert") }
        let target = chosen == .xcode ? (xcodeFile ?? folder) : folder
        _ = try await NSWorkspace.shared.open([target], withApplicationAt: app,
                                              configuration: NSWorkspace.OpenConfiguration())
    }

    /// Öffnet ein Ghostty-Fenster im Projektordner und startet dort `claude`.
    private func launchClaudeCode(in folder: URL) async throws {
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.mitchellh.ghostty") else {
            throw ShellError("Ghostty ist nicht installiert")
        }
        let configuration = NSWorkspace.OpenConfiguration()
        // Argumente kommen nur bei einer neuen Instanz an.
        configuration.createsNewApplicationInstance = true
        // Login-Shell, damit `claude` über den PATH aus der eigenen zsh-Konfiguration gefunden wird.
        configuration.arguments = ["--working-directory=" + folder.path, "-e", "/bin/zsh", "-lic", "claude"]
        _ = try await NSWorkspace.shared.openApplication(at: app, configuration: configuration)
    }
}

// MARK: - GitHub-Daten

struct RemoteRepo: Decodable {
    struct Language: Decodable { let name: String }
    let nameWithOwner: String
    let primaryLanguage: Language?
    let pushedAt: Date?
    let isPrivate: Bool
    let defaultBranchRef: Branch?       // fehlt bei leeren Repos

    struct Branch: Decodable { let target: Target? }
    struct Target: Decodable { let history: History? }
    struct History: Decodable { let nodes: [Commit] }
}

/// Letzte GitHub-Antwort auf der Platte, damit die Kacheln sofort und auch offline da sind.
enum RepoCache {
    private static let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
    private static let file = support.appendingPathComponent("Theia/repos.json")
    private static let legacy = support.appendingPathComponent("Launcher/repos.json")

    static func decode(_ data: Data) throws -> [RemoteRepo] {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([RemoteRepo].self, from: data)
    }

    static func load() -> [RemoteRepo] {
        migrateLegacyCache()
        return (try? Data(contentsOf: file)).flatMap { try? decode($0) } ?? []
    }

    /// Nimmt den alten Launcher-Cache mit, damit die Projektliste nach der Umbenennung nicht leer startet.
    private static func migrateLegacyCache() {
        let fm = FileManager.default
        guard !fm.fileExists(atPath: file.path), fm.fileExists(atPath: legacy.path) else { return }
        try? fm.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? fm.copyItem(at: legacy, to: file)
    }

    static func save(_ data: Data) {
        try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: file, options: .atomic)
    }
}

// MARK: - Lokale Klone

enum LocalRepos {
    struct Clone {
        let fullName: String
        let url: URL
        let modified: Date?
    }

    /// Ordnet Klone über ihre `origin`-Adresse zu, denn der Ordnername kann vom Repo abweichen.
    static func scan(root: URL) -> [String: Clone] {
        var result: [String: Clone] = [:]
        for owner in folders(in: root) {
            for repo in folders(in: owner) {
                let config = repo.appendingPathComponent(".git/config")
                guard let text = try? String(contentsOf: config, encoding: .utf8),
                      let name = originName(gitConfig: text) else { continue }
                let modified = try? repo.appendingPathComponent(".git")
                    .resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
                result[name.lowercased()] = Clone(fullName: name, url: repo, modified: modified)
            }
        }
        return result
    }

    /// Liest "owner/name" aus der origin-Adresse (https oder ssh), nur für github.com.
    static func originName(gitConfig: String) -> String? {
        var inOrigin = false
        for raw in gitConfig.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespaces)
            if line.hasPrefix("[") { inOrigin = line == "[remote \"origin\"]"; continue }
            guard inOrigin, line.hasPrefix("url"), let host = line.range(of: "github.com") else { continue }
            var path = line[host.upperBound...].trimmingCharacters(in: CharacterSet(charactersIn: ":/ "))
            if path.hasSuffix(".git") { path.removeLast(4) }
            return path.split(separator: "/").count == 2 ? path : nil
        }
        return nil
    }

    /// Workspace vor Projekt, weil nur der Workspace auch die Abhängigkeiten enthält.
    static func xcodeFile(in folder: URL) -> URL? {
        let items = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return items.first { $0.pathExtension == "xcworkspace" } ?? items.first { $0.pathExtension == "xcodeproj" }
    }

    private static func folders(in url: URL) -> [URL] {
        let items = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: [.isDirectoryKey], options: .skipsHiddenFiles)) ?? []
        return items.filter { (try? $0.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true }
    }
}
