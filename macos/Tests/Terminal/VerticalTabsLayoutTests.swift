import Foundation
import Testing
@testable import Ghostty

struct VerticalTabsLayoutTests {
    typealias Layout = VerticalTabsLayout
    private let a = VerticalTabSection.group("a")
    private let b = VerticalTabSection.group("b")

    @Test func order() {
        #expect(Layout.order([.none, a, .pinned, b, a, .none, .pinned]) == [2, 6, 0, 1, 4, 3, 5])
        #expect(Layout.order([]) == [])
    }

    @Test func surroundingGroup() {
        #expect(Layout.surroundingGroup(of: 1, in: [a, .none, a]) == "a")
        #expect(Layout.surroundingGroup(of: 1, in: [a, .none, b]) == nil)
        #expect(Layout.surroundingGroup(of: 1, in: [a, .none]) == nil)
        #expect(Layout.surroundingGroup(of: 1, in: [a, b, a]) == nil)
        #expect(Layout.surroundingGroup(of: 1, in: [.pinned, .none, .pinned]) == nil)
    }

    @Test func items() {
        let sections = [.pinned, a, a, .none, b]
        #expect(Layout.items(sections, collapsed: [], selected: 0)
            == [.tab(0), .header("a"), .tab(1), .tab(2), .tab(3), .header("b"), .tab(4)])
        #expect(Layout.items(sections, collapsed: ["a", "b"], selected: 2)
            == [.tab(0), .header("a"), .tab(2), .tab(3), .header("b")])
    }

    @Test(arguments: [
        // Less than half a row doesn't move it.
        (CGFloat(19), Layout.Item?.some(.tab(0))),
        (-19, .tab(0)),
        (31, .tab(2)),
        (500, .tab(2)),
        (-30, nil),
        (-500, nil),
    ])
    func dropTarget(offset: CGFloat, expected: Layout.Item?) {
        let target = Layout.dropTarget(
            items: [.tab(0), .tab(1), .tab(2)], dragged: .tab(1), offset: offset, spacing: 2) { _ in 40 }
        #expect(target == expected)
    }

    @Test func dropReorders() {
        let sections = [VerticalTabSection](repeating: .none, count: 3)
        #expect(Layout.drop(0, after: .tab(2), sections: sections, collapsed: []) == ([1, 2, 0], .none))
        #expect(Layout.drop(2, after: nil, sections: sections, collapsed: []) == ([2, 0, 1], .none))
    }

    @Test func dropIntoGroup() {
        let sections = [.none, a, a, .none]
        #expect(Layout.drop(0, after: .tab(1), sections: sections, collapsed: []) == ([1, 0, 2, 3], a))
        #expect(Layout.drop(3, after: .header("a"), sections: sections, collapsed: []) == ([0, 3, 1, 2], a))
        // Below the last tab of a group is outside of it.
        #expect(Layout.drop(0, after: .tab(2), sections: sections, collapsed: []) == ([1, 2, 0, 3], .none))
        // Collapsed groups are passed as a whole.
        #expect(Layout.drop(0, after: .header("a"), sections: sections, collapsed: ["a"]) == ([1, 2, 0, 3], .none))
    }

    @Test func dropOutOfGroup() {
        let sections = [.none, a, a, .none]
        #expect(Layout.drop(1, after: .tab(0), sections: sections, collapsed: []) == ([0, 1, 2, 3], .none))
        #expect(Layout.drop(1, after: .tab(3), sections: sections, collapsed: []) == ([0, 2, 3, 1], .none))
        #expect(Layout.drop(1, after: .tab(2), sections: sections, collapsed: []) == ([0, 2, 1, 3], a))
        // The only tab of a group stays in it.
        #expect(Layout.drop(1, after: .header("a"), sections: [.none, a], collapsed: []) == ([0, 1], a))
    }

    @Test func dropPinned() {
        let sections: [VerticalTabSection] = [.pinned, .pinned, .none, .none]
        #expect(Layout.drop(3, after: .tab(0), sections: sections, collapsed: []) == ([0, 3, 1, 2], .pinned))
        #expect(Layout.drop(3, after: .tab(1), sections: sections, collapsed: []) == ([0, 1, 3, 2], .none))
        #expect(Layout.drop(0, after: .tab(1), sections: sections, collapsed: []) == ([1, 0, 2, 3], .pinned))
        #expect(Layout.drop(0, after: .tab(2), sections: sections, collapsed: []) == ([1, 2, 0, 3], .none))
        #expect(Layout.drop(0, after: nil, sections: [.pinned, .none], collapsed: []) == ([0, 1], .pinned))
    }

    @Test func dropResultIsSorted() {
        let sections = [.pinned, .none, a, a, .none, b]
        for collapsed in [Set<String>(), ["a"], ["a", "b"]] {
            for selected in sections.indices {
                let items = Layout.items(sections, collapsed: collapsed, selected: selected)
                for case .tab(let tab) in items {
                    for target in [nil] + items.filter({ $0 != .tab(tab) }).map(Optional.some) {
                        let (order, section) = Layout.drop(tab, after: target, sections: sections, collapsed: collapsed)
                        #expect(order.sorted() == Array(sections.indices))
                        // Only pinning may still move the tab, to the end of the pinned tabs.
                        let dropped = order.map { $0 == tab ? section : sections[$0] }
                        for name in ["a", "b"] {
                            let indices = dropped.indices.filter { dropped[$0] == .group(name) }
                            guard let first = indices.first, let last = indices.last else { continue }
                            // A row next to the visible tab of a collapsed group is sorted later.
                            if collapsed.contains(name) { continue }
                            #expect(last - first + 1 == indices.count)
                        }
                    }
                }
            }
        }
    }
}

struct VerticalTabStatusTests {
    typealias Report = Ghostty.Action.ProgressReport

    @Test func priority() {
        #expect(VerticalTabStatus(bell: false, progress: [], commands: [.idle]) == nil)
        #expect(VerticalTabStatus(bell: false, progress: [], commands: [.finished(exitCode: 0), .idle]) == .succeeded)
        #expect(VerticalTabStatus(bell: false, progress: [], commands: [.finished(exitCode: nil)]) == .succeeded)
        #expect(VerticalTabStatus(bell: false, progress: [], commands: [.finished(exitCode: 0), .finished(exitCode: 2)]) == .failed)
        #expect(VerticalTabStatus(bell: true, progress: [], commands: [.finished(exitCode: 2)]) == .attention)
    }

    @Test func progress() {
        let set = Report(state: .set, progress: 40)
        #expect(VerticalTabStatus(bell: false, progress: [set, .init(state: .set, progress: 20)], commands: [.finished(exitCode: 0)])
            == .progress(20))
        #expect(VerticalTabStatus(bell: false, progress: [.init(state: .indeterminate, progress: nil)], commands: [])
            == nil)
        #expect(VerticalTabStatus(bell: false, progress: [set, .init(state: .pause, progress: 1)], commands: [])
            == .paused)
        #expect(VerticalTabStatus(bell: false, progress: [set, .init(state: .error, progress: 1)], commands: [])
            == .failed)
    }
}
