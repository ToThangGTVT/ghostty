import AppKit
import Combine

/// The tabs shown in the sidebar of a single window. The native tab group remains the source of
/// truth, this only mirrors it.
final class VerticalTabsModel: ObservableObject {
    struct Tab: Identifiable {
        let id: ObjectIdentifier
        /// Weak so that the sidebar never keeps a closed tab alive.
        weak var window: NSWindow?
        let title: String
        let color: TerminalTabColor
        let shortcut: String?
        let isSelected: Bool

        var controller: TerminalController? {
            window?.windowController as? TerminalController
        }
    }

    @Published private(set) var tabs: [Tab] = []
    @Published var backgroundColor: NSColor?

    private weak var window: NSWindow?
    private weak var observedGroup: NSWindowTabGroup?
    private var groupCancellable: AnyCancellable?
    private var titleCancellables: Set<AnyCancellable> = []
    private var windowCancellables: Set<AnyCancellable> = []
    private var refreshScheduled = false

    func attach(to window: NSWindow) {
        guard self.window !== window else { return }
        self.window = window

        // Only the selected tab's window is visible and it becomes key or main when it is
        // selected, so this catches any change KVO missed, such as moving to another tab group.
        let center = NotificationCenter.default
        windowCancellables = []
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification] {
            center.publisher(for: name, object: window)
                .sink { [weak self] _ in self?.scheduleRefresh() }
                .store(in: &windowCancellables)
        }
        center.publisher(for: .ghosttyConfigDidChange, object: nil)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &windowCancellables)

        scheduleRefresh()
    }

    /// Refresh on the next main queue turn. The tab group is inconsistent while AppKit is changing
    /// it, and replacing a KVO observation from within its own callback leaks the window.
    func scheduleRefresh() {
        guard !refreshScheduled else { return }
        refreshScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            refreshScheduled = false
            refresh()
        }
    }

    @MainActor private func refresh() {
        guard let window else { return }

        let group = window.tabGroup
        if group == nil || group !== observedGroup {
            groupCancellable = group?.publisher(for: \.windows, options: [.new])
                .sink { [weak self] _ in self?.scheduleRefresh() }
            observedGroup = group
        }

        (window as? TerminalWindow)?.hideNativeTabBarIfNeeded()

        var windows = group?.windows ?? []
        if windows.isEmpty { windows = [window] }

        titleCancellables = []
        for tabWindow in windows {
            tabWindow.publisher(for: \.title, options: [.new])
                .sink { [weak self] _ in self?.scheduleRefresh() }
                .store(in: &titleCancellables)
        }

        let config = (NSApp.delegate as? AppDelegate)?.ghostty.config
        tabs = windows.enumerated().map { index, tabWindow in
            Tab(
                id: ObjectIdentifier(tabWindow),
                window: tabWindow,
                title: tabWindow.title,
                color: (tabWindow as? TerminalWindow)?.tabColor ?? .none,
                shortcut: index < 9
                    ? config?.keyboardShortcut(for: "goto_tab:\(index + 1)").map { "\($0)" }
                    : nil,
                // A window is only visible while it is the selected tab.
                isSelected: tabWindow === window)
        }
    }

    // MARK: Actions

    func select(_ tab: Tab) {
        tab.window?.makeKeyAndOrderFront(nil)
    }

    func newTab() {
        (window?.windowController as? TerminalController)?.newTab(nil)
    }

    func setColor(_ color: TerminalTabColor, for tab: Tab) {
        (tab.window as? TerminalWindow)?.tabColor = color
        scheduleRefresh()
    }

    /// The index a tab ends up at when moved by the given number of positions.
    static func destination(from index: Int, by amount: Int, count: Int) -> Int {
        min(max(index + amount, 0), count - 1)
    }

    /// Move a tab by the given number of positions, clamped to the ends of the list.
    func move(_ tab: Tab, by amount: Int) {
        guard let moved = tab.window,
              let group = moved.tabGroup,
              let from = group.windows.firstIndex(of: moved) else { return }
        let windows = group.windows
        let to = Self.destination(from: from, by: amount, count: windows.count)
        guard to != from else { return }

        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        defer { NSAnimationContext.endGrouping() }

        guard moved === group.selectedWindow else {
            group.removeWindow(moved)
            windows[to].addTabbedWindowSafely(moved, ordered: to < from ? .below : .above)
            return
        }

        // Removing the selected tab makes AppKit briefly show a neighbor, so move the tabs we
        // pass over to our other side instead.
        if to < from {
            for passed in windows[to..<from].reversed() {
                group.removeWindow(passed)
                moved.addTabbedWindowSafely(passed, ordered: .above)
            }
        } else {
            for passed in windows[(from + 1)...to] {
                group.removeWindow(passed)
                moved.addTabbedWindowSafely(passed, ordered: .below)
            }
        }
    }
}
