import AppKit
import Carbon.HIToolbox
import WidgetKit

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let index = AppIndex()
    private let store = ProjectStore()
    private var web: WebUI!
    private var panel: TheiaPanel!
    private var hotKey: HotKey?
    private var statusItem: NSStatusItem?
    private var keyMonitor: Any?

    func applicationDidFinishLaunching(_ notification: Notification) {
        index.reload()
        store.refresh()
        web = WebUI(store: store, index: index)
        web.onDone = { [weak self] in self?.hide() }
        panel = TheiaPanel(contentView: web.view)
        panel.delegate = self

        // Globaler Hotkey: ⌥ + Leertaste  (in HotKey.swift / hier änderbar)
        hotKey = HotKey(keyCode: UInt32(kVK_Space), modifiers: UInt32(optionKey)) { [weak self] in
            Task { @MainActor in self?.toggle() }
        }

        setupStatusItem()
        setupKeyMonitor()
        CalendarSync.start()

        // Zum Entwickeln: `swift run Theia --show` öffnet das Fenster ohne Hotkey.
        if CommandLine.arguments.contains("--show") { show() }
    }

    // MARK: - Anzeigen / Verstecken

    func toggle() {
        panel.isVisible ? hide() : show()
    }

    func show() {
        index.reload()
        store.refresh()

        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { NSMouseInRect(mouse, $0.frame, false) } ?? NSScreen.main
        if let f = screen?.visibleFrame {
            let size = NSSize(width: min(TheiaPanel.size.width, f.width - 40),
                              height: min(TheiaPanel.size.height, f.height - 40))
            panel.setFrame(NSRect(x: f.midX - size.width / 2, y: f.midY - size.height / 2,
                                  width: size.width, height: size.height), display: true)
        }
        panel.makeKeyAndOrderFront(nil)
        panel.makeFirstResponder(web.view)
        web.didShow()
    }

    func hide() {
        guard panel.isVisible else { return }
        panel.orderOut(nil)
        web.didHide()
        // Angenommen, abgelehnt, gestartet: das Widget auf dem Schreibtisch holt sich den neuen Stand.
        WidgetCenter.shared.reloadAllTimelines()
    }

    // MARK: - Links aus dem Widget

    /// `theia://open/projekt-…` oder `theia://open/eingang-…` öffnet Theia auf dieser Seite.
    func application(_ application: NSApplication, open urls: [URL]) {
        guard let url = urls.first, url.scheme == "theia" else { return }
        let route = url.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")).removingPercentEncoding ?? ""
        show()
        let known = ["uebersicht", "projekte", "planer", "themen"].contains(route)
            || route.hasPrefix("projekt-") || route.hasPrefix("eingang-") || route.hasPrefix("thema-") || route.hasPrefix("planer-")
        if known { web.open(route) }
    }

    func windowDidResignKey(_ notification: Notification) {
        hide()
    }

    // MARK: - Tastatur

    /// Pfeiltasten, ↩ und Esc behandelt die Weboberfläche selbst. Hier bleiben nur die ⌘-Kürzel fürs Textfeld,
    /// weil es kein Bearbeiten-Menü gibt.
    private func setupKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.panel.isKeyWindow,
                  event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting(.capsLock) == .command,
                  let chars = event.charactersIgnoringModifiers else { return event }
            let action: Selector
            switch chars {
            case "v": action = #selector(NSText.paste(_:))
            case "c": action = #selector(NSText.copy(_:))
            case "x": action = #selector(NSText.cut(_:))
            case "a": action = #selector(NSText.selectAll(_:))
            case "z": action = Selector(("undo:"))
            default:  return event
            }
            NSApp.sendAction(action, to: nil, from: nil)
            return nil
        }
    }

    // MARK: - Menüleiste

    private func setupStatusItem() {
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        item.button?.image = NSImage(systemSymbolName: "sparkle.magnifyingglass", accessibilityDescription: "Theia")

        let menu = NSMenu()
        let open = NSMenuItem(title: "Theia öffnen  (⌥ Leertaste)", action: #selector(openFromMenu), keyEquivalent: "")
        open.target = self
        menu.addItem(open)
        let reload = NSMenuItem(title: "Apps und Projekte neu einlesen", action: #selector(reloadIndex), keyEquivalent: "")
        reload.target = self
        menu.addItem(reload)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Beenden", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        item.menu = menu
        statusItem = item
    }

    @objc private func openFromMenu() { show() }
    @objc private func reloadIndex() {
        index.reload()
        store.refresh(force: true)
    }
}
