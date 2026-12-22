import AppKit
import SwiftUI
import WidgetKit

// Widget auf dem Schreibtisch. Liegt als Erweiterung in Theia.app (Contents/PlugIns), gebaut von scripts/make-app.sh.
// Mittel: Gesicht links, der letzte Projekttitel mittig zwischen Gesichtskante und Pfeil, darunter die offenen Punkte.
// Groß: Gesicht oben links, nächster Termin oben rechts, darunter Projekte wie in Theia, darunter die offenen Punkte.
// Die Daten holt es von Theia selbst: GET http://127.0.0.1:17321/widget. Theia hält den letzten Gaia-Stand, falls der PC ausfällt. Läuft Theia nicht, schläft das Gesicht.
// Das Gesicht ist ein Bild mit voller Farbe, damit macOS es auf dem Schreibtisch nicht einfärbt.

@main
struct TheiaWidgets: WidgetBundle {
    var body: some Widget { TheiaWidget() }
}

struct TheiaWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Theia", provider: Provider()) { entry in
            TheiaWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Theia")
        .description("Letztes Projekt, nächster Termin, Projekte und offene Punkte.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

// MARK: - Daten

struct Feed: Decodable {
    struct Project: Decodable, Identifiable {
        let id, name: String
        let commit: String?
        let date: String?
        let lang: String?
        let sync: String?
    }
    struct Point: Decodable, Identifiable {
        let id, title: String
        let kind: String?
        let vorhaben: String?
        let route: String?
    }
    struct Appointment: Decodable {
        let id, title: String
        let start, end: String?
        let route: String?
    }
    let gaia: String?
    let count: Int?
    let project: Project?
    let projects: [Project]?
    let appointment: Appointment?
    let points: [Point]?
    let themes: [String]?
}

struct Entry: TimelineEntry {
    let date: Date
    let feed: Feed?

    static let sample = Entry(date: .now, feed: Feed(
        gaia: "live", count: 2,
        project: .init(id: "zorroinvader/theia", name: "Theia", commit: "Startseite zeigt Vorschläge vom Home-PC",
                       date: ISO8601DateFormatter().string(from: .now.addingTimeInterval(-3 * 3600)),
                       lang: "Swift", sync: "current"),
        projects: [
            .init(id: "zorroinvader/theia", name: "Theia", commit: "Startseite zeigt Vorschläge vom Home-PC",
                  date: ISO8601DateFormatter().string(from: .now.addingTimeInterval(-3 * 3600)),
                  lang: "Swift", sync: "current"),
            .init(id: "zorroinvader/visualizations", name: "Visualizations", commit: nil, date: nil,
                  lang: nil, sync: "unknown"),
        ],
        appointment: .init(id: "treffen", title: "Projekttreffen", start: "2026-12-22", end: "2026-12-22", route: "planer-treffen"),
        points: [
            .init(id: "1", title: "Bewerbungsmappe abschicken", kind: "aufgabe", vorhaben: "Kunst", route: "planer-1"),
            .init(id: "2", title: "Bücher zurückbringen", kind: "aufgabe", vorhaben: nil, route: "planer-2"),
        ],
        themes: ["Kunst", "Küche", "Norwegen"]))
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { return completion(.sample) }
        load { completion(Entry(date: .now, feed: $0)) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        load { feed in
            // Theia stößt nach jeder Änderung selbst ein Neuladen an. Das hier ist nur der Plan B.
            let next = Date.now.addingTimeInterval(feed == nil ? 5 * 60 : 15 * 60)
            completion(Timeline(entries: [Entry(date: .now, feed: feed)], policy: .after(next)))
        }
    }

    private func load(_ done: @escaping (Feed?) -> Void) {
        var request = URLRequest(url: URL(string: "http://127.0.0.1:17321/widget")!, timeoutInterval: 10)
        request.cachePolicy = .reloadIgnoringLocalCacheData
        URLSession.shared.dataTask(with: request) { data, _, _ in
            done(data.flatMap { try? JSONDecoder().decode(Feed.self, from: $0) })
        }.resume()
    }
}

// MARK: - Ansicht

private let brand = Color(red: 1, green: 0x44 / 255, blue: 0x21 / 255)
private let muted = Color(white: 0.54)

private func link(_ route: String) -> URL {
    let safe = route.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? route
    return URL(string: "theia://open/\(safe)")!
}

struct TheiaWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var feed: Feed? { entry.feed }
    private var points: [Feed.Point] { feed?.points ?? [] }
    private var projects: [Feed.Project] { feed?.projects ?? [] }
    private var shown: Int { family == .systemLarge ? 3 : 3 }

    var body: some View {
        switch family {
        case .systemSmall: small
        case .systemLarge: large
        default: medium
        }
    }

    /// Klein: großes Gesicht und letztes Projekt.
    private var small: some View {
        VStack(alignment: .leading, spacing: 10) {
            IrisFace(asleep: feed == nil, size: 28)
            Spacer(minLength: 0)
            project
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(link(feed?.project.map { "projekt-\($0.id)" } ?? "uebersicht"))
    }

    /// Mittel: Gesicht links, letzter Projekttitel mittig zwischen Gesichtskante und Pfeil, darunter die offenen Punkte.
    private var medium: some View {
        GeometryReader { geo in
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .center, spacing: 10) {
                    Link(destination: link("uebersicht")) {
                        IrisFace(asleep: feed == nil, size: 26)
                    }
                    project
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .frame(height: geo.size.height * 2 / 3)
                list
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
    }

    /// Groß: Gesicht oben links, nächster Termin oben rechts, darunter Projekte wie in Theia, darunter die offenen Punkte.
    private var large: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 12) {
                Link(destination: link("uebersicht")) {
                    IrisFace(asleep: feed == nil, size: 30)
                }
                Spacer(minLength: 8)
                appointment
            }
            projectRows
            list
            Spacer(minLength: 0)
        }
    }

    /// Letztes Projekt: Titel mittig zwischen Gesicht und Pfeil.
    @ViewBuilder private var project: some View {
        if let p = feed?.project {
            Link(destination: link("projekt-\(p.id)")) {
                HStack(alignment: .center, spacing: 8) {
                    VStack(alignment: .center, spacing: 2) {
                        if let date = p.date.flatMap(parse) {
                            Text(age(date)).font(.system(size: 11)).foregroundStyle(muted)
                        }
                        Text(p.name)
                            .font(.system(size: 18))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .multilineTextAlignment(.center)
                        if let commit = p.commit {
                            Text(commitTitle(commit)).font(.system(size: 12)).foregroundStyle(muted).lineLimit(1)
                        }
                    }
                    .frame(maxWidth: .infinity)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(muted)
                        .frame(minWidth: 24, minHeight: 24)
                }
            }
        } else {
            Text(feed == nil ? "Theia läuft nicht" : "Keine Projekte")
                .font(.system(size: 13)).foregroundStyle(muted)
                .frame(maxWidth: .infinity)
        }
    }

    /// Nächster Termin, rechts neben dem Gesicht.
    @ViewBuilder private var appointment: some View {
        if let item = feed?.appointment {
            Link(destination: link(item.route ?? "planer-\(item.id)")) {
                VStack(alignment: .trailing, spacing: 4) {
                    if let start = item.start, !start.isEmpty {
                        Text(dayLabel(start)).font(.system(size: 12)).foregroundStyle(muted)
                    }
                    Text(item.title)
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .multilineTextAlignment(.trailing)
                }
            }
        } else if feed != nil {
            Text(feed?.gaia == "error" ? "Keine Verbindung" : "Kein Termin")
                .font(.system(size: 13)).foregroundStyle(muted)
        }
    }

    /// Projektzeilen wie in Theia: dunkle Karte, Tags, Name → Commit, Pfeil.
    @ViewBuilder private var projectRows: some View {
        if feed == nil {
            EmptyView()
        } else if projects.isEmpty {
            Text("Keine Projekte").font(.system(size: 13)).foregroundStyle(muted)
        } else {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(projects.prefix(3)) { item in
                    Link(destination: link("projekt-\(item.id)")) {
                        projectRow(item)
                    }
                }
            }
        }
    }

    private func projectRow(_ item: Feed.Project) -> some View {
        HStack(alignment: .center, spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color(red: 0x0d / 255, green: 0x11 / 255, blue: 0x17 / 255))
                Text(item.name)
                    .font(.system(size: 12))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .padding(.horizontal, 6)
            }
            .frame(width: 88, height: 44)
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    if let lang = item.lang, !lang.isEmpty { tag(lang) }
                    if let sync = item.sync { tag(syncText(sync)) }
                    if let date = item.date.flatMap(parse) { tag(age(date)) }
                }
                HStack(spacing: 0) {
                    Text(item.name).foregroundStyle(.white)
                    if let commit = item.commit {
                        Text(" → \(commitTitle(commit))").foregroundStyle(muted)
                    }
                }
                .font(.system(size: 13))
                .lineLimit(1)
            }
            Spacer(minLength: 4)
            Image(systemName: "chevron.right")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(muted)
                .frame(minWidth: 24, minHeight: 24)
        }
    }

    private func tag(_ text: String) -> some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.white)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(Color(white: 0.17), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
            .lineLimit(1)
    }

    @ViewBuilder private var list: some View {
        if feed == nil {
            EmptyView()
        } else if points.isEmpty {
            Text(feed?.gaia == "error" ? "Keine Verbindung zu Gaia" : "Nichts offen")
                .font(.system(size: 13)).foregroundStyle(muted)
        } else {
            // Gleiche Zeilenhöhe und gleicher Abstand, damit die offenen Punkte als eine Liste lesbar bleiben.
            VStack(alignment: .leading, spacing: 8) {
                ForEach(points.prefix(shown)) { point in
                    Link(destination: link(point.route ?? "planer-\(point.id)")) {
                        Text(point.title)
                            .font(.system(size: 13))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .frame(maxWidth: .infinity, minHeight: 18, alignment: .leading)
                    }
                }
            }
        }
    }

}

