import AppKit

/// The "Workspaces" submenu of the File menu.
@MainActor
final class WorkspaceMenu: NSObject, NSMenuDelegate {
    private let ghostty: Ghostty.App
    private let store = WorkspaceStore.shared

    init(_ ghostty: Ghostty.App) {
        self.ghostty = ghostty
    }

    func install(after item: NSMenuItem) {
        guard let menu = item.menu else { return }
        let submenu = NSMenu(title: "Workspaces")
        submenu.delegate = self
        submenu.autoenablesItems = false
        let workspaces = NSMenuItem(title: "Workspaces", action: nil, keyEquivalent: "")
        workspaces.submenu = submenu
        menu.insertItem(workspaces, at: menu.index(of: item) + 1)
    }

    /// The window that is saved.
    private var window: NSWindow? {
        guard let window = NSApp.mainWindow, window.windowController is TerminalController else { return nil }
        return window
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let save = item("Save Window as Workspace...", #selector(save(_:)))
        save.isEnabled = window != nil
        menu.addItem(save)
        let reopen = item("Reopen Closed Window", #selector(reopen(_:)))
        reopen.isEnabled = !ClosedWindows.shared.windows.isEmpty
        menu.addItem(reopen)
        guard !store.workspaces.isEmpty else { return }

        menu.addItem(.separator())
        let deleteMenu = NSMenu(title: "Delete")
        for workspace in store.workspaces {
            menu.addItem(item(workspace.name, #selector(open(_:)), workspace))
            deleteMenu.addItem(item(workspace.name, #selector(delete(_:)), workspace))
        }
        menu.addItem(.separator())
        let delete = NSMenuItem(title: "Delete", action: nil, keyEquivalent: "")
        delete.submenu = deleteMenu
        menu.addItem(delete)
    }

    private func item(_ title: String, _ action: Selector, _ workspace: Workspace? = nil) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = workspace
        return item
    }

    @objc private func save(_ sender: NSMenuItem) {
        guard let window else { return }
        store.promptSave(window)
    }

    @objc private func reopen(_ sender: NSMenuItem) {
        ClosedWindows.shared.reopenLast(ghostty)
    }

    @objc private func open(_ sender: NSMenuItem) {
        (sender.representedObject as? Workspace)?.open(ghostty)
    }

    @objc private func delete(_ sender: NSMenuItem) {
        guard let workspace = sender.representedObject as? Workspace else { return }
        store.promptDelete(workspace, in: window)
    }
}
