import Foundation
import Testing
@testable import Ghostty

struct VerticalTabsTests {
    @Test func defaults() throws {
        let config = try TemporaryConfig("")
        #expect(config.macosTabsLocation == .left)
        #expect(config.windowSaveState == "always")
    }

    @Test(arguments: [
        ("top", Ghostty.Config.MacOSTabsLocation.top),
        ("left", .left),
        ("right", .right),
    ])
    func location(raw: String, expected: Ghostty.Config.MacOSTabsLocation) throws {
        let config = try TemporaryConfig("macos-tabs-location = \(raw)")
        #expect(config.effectiveTabsLocation == expected)
    }

    @Test func stylesWithoutTabs() throws {
        let hidden = try TemporaryConfig("macos-tabs-location = left\nmacos-titlebar-style = hidden")
        #expect(hidden.effectiveTabsLocation == .top)
        #expect(hidden.effectiveTitlebarStyle == .hidden)
        let undecorated = try TemporaryConfig("macos-tabs-location = left\nwindow-decoration = none")
        #expect(undecorated.effectiveTabsLocation == .top)
    }

    @Test func titlebarTabsFallback() throws {
        let vertical = try TemporaryConfig("macos-tabs-location = left\nmacos-titlebar-style = tabs")
        #expect(vertical.effectiveTitlebarStyle == .transparent)
        let top = try TemporaryConfig("macos-tabs-location = top\nmacos-titlebar-style = tabs")
        #expect(top.effectiveTitlebarStyle == .tabs)
    }

    @Test func moveDestinationIsClamped() {
        #expect(VerticalTabsModel.destination(from: 1, by: 1, count: 4) == 2)
        #expect(VerticalTabsModel.destination(from: 1, by: -5, count: 4) == 0)
        #expect(VerticalTabsModel.destination(from: 1, by: 9, count: 4) == 3)
    }

    @Test func settingsPersistAndClamp() throws {
        let suite = "VerticalTabsTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let settings = VerticalTabsSettings(defaults: defaults)
        #expect(settings.effectiveWidth == VerticalTabsSettings.defaultWidth)
        settings.setWidth(10_000)
        settings.toggleVisible()
        #expect(settings.effectiveWidth == 0)

        let reloaded = VerticalTabsSettings(defaults: defaults)
        #expect(reloaded.width == VerticalTabsSettings.widthRange.upperBound)
        #expect(!reloaded.isVisible)
    }
}
