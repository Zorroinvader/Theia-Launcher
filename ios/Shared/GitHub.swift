import Foundation

/// Ein Projektname für App und Widget. Die Liste kommt vom Mac-Bau, ohne GitHub-Token auf dem Handy.
struct GitHubRepo: Identifiable, Hashable {
    let id: String
    let name: String
}

enum GitHub {
    static func recent(limit: Int = 6) async -> [GitHubRepo] {
        Array(ProjectSnapshot.repos.prefix(limit))
    }
}

/// Was App und Widget zeigen: Termin, offene Punkte und Themen von Gaia.
struct TheiaFeed {
    let gaia: String
    let appointment: InboxItem?
    let reminder: InboxItem?
    let open: [InboxItem]
    let themes: [String]
    let projects: [GitHubRepo]

    static func load() async -> TheiaFeed {
        guard GaiaConfig.isReady else {
            return cached(gaia: "missing") ?? empty("missing")
        }
        async let inboxTask = Gaia.inbox()
        async let planerTask = Gaia.planer()
        do {
            let inbox = try await inboxTask
            let planer = try await planerTask
            GaiaSnapshot.save(inbox: inbox, planer: planer)
            return build(gaia: "live", inbox: inbox, planer: planer)
        } catch {
            return cached(gaia: "error") ?? empty("error")
        }
    }

    /// Letzter Live-Stand, sofort sichtbar bevor Gaia antwortet.
    static func cached(gaia: String = "cached") -> TheiaFeed? {
        guard let snap = GaiaSnapshot.load() else { return nil }
        return build(gaia: gaia, inbox: snap.inbox, planer: snap.planer)
    }

    private static func empty(_ gaia: String) -> TheiaFeed {
        TheiaFeed(gaia: gaia, appointment: nil, reminder: nil, open: [], themes: [], projects: [])
    }

    /// Baut Termin, offene Punkte und Themen aus Eingang und Planer. Ausgeblendete Punkte bleiben draußen.
    private static func build(gaia: String, inbox: [InboxItem], planer: [InboxItem]) -> TheiaFeed {
        let items = planer + inbox
        let appointment = LageText.nextAppointment(in: items)
        let open = LageText.soonOpen(in: items, besides: appointment).filter { !PhoneHidden.ids.contains($0.id) }
        return TheiaFeed(
            gaia: gaia,
            appointment: appointment,
            reminder: open.first,
            open: open,
            themes: LageText.themes(inbox: inbox, planer: planer),
            projects: []
        )
    }
}

/// Letzter Gaia-Stand in der App Group, damit App und Widget ihn ohne PC zeigen.
enum GaiaSnapshot {
    private static let key = "gaiaSnapshot"
    private static var defaults: UserDefaults { UserDefaults(suiteName: GaiaConfig.group) ?? .standard }

    struct Stand: Codable {
        let inbox: [InboxItem]
        let planer: [InboxItem]
    }

    static func save(inbox: [InboxItem], planer: [InboxItem]) {
        guard let data = try? JSONEncoder().encode(Stand(inbox: inbox, planer: planer)) else { return }
        defaults.set(data, forKey: key)
    }

    static func load() -> Stand? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(Stand.self, from: data)
    }
}
