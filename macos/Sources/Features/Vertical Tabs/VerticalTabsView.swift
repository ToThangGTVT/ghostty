import SwiftUI

/// The sidebar with the list of tabs.
struct VerticalTabsView: View {
    @ObservedObject var model: VerticalTabsModel
    @ObservedObject private var settings = VerticalTabsSettings.shared

    static let spacing: CGFloat = 2

    private var isFiltering: Bool { !model.query.isEmpty }

    private var items: [VerticalTabsLayout.Item] {
        VerticalTabsLayout.items(
            model.tabs.map(\.section),
            collapsed: settings.collapsedGroups,
            selected: model.tabs.firstIndex(where: \.isSelected))
    }

    var body: some View {
        VStack(spacing: 0) {
            VerticalTabsFilterField(model: model)
                .padding([.horizontal, .top], 8)

            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: Self.spacing) {
                        if isFiltering {
                            filteredRows
                        } else {
                            rows
                        }
                    }
                    .padding(8)
                }
                .onChange(of: model.tabs.map(\.id)) { _ in
                    guard let selected = model.tabs.first(where: \.isSelected) else { return }
                    proxy.scrollTo(selected.id)
                }
            }

            Button(action: model.newTab) {
                Label("New Tab", systemImage: "plus")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .foregroundColor(.secondary)
            .backport.pointerStyle(.link)
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(model.backgroundColor ?? .clear))
        .environment(\.colorScheme, colorScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    @ViewBuilder private var filteredRows: some View {
        let tabs = model.filteredTabs
        if tabs.isEmpty {
            Text("No matching tabs")
                .foregroundColor(.secondary)
                .padding(.top, 8)
        }
        ForEach(tabs) { tab in
            VerticalTabRow(model: model, tab: tab, info: tab.info ?? .init(), onDrop: nil)
        }
    }

    @ViewBuilder private var rows: some View {
        let items = items
        ForEach(Row.rows(items, tabs: model.tabs)) { row in
            switch row.item {
            case .header(let name):
                VerticalTabGroupHeader(
                    model: model,
                    name: name,
                    tabs: model.tabs(in: name),
                    isCollapsed: settings.collapsedGroups.contains(name))
                .modifier(VerticalTabGroupCard(isFirst: true, isLast: row.isLastInGroup))
            case .tab(let index):
                let tab = model.tabs[index]
                VerticalTabRow(model: model, tab: tab, info: tab.info ?? .init(), isLastInGroup: row.isLastInGroup) { offset in
                    model.drop(tab, after: VerticalTabsLayout.dropTarget(
                        items: items,
                        dragged: row.item,
                        offset: offset,
                        spacing: Self.spacing,
                        height: { height($0, in: items) }))
                }
            }
        }
    }

    private func height(_ item: VerticalTabsLayout.Item, in items: [VerticalTabsLayout.Item]) -> CGFloat {
        let isLast = Row.lastInGroups(items, tabs: model.tabs).contains(item)
        return switch item {
        case .header:
            VerticalTabGroupHeader.height + VerticalTabGroupCard.height(isFirst: true, isLast: isLast)
        case .tab:
            VerticalTabRow.height + VerticalTabGroupCard.height(isFirst: false, isLast: isLast)
        }
    }

    /// Identifies rows by their tab rather than by their position.
    private struct Row: Identifiable {
        let item: VerticalTabsLayout.Item
        let id: AnyHashable
        let isLastInGroup: Bool

        static func rows(_ items: [VerticalTabsLayout.Item], tabs: [VerticalTabsModel.Tab]) -> [Row] {
            let last = lastInGroups(items, tabs: tabs)
            return items.map { item in
                let id = switch item {
                case .header(let name): AnyHashable(name)
                case .tab(let index): AnyHashable(tabs[index].id)
                }
                return Row(item: item, id: id, isLastInGroup: last.contains(item))
            }
        }

        /// The last visible row of every group.
        static func lastInGroups(
            _ items: [VerticalTabsLayout.Item],
            tabs: [VerticalTabsModel.Tab]
        ) -> Set<VerticalTabsLayout.Item> {
            var last: [String: VerticalTabsLayout.Item] = [:]
            for item in items {
                switch item {
                case .header(let name): last[name] = item
                case .tab(let index):
                    if let name = tabs[index].section.groupName { last[name] = item }
                }
            }
            return Set(last.values)
        }
    }

    /// Follow the terminal background, which may not match the system appearance.
    @Environment(\.colorScheme) private var systemColorScheme
    private var colorScheme: ColorScheme {
        guard let color = model.backgroundColor, color.alphaComponent > 0 else { return systemColorScheme }
        return color.isLightColor ? .light : .dark
    }
}

