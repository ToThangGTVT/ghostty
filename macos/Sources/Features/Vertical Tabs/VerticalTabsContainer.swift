import AppKit
import Combine
import SwiftUI

/// A terminal container that shows a sidebar with the window's tabs next to the terminal when
/// `macos-tabs-location` is `left` or `right`. It otherwise behaves exactly like its superclass.
final class VerticalTabsContainer: TerminalViewContainer {
    /// The location is fixed for the lifetime of the window, like the titlebar style.
    let location: Ghostty.Config.MacOSTabsLocation

    private let model = VerticalTabsModel()
    private let settings = VerticalTabsSettings.shared
    private var settingsCancellable: AnyCancellable?
    private var sidebar: NSView?
    private var handle: NSView?
    private var sidebarWidth: NSLayoutConstraint?
    private var terminalInset: NSLayoutConstraint?

    override init<Root: View>(@ViewBuilder rootView: () -> Root) {
        location = (NSApp.delegate as? AppDelegate)?.ghostty.config.effectiveTabsLocation ?? .top
        super.init(rootView: rootView)
        guard location != .top else { return }

        // At this point the only constraints are the ones pinning the terminal to our edges.
        let edge: NSLayoutConstraint.Attribute = location == .left ? .leading : .trailing
        terminalInset = constraints.first { $0.firstAttribute == edge }
        setupSidebar()

        settingsCancellable = settings.$width.combineLatest(settings.$isVisible)
            .sink { [weak self] width, isVisible in
                self?.applyWidth(isVisible ? width : 0)
            }
    }

    private func setupSidebar() {
        let sidebar = NSHostingView(rootView: VerticalTabsView(model: model))
        // Our constraints fully determine the size, the content must not affect the window.
        sidebar.sizingOptions = []

        let handle = VerticalTabsResizeHandle(location: location, settings: settings)
        let separator = VerticalTabsTitlebarSeparator()
        for view in [sidebar, handle, separator] {
            view.translatesAutoresizingMaskIntoConstraints = false
            view.clipsToBounds = true
            addSubview(view)
        }

        let width = sidebar.widthAnchor.constraint(equalToConstant: settings.effectiveWidth)
        NSLayoutConstraint.activate([
            width,
            sidebar.topAnchor.constraint(equalTo: topAnchor),
            sidebar.bottomAnchor.constraint(equalTo: bottomAnchor),
            handle.topAnchor.constraint(equalTo: topAnchor),
            handle.bottomAnchor.constraint(equalTo: bottomAnchor),
            handle.widthAnchor.constraint(equalToConstant: 5),
            separator.topAnchor.constraint(equalTo: safeAreaLayoutGuide.topAnchor),
            separator.leadingAnchor.constraint(equalTo: leadingAnchor),
            separator.trailingAnchor.constraint(equalTo: trailingAnchor),
            separator.heightAnchor.constraint(equalToConstant: 1),
        ] + (location == .left ? [
            sidebar.leadingAnchor.constraint(equalTo: leadingAnchor),
            handle.trailingAnchor.constraint(equalTo: sidebar.trailingAnchor),
        ] : [
            sidebar.trailingAnchor.constraint(equalTo: trailingAnchor),
            handle.leadingAnchor.constraint(equalTo: sidebar.leadingAnchor),
        ]))

        self.sidebar = sidebar
        self.handle = handle
        sidebarWidth = width
    }

    private func applyWidth(_ width: CGFloat) {
        sidebar?.isHidden = width == 0
        handle?.isHidden = width == 0
        sidebarWidth?.constant = width
        terminalInset?.constant = location == .left ? width : -width
        invalidateIntrinsicContentSize()
    }

    // MARK: TerminalViewContainer

    override var intrinsicContentSize: NSSize {
        var size = super.intrinsicContentSize
        if location != .top, size.width != NSView.noIntrinsicMetric {
            size.width += settings.effectiveWidth
        }
        return size
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        guard location != .top, let window else { return }
        model.attach(to: window)
    }

    override func ghosttyConfigDidChange(_ config: Ghostty.Config, preferredBackgroundColor: NSColor?) {
        super.ghosttyConfigDidChange(config, preferredBackgroundColor: preferredBackgroundColor)
        guard location != .top else { return }

        // With glass the background is drawn behind the whole container.
        let color = config.backgroundBlur.isGlassStyle
            ? NSColor.clear
            : preferredBackgroundColor ?? NSColor(config.backgroundColor)
        guard color != model.backgroundColor else { return }
        if model.backgroundColor == nil {
            model.backgroundColor = color
        } else {
            // This can be called while SwiftUI is rendering.
            DispatchQueue.main.async { [model] in model.backgroundColor = color }
        }
    }
}

/// A thin line between the titlebar and the content, matching the one next to the sidebar.
private final class VerticalTabsTitlebarSeparator: NSView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        bounds.fill()
    }
}

/// Dragging this resizes the sidebar.
private final class VerticalTabsResizeHandle: NSView {
    private let location: Ghostty.Config.MacOSTabsLocation
    private let settings: VerticalTabsSettings
    private var dragStart: (x: CGFloat, width: CGFloat)?

    init(location: Ghostty.Config.MacOSTabsLocation, settings: VerticalTabsSettings) {
        self.location = location
        self.settings = settings
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var mouseDownCanMoveWindow: Bool { false }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.setFill()
        NSRect(x: location == .left ? bounds.maxX - 1 : 0, y: 0, width: 1, height: bounds.height).fill()
    }

    override func resetCursorRects() {
        addCursorRect(bounds, cursor: .resizeLeftRight)
    }

    override func mouseDown(with event: NSEvent) {
        dragStart = (event.locationInWindow.x, settings.width)
    }

    override func mouseDragged(with event: NSEvent) {
        guard let dragStart else { return }
        let delta = event.locationInWindow.x - dragStart.x
        settings.setWidth(dragStart.width + (location == .left ? delta : -delta))
    }

    override func mouseUp(with event: NSEvent) {
        dragStart = nil
    }
}
