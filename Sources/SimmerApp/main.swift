import AppKit

// Plain AppKit entry point. A SwiftUI `App` needs at least one scene, and its placeholder
// `Settings` scene would open an empty window alongside ours, so there is no SwiftUI App here.
if let i = CommandLine.arguments.firstIndex(of: "--render-icon"), i + 1 < CommandLine.arguments.count {
    do { try SimmerGlyph.renderIconSet(to: URL(fileURLWithPath: CommandLine.arguments[i + 1])); exit(0) }
    catch { print(error); exit(1) }
}

MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    withExtendedLifetime(delegate) { app.run() }
}
