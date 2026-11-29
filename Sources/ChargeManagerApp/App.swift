import ChargeCore
import Combine
import SwiftUI

@main
struct ChargeManagerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    var body: some Scene { Settings { EmptyView() } }
}

/// Status item + NSPopover. Unlike MenuBarExtra's window, a popover stays anchored to the
/// menu bar icon when its content grows or shrinks (e.g. expanding/collapsing sections).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ChargeModel()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var observer: AnyCancellable?
    private var settingsWindow: NSWindow?

    func applicationDidFinishLaunching(_ note: Notification) {
        let host = NSHostingController(rootView: PanelView().environmentObject(model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        model.openSettings = { [weak self] in self?.showSettings() }
        updateButton()
        observer = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateButton() }
    }

    private func updateButton() {
        guard let b = item.button else { return }
        // ~19pt tall: fills the menu bar like other apps' icons (the default symbol size is only 15pt).
        let image = NSImage(systemSymbolName: model.menuBarSymbol, accessibilityDescription: "ChargeManager")?
            .withSymbolConfiguration(.init(pointSize: 16, weight: .regular, scale: .medium))
        image?.isTemplate = true
        b.image = image
        b.title = ""
        b.toolTip = "ChargeManager · \(model.battery.percent)% · \(model.stateText)"
    }

    func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(model))
            let w = NSWindow(contentViewController: host)
            w.title = "ChargeManager Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.toolbarStyle = .unified
            w.setContentSize(NSSize(width: 680, height: 480))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc private func toggle() {
        if popover.isShown {
            popover.performClose(nil)
        } else if let b = item.button {
            model.refresh()
            model.checkHelperVersion()
            popover.show(relativeTo: b.bounds, of: b, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
        }
    }
}