/// Das orange IRIS-Gesicht. Als Bild mit voller Farbe, sonst färbt der Schreibtisch es mit dem Hintergrund.
struct IrisFace: View {
    let asleep: Bool
    let size: CGFloat

    private var sleeping: Bool {
        let hour = Calendar.current.component(.hour, from: .now)
        return asleep || hour >= 23 || hour < 7
    }

    var body: some View {
        // Nur das Gesicht bestimmt die Mitte. zZ liegt darüber und schiebt es nicht nach unten.
        faceImage(Self.picture(asleep: sleeping, size: size))
            .overlay(alignment: .topTrailing) {
                if sleeping {
                    faceImage(Self.zzz(size: size))
                        .offset(x: 2, y: -size * 0.42)
                }
            }
            .accessibilityLabel(sleeping ? "Theia schläft" : "Theia")
    }

    @ViewBuilder private func faceImage(_ image: NSImage) -> some View {
        let view = Image(nsImage: image).renderingMode(.original)
        if #available(macOS 15.0, *) {
            view.widgetAccentedRenderingMode(.fullColor)
        } else {
            view
        }
    }

    /// Zeichnet nur das Gesicht, wach oder mit geschlossenen Augen.
    private static func picture(asleep: Bool, size: CGFloat) -> NSImage {
        let face = asleep ? "( -_- )" : "( •_• )"
        let faceFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let orange = NSColor(srgbRed: 1, green: 0x44 / 255, blue: 0x21 / 255, alpha: 1)
        let red = NSColor(srgbRed: 1, green: 40 / 255, blue: 80 / 255, alpha: 0.75)
        let blue = NSColor(srgbRed: 40 / 255, green: 180 / 255, blue: 1, alpha: 0.75)
        let faceSize = (face as NSString).size(withAttributes: [.font: faceFont])
        let canvas = NSSize(width: ceil(faceSize.width + 2), height: ceil(faceSize.height))
        let image = NSImage(size: canvas)
        image.lockFocus()
        let origin = NSPoint(x: 1, y: 0)
        (face as NSString).draw(at: NSPoint(x: origin.x - 1, y: origin.y), withAttributes: [.font: faceFont, .foregroundColor: red])
        (face as NSString).draw(at: NSPoint(x: origin.x + 1, y: origin.y), withAttributes: [.font: faceFont, .foregroundColor: blue])
        (face as NSString).draw(at: origin, withAttributes: [.font: faceFont, .foregroundColor: orange])
        image.unlockFocus()
        image.isTemplate = false
        return image
    }

    /// zZ neben dem schlafenden Gesicht, ohne die Gesichtsmitte zu verschieben.
    private static func zzz(size: CGFloat) -> NSImage {
        let zFont = NSFont.monospacedSystemFont(ofSize: max(11, size * 0.45), weight: .regular)
        let orange = NSColor(srgbRed: 1, green: 0x44 / 255, blue: 0x21 / 255, alpha: 1)
        let zSize = ("zZ" as NSString).size(withAttributes: [.font: zFont])
        let image = NSImage(size: NSSize(width: ceil(zSize.width), height: ceil(zSize.height)))
        image.lockFocus()
        ("zZ" as NSString).draw(at: .zero, withAttributes: [.font: zFont, .foregroundColor: orange])
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}

