import AppKit

/// Randloses, schwebendes Panel. "nonactivating" = nimmt Tastatureingaben an,
/// ohne die gerade aktive App in den Hintergrund zu schicken (wie Spotlight).
final class TheiaPanel: NSPanel {
    static let size = NSSize(width: 1080, height: 720)

    init(contentView: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: Self.size),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        backgroundColor = .clear
        isOpaque = false
        hasShadow = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false

        // Hülle ohne Zuschnitt, damit das Glow außen sichtbar bleibt. Der Inhalt selbst bleibt rund.
        let wrap = NSView(frame: NSRect(origin: .zero, size: Self.size))
        wrap.wantsLayer = true
        wrap.layer?.masksToBounds = false
        wrap.layer?.shadowColor = NSColor.white.cgColor
        wrap.layer?.shadowOpacity = 0.16
        wrap.layer?.shadowRadius = 10
        wrap.layer?.shadowOffset = .zero

        contentView.frame = wrap.bounds
        contentView.autoresizingMask = [.width, .height]
        contentView.wantsLayer = true
        contentView.layer?.cornerRadius = 14
        contentView.layer?.cornerCurve = .continuous
        contentView.layer?.masksToBounds = true
        contentView.layer?.borderWidth = 1
        contentView.layer?.borderColor = NSColor.white.withAlphaComponent(0.14).cgColor
        wrap.addSubview(contentView)
        self.contentView = wrap
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
