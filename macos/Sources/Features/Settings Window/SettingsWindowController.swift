import AppKit
import SwiftUI

/// The window to edit all configuration options.
@MainActor final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    private static var shared: SettingsWindowController?

    private let model: SettingsModel

    /// Show the settings instead of opening the given configuration file in an editor.
    /// Returns true if the settings are shown.
    nonisolated static func open(path: String, app: Ghostty.App) -> Bool {
        // Menu items and libghostty actions are always handled on the main thread.
        MainActor.assumeIsolated {
            show(path: path) { [weak app] in app?.reloadConfig() }
        }
        return true
    }

    private static func show(path: String, reload: @escaping () -> Void) {
        let controller = shared ?? SettingsWindowController(
            model: SettingsModel(url: URL(fileURLWithPath: path), reload: reload))
        shared = controller
        controller.model.refresh()
        controller.showWindow(nil)
        controller.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private init(model: SettingsModel) {
        self.model = model
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 860, height: 620),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false)
        super.init(window: window)
        window.title = "Settings"
        window.tabbingMode = .disallowed
        window.isRestorable = false
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentViewController = NSHostingController(rootView: SettingsWindowView(model: model))
        window.setContentSize(NSSize(width: 860, height: 620))
        window.contentMinSize = NSSize(width: 680, height: 420)
        window.center()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // The "Close" and "Close Window" menu items.
    @IBAction func close(_ sender: Any) {
        window?.performClose(sender)
    }

    @IBAction func closeWindow(_ sender: Any) {
        window?.performClose(sender)
    }

    func windowDidBecomeKey(_ notification: Notification) {
        // The file may have been edited while we were in the background.
        model.refresh()
    }

    func windowWillClose(_ notification: Notification) {
        // Commit a text field that is still being edited.
        window?.makeFirstResponder(nil)
        Self.shared = nil
    }
}
