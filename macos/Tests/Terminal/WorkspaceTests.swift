import Foundation
import Testing
@testable import Ghostty

struct WorkspaceTests {
    private func workspace(_ name: String, directory: String = "/tmp") -> Workspace {
        Workspace(name: name, size: CGSize(width: 800, height: 600), selectedTab: 0, tabs: [
            .init(title: "t", color: .green, section: .group("g"), layout: .split(
                isVertical: true,
                ratio: 0.25,
                first: .terminal(directory: directory),
                second: .terminal(directory: nil)), focused: 1),
        ])
    }

    @Test func storePersists() throws {
        let suite = "WorkspaceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = WorkspaceStore(defaults: defaults)
        store.save(workspace("b"))
        store.save(workspace("a"))
        store.save(workspace("c"))
        store.save(workspace("b", directory: "/usr"))
        store.delete(named: "c")

        let reloaded = WorkspaceStore(defaults: defaults)
        #expect(reloaded.workspaces == [workspace("a"), workspace("b", directory: "/usr")])
    }

    @MainActor
    @Test func layoutRoundTrip() throws {
        let (tree, view1, _) = try SplitTreeTests.makeHorizontalSplit()
        let root = try #require(tree.inserting(view: MockView(), at: view1, direction: .down).root)
        var count = 0
        let layout = Workspace.Layout(root) { _ in
            count += 1
            return ("/\(count)", nil)
        }
        #expect(layout == .split(
            isVertical: false,
            ratio: 0.5,
            first: .split(
                isVertical: true,
                ratio: 0.5,
                first: .terminal(directory: "/1"),
                second: .terminal(directory: "/2")),
            second: .terminal(directory: "/3")))

        // Every terminal is new, in the same place and with its own directory.
        var directories: [ObjectIdentifier: String] = [:]
        let restored: SplitTree<MockView>.Node = layout.node { directory in
            let view = MockView()
            directories[ObjectIdentifier(view)] = directory
            return view
        }
        #expect(Workspace.Layout(restored) { (directories[ObjectIdentifier($0)], nil) } == layout)
    }

    @Test func decodesWorkspacesWithoutIDs() throws {
        let json = #"{"terminal":{"directory":"/tmp"}}"#
        let layout = try JSONDecoder().decode(Workspace.Layout.self, from: Data(json.utf8))
        #expect(layout == .terminal(directory: "/tmp"))
    }

    @MainActor
    @Test func closedWindows() throws {
        let suite = "WorkspaceTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let ids = [UUID(), UUID(), UUID()]
        let windows = [[ids[0], ids[1]], [ids[2]]].map { ids in
            Workspace(name: "", size: nil, selectedTab: 0, tabs: ids.map {
                .init(title: nil, color: .none, section: .none,
                      layout: .terminal(directory: nil, id: $0), focused: 0)
            })
        }
        let closed = ClosedWindows(defaults: defaults)
        windows.forEach { closed.add($0) }
        #expect(ClosedWindows(defaults: defaults).windows == windows)

        closed.discard(containing: [ids[1]])
        #expect(ClosedWindows(defaults: defaults).windows == [windows[1]])
    }
}
