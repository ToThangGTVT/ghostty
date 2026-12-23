import AppKit

/// Windows that were closed as a whole. Only closing a tab deletes it, so these windows open again
/// with the next launch or when clicking the Dock icon while no window is open. The contents of the
/// terminals are never saved, since they may contain secrets.
@MainActor
final class ClosedWindows {
    static let shared = ClosedWindows(defaults: .ghostty)

    private static let key = "ClosedWindows"
    private let defaults: UserDefaults

    /// The most recently closed window is last.
    private(set) var windows: [Workspace] {
        didSet { defaults.set(try? JSONEncoder().encode(windows), forKey: Self.key) }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        windows = defaults.data(forKey: Self.key)
            .flatMap { try? JSONDecoder().decode([Workspace].self, from: $0) } ?? []
    }

    /// Remember a window with all of its tabs, or only a single tab, that is about to close.
    func add(_ window: NSWindow, onlyTab: Bool = false) {
        guard isEnabled, let workspace = Workspace(
            name: "", window: window, onlyTab: onlyTab, savesIDs: true) else { return }
        add(workspace)
    }

    func add(_ workspace: Workspace) {
        windows.append(workspace)
    }

    /// Forget the windows containing any of the terminals, because closing them was undone.
    func discard(containing surfaces: some Sequence<Ghostty.SurfaceView>) {
        discard(containing: Set(surfaces.map(\.id)))
    }

    func discard(containing ids: Set<UUID>) {
        let kept = windows.filter { ids.isDisjoint(with: $0.surfaceIDs) }
        if kept.count != windows.count { windows = kept }
    }

    func reopenLast(_ ghostty: Ghostty.App) {
        windows.popLast()?.open(ghostty)
    }

    /// Returns false if there are no closed windows.
    @discardableResult
    func reopenAll(_ ghostty: Ghostty.App) -> Bool {
        guard isEnabled, !windows.isEmpty else { return false }
        let closed = windows
        windows = []
        closed.forEach { $0.open(ghostty) }
        return true
    }

    private var isEnabled: Bool {
        (NSApp.delegate as? AppDelegate)?.ghostty.config.windowSaveState != "never"
    }
}
