import AppKit
import Combine

/// What is going on in a tab, across all of its splits.
enum VerticalTabStatus: Equatable {
    case attention
    case failed
    case paused
    case progress(Int)
    case succeeded

    /// The most important status, or nil if there is nothing to show.
    init?(
        bell: Bool,
        progress: [Ghostty.Action.ProgressReport],
        commands: [Ghostty.OSSurfaceView.CommandState]
    ) {
        let isFailed = commands.contains {
            if case .finished(let code?) = $0 { return code != 0 }
            return false
        }
        let isSucceeded = commands.contains {
            if case .finished = $0 { return true }
            return false
        }

        if bell {
            self = .attention
        } else if isFailed || progress.contains(where: { $0.state == .error }) {
            self = .failed
        } else if progress.contains(where: { $0.state == .pause }) {
            self = .paused
        } else if let percent = progress.filter({ $0.state == .set }).compactMap(\.progress).min() {
            self = .progress(Int(percent))
        } else if isSucceeded {
            self = .succeeded
        } else {
            return nil
        }
    }

    var label: String {
        switch self {
        case .attention: "Needs attention"
        case .failed: "Failed"
        case .paused: "Paused"
        case .progress(let percent): "\(percent)% done"
        case .succeeded: "Finished"
        }
    }
}

/// The information the sidebar shows for a tab. Every tab has a single one that is shared by the
/// sidebars of all tabs in the window.
final class VerticalTabInfo: ObservableObject {
    @Published private(set) var status: VerticalTabStatus?
    /// The directory of the focused terminal, for the tooltip and the filter.
    @Published private(set) var directory: String?

    /// Set by the sidebar and saved with the window.
    @Published var section: VerticalTabSection = .none {
        didSet {
            guard section != oldValue else { return }
            controller?.invalidateRestorableState()
        }
    }

    private weak var controller: TerminalController?
    private var cancellables: Set<AnyCancellable> = []
    private var updateScheduled = false

    func attach(to controller: TerminalController) {
        self.controller = controller
        let changes: [AnyPublisher<Void, Never>] = [
            controller.surfaceValuesPublisher(valueKeyPath: \.pwd, publisherKeyPath: \.$pwd)
                .map { _ in }.eraseToAnyPublisher(),
            controller.surfaceValuesPublisher(valueKeyPath: \.progressReport, publisherKeyPath: \.$progressReport)
                .map { _ in }.eraseToAnyPublisher(),
            controller.surfaceValuesPublisher(valueKeyPath: \.commandState, publisherKeyPath: \.$commandState)
                .map { _ in }.eraseToAnyPublisher(),
            controller.$bell.map { _ in }.eraseToAnyPublisher(),
        ]
        Publishers.MergeMany(changes)
            .sink { [weak self] in self?.scheduleUpdate() }
            .store(in: &cancellables)
    }

    /// Update on the next main queue turn, since publishers emit before the value is set.
    func scheduleUpdate() {
        guard !updateScheduled else { return }
        updateScheduled = true
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            updateScheduled = false
            update()
        }
    }

    private func update() {
        guard let controller else { return }
        let surfaces = Array(controller.surfaceTree)

        let status = VerticalTabStatus(
            bell: controller.bell,
            progress: surfaces.compactMap(\.progressReport),
            commands: surfaces.map(\.commandState))
        if status != self.status { self.status = status }

        let focused = controller.focusedSurface.flatMap { surfaces.contains($0) ? $0 : nil }
        let directory = (focused ?? surfaces.first)?.pwd.flatMap { $0.isEmpty ? nil : $0 }
        if directory != self.directory { self.directory = directory }
    }

    /// The user is looking at the tab.
    func acknowledge() {
        controller?.surfaceTree.forEach { $0.acknowledgeFinishedCommand() }
    }

    /// New tabs open next to the current one, so they belong to the same group.
    func inheritSection(from parent: VerticalTabInfo) {
        guard parent.section.groupName != nil,
              controller?.ghostty.config.windowNewTabPosition != "end" else { return }
        section = parent.section
    }
}

extension NSWindow {
    /// The sidebar information if this is a terminal window.
    var tabInfo: VerticalTabInfo? {
        (windowController as? TerminalController)?.tabInfo
    }

    /// True if this tab is pinned in the sidebar.
    var isPinnedTab: Bool {
        usesVerticalTabs && tabInfo?.section == .pinned
    }
}
