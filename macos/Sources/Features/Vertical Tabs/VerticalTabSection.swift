import Foundation

/// The part of the sidebar a tab belongs to.
enum VerticalTabSection: Codable, Hashable {
    case none
    case pinned
    case group(String)

    var groupName: String? {
        if case .group(let name) = self { return name }
        return nil
    }
}

/// The order of the sidebar. The native tab order always follows it, so that shortcuts such as
/// `goto_tab` and `next_tab` match what is shown. Tabs are identified by their index.
enum VerticalTabsLayout {
    enum Item: Hashable {
        case header(String)
        case tab(Int)
    }

    /// The order with pinned tabs first and the tabs of every group next to each other. A group is
    /// positioned where its first tab is.
    static func order(_ sections: [VerticalTabSection]) -> [Int] {
        var firstIndex: [String: Int] = [:]
        for (index, section) in sections.enumerated() {
            guard let name = section.groupName, firstIndex[name] == nil else { continue }
            firstIndex[name] = index
        }

        func key(_ index: Int) -> (Int, Int) {
            switch sections[index] {
            case .pinned: (-1, index)
            case .none: (index, index)
            case .group(let name): (firstIndex[name] ?? index, index)
            }
        }
        return sections.indices.sorted { key($0) < key($1) }
    }

    /// The group that an ungrouped tab joins because it was moved between two of its tabs.
    static func surroundingGroup(of index: Int, in sections: [VerticalTabSection]) -> String? {
        guard sections[index] == .none,
              index > 0, index + 1 < sections.count,
              let name = sections[index - 1].groupName,
              sections[index + 1].groupName == name else { return nil }
        return name
    }

    /// The visible rows for tabs that are in the order above. The selected tab is visible even if
    /// its group is collapsed.
    static func items(_ sections: [VerticalTabSection], collapsed: Set<String>, selected: Int?) -> [Item] {
        var result: [Item] = []
        for (index, section) in sections.enumerated() {
            if let name = section.groupName {
                if index == 0 || sections[index - 1] != section { result.append(.header(name)) }
                if collapsed.contains(name), index != selected { continue }
            }
            result.append(.tab(index))
        }
        return result
    }

    /// The row that a dragged row is dropped after, or nil for the top of the list.
    static func dropTarget(
        items: [Item],
        dragged: Item,
        offset: CGFloat,
        spacing: CGFloat,
        height: (Item) -> CGFloat
    ) -> Item? {
        guard let draggedIndex = items.firstIndex(of: dragged) else { return nil }
        let top = items[..<draggedIndex].reduce(0) { $0 + height($1) + spacing } + offset
        let bottom = top + height(dragged)

        var target: Item?
        var y: CGFloat = 0
        for (index, item) in items.enumerated() {
            let center = y + height(item) / 2
            y += height(item) + spacing
            guard index != draggedIndex else { continue }
            guard (index < draggedIndex ? top : bottom) >= center else { break }
            target = item
        }
        return target
    }

    /// The order and the section of a tab after dropping it below the given row.
    static func drop(
        _ tab: Int,
        after target: Item?,
        sections: [VerticalTabSection],
        collapsed: Set<String>
    ) -> (order: [Int], section: VerticalTabSection) {
        var order = sections.indices.filter { $0 != tab }
        let own = sections[tab]

        let position: Int
        var joined: VerticalTabSection?
        switch target {
        case nil:
            position = 0
        case .tab(let index):
            position = (order.firstIndex(of: index) ?? -1) + 1
        case .header(let name):
            let group = VerticalTabSection.group(name)
            if collapsed.contains(name) {
                position = (order.lastIndex { sections[$0] == group } ?? tab - 1) + 1
                joined = own == group ? group : VerticalTabSection.none
            } else {
                position = order.firstIndex { sections[$0] == group } ?? tab
                joined = group
            }
        }

        let above = position > 0 ? sections[order[position - 1]] : nil
        let below = position < order.count ? sections[order[position]] : nil
        let section: VerticalTabSection
        if let joined {
            section = joined
        } else if let above, above.groupName != nil, above == below || above == own {
            section = above
        } else if below == .pinned || (own == .pinned && (above == nil || above == .pinned)) {
            section = .pinned
        } else {
            section = .none
        }

        order.insert(tab, at: position)
        return (order, section)
    }
}
