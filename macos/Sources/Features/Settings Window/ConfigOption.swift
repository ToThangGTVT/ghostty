import Foundation

/// A single configuration option, parsed from the output of `+show-config --default --docs`. This
/// way the settings window always covers every option without having to maintain a list.
struct ConfigOption: Identifiable, Equatable {
    enum Kind: Equatable {
        case toggle
        case choice([String])
        /// A number from 0 to 1.
        case fraction
        case color
        case theme
        case font
        /// A named style of the configured font family.
        case fontStyle
        /// A small whole number.
        case number
        case text
    }

    let key: String
    /// Related options are often documented together, in which case this is the same for all.
    let docs: String
    let defaults: [String]
    let kind: Kind
    /// True if the option can be set multiple times.
    let isList: Bool

    var id: String { key }
    var defaultValue: String { defaults.count == 1 ? defaults[0] : "" }

    init(key: String, docs: String, defaults: [String]) {
        self.key = key
        self.docs = docs
        self.defaults = defaults
        isList = defaults.count > 1 || Self.listKeys.contains(key)
        kind = Self.kind(key: key, docs: docs, value: defaults.first ?? "")
    }

    /// "macos-titlebar-style" to "macOS Titlebar Style"
    var title: String {
        key.split(separator: "-").map { word in
            Self.specialWords[String(word)] ?? word.prefix(1).uppercased() + word.dropFirst()
        }.joined(separator: " ")
    }

    /// The first paragraph of the documentation.
    var summary: String {
        let paragraph = docs.components(separatedBy: "\n\n").first ?? ""
        return paragraph.split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// True if the option has no effect on macOS or in this fork, which has updates disabled.
    var isUnsupported: Bool {
        if ["gtk-", "linux-", "x11-", "freetype-", "auto-update"].contains(where: key.hasPrefix) { return true }
        if ["class", "language", "async-backend"].contains(key) { return true }
        let docs = docs.split(whereSeparator: \.isWhitespace).joined(separator: " ").lowercased()
        return docs.range(
            of: #"(^|\. )(gtk only\.|linux only\.|((this|this feature|this configuration) is )?(currently )?(only )(supported|implemented|has an effect) (on|in) (linux|gtk|the gtk)( \(gtk\))?( app runtime)?\.)"#,
            options: .regularExpression) != nil
    }

    // MARK: Parsing

    static func parse(_ output: String) -> [ConfigOption] {
        var options: [(key: String, docs: [String], values: [String])] = []
        var docs: [String] = []
        for line in output.components(separatedBy: "\n") {
            if line.hasPrefix("#") {
                docs.append(String(line.dropFirst(line.hasPrefix("# ") ? 2 : 1)))
            } else if let separator = line.range(of: " = ") ?? line.range(of: " =") {
                let key = String(line[..<separator.lowerBound])
                let value = String(line[separator.upperBound...])
                if options.last?.key == key {
                    options[options.count - 1].values.append(value)
                } else {
                    options.append((key, docs, [value]))
                }
                docs = []
            }
        }
        for index in options.indices.dropFirst() where options[index].docs.isEmpty {
            options[index].docs = options[index - 1].docs
        }
        return options.map {
            ConfigOption(
                key: $0.key,
                docs: $0.docs.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines),
                defaults: $0.values.filter { !$0.isEmpty })
        }
    }

    private static func kind(key: String, docs: String, value: String) -> Kind {
        if key == "theme" { return .theme }
        if key.hasPrefix("font-family") || key == "window-title-font-family" { return .font }
        if key.hasPrefix("font-style") { return .fontStyle }
        if let choices = knownChoices[key] { return .choice(choices) }
        if key.hasSuffix("-opacity") || key == "bell-audio-volume" { return .fraction }
        if value.range(of: "^#[0-9a-f]{6}$", options: .regularExpression) != nil || colorKeys.contains(key) {
            return .color
        }

        let choices = documentedChoices(docs)
        if choices.count > 1, value.isEmpty || choices.contains(value) { return .choice(choices) }
        if let number = Int(value), (0...1000).contains(number) { return .number }
        return value == "true" || value == "false" ? .toggle : .text
    }

    /// The values of the first list in the documentation where every item starts with a value.
    private static func documentedChoices(_ docs: String) -> [String] {
        var result: [String] = []
        for line in docs.components(separatedBy: "\n") {
            guard let match = line.range(of: #"^\s*[*-]\s+`[a-z0-9-]+`"#, options: .regularExpression) else {
                continue
            }
            let value = line[match].split(separator: "`")[1]
            if !result.contains(String(value)) { result.append(String(value)) }
        }
        return result
    }

