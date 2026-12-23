import AppKit

/// The saved workspaces.
final class WorkspaceStore {
    static let shared = WorkspaceStore(defaults: .ghostty)

    private static let key = "Workspaces"
    private let defaults: UserDefaults

    /// Sorted by name.
    private(set) var workspaces: [Workspace]

    init(defaults: UserDefaults) {
        self.defaults = defaults
        guard let data = defaults.data(forKey: Self.key) else {
            workspaces = []
            return
        }
        do {
            workspaces = try JSONDecoder().decode([Workspace].self, from: data)
        } catch {
            AppDelegate.logger.error("failed to load workspaces: \(error, privacy: .public)")
            workspaces = []
        }
    }

    func workspace(named name: String) -> Workspace? {
        workspaces.first { $0.name == name }
    }

    /// Save a workspace, replacing the one with the same name.
    func save(_ workspace: Workspace) {
        workspaces.removeAll { $0.name == workspace.name }
        workspaces.append(workspace)
        workspaces.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        write()
    }

    func delete(named name: String) {
        workspaces.removeAll { $0.name == name }
        write()
    }

    private func write() {
        do {
            defaults.set(try JSONEncoder().encode(workspaces), forKey: Self.key)
        } catch {
            AppDelegate.logger.error("failed to save workspaces: \(error, privacy: .public)")
        }
    }
}

// MARK: UI

@MainActor
extension WorkspaceStore {
    /// Ask for a name and save the window.
    func promptSave(_ window: NSWindow) {
        NSAlert.promptForText(
            message: "Save Workspace",
            informativeText: "Saves the tabs, splits and directories of this window. Running programs aren't saved.",
            button: "Save",
            value: "",
            in: window
        ) { [weak self] name in
            guard let self, let workspace = Workspace(name: name, window: window) else { return }
            guard self.workspace(named: name) != nil else {
                save(workspace)
                return
            }
            confirm("Replace the workspace \u{201C}\(name)\u{201D}?", button: "Replace", in: window) {
                self.save(workspace)
            }
        }
    }

    func promptDelete(_ workspace: Workspace, in window: NSWindow?) {
        confirm("Delete the workspace \u{201C}\(workspace.name)\u{201D}?", button: "Delete", in: window) {
            self.delete(named: workspace.name)
        }
    }

    private func confirm(
        _ message: String,
        button: String,
        in window: NSWindow?,
        action: @escaping () -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = "This can't be undone."
        alert.addButton(withTitle: button).hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        guard let window else {
            if alert.runModal() == .alertFirstButtonReturn { action() }
            return
        }
        // The sheet with the name may still be closing.
        DispatchQueue.main.async {
            alert.beginSheetModal(for: window) { response in
                if response == .alertFirstButtonReturn { action() }
            }
        }
    }
}
