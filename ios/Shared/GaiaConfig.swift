import Foundation
import WidgetKit

/// Gleicher Zugang wie Theia auf dem Mac: Gaia im Tailscale-Netz, Token vom Gerät.
enum GaiaConfig {
    static let group = "group.com.juanwiegmann.theia.ios"
    static let defaultURL = "http://gaia:8700"

    private static var defaults: UserDefaults { UserDefaults(suiteName: group) ?? .standard }

    static var url: String {
        get { defaults.string(forKey: "gaiaURL")?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmpty ?? defaultURL }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "gaiaURL") }
    }

    static var token: String {
        get { defaults.string(forKey: "gaiaToken") ?? "" }
        set { defaults.set(newValue.trimmingCharacters(in: .whitespacesAndNewlines), forKey: "gaiaToken") }
    }

    static var isReady: Bool { !token.isEmpty && URL(string: url) != nil }

    static func save(url: String, token: String) {
        self.url = url
        self.token = token
        WidgetCenter.shared.reloadAllTimelines()
    }
}

/// Nur auf dem iPhone ausgeblendet. Gaia, Mac und PC behalten den Punkt.
enum PhoneHidden {
    private static let key = "hiddenOpenIDs"
    private static var defaults: UserDefaults { UserDefaults(suiteName: GaiaConfig.group) ?? .standard }

    static var ids: Set<String> {
        Set(defaults.stringArray(forKey: key) ?? [])
    }

    static func hide(_ id: String) {
        var next = ids
        next.insert(id)
        defaults.set(Array(next), forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }

    static func show(_ id: String) {
        var next = ids
        next.remove(id)
        defaults.set(Array(next), forKey: key)
        WidgetCenter.shared.reloadAllTimelines()
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

struct InboxItem: Codable, Identifiable, Hashable {
    let id, title: String
    let kind: String?
    let vorhaben: String?
    let text: String?
    let from: String?
    let start: String?
    let end: String?

    /// Kalendertag des Termins, falls Gaia eines gespeichert hat.
    var day: Date? {
        let raw = (start?.isEmpty == false ? start : end) ?? ""
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "yyyy-MM-dd"
        return format.date(from: raw)
    }

    /// Letzter Kalendertag, bei einer Reise das Ende.
    var lastDay: Date? {
        let raw = (end?.isEmpty == false ? end : start) ?? ""
        let format = DateFormatter()
        format.calendar = Calendar(identifier: .gregorian)
        format.locale = Locale(identifier: "en_US_POSIX")
        format.timeZone = TimeZone(secondsFromGMT: 0)
        format.dateFormat = "yyyy-MM-dd"
        return format.date(from: raw)
    }
}

enum LageText {
    /// 18. Februar, im anderen Jahr mit Jahreszahl.
    static func day(_ date: Date, now: Date = .now) -> String {
        let format = DateFormatter()
        format.locale = Locale(identifier: "de_DE")
        let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
        format.dateFormat = sameYear ? "d. MMMM" : "d. MMMM yyyy"
        return format.string(from: date)
    }

    /// Frühester Termin, der noch läuft oder noch kommt. Ohne Datum bleibt die Reihenfolge von Gaia.
    static func nextAppointment(in items: [InboxItem], now: Date = .now) -> InboxItem? {
        let dates = items.filter { $0.kind == "termin" || $0.kind == "kalender" }
        let start = Calendar.current.startOfDay(for: now)
        let upcoming = dates.filter { item in
            guard let last = item.lastDay ?? item.day else { return false }
            return last >= start
        }.sorted { ($0.day ?? .distantFuture) < ($1.day ?? .distantFuture) }
        return upcoming.first ?? dates.first
    }

    /// Erste offene Aufgabe oder Notiz, nicht der nächste Termin.
    static func nextReminder(in items: [InboxItem], besides appointment: InboxItem?) -> InboxItem? {
        soonOpen(in: items, besides: appointment).first
    }

    /// Offene Aufgaben und Notizen, zeitnahe zuerst. Termine bleiben draußen.
    static func soonOpen(in items: [InboxItem], besides appointment: InboxItem?, now: Date = .now) -> [InboxItem] {
        let open = items.filter { item in
            item.id != appointment?.id && (item.kind == "aufgabe" || item.kind == "notiz")
        }
        return open.sorted { rank($0, now: now) < rank($1, now: now) }
    }

    /// 0 bald fällig, 1 ohne Datum, 2 später. Gleichstand behält die Gaia-Reihenfolge.
    private static func rank(_ item: InboxItem, now: Date) -> (Int, Date) {
        let horizon = Calendar.current.date(byAdding: .day, value: 45, to: Calendar.current.startOfDay(for: now)) ?? now
        if let day = item.day {
            return (day <= horizon ? 0 : 2, day)
        }
        let title = item.title.localizedLowercase
        let later = title.contains("2027") || title.contains("frühjahr") || title.contains("fruehjahr")
        return (later ? 2 : 1, .distantFuture)
    }

    /// Oberkategorien, angenommene Punkte zuerst.
    static func themes(inbox: [InboxItem], planer: [InboxItem]) -> [String] {
        var seen = Set<String>()
        var names: [String] = []
        for item in planer + inbox {
            let name = item.vorhaben?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            guard !name.isEmpty, seen.insert(name).inserted else { continue }
            names.append(name)
        }
        return names
    }
}

struct InboxList: Decodable {
    let items: [InboxItem]
}

enum Gaia {
    static func inbox() async throws -> [InboxItem] {
        try await get("/inbox")
    }

    /// Angenommene Punkte: Themen und Termine, auch wenn der Eingang leer ist.
    static func planer() async throws -> [InboxItem] {
        try await get("/planer")
    }

    static func health() async -> Bool {
        guard let url = URL(string: GaiaConfig.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/health") else { return false }
        var request = URLRequest(url: url, timeoutInterval: 6)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (_, response) = try? await URLSession.shared.data(for: request) else { return false }
        return (200..<300).contains((response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static func get(_ path: String) async throws -> [InboxItem] {
        guard GaiaConfig.isReady else { throw GaiaError.missing }
        let base = GaiaConfig.url.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        guard let url = URL(string: base + path) else { throw GaiaError.badURL }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        request.setValue("Bearer \(GaiaConfig.token)", forHTTPHeaderField: "Authorization")
        let (data, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw GaiaError.http(code) }
        return try JSONDecoder().decode(InboxList.self, from: data).items
    }
}

enum GaiaError: LocalizedError {
    case missing, badURL, http(Int)
    var errorDescription: String? {
        switch self {
        case .missing: "Zugang zu Gaia fehlt"
        case .badURL: "Ungültige Gaia-Adresse"
        case .http(let code): "Gaia antwortet nicht (\(code))"
        }
    }
}
