import Foundation

/// Sidebar state shared by all windows. Every native tab is its own window with its own sidebar,
/// so this has to be shared for the sidebar to look like a single view when switching tabs.
final class VerticalTabsSettings: ObservableObject {
    static let shared = VerticalTabsSettings(defaults: .ghostty)

    static let widthRange: ClosedRange<CGFloat> = 120...480
    static let defaultWidth: CGFloat = 200

    private static let widthKey = "VerticalTabsWidth"
    private static let hiddenKey = "VerticalTabsHidden"
    private static let collapsedKey = "VerticalTabsCollapsedGroups"

    private let defaults: UserDefaults

    @Published private(set) var width: CGFloat
    @Published private(set) var isVisible: Bool
    @Published private(set) var collapsedGroups: Set<String>

    /// The width the sidebar currently takes up in a window.
    var effectiveWidth: CGFloat { isVisible ? width : 0 }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        let saved = defaults.object(forKey: Self.widthKey) as? Double
        width = Self.clamp(saved.map { CGFloat($0) } ?? Self.defaultWidth)
        isVisible = !defaults.bool(forKey: Self.hiddenKey)
        collapsedGroups = Set(defaults.stringArray(forKey: Self.collapsedKey) ?? [])
    }

    func setWidth(_ value: CGFloat) {
        let value = Self.clamp(value)
        guard value != width else { return }
        width = value
        defaults.set(Double(value), forKey: Self.widthKey)
    }

    func toggleVisible() {
        isVisible.toggle()
        defaults.set(!isVisible, forKey: Self.hiddenKey)
    }

    func setCollapsed(_ collapsed: Bool, group: String) {
        guard collapsed != collapsedGroups.contains(group) else { return }
        if collapsed {
            collapsedGroups.insert(group)
        } else {
            collapsedGroups.remove(group)
        }
        defaults.set(collapsedGroups.sorted(), forKey: Self.collapsedKey)
    }

    private static func clamp(_ value: CGFloat) -> CGFloat {
        min(max(value, widthRange.lowerBound), widthRange.upperBound)
    }
}