// MARK: - Text wie in Theia

private func parse(_ value: String) -> Date? { ISO8601DateFormatter().date(from: value) }

/// 22. Dezember, im anderen Jahr mit Jahreszahl. Wie das iPhone-Widget.
private func dayLabel(_ value: String, now: Date = .now) -> String {
    let parts = value.split(separator: "-").compactMap { Int($0) }
    guard parts.count == 3,
          let date = Calendar.current.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    else { return value }
    let format = DateFormatter()
    format.locale = Locale(identifier: "de_DE")
    let sameYear = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: now)
    format.dateFormat = sameYear ? "d. MMMM" : "d. MMMM yyyy"
    return format.string(from: date)
}

/// Dieselben Stand-Texte wie in der Theia-Projektzeile.
private func syncText(_ sync: String) -> String {
    switch sync {
    case "remote": return "extern"
    case "checking": return "Wird geprüft …"
    case "unknown": return "Stand unbekannt"
    case "current": return "Aktuell"
    case "outdated", "diverged": return "Nicht aktuell"
    default: return sync
    }
}

private func age(_ date: Date) -> String {
    let hours = Date.now.timeIntervalSince(date) / 3600
    let days = Int(hours / 24)
    func ago(_ n: Int, _ one: String, _ many: String) -> String { "vor \(n) \(n == 1 ? one : many)" }
    if hours < 1 { return "gerade eben" }
    if days < 1 { return ago(Int(hours), "Stunde", "Stunden") }
    if days < 31 { return ago(days, "Tag", "Tagen") }
    if days < 365 { return ago(Int(Double(days) / 30.44), "Monat", "Monaten") }
    return ago(days / 365, "Jahr", "Jahren")
}

/// „Merge pull request #9 from name/cursor/neues-spiel“ wird zu „neues-spiel“.
private func commitTitle(_ text: String) -> String {
    let first = text.split(separator: "\n").first.map(String.init) ?? text
    guard first.hasPrefix("Merge pull request"), let from = first.range(of: " from ") else { return first }
    let ref = first[from.upperBound...].split(separator: " ").first.map(String.init) ?? first
    return ref.split(separator: "/").last.map(String.init) ?? ref
}