/// Return opens the first match and escape returns to the terminal.
private struct VerticalTabsFilterField: View {
    @ObservedObject var model: VerticalTabsModel

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11))
                .foregroundColor(.secondary)
                .accessibilityHidden(true)

            TextField("Filter Tabs", text: $model.filter)
                .textFieldStyle(.plain)
                .onSubmit {
                    guard !model.query.isEmpty, let tab = model.filteredTabs.first else { return }
                    if tab.isSelected {
                        model.endFiltering()
                    } else {
                        model.select(tab)
                    }
                }
                .onExitCommand { model.endFiltering() }

            if !model.filter.isEmpty {
                Button(action: model.endFiltering) {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .backport.pointerStyle(.link)
                .help("Clear Filter")
                .accessibilityLabel("Clear Filter")
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 26)
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.07)))
    }
}

/// Draws the part of a group's card that is behind one of its rows. The parts connect to a single
/// card, which keeps every row a direct child of the list so that it can be dragged anywhere.
private struct VerticalTabGroupCard: ViewModifier {
    /// The space between the card and the tabs in it, and between the card and other rows.
    static let inset: CGFloat = 4
    private static let radius: CGFloat = 9

    let isFirst: Bool
    let isLast: Bool

    /// The height this adds to a row.
    static func height(isFirst: Bool, isLast: Bool) -> CGFloat {
        (isFirst ? inset : 0) + (isLast ? 2 * inset : 0)
    }

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, Self.inset)
            .padding(.bottom, isLast ? Self.inset : 0)
            .background(
                UnevenRoundedRectangle(
                    topLeadingRadius: isFirst ? Self.radius : 0,
                    bottomLeadingRadius: isLast ? Self.radius : 0,
                    bottomTrailingRadius: isLast ? Self.radius : 0,
                    topTrailingRadius: isFirst ? Self.radius : 0,
                    style: .continuous)
                    .fill(Color.primary.opacity(0.06))
                    .padding(.bottom, isLast ? 0 : -VerticalTabsView.spacing)
            )
            .padding(.top, isFirst ? Self.inset : 0)
            .padding(.bottom, isLast ? Self.inset : 0)
    }
}

private struct VerticalTabGroupHeader: View {
    static let height: CGFloat = 30

    let model: VerticalTabsModel
    let name: String
    /// Passed in because the header is only updated when its properties change.
    let tabs: [VerticalTabsModel.Tab]
    let isCollapsed: Bool

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "chevron.right")
                .font(.system(size: 9, weight: .bold))
                .rotationEffect(.degrees(isCollapsed ? 0 : 90))
                .frame(width: 10)
                .foregroundColor(.secondary)

            Text(name)
                .font(.system(size: 12, weight: .semibold))
                .foregroundColor(.primary.opacity(isHovering ? 1 : 0.8))
                .lineLimit(1)

            Spacer(minLength: 4)

            if isCollapsed {
                ForEach(tabs.filter { !$0.isSelected }) { tab in
                    if let info = tab.info { CollapsedStatus(info: info) }
                }
            }

            Text("\(tabs.count)")
                .font(.system(size: 10, weight: .medium).monospacedDigit())
                .foregroundColor(.secondary)
                .padding(.horizontal, 6)
                .padding(.vertical, 1)
                .background(Capsule().fill(Color.primary.opacity(0.1)))
        }
        .padding(.leading, 6)
        .padding(.trailing, 8)
        .frame(height: Self.height)
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .backport.pointerStyle(.link)
        .onTapGesture(perform: toggle)
        .contextMenu {
            Button("Rename Group...") { model.promptRename(group: name) }
            Button("Ungroup Tabs") { model.setSection(.none, for: tabs) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(name), \(tabs.count) tabs")
        .accessibilityValue(isCollapsed ? "Collapsed" : "Expanded")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction(.default, toggle)
    }

    private func toggle() {
        withAnimation(.easeInOut(duration: 0.15)) {
            VerticalTabsSettings.shared.setCollapsed(!isCollapsed, group: name)
        }
    }

    private struct CollapsedStatus: View {
        @ObservedObject var info: VerticalTabInfo

        var body: some View {
            if let status = info.status { VerticalTabStatusIcon(status: status) }
        }
    }
}

private struct VerticalTabStatusIcon: View {
    let status: VerticalTabStatus

    var body: some View {
        content
            .font(.system(size: 11))
            .help(status.label)
            .accessibilityLabel(status.label)
    }

    @ViewBuilder private var content: some View {
        switch status {
        case .attention:
            Image(systemName: "bell.fill").foregroundColor(.orange)
        case .failed:
            Image(systemName: "xmark.circle.fill").foregroundColor(.red)
        case .paused:
            Image(systemName: "pause.circle.fill").foregroundColor(.orange)
        case .progress(let percent):
            Text("\(percent)%").monospacedDigit().foregroundColor(.blue)
        case .succeeded:
            Image(systemName: "checkmark.circle.fill").foregroundColor(.green)
        }
    }
}

private struct VerticalTabRow: View {
    static let height: CGFloat = 30

