import AppKit

extension TerminalCommandPaletteView {
    /// Commands for saving, opening and deleting workspaces.
    @MainActor var workspaceOptions: [CommandOption] {
        guard let ghostty = (NSApp.delegate as? AppDelegate)?.ghostty else { return [] }
        let store = WorkspaceStore.shared
        let window = surfaceView.window
        var options: [CommandOption] = []
        if let window, window.windowController is TerminalController {
            options.append(CommandOption(
                title: "Workspace: Save Window...",
                description: "Save the tabs, splits and directories of this window.",
                leadingIcon: "square.and.arrow.down"
            ) {
                store.promptSave(window)
            })
        }
        if !ClosedWindows.shared.windows.isEmpty {
            options.append(CommandOption(
                title: "Workspace: Reopen Closed Window",
                description: "Open the last closed window with its tabs.",
                leadingIcon: "arrow.uturn.backward"
            ) {
                ClosedWindows.shared.reopenLast(ghostty)
            })
        }
        for workspace in store.workspaces {
            options.append(CommandOption(
                title: "Workspace: Open \(workspace.name)",
                description: "Open the workspace in a new window.",
                leadingIcon: "square.stack.3d.up"
            ) {
                workspace.open(ghostty)
            })
        }
        for workspace in store.workspaces {
            options.append(CommandOption(
                title: "Workspace: Delete \(workspace.name)...",
                description: "Delete the saved workspace.",
                leadingIcon: "trash"
            ) {
                store.promptDelete(workspace, in: window)
            })
        }
        return options
    }
}
