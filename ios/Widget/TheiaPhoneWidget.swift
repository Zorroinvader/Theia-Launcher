import SwiftUI
import UIKit
import WidgetKit

// iPhone-Widget nach Apple HIG: volle Breite, Systemschrift.
// Das Gesicht sitzt vertikal in der Mitte und bleibt orange, auch im getönten Modus.
// Klein bleibt eine Sache. Mittel und groß legen weitere Ebenen dazu.
// Überschriften grau, Inhalt weiß. Unter den Überschriften ein feiner Strich.

@main
struct TheiaPhoneWidgets: WidgetBundle {
    var body: some Widget { TheiaPhoneWidget() }
}

struct TheiaPhoneWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "TheiaPhone", provider: Provider()) { entry in
            TheiaPhoneWidgetView(entry: entry)
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Theia")
        .description("Nächster Termin und offene Punkte.")
        .supportedFamilies([.systemSmall, .systemMedium, .systemLarge])
    }
}

struct Entry: TimelineEntry {
    let date: Date
    let feed: TheiaFeed?

    static let sample = Entry(date: .now, feed: TheiaFeed(
        gaia: "live",
        appointment: InboxItem(id: "1", title: "Konzert in Köln", kind: "termin", vorhaben: nil, text: nil, from: nil, start: "2027-02-07", end: nil),
        reminder: InboxItem(id: "2", title: "Bewerbungsmappe abschicken", kind: "aufgabe", vorhaben: "Kunst", text: nil, from: nil, start: nil, end: nil),
        open: [
            InboxItem(id: "2", title: "Bewerbungsmappe abschicken", kind: "aufgabe", vorhaben: "Kunst", text: nil, from: nil, start: nil, end: nil),
            InboxItem(id: "3", title: "Bücher zurückbringen", kind: "aufgabe", vorhaben: nil, text: nil, from: nil, start: nil, end: nil),
        ],
        themes: ["Kunst", "Küche", "Norwegen"],
        projects: []
    ))
}

struct Provider: TimelineProvider {
    func placeholder(in context: Context) -> Entry { .sample }

    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) {
        if context.isPreview { return completion(.sample) }
        Task { completion(Entry(date: .now, feed: await TheiaFeed.load())) }
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        Task {
            let feed = await TheiaFeed.load()
            // Ohne Gaia den letzten Stand behalten und öfter nachfragen, bis der PC wieder da ist.
            let next = Date.now.addingTimeInterval(feed.gaia == "live" ? 15 * 60 : 5 * 60)
            completion(Timeline(entries: [Entry(date: .now, feed: feed)], policy: .after(next)))
        }
    }
}

private let brand = Color(red: 1, green: 0x44 / 255, blue: 0x21 / 255)
private let muted = Color(white: 0.55)
private let rule = Color(white: 0.28)

private var hairline: some View {
    Rectangle()
        .fill(rule)
        .frame(height: 0.5)
        .frame(maxWidth: .infinity)
}

struct TheiaPhoneWidgetView: View {
    let entry: Entry
    @Environment(\.widgetFamily) private var family

    private var feed: TheiaFeed? { entry.feed }