    private static let specialWords = [
        "macos": "macOS", "osc": "OSC", "osc8": "OSC 8", "vt": "VT", "xt": "XT", "url": "URL",
        "x": "X", "y": "Y", "ui": "UI", "id": "ID", "kam": "KAM", "vsync": "VSync",
    ]

    /// `Repeatable*` types in `src/config/Config.zig`. Options with several defaults or several
    /// values in the file are detected without this.
    private static let listKeys: Set<String> = [
        "font-family", "font-family-bold", "font-family-italic", "font-family-bold-italic",
        "font-feature", "font-variation", "font-variation-bold", "font-variation-italic",
        "font-variation-bold-italic", "font-codepoint-map", "clipboard-codepoint-map", "palette",
        "env", "input", "keybind", "key-remap", "config-file", "command-palette-entry", "custom-shader",
    ]

    private static let colorKeys: Set<String> = [
        "selection-foreground", "selection-background", "cursor-color", "cursor-text",
        "unfocused-split-fill", "split-divider-color", "macos-icon-ghost-color",
    ]

    /// Options where the documentation can't be parsed.
    private static let knownChoices: [String: [String]] = [
        "clipboard-write": ["ask", "allow", "deny"],
        "custom-shader-animation": ["true", "false", "always"],
        "macos-icon": ["official", "blueprint", "chalkboard", "microchip", "glass", "holographic", "paper",
                       "retro", "xray", "custom", "custom-style"],
        "macos-titlebar-style": ["native", "transparent", "tabs", "hidden"],
        "shell-integration": ["none", "detect", "bash", "elvish", "fish", "nushell", "zsh"],
        "background-blur": ["false", "true", "macos-glass-regular", "macos-glass-clear"],
        "confirm-close-surface": ["true", "false", "always"],
        "cursor-style-blink": ["true", "false"],
        "macos-option-as-alt": ["true", "false", "left", "right"],
    ]
}

/// The sections of the settings window.
enum ConfigCategory: String, CaseIterable, Identifiable {
    case popular = "Popular"
    case font = "Font"
    case colors = "Colors & Cursor"
    case window = "Window"
    case tabs = "Tabs & Splits"
    case quickTerminal = "Quick Terminal"
    case keyboard = "Keyboard"
    case mouse = "Mouse & Clipboard"
    case shell = "Shell"
    case notifications = "Notifications"
    case macos = "macOS"
    case advanced = "Advanced"

    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .popular: "star"
        case .font: "textformat"
        case .colors: "paintpalette"
        case .window: "macwindow"
        case .tabs: "sidebar.left"
        case .quickTerminal: "rectangle.topthird.inset.filled"
        case .keyboard: "keyboard"
        case .mouse: "cursorarrow"
        case .shell: "terminal"
        case .notifications: "bell"
        case .macos: "apple.logo"
        case .advanced: "gearshape.2"
        }
    }

    static let popularKeys = [
        "theme", "font-family", "font-size", "background-opacity", "background-blur", "cursor-style",
        "window-padding-x", "window-padding-y", "macos-tabs-location", "macos-titlebar-style",
        "window-save-state", "confirm-close-surface", "copy-on-select", "macos-option-as-alt",
        "scrollback-limit-bytes", "macos-icon",
    ]

    /// Key prefixes for each category. The first match wins, anything else is advanced.
    private static let prefixes: [(ConfigCategory, [String])] = [
        (.tabs, ["macos-tabs-location", "window-new-tab", "window-close-tab", "window-show-tab", "tab-", "split-",
                 "unfocused-split", "drag-handle", "focus-follows-mouse"]),
        (.keyboard, ["keybind", "key-remap", "macos-option-as-alt"]),
        (.mouse, ["mouse-", "click-", "right-click", "middle-click", "cursor-click", "scroll-to", "scrollbar",
                  "copy-on-select", "clipboard-", "selection-clear", "selection-word", "link"]),
        (.font, ["font-", "adjust-", "alpha-blending", "grapheme-"]),
        (.colors, ["theme", "background", "foreground", "palette", "selection-", "minimum-contrast", "cursor-",
                   "bold-color", "faint-opacity", "search-", "custom-shader"]),
        (.quickTerminal, ["quick-terminal"]),
        (.window, ["window-", "maximize", "fullscreen", "title", "resize-overlay", "initial-window",
                   "confirm-close", "quit-after"]),
        (.shell, ["command-palette", "command", "initial-command", "env", "input", "wait-after", "working-directory",
                  "shell-integration", "term", "abnormal-", "scrollback-"]),
        (.notifications, ["bell-", "notify-", "app-notifications", "desktop-notifications", "progress-style"]),
        (.macos, ["macos-", "undo-timeout"]),
    ]

    static func category(for key: String) -> ConfigCategory {
        prefixes.first { $0.1.contains(where: key.hasPrefix) }?.0 ?? .advanced
    }
}