    let model: VerticalTabsModel
    let tab: VerticalTabsModel.Tab
    @ObservedObject var info: VerticalTabInfo

    var isLastInGroup = false

    /// Called with the distance the row was dragged, or nil if it can't be dragged.
    let onDrop: ((CGFloat) -> Void)?

    @State private var isHovering = false
    @GestureState private var dragOffset: CGFloat = 0

    /// We show the bell ourselves, so remove the one that `bell-features` adds to the title.
    private var title: String {
        let bell = "🔔 "
        guard info.status == .attention, tab.title.hasPrefix(bell) else { return tab.title }
        return String(tab.title.dropFirst(bell.count))
    }

    var body: some View {
        if tab.section.groupName != nil, onDrop != nil {
            row
                .modifier(VerticalTabGroupCard(isFirst: false, isLast: isLastInGroup))
                .zIndex(dragOffset == 0 ? 0 : 1)
        } else {
            row.zIndex(dragOffset == 0 ? 0 : 1)
        }
    }

    private var row: some View {
        HStack(spacing: 6) {
            if let color = tab.color.displayColor {
                Circle()
                    .fill(Color(color))
                    .frame(width: 7, height: 7)
            }

            Text(title)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(tab.isSelected ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let status = info.status {
                VerticalTabStatusIcon(status: status)
            }

            if isHovering {
                Button(action: { tab.controller?.closeTab(nil) }, label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .frame(width: 16, height: 16)
                        .contentShape(Rectangle())
                })
                .buttonStyle(.plain)
                .foregroundColor(.secondary)
                .help("Close Tab")
                .accessibilityLabel("Close Tab")
            } else if tab.section == .pinned {
                Image(systemName: "pin.fill")
                    .font(.system(size: 9))
                    .foregroundColor(.secondary)
                    .accessibilityLabel("Pinned")
            } else if let shortcut = tab.shortcut {
                Text(shortcut)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background(
            Rectangle()
                .fill(backgroundColor)
                .overlay(alignment: .leading) {
                    if tab.isSelected {
                        Rectangle()
                            .fill(tab.color.displayColor.map { Color($0) } ?? .accentColor)
                            .frame(width: 4)
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 6))
        )
        .contentShape(Rectangle())
        .help(tooltip)
        .onHover { isHovering = $0 }
        .backport.pointerStyle(.link)
        .onTapGesture { model.select(tab) }
        .offset(y: dragOffset)
        // The global space is required because the row itself moves with the drag.
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($dragOffset) { value, state, _ in state = value.translation.height }
            .onEnded { onDrop?($0.translation.height) },
            including: onDrop == nil ? .subviews : .all)
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(tab.isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(tab) }
    }

    private var tooltip: String {
        [title, info.directory?.abbreviatedPath]
            .compactMap { $0 }
            .joined(separator: "\n")
    }

    /// Rows with a tab color are always tinted, and more strongly when selected or hovered.
    private var backgroundColor: Color {
        if let color = tab.color.displayColor {
            return Color(color).opacity(tab.isSelected ? 0.45 : isHovering ? 0.28 : 0.18)
        }
        return Color.primary.opacity(tab.isSelected ? 0.14 : isHovering ? 0.07 : 0)
    }

    @ViewBuilder private var menu: some View {
        Button("New Tab") { model.newTab() }
        Divider()
        Button("Close Tab") { tab.controller?.closeTab(nil) }
        Button("Close Other Tabs") { tab.controller?.closeOtherTabs(nil) }
            .disabled(!model.tabs.contains { $0.id != tab.id && $0.section != .pinned })
        Button("Close Tabs Below") { tab.controller?.closeTabsOnTheRight(nil) }
            .disabled(tab.id == model.tabs.last?.id)
        Divider()
        if tab.section == .pinned {
            Button("Unpin Tab") { model.setSection(.none, for: [tab]) }
        } else {
            Button("Pin Tab") { model.setSection(.pinned, for: [tab]) }
        }
        Menu("Move to Group") {
            ForEach(model.groupNames, id: \.self) { name in
                Button(name) { model.setSection(.group(name), for: [tab]) }
                    .disabled(tab.section == .group(name))
            }
            if !model.groupNames.isEmpty { Divider() }
            Button("New Group...") { model.promptNewGroup(for: tab) }
        }
        if tab.section.groupName != nil {
            Button("Remove from Group") { model.setSection(.none, for: [tab]) }
        }
        Divider()
        Button("Rename Tab...") { tab.controller?.promptTabTitle() }
        Menu("Tab Color") {
            ForEach(TerminalTabColor.allCases, id: \.self) { color in
                Toggle(isOn: Binding(
                    get: { tab.color == color },
                    set: { _ in model.setColor(color, for: tab) })) {
                    Label {
                        Text(color.localizedName)
                    } icon: {
                        Image(nsImage: color.swatchImage(selected: false))
                    }
                }
            }
        }
    }
}
