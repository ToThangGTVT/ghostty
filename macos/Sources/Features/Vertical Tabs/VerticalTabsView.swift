import SwiftUI

/// The sidebar with the list of tabs.
struct VerticalTabsView: View {
    @ObservedObject var model: VerticalTabsModel

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: VerticalTabRow.spacing) {
                        ForEach(model.tabs) { tab in
                            VerticalTabRow(model: model, tab: tab)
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
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(model.backgroundColor ?? .clear))
        .environment(\.colorScheme, colorScheme)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabs")
    }

    /// Follow the terminal background, which may not match the system appearance.
    @Environment(\.colorScheme) private var systemColorScheme
    private var colorScheme: ColorScheme {
        guard let color = model.backgroundColor, color.alphaComponent > 0 else { return systemColorScheme }
        return color.isLightColor ? .light : .dark
    }
}

private struct VerticalTabRow: View {
    static let height: CGFloat = 30
    static let spacing: CGFloat = 2

    let model: VerticalTabsModel
    let tab: VerticalTabsModel.Tab

    @State private var isHovering = false
    @GestureState private var dragOffset: CGFloat = 0

    var body: some View {
        HStack(spacing: 6) {
            if let color = tab.color.displayColor {
                Circle()
                    .fill(Color(color))
                    .frame(width: 7, height: 7)
            }

            Text(tab.title)
                .lineLimit(1)
                .truncationMode(.middle)
                .foregroundColor(tab.isSelected ? .primary : .secondary)
                .frame(maxWidth: .infinity, alignment: .leading)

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
            } else if let shortcut = tab.shortcut {
                Text(shortcut)
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: Self.height)
        .background(
            RoundedRectangle(cornerRadius: 6)
                .fill(backgroundColor)
        )
        .contentShape(Rectangle())
        .help(tab.title)
        .onHover { isHovering = $0 }
        .onTapGesture { model.select(tab) }
        .offset(y: dragOffset)
        .zIndex(dragOffset == 0 ? 0 : 1)
        // The global space is required because the row itself moves with the drag.
        .gesture(DragGesture(minimumDistance: 6, coordinateSpace: .global)
            .updating($dragOffset) { value, state, _ in state = value.translation.height }
            .onEnded { value in
                let step = Self.height + Self.spacing
                model.move(tab, by: Int((value.translation.height / step).rounded()))
            })
        .contextMenu { menu }
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(tab.isSelected ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { model.select(tab) }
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
            .disabled(model.tabs.count < 2)
        Button("Close Tabs Below") { tab.controller?.closeTabsOnTheRight(nil) }
            .disabled(tab.id == model.tabs.last?.id)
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
