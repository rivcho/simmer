import SimmerCore
import Combine
import SwiftUI

/// Status item + NSPopover. Unlike MenuBarExtra's window, a popover stays anchored to the
/// menu bar icon when its content grows or shrinks (e.g. expanding/collapsing sections).
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let model = ChargeModel()
    private let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    private let popover = NSPopover()
    private var observer: AnyCancellable?
    private var settingsWindow: NSWindow?
    private let glyph = SimmerGlyph.menuBarImage()

    func applicationDidFinishLaunching(_ note: Notification) {
        let host = NSHostingController(rootView: PanelView().environmentObject(model))
        host.sizingOptions = .preferredContentSize
        popover.contentViewController = host
        popover.behavior = .transient
        popover.animates = false

        item.button?.target = self
        item.button?.action = #selector(toggle)
        item.button?.imagePosition = .imageOnly
        model.showSettingsWindow = { [weak self] in self?.showSettings() }
        updateButton()
        logStatusItemPlacement()
        DevSnapshots.run(showSettings: { self.model.openSettings($0) }, showPopover: { self.toggle() },
                         windows: { [self.settingsWindow, self.popover.contentViewController?.view.window] })
        observer = model.objectWillChange.receive(on: RunLoop.main).sink { [weak self] _ in self?.updateButton() }
    }

    /// Logs where the menu bar icon ended up; on notched Macs a crowded menu bar hides new icons behind the notch.
    private func logStatusItemPlacement() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self else { return }
            guard let w = self.item.button?.window, let scr = w.screen ?? NSScreen.main else {
                NSLog("Simmer status item: no window (button=%d)", self.item.button == nil ? 0 : 1)
                return
            }
            let x = w.frame.midX
            let underNotch = scr.auxiliaryTopLeftArea.map { l in
                scr.auxiliaryTopRightArea.map { r in x > l.maxX && x < r.minX } ?? false } ?? false
            if let i = CommandLine.arguments.firstIndex(of: "--capture-status-item"), i + 1 < CommandLine.arguments.count,
               let v = self.item.button, let rep = v.bitmapImageRepForCachingDisplay(in: v.bounds) {
                v.cacheDisplay(in: v.bounds, to: rep)
                try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: CommandLine.arguments[i + 1]))
                NSLog("Simmer status item: image=%@ template=%d buttonBounds=%@", String(describing: v.image?.size),
                      v.image?.isTemplate == true ? 1 : 0, NSStringFromRect(v.bounds))
            }
            NSLog("Simmer status item: frame=%@ screenWidth=%.0f underNotch=%d occluded=%d",
                  NSStringFromRect(w.frame), scr.frame.width, underNotch ? 1 : 0,
                  w.occlusionState.contains(.visible) ? 0 : 1)
        }
    }

    private func updateButton() {
        guard let b = item.button else { return }
        // Same mark as the app icon. Set it by identity, not `image == nil`: on recent macOS a new
        // status button starts with a 1x1 placeholder image, so a nil check would leave it blank.
        if b.image !== glyph { b.image = glyph }
        b.title = ""
        b.toolTip = "Simmer · \(model.battery.percent)% · \(model.stateText)"
    }

    /// Opening Simmer again (Spotlight, Finder, Launchpad) shows Settings. Useful when the menu bar
    /// icon is hidden, e.g. behind the notch on a crowded menu bar.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showSettings()
        return false
    }

    func showSettings() {
        popover.performClose(nil)
        if settingsWindow == nil {
            let host = NSHostingController(rootView: SettingsView().environmentObject(model))
            let w = NSWindow(contentViewController: host)
            w.title = "Simmer Settings"
            w.styleMask = [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView]
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden            // the page title is drawn in the content
            w.titlebarSeparatorStyle = .none
            w.toolbar = NSToolbar()                // taller title row: window buttons centred at 26pt
            w.toolbarStyle = .unified
            w.isMovableByWindowBackground = true
            w.setContentSize(NSSize(width: 700, height: 500))
            w.isReleasedWhenClosed = false
            w.center()
            settingsWindow = w
        }
        NSApp.activate()
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    @objc func toggle() {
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