    var body: some View {
        Group {
            switch family {
            case .systemSmall: small
            case .systemMedium: medium
            default: large
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .widgetURL(URL(string: "theia://open/themen"))
    }

    // Klein: eine Sache, Gesicht und nächster Termin.
    private var small: some View {
        HStack(alignment: .center, spacing: 10) {
            IrisFace(asleep: feed?.gaia != "live", size: 15)
            event(title: .headline, align: .trailing)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // Mittel: Gesicht mittig, Termin plus die nächsten offenen Punkte.
    private var medium: some View {
        HStack(alignment: .center, spacing: 14) {
            IrisFace(asleep: feed?.gaia != "live", size: 16)
            VStack(alignment: .leading, spacing: 12) {
                event(title: .title3, align: .leading)
                openPoints(limit: 2, lines: 1)
                Spacer(minLength: 0)
            }
        }
    }

    // Groß: Gesicht mittig, Termin und die offenen Punkte.
    private var large: some View {
        HStack(alignment: .center, spacing: 14) {
            IrisFace(asleep: feed?.gaia != "live", size: 18)
            VStack(alignment: .leading, spacing: 16) {
                event(title: .title2, align: .leading)
                openPoints(limit: 5, lines: 2)
                Spacer(minLength: 0)
            }
        }
    }

    private func event(title: Font, align: HorizontalAlignment) -> some View {
        VStack(alignment: align, spacing: 6) {
            if let item = feed?.appointment {
                if let day = item.day {
                    Text(LageText.day(day))
                        .font(.subheadline)
                        .foregroundStyle(muted)
                        .frame(maxWidth: .infinity, alignment: align == .trailing ? .trailing : .leading)
                    if family != .systemSmall { hairline }
                }
                Text(item.title)
                    .font(title)
                    .foregroundStyle(.white)
                    .multilineTextAlignment(align == .trailing ? .trailing : .leading)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: align == .trailing ? .trailing : .leading)
            } else {
                Text(feed?.gaia == "error" ? "Keine Verbindung" : feed?.gaia == "missing" ? "Zugang fehlt" : "Kein Termin")
                    .font(.body)
                    .foregroundStyle(muted)
            }
        }
        .frame(maxWidth: .infinity, alignment: align == .trailing ? .trailing : .leading)
    }

    private func openPoints(limit: Int, lines: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            heading("Offen")
            let rows = Array((feed?.open ?? []).prefix(limit))
            if rows.isEmpty {
                Text("Nichts offen").font(.body).foregroundStyle(muted)
            }
            ForEach(rows) { item in
                Text(item.title)
                    .font(.body)
                    .foregroundStyle(.white)
                    .lineLimit(lines)
            }
        }
    }

    private func heading(_ title: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.subheadline).foregroundStyle(muted)
            hairline
        }
    }
}

struct IrisFace: View {
    let asleep: Bool
    let size: CGFloat

    private var sleeping: Bool {
        let hour = Calendar.current.component(.hour, from: .now)
        return asleep || hour >= 23 || hour < 7
    }

    var body: some View {
        let image = Image(uiImage: Self.picture(asleep: sleeping, size: size))
            .renderingMode(.original)
        Group {
            if #available(iOS 18.0, *) {
                image.widgetAccentedRenderingMode(.fullColor)
            } else {
                image
            }
        }
        .accessibilityLabel(sleeping ? "Theia schläft" : "Theia")
    }

    /// Als Bild, damit iOS die orange Farbe im getönten Widget nicht überschreibt.
    private static func picture(asleep: Bool, size: CGFloat) -> UIImage {
        let face = asleep ? "( -_- )" : "( •_• )"
        let faceFont = UIFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let zFont = UIFont.monospacedSystemFont(ofSize: 11, weight: .regular)
        let orange = UIColor(red: 1, green: 0x44 / 255, blue: 0x21 / 255, alpha: 1)
        let faceSize = (face as NSString).size(withAttributes: [.font: faceFont])
        let zSize = asleep ? ("zZ" as NSString).size(withAttributes: [.font: zFont]) : .zero
        let canvas = CGSize(
            width: ceil(faceSize.width + (asleep ? zSize.width + 4 : 0)),
            height: ceil(max(faceSize.height, zSize.height))
        )
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        return UIGraphicsImageRenderer(size: canvas, format: format).image { _ in
            (face as NSString).draw(at: .zero, withAttributes: [.font: faceFont, .foregroundColor: orange])
            if asleep {
                ("zZ" as NSString).draw(
                    at: CGPoint(x: faceSize.width + 4, y: 0),
                    withAttributes: [.font: zFont, .foregroundColor: orange]
                )
            }
        }
    }
}
