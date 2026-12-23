import AppKit

/// A saved window: its tabs, their splits and the directory of every terminal. This doesn't use the
/// format of the window restoration because that also saves the identity of the terminals, so
/// opening it twice would result in duplicates.
struct Workspace: Codable, Equatable, Identifiable {
    struct Tab: Codable, Equatable {
        let title: String?
        let color: TerminalTabColor
        let section: VerticalTabSection
        let layout: Layout
        /// The index of the focused terminal in the layout.
        let focused: Int
    }

    indirect enum Layout: Codable, Equatable {
        /// The identifier of the original terminal is only set for closed windows.
        case terminal(directory: String?, id: UUID? = nil)
        case split(isVertical: Bool, ratio: Double, first: Layout, second: Layout)
    }

    let name: String
    let size: CGSize?
    let selectedTab: Int
    let tabs: [Tab]

    var id: String { name }
}

extension Workspace.Layout {
    init<View>(_ node: SplitTree<View>.Node, terminal: (View) -> (directory: String?, id: UUID?)) {
        switch node {
        case .leaf(let view):
            let (directory, id) = terminal(view)
            self = .terminal(directory: directory, id: id)
        case .split(let split):
            self = .split(
                isVertical: split.direction == .vertical,
                ratio: split.ratio,
                first: .init(split.left, terminal: terminal),
                second: .init(split.right, terminal: terminal))
        }
    }

    func node<View>(makeView: (String?) -> View) -> SplitTree<View>.Node {
        switch self {
        case .terminal(let directory, _):
            return .leaf(view: makeView(directory))
        case .split(let isVertical, let ratio, let first, let second):
            return .split(.init(
                direction: isVertical ? .vertical : .horizontal,
                ratio: ratio,
                left: first.node(makeView: makeView),
                right: second.node(makeView: makeView)))
        }
    }
}

extension Workspace.Layout {
    var surfaceIDs: [UUID] {
        switch self {
        case .terminal(_, let id): id.map { [$0] } ?? []
        case .split(_, _, let first, let second): first.surfaceIDs + second.surfaceIDs
        }
    }
}

extension Workspace {
    var surfaceIDs: [UUID] { tabs.flatMap(\.layout.surfaceIDs) }
}

// MARK: Windows

@MainActor
extension Workspace {
    init?(name: String, window: NSWindow, onlyTab: Bool = false, savesIDs: Bool = false) {
        let windows = onlyTab ? [window] : window.tabGroup?.windows ?? [window]
        let controllers = windows.compactMap { $0.windowController as? TerminalController }
        let saved: [(controller: TerminalController, tab: Tab)] = controllers.compactMap { controller in
            guard let root = controller.surfaceTree.root else { return nil }
            let focused = controller.surfaceTree.firstIndex { $0 === controller.focusedSurface }
            return (controller, Tab(
                title: controller.titleOverride,
                color: (controller.window as? TerminalWindow)?.tabColor ?? .none,
                section: controller.tabInfo.section,
                layout: .init(root) { surface in
                    (surface.pwd, savesIDs ? surface.id : nil)
                },
                focused: focused ?? 0))
        }
        guard !saved.isEmpty else { return nil }

        self.name = name
        size = window.contentView?.frame.size
        selectedTab = saved.firstIndex { $0.controller.window === window } ?? 0
        tabs = saved.map(\.tab)
    }

    /// Open this workspace in a new window.
    func open(_ ghostty: Ghostty.App) {
        guard let app = ghostty.app else { return }
        let opened = tabs.map { tab in
            let root: SplitTree<Ghostty.SurfaceView>.Node = tab.layout.node { directory in
                var config = Ghostty.SurfaceConfiguration()
                config.workingDirectory = directory
                return Ghostty.SurfaceView(app, baseConfig: config)
            }

            let controller = TerminalController(ghostty, withSurfaceTree: .init(root: root, zoomed: nil))
            (controller.window as? TerminalWindow)?.tabColor = tab.color
            controller.titleOverride = tab.title
            controller.tabInfo.section = tab.section
            let surfaces = Array(controller.surfaceTree)
            let focused = surfaces.indices.contains(tab.focused) ? surfaces[tab.focused] : surfaces[0]
            controller.focusedSurface = focused
            return (controller: controller, focused: focused)
        }
        let controllers = opened.map(\.controller)

        // AppKit may add a window to the tabs of the key window if we show it right away, see
        // TerminalController.newWindow.
        let parent = TerminalController.preferredParent?.window
        DispatchQueue.main.async {
            present(controllers, parent: parent)
            for (controller, focused) in opened where controller.surfaceTree.isSplit {
                Self.restoreFocus(to: focused, in: controller)
            }
        }
    }

    /// SwiftUI focuses the first split at some point after a window opens, so keep correcting the
    /// focus for a moment.
    private static func restoreFocus(
        to surface: Ghostty.SurfaceView,
        in controller: TerminalController,
        attempts: Int = 15
    ) {
        guard attempts > 0, controller.surfaceTree.contains(surface) else { return }
        // Don't take the focus from anything else, such as a text field.
        if let window = surface.window, window.firstResponder !== surface,
           window.firstResponder === window || window.firstResponder is Ghostty.SurfaceView {
            window.makeFirstResponder(surface)
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
            restoreFocus(to: surface, in: controller, attempts: attempts - 1)
        }
    }

    private func present(_ controllers: [TerminalController], parent: NSWindow?) {
        guard let first = controllers.first, let window = first.window else { return }
        first.showWindowSafely(nil)
        if let group = window.tabGroup, group.windows.count > 1 { group.removeWindow(window) }

        if let size { window.setContentSize(size) }
        if let parent, !parent.styleMask.contains(.fullScreen) {
            window.setFrameTopLeftPoint(NSPoint(x: parent.frame.minX + 24, y: parent.frame.maxY - 24))
        }
        window.constrainToScreen()

        var last = window
        for controller in controllers.dropFirst() {
            guard let tab = controller.window else { continue }
            if tab.tabbingMode == .disallowed || !last.addTabbedWindowSafely(tab, ordered: .above) {
                controller.showWindowSafely(nil)
            } else {
                last = tab
            }
        }

        let selected = controllers.indices.contains(selectedTab) ? controllers[selectedTab] : first
        selected.window?.makeKeyAndOrderFront(nil)
        for controller in controllers {
            controller.relabelTabs()
            if let surface = controller.focusedSurface, !controller.surfaceTree.isSplit {
                Ghostty.moveFocus(to: surface)
            }
        }
        NSApp.activate(ignoringOtherApps: true)
    }
}
