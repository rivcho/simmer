import AppKit
import SwiftUI

/// A borderless, rounded panel shown under the menu bar icon (like Control Center's modules).
/// Replaces NSPopover so the background can be properly opaque edge to edge, and so the panel stays
/// pinned under the menu bar while its content grows or shrinks.
@MainActor
final class StatusPanel: NSObject, NSWindowDelegate {
    private let panel: KeyablePanel
    private let host: ResizingHostingView<AnyView>
    private weak var anchor: NSStatusBarButton?
    private var outsideClickMonitor: Any?

    static let cornerRadius: CGFloat = 16
    static let gapBelowMenuBar: CGFloat = 6

    var isShown: Bool { panel.isVisible }
    var window: NSWindow { panel }

    init<Content: View>(@ViewBuilder content: () -> Content) {
        host = ResizingHostingView(rootView: AnyView(content()))
        panel = KeyablePanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
                             backing: .buffered, defer: true)
        super.init()

        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .transient, .fullScreenAuxiliary, .ignoresCycle]
        panel.isReleasedWhenClosed = false
        panel.hidesOnDeactivate = false
        panel.delegate = self

        // Frosted base + rounded clipping; the SwiftUI content adds an opaque tint on top.
        let effect = NSVisualEffectView()
        effect.material = .popover
        effect.blendingMode = .behindWindow
        effect.state = .active
        // A behind-window blur ignores layer corner masks (it fills the full rect, leaving square
        // corners and a square shadow); maskImage is what actually clips the material and the shadow.
        effect.maskImage = Self.roundedMask(radius: Self.cornerRadius)
        effect.wantsLayer = true
        effect.layer?.cornerRadius = Self.cornerRadius
        effect.layer?.cornerCurve = .continuous
        effect.layer?.masksToBounds = true
        effect.layer?.borderWidth = 0.5
        effect.layer?.borderColor = NSColor.separatorColor.cgColor

        host.translatesAutoresizingMaskIntoConstraints = false
        effect.addSubview(host)
        NSLayoutConstraint.activate([
            host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
            host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
            host.topAnchor.constraint(equalTo: effect.topAnchor),
            host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
        ])
        panel.contentView = effect
        panel.onCancel = { [weak self] in self?.close() }
        host.onSizeChange = { [weak self] in self?.relayout() }
    }

    func show(below button: NSStatusBarButton) {
        anchor = button
        relayout()
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
    }

    var onClose: (() -> Void)?

    func close() {
        guard panel.isVisible else { return }
        onClose?()
        panel.orderOut(nil)
        if let m = outsideClickMonitor { NSEvent.removeMonitor(m); outsideClickMonitor = nil }
    }

    func windowDidResignKey(_ notification: Notification) { close() }

    /// Sizes the panel to its content, centred under the icon, top edge pinned under the menu bar.
    private func relayout() {
        guard let button = anchor, let buttonWindow = button.window,
              let screen = buttonWindow.screen ?? NSScreen.main else { return }
        let size = host.fittingSize
        let iconFrame = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let visible = screen.visibleFrame
        var x = iconFrame.midX - size.width / 2
        x = min(max(x, visible.minX + 8), visible.maxX - size.width - 8)
        let top = iconFrame.minY - Self.gapBelowMenuBar
        panel.setFrame(NSRect(x: x, y: top - size.height, width: size.width, height: size.height), display: true)
        panel.invalidateShadow()
    }

    /// Stretchable rounded-rect image used as the visual effect view's mask.
    private static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

/// Borderless panels can't become key by default; this one can (so controls take focus) and closes on Esc.
final class KeyablePanel: NSPanel {
    var onCancel: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
}

/// Hosting view that reports intrinsic size changes, so the panel can follow its content.
final class ResizingHostingView<Content: View>: NSHostingView<Content> {
    var onSizeChange: (() -> Void)?
    override func invalidateIntrinsicContentSize() {
        super.invalidateIntrinsicContentSize()
        DispatchQueue.main.async { [weak self] in self?.onSizeChange?() }
    }
}
