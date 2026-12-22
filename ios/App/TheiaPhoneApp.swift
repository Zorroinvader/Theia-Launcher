import SwiftUI
import WidgetKit

@main
struct TheiaPhoneApp: App {
    var body: some Scene {
        WindowGroup {
            PhoneRoot()
                .preferredColorScheme(.dark)
        }
    }
}

struct PhoneRoot: View {
    @State private var feed = TheiaFeed.cached() ?? TheiaFeed(gaia: "missing", appointment: nil, reminder: nil, open: [], themes: [], projects: [])
    @State private var loading = false
    @State private var editing = !GaiaConfig.isReady
    @State private var url = GaiaConfig.url
    @State private var token = GaiaConfig.token
    @State private var lastHidden: InboxItem?

    var body: some View {
        NavigationStack {
            Group {
                if editing { setup } else { lage }
            }
            .background(Color.black.ignoresSafeArea())
            .navigationTitle("Theia")
            .toolbar {
                if GaiaConfig.isReady {
                    Button(editing ? "Fertig" : "Zugang") { editing.toggle() }
                }
            }
        }
        .task {
            if GaiaConfig.isReady { await reload() }
            WidgetCenter.shared.reloadAllTimelines()
        }
        .onOpenURL { _ in
            editing = !GaiaConfig.isReady
            Task { if GaiaConfig.isReady { await reload() } }
        }
    }

    private var setup: some View {
        Form {
            Section {
                Text("Dieselben Daten wie Theia auf dem Mac. Tailscale muss auf dem iPhone verbunden sein.")
                    .foregroundStyle(.secondary)
            }
            Section("Gaia") {
                TextField("Adresse", text: $url)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .keyboardType(.URL)
                SecureField("Token", text: $token)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
            }
            Section {
                Button("Speichern") {
                    GaiaConfig.save(url: url, token: token)
                    editing = false
                    Task { await reload() }
                }
                .disabled(token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                Text("Adresse und Token stehen auf dem Mac in ~/.iris/sync/config.json.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var lage: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if loading && feed.themes.isEmpty && feed.open.isEmpty {
                    Text("Wird gelesen …").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                if feed.gaia == "error" {
                    Text("Keine Verbindung zu Gaia").font(.system(size: 15)).foregroundStyle(.secondary)
                }
                if let item = feed.appointment {
                    if let day = item.day {
                        Text(LageText.day(day)).font(.system(size: 15)).foregroundStyle(.secondary)
                    }
                    Text(item.title).font(.system(size: 26)).foregroundStyle(.white).padding(.top, 8)
                }
                openSection
                section("Aktuelle Themen", feed.themes)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .refreshable { await reload() }
    }

    /// Offene Punkte nur auf diesem iPhone abhaken oder verwerfen. Der Mac behält sie.
    private var openSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Offen").font(.system(size: 20)).foregroundStyle(Color(white: 0.55)).padding(.top, 32)
            Rectangle()
                .fill(Color(white: 0.28))
                .frame(height: 0.5)
            if feed.open.isEmpty {
                Text("Nichts da").font(.system(size: 15)).foregroundStyle(.secondary)
            }
            ForEach(feed.open) { item in
                HStack(alignment: .center, spacing: 12) {
                    Button { hide(item) } label: {
                        Circle()
                            .stroke(Color(white: 0.55), lineWidth: 1)
                            .frame(width: 18, height: 18)
                            .frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Abhaken: \(item.title)")
                    Text(item.title)
                        .font(.system(size: 15))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    Button("Nein") { hide(item) }
                        .font(.system(size: 15))
                        .foregroundStyle(Color(white: 0.55))
                        .buttonStyle(.plain)
                        .frame(minWidth: 44, minHeight: 44)
                        .accessibilityLabel("Verwerfen: \(item.title)")
                }
                .padding(.vertical, 6)
            }
            if let lastHidden {
                Button("Rückgängig") { show(lastHidden) }
                    .font(.system(size: 15))
                    .foregroundStyle(Color(white: 0.55))
                    .buttonStyle(.plain)
                    .padding(.top, 4)
            }
        }
    }

    private func section(_ title: String, _ rows: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.system(size: 20)).foregroundStyle(Color(white: 0.55)).padding(.top, 32)
            Rectangle()
                .fill(Color(white: 0.28))
                .frame(height: 0.5)
            if rows.isEmpty {
                Text("Nichts da").font(.system(size: 15)).foregroundStyle(.secondary)
            }
            ForEach(rows, id: \.self) { row in
                Text(row).font(.system(size: 15)).foregroundStyle(.white).lineLimit(2)
            }
        }
    }

    private func hide(_ item: InboxItem) {
        PhoneHidden.hide(item.id)
        lastHidden = item
        let open = feed.open.filter { $0.id != item.id }
        feed = TheiaFeed(gaia: feed.gaia, appointment: feed.appointment, reminder: open.first, open: open, themes: feed.themes, projects: feed.projects)
    }

    private func show(_ item: InboxItem) {
        PhoneHidden.show(item.id)
        lastHidden = nil
        Task { await reload() }
    }

    private func reload() async {
        loading = true
        defer { loading = false }
        feed = await TheiaFeed.load()
    }
}
