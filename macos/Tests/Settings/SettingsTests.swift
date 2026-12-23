import Foundation
import Testing
@testable import Ghostty

struct ConfigFileTests {
    private let text = "# Comment\nfont-size = 13\n\n  theme=\"A B\"\nkeybind = ctrl+a=new_tab\n# mid\nkeybind = ctrl+b=quit\n"

    @Test func readsValues() {
        let file = ConfigFile(text: text)
        #expect(file.text == text)
        #expect(file.values(for: "theme") == ["A B"])
        #expect(file.values(for: "keybind") == ["ctrl+a=new_tab", "ctrl+b=quit"])
        #expect(file.keys == ["font-size", "theme", "keybind"])
    }

    @Test func replacesInPlace() {
        var file = ConfigFile(text: text)
        file.set(["15"], for: "font-size")
        #expect(file.text == text.replacingOccurrences(of: "13", with: "15"))
    }

    @Test func removesAndAppends() {
        var file = ConfigFile(text: text)
        file.set([], for: "font-size")
        file.set(["true"], for: "maximize")
        #expect(file.values(for: "font-size").isEmpty)
        #expect(file.text.hasPrefix("# Comment\n\n  theme"))
        #expect(file.text.hasSuffix("ctrl+b=quit\nmaximize = true\n"))
    }

    @Test func editsLists() {
        var file = ConfigFile(text: text)
        file.set(["ctrl+a=new_tab", "ctrl+c=quit", "ctrl+d=quit"], for: "keybind")
        #expect(file.text.hasSuffix("ctrl+a=new_tab\n# mid\nkeybind = ctrl+c=quit\nkeybind = ctrl+d=quit\n"))
    }

    @Test(arguments: ["plain", " padded ", "\"quoted\"", "a=b", "#fff"])
    func roundTrips(value: String) {
        var file = ConfigFile(text: "")
        file.set([value], for: "title")
        #expect(file.values(for: "title") == [value])
    }
}

struct ConfigOptionTests {
    @Test func parsesDocs() throws {
        let options = ConfigOption.parse("""
        # Mode. Valid values:
        #\u{20}
        #   * `on` - On
        #   * `off` - Off
        mode = on

        # Docs
        flag = false

        color = #aabbcc
        empty =\u{20}

        # Only supported on Linux.
        other = 1

        many = a
        many = b
        """)
        #expect(options.map(\.key) == ["mode", "flag", "color", "empty", "other", "many"])
        #expect(options.map(\.kind) == [.choice(["on", "off"]), .toggle, .color, .text, .number, .text])
        #expect(options[0].summary == "Mode. Valid values:")
        #expect(options[3].defaults.isEmpty)
        #expect(options[3].docs == "Docs")
        #expect(options.map(\.isUnsupported) == [false, false, false, false, true, true])
        #expect(options[5].isList)
    }
}

@MainActor struct SettingsModelTests {
    /// This runs the real CLI, so it also verifies that the format we parse didn't change.
    @Test func savesValidValues() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let target = directory.appendingPathComponent("target")
        try "# Mine\nfont-size = 13\n".write(to: target, atomically: true, encoding: .utf8)
        let link = directory.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: target)

        var reloads = 0
        let model = SettingsModel(url: link) { reloads += 1 }
        await model.loadOptions()
        #expect(model.options.count > 150)
        #expect(model.options(in: .popular).count == ConfigCategory.popularKeys.count)
        #expect(!model.themes.isEmpty)
        #expect(model.monospacedFonts.contains("Menlo"))
        func option(_ key: String) throws -> ConfigOption {
            try #require(model.options.first { $0.key == key })
        }

        model.set("20", for: try option("font-size"))
        model.set("left", for: try option("macos-option-as-alt"))
        #expect(model.errors.isEmpty)
        #expect(try option("font-size").kind == .number)
        #expect(model.fontStyles(for: try option("font-style-bold")) == ["default", "false"])
        let expected = "# Mine\nfont-size = 20\nmacos-option-as-alt = left\n"
        #expect(try String(contentsOf: target, encoding: .utf8) == expected)
        #expect(try FileManager.default.destinationOfSymbolicLink(atPath: link.path) == target.path)
        #expect(reloads == 2)

        model.set("huge", for: try option("font-size"))
        model.set(["nonsense"], for: try option("keybind"))
        #expect(model.errors.keys.sorted() == ["font-size", "keybind"])
        #expect(try String(contentsOf: target, encoding: .utf8) == expected)

        model.reset(try option("font-size"))
        #expect(try String(contentsOf: target, encoding: .utf8) == "# Mine\nmacos-option-as-alt = left\n")
        #expect(model.value(try option("font-size")) == "13")
        #expect(reloads == 3)
    }
}
