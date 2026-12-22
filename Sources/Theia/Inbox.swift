import EventKit
import Foundation

/// Ein Vorschlag aus einem Claude-Chat, den die lokale KI in Gaia gemacht hat.
struct InboxItem: Codable {
    let id, from, title, action, kind: String
    let start, end, text, chat_id: String
    let vorhaben: String?

    var category: String { vorhaben ?? "" }
}

/// Holt Eingang und Planer von Gaia. Angenommene Termine schreibt Theia in den Kalender.
enum Inbox {
    private struct Config: Decodable {
        let url: String
        let token: String
    }

    private struct List: Decodable { let items: [InboxItem] }
    private struct Decision: Encodable { let key, state: String }

    /// Offene Vorschläge. Nach jedem Erfolg liegt der Stand auf der Platte.
    static func load() async throws -> [InboxItem] {
        let items = try await call("GET", "/inbox", body: nil, as: List.self).items
        InboxCache.saveInbox(items)
        return items
    }

    /// Angenommene Vorschläge für den Planer. Nach jedem Erfolg liegt der Stand auf der Platte.
    static func loadPlaner() async throws -> [InboxItem] {
        let items = try await call("GET", "/planer", body: nil, as: List.self).items
        InboxCache.savePlaner(items)
        return items
    }

    /// Letzter gespeicherter Eingang, falls Gaia gerade nicht antwortet.
    static func lastInbox() -> [InboxItem] { InboxCache.inbox }

    /// Letzter gespeicherter Planer, falls Gaia gerade nicht antwortet.
    static func lastPlaner() -> [InboxItem] { InboxCache.planer }

    /// Annehmen, ablehnen, abhaken oder rückgängig. Ablehnen speichert den Punkt als Wissen. Kalender erst nach dem Schreiben, sonst bleibt der Vorschlag offen.
    static func decide(_ item: InboxItem, state: String) async throws {
        _ = try await call("POST", "/inbox", body: Decision(key: item.id, state: state), as: Answer.self)
        if state == "accepted", item.kind == "termin" || item.kind == "kalender" {
            try await CalendarStore.add(item)
        }
    }

    private struct Answer: Decodable { let state: String }

    private static func config() throws -> Config {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".iris/sync/config.json")
        guard let data = try? Data(contentsOf: path) else { throw ShellError("IRIS ist auf diesem Mac nicht verbunden") }
        return try JSONDecoder().decode(Config.self, from: data)
    }

    private static func call<T: Decodable>(_ method: String, _ path: String, body: (any Encodable)?, as: T.Type) async throws -> T {
        let config = try config()
        guard let url = URL(string: config.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + path) else {
            throw ShellError("Ungültige IRIS-Adresse")
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = method
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONEncoder().encode(body)
        }
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw ShellError("Gaia antwortet nicht (\(code))") }
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Letzter Gaia-Stand auf der Platte, damit Widget und Theia ihn auch ohne PC zeigen.
enum InboxCache {
    private static let folder = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Theia")
    private static let inboxFile = folder.appendingPathComponent("inbox.json")
    private static let planerFile = folder.appendingPathComponent("planer.json")

    static var inbox: [InboxItem] { load(inboxFile) }
    static var planer: [InboxItem] { load(planerFile) }

    static func saveInbox(_ items: [InboxItem]) { save(items, to: inboxFile) }
    static func savePlaner(_ items: [InboxItem]) { save(items, to: planerFile) }

    private static func load(_ file: URL) -> [InboxItem] {
        (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode([InboxItem].self, from: $0) } ?? []
    }

    private static func save(_ items: [InboxItem], to file: URL) {
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try? JSONEncoder().encode(items).write(to: file, options: .atomic)
    }
}

/// Schreibt einen ganztägigen Termin in den Standardkalender.
enum CalendarStore {
    static func add(_ item: InboxItem) async throws {
        let store = EKEventStore()
        let allowed = try await store.requestFullAccessToEvents()
        guard allowed else { throw ShellError("Kalenderzugriff fehlt") }
        guard let start = day(item.start) else { throw ShellError("Dem Termin fehlt das Datum") }
        let event = EKEvent(eventStore: store)
        event.title = item.title
        event.notes = item.text
        event.isAllDay = true
        event.startDate = start
        // Ganztägig: EventKit erwartet das Ende am Folgetag.
        event.endDate = Calendar.current.date(byAdding: .day, value: 1, to: day(item.end) ?? start) ?? start
        event.calendar = store.defaultCalendarForNewEvents
        try store.save(event, span: .thisEvent)
    }

    private static func day(_ value: String) -> Date? {
        let parts = value.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }
}
