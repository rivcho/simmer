import AppKit

/// Development aid: `ChargeManager --snapshot <dir>` renders the popover and every Settings page to PNGs
/// (the app draws its own windows, so no screen-recording permission is needed), then quits.
@MainActor
enum DevSnapshots {
    static func run(showSettings: @escaping (SettingsView.Page) -> Void, showPopover: @escaping () -> Void,
                    windows: @escaping () -> [NSWindow?]) {
        let args = CommandLine.arguments
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return }
        let dir = URL(fileURLWithPath: args[i + 1])
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)

        var steps: [(String, () -> Void, Int)] = [("popover", showPopover, 1)]
        for page in SettingsView.Page.allCases {
            steps.append(("settings-\(page.rawValue.lowercased().replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "&", with: "-"))", { showSettings(page) }, 0))
        }
        func next(_ n: Int) {
            guard n < steps.count else { NSApp.terminate(nil); return }
            let (name, show, windowIndex) = steps[n]
            show()
            if windowIndex == 0, let w = windows()[0] { w.setContentSize(NSSize(width: 720, height: 1150)) }
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) {
                if let view = windows()[windowIndex]?.contentView?.superview ?? windows()[windowIndex]?.contentView,
                   let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) {
                    view.cacheDisplay(in: view.bounds, to: rep)
                    try? rep.representation(using: .png, properties: [:])?.write(to: dir.appendingPathComponent("\(name).png"))
                }
                if windowIndex == 1 { show() }   // close the popover again
                next(n + 1)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0) { next(0) }
    }
}
