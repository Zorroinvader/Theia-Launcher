import CryptoKit
import EventKit
import Foundation

/// Liest den Apple-Kalender auf dem Mac, in den das iPhone seine Termine legt, und schickt ihn an Gaia.
enum CalendarSync {
    private static let skipTypes: Set<EKCalendarType> = [.birthday, .subscription]
    private static let skipNames: Set<String> = [
        "Deutsche Feiertage", "Birthdays", "Scheduled Reminders", "Siri Suggestions", "Feiertage",
    ]
    /// Genaue Titel: Blocker bleiben im Kalender, Gaia zeigt sie nicht als Termin.
    private static let blockers: Set<String> = ["arbeit", "homeoffice", "schule"]
    private static var started = false
    private static var pushing = false
    private static var timer: Timer?
    private static let store = EKEventStore()

    private struct Config: Decodable {
        let url: String
        let token: String
    }

    private struct Event: Encodable {
        let id, title, start, end, calendar, text: String
    }

    private struct Snapshot: Encodable {
        let events: [Event]
    }

    private struct Answer: Decodable {
        let stored: Int
    }

    /// Beim Start und danach regelmäßig, damit Gaia den Kalender vom iPhone kennt.
    static func start() {
        guard !started else { return }
        started = true
        Task { @MainActor in
            // Kurz warten, damit macOS die Kalenderfrage zeigen kann.
            try? await Task.sleep(for: .milliseconds(400))
            await push()
        }
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            Task { await push() }
        }
        NotificationCenter.default.addObserver(
            forName: .EKEventStoreChanged, object: store, queue: nil
        ) { _ in
            Task { await push() }
        }
    }

    /// Einmal den aktuellen Kalender lesen und nach Gaia legen.
    static func push() async {
        guard !pushing else { return }
        pushing = true
        defer { pushing = false }
        do {
            let allowed = try await store.requestFullAccessToEvents()
            guard allowed else {
                note("Kalenderzugriff fehlt")
                return
            }
            renameHomeoffice()
            let events = snapshot()
            _ = try await send(events)
            note("\(events.count) Termine")
        } catch {
            // Ohne Gaia oder ohne Kalender bleibt der letzte Stand in Gaia stehen.
            note(error.localizedDescription)
        }
    }

    /// Letzter Stand neben den anderen Theia-Daten, ohne den Kalender selbst zu speichern.
    private static func note(_ text: String) {
        let folder = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Theia")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let line = "\(ISO8601DateFormatter().string(from: Date())) \(text)\n"
        let path = folder.appendingPathComponent("calendar-sync.log")
        try? line.data(using: .utf8)?.write(to: path)
    }

    /// Homeoffice heißt im Kalender künftig Arbeit. Beides bleibt ein Blocker.
    private static func renameHomeoffice(now: Date = .now) {
        let calendars = store.calendars(for: .event).filter { calendar in
            !skipTypes.contains(calendar.type) && !skipNames.contains(calendar.title)
        }
        let start = Calendar.current.date(byAdding: .year, value: -1, to: now) ?? now
        let end = Calendar.current.date(byAdding: .year, value: 1, to: now) ?? now
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        var seen = Set<String>()
        for event in store.events(matching: predicate) {
            guard event.title?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == "homeoffice" else { continue }
            let ident = event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? event.title ?? ""
            if !seen.insert(ident).inserted { continue }
            event.title = "Arbeit"
            try? store.save(event, span: event.hasRecurrenceRules ? .futureEvents : .thisEvent, commit: false)
        }
        try? store.commit()
    }

    /// Termine von heute an, ohne Feiertage, Geburtstage und Erinnerungen.
    private static func snapshot(now: Date = .now) -> [Event] {
        let calendars = store.calendars(for: .event).filter { calendar in
            !skipTypes.contains(calendar.type) && !skipNames.contains(calendar.title)
        }
        let start = Calendar.current.startOfDay(for: now)
        let end = Calendar.current.date(byAdding: .year, value: 1, to: start) ?? start
        let predicate = store.predicateForEvents(withStart: start, end: end, calendars: calendars)
        var found: [Event] = []
        // Derselbe Termin liegt oft in Kalender und Privat, weil Theia Angenommenes nach Privat schreibt.
        let ranked = store.events(matching: predicate).sorted { left, right in
            rank(left.calendar) < rank(right.calendar)
        }
        for event in ranked {
            guard event.status != .canceled, let title = event.title?.trimmingCharacters(in: .whitespacesAndNewlines),
                  !title.isEmpty, let from = day(event.startDate) else { continue }
            if blockers.contains(title.lowercased()) { continue }
            if found.contains(where: { $0.start == from && same($0.title, title) }) { continue }
            let ident = event.calendarItemExternalIdentifier ?? event.eventIdentifier ?? title
            found.append(Event(
                id: digest("\(ident)|\(from)"),
                title: title,
                start: from,
                end: lastDay(event) ?? from,
                calendar: event.calendar.title,
                text: [event.location, event.notes].compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " · ")
            ))
        }
        return found.sorted { $0.start < $1.start || ($0.start == $1.start && $0.title < $1.title) }
    }

    /// Kalender vor Privat, damit der iPhone-Eintrag bleibt.
    private static func rank(_ calendar: EKCalendar?) -> Int {
        switch calendar?.title {
        case "Kalender": 0
        case "Arbeit": 1
        case "Privat": 2
        default: 3
        }
    }

    private static func lastDay(_ event: EKEvent) -> String? {
        guard let end = event.endDate else { return day(event.startDate) }
        // Ganztägig endet in EventKit oft um Mitternacht des Folgetags. 23:59 gehört noch zum letzten Tag.
        var last = end
        if event.isAllDay,
           Calendar.current.component(.hour, from: end) == 0,
           Calendar.current.component(.minute, from: end) == 0,
           let previous = Calendar.current.date(byAdding: .day, value: -1, to: end) {
            last = previous
        }
        if last < event.startDate { last = event.startDate }
        return day(last)
    }

    private static func day(_ date: Date?) -> String? {
        guard let date else { return nil }
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        guard let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return String(format: "%04d-%02d-%02d", year, month, day)
    }

    private static func fold(_ title: String) -> String {
        title.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Gleicher Tag und ein Titel, der denselben Termin meint.
    private static func same(_ left: String, _ right: String) -> Bool {
        let a = fold(left), b = fold(right)
        if a.count < 4 || b.count < 4 { return a == b && !a.isEmpty }
        return a == b || a.contains(b) || b.contains(a)
    }

    private static func digest(_ value: String) -> String {
        String(SHA256.hash(data: Data(value.utf8)).compactMap { String(format: "%02x", $0) }.joined().prefix(24))
    }

    private static func send(_ events: [Event]) async throws -> Answer {
        let path = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".iris/sync/config.json")
        guard let data = try? Data(contentsOf: path) else { throw ShellError("IRIS ist auf diesem Mac nicht verbunden") }
        let config = try JSONDecoder().decode(Config.self, from: data)
        guard let url = URL(string: config.url.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/calendar") else {
            throw ShellError("Ungültige IRIS-Adresse")
        }
        var request = URLRequest(url: url, timeoutInterval: 8)
        request.httpMethod = "POST"
        request.setValue("Bearer \(config.token)", forHTTPHeaderField: "Authorization")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONEncoder().encode(Snapshot(events: events))
        let (body, response) = try await URLSession.shared.data(for: request)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let detail = String(decoding: body, as: UTF8.self)
            throw ShellError("Gaia antwortet nicht (\(code)) \(detail)")
        }
        return try JSONDecoder().decode(Answer.self, from: body)
    }
}
