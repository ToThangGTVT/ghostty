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
        let section: VerticalTabSection
        let info: VerticalTabInfo?

        var controller: TerminalController? {
            window?.windowController as? TerminalController
        }

        func matches(_ query: String) -> Bool {
            [title, info?.directory, section.groupName]
                .contains { $0?.localizedStandardContains(query) ?? false }
        }
    }

    /// Posted when something the sidebars can't observe changed, such as the color of a tab.
    private static let didChange = Notification.Name("com.mitchellh.ghostty.verticalTabsDidChange")

    @Published private(set) var tabs: [Tab] = []
    @Published var backgroundColor: NSColor?
    @Published var filter = ""

    var query: String { filter.trimmingCharacters(in: .whitespaces) }

    var filteredTabs: [Tab] { tabs.filter { $0.matches(query) } }

    /// The names of the groups in this window, in the order they are shown.
    var groupNames: [String] {
        tabs.compactMap(\.section.groupName).reduce(into: []) { names, name in
            if !names.contains(name) { names.append(name) }
        }
    }

    private weak var window: NSWindow?
    private weak var observedGroup: NSWindowTabGroup?
    private var groupCancellable: AnyCancellable?
    private var titleCancellables: Set<AnyCancellable> = []
    private var windowCancellables: Set<AnyCancellable> = []
    private var refreshScheduled = false
    /// The order that we failed to sort, so that we don't endlessly retry.
    private var unsortableOrder: [NSWindow] = []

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
        center.publisher(for: Self.didChange, object: nil)
            .sink { [weak self] _ in self?.scheduleRefresh() }
            .store(in: &windowCancellables)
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

        // Only one of the sidebars may move tabs.
        if let group, group.selectedWindow === window { sortTabs(in: group) }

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
                isSelected: tabWindow === window,
                section: tabWindow.tabInfo?.section ?? .none,
                info: tabWindow.tabInfo)
        }
    }

    // MARK: Actions

    func select(_ tab: Tab) {
        filter = ""
        tab.window?.makeKeyAndOrderFront(nil)
    }

    func newTab() {
        (window?.windowController as? TerminalController)?.newTab(nil)
    }

    /// Stop filtering and return to the terminal.
    func endFiltering() {
        filter = ""
        guard let surface = (window?.windowController as? TerminalController)?.focusedSurface else { return }
        window?.makeFirstResponder(surface)
    }

    func setColor(_ color: TerminalTabColor, for tab: Tab) {
        (tab.window as? TerminalWindow)?.tabColor = color
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    @MainActor func setSection(_ section: VerticalTabSection, for tabs: [Tab]) {
        for tab in tabs { tab.info?.section = section }
        // Sort right away. Otherwise a tab removed from the middle of its group looks like a tab
        // that was moved into the group.
        if let group = window?.tabGroup {
            let windows = group.windows
            let order = VerticalTabsLayout.order(windows.map { $0.tabInfo?.section ?? .none })
            Self.arrange(order.map { windows[$0] }, in: group)
        }
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    @MainActor func promptNewGroup(for tab: Tab) {
        prompt(message: "New Group", button: "Create", value: "") { [weak self] name in
            VerticalTabsSettings.shared.setCollapsed(false, group: name)
            self?.setSection(.group(name), for: [tab])
        }
    }

    @MainActor func promptRename(group: String) {
        prompt(message: "Rename Group", button: "Rename", value: group) { [weak self] name in
            guard let self, name != group else { return }
            let settings = VerticalTabsSettings.shared
            settings.setCollapsed(settings.collapsedGroups.contains(group), group: name)
            setSection(.group(name), for: tabs(in: group))
        }
    }

    func tabs(in group: String) -> [Tab] {
        tabs.filter { $0.section == .group(group) }
    }

    @MainActor private func prompt(
        message: String,
        button: String,
        value: String,
        completion: @escaping (String) -> Void
    ) {
        guard let window else { return }
        NSAlert.promptForText(message: message, button: button, value: value, in: window, completion: completion)
    }

    /// Drop a tab below the given row, or at the top if it is nil.
    @MainActor func drop(_ tab: Tab, after target: VerticalTabsLayout.Item?) {
        // Something else may have changed the tabs during the drag.
        guard let index = tabs.firstIndex(where: { $0.id == tab.id }),
              let group = window?.tabGroup,
              group.windows.elementsEqual(tabs.map(\.window), by: { $0 === $1 }) else { return }

        let (order, section) = VerticalTabsLayout.drop(
            index,
            after: target,
            sections: tabs.map(\.section),
            collapsed: VerticalTabsSettings.shared.collapsedGroups)
        let windows = order.compactMap { tabs[$0].window }
        guard windows.count == tabs.count else { return }
        tab.info?.section = section
        Self.arrange(windows, in: group)
        NotificationCenter.default.post(name: Self.didChange, object: nil)
    }

    // MARK: Order

    @MainActor private func sortTabs(in group: NSWindowTabGroup) {
        let windows = group.windows
        guard windows.count > 1 else { return }

        var sections = windows.map { $0.tabInfo?.section ?? .none }
        if let selected = windows.firstIndex(where: { $0 === group.selectedWindow }),
           let name = VerticalTabsLayout.surroundingGroup(of: selected, in: sections) {
            sections[selected] = .group(name)
            windows[selected].tabInfo?.section = .group(name)
        }

        let sorted = VerticalTabsLayout.order(sections).map { windows[$0] }
        guard sorted != windows, unsortableOrder != windows else { return }
        Self.arrange(sorted, in: group)
        unsortableOrder = group.windows == sorted ? [] : group.windows
    }

    /// Move the tabs of a group so that they are in the given order.
    private static func arrange(_ windows: [NSWindow], in group: NSWindowTabGroup) {
        // A single moved tab must not be handled as if all tabs that it passes were moved.
        let current = group.windows
        guard current != windows, Set(current) == Set(windows) else { return }
        let start = zip(current, windows).prefix { $0 === $1 }.count
        let end = windows.count - zip(current.reversed(), windows.reversed()).prefix { $0 === $1 }.count
        if current[start] === windows[end - 1],
           current[(start + 1)..<end].elementsEqual(windows[start..<(end - 1)]) {
            move(current[start], to: end - 1, in: group)
            return
        }

        for (index, window) in windows.enumerated() where group.windows[index] !== window {
            move(window, to: index, in: group)
            // AppKit refused to move it.
            guard group.windows.count == windows.count, group.windows[index] === window else { return }
        }
    }

    private static func move(_ moved: NSWindow, to: Int, in group: NSWindowTabGroup) {
        let windows = group.windows
        guard let from = windows.firstIndex(of: moved), to != from else { return }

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
