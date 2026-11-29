import AppKit

// Plain AppKit entry point. A SwiftUI `App` needs at least one scene, and its placeholder
// `Settings` scene would open an empty window alongside ours, so there is no SwiftUI App here.
MainActor.assumeIsolated {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)   // menu bar only, no Dock icon
    withExtendedLifetime(delegate) { app.run() }
}
