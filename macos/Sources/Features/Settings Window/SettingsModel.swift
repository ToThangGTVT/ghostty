import AppKit

/// Reads and writes the configuration file for the settings window.
@MainActor final class SettingsModel: ObservableObject {
    @Published private(set) var options: [ConfigOption] = []
    @Published private(set) var file = ConfigFile(text: "")
    /// Rejected changes by option. These are not saved.
    @Published private(set) var errors: [String: String] = [:]
    /// Set if the options or the file can't be read or written.
    @Published private(set) var failure: String?

    private(set) var themes: [String] = []
    private(set) lazy var fonts = NSFontManager.shared.availableFontFamilies.sorted()
    private(set) lazy var monospacedFonts: [String] = {
        let names = NSFontManager.shared.availableFontNames(with: .fixedPitchFontMask) ?? []
        let families = Set(names.compactMap { NSFont(name: $0, size: 12)?.familyName })
        return fonts.filter { families.contains($0) || $0.localizedCaseInsensitiveContains("mono") }
    }()

    let url: URL
    private let reload: () -> Void

    /// - Parameter reload: Called to apply the configuration after it was changed.
    init(url: URL, reload: @escaping () -> Void) {
        // Resolve symlinks so that writing doesn't replace a link to e.g. a dotfiles repository.
        self.url = url.resolvingSymlinksInPath()
        self.reload = reload
        themes = Self.findThemes()
        refresh()
    }

    // MARK: Reading

    /// Load the list of options from our own CLI.
    func loadOptions() async {
        guard options.isEmpty, let executable = Bundle.main.executableURL else { return }
        let output = await Task.detached { () -> String? in
            let process = Process()
            process.executableURL = executable
            process.arguments = ["+show-config", "--default", "--docs"]
            let pipe = Pipe()
            process.standardOutput = pipe
            process.standardError = FileHandle.nullDevice
            guard (try? process.run()) != nil else { return nil }
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            return String(data: data, encoding: .utf8)
        }.value
        options = ConfigOption.parse(output ?? "").filter { !$0.isUnsupported }
        if options.isEmpty { failure = "The list of options could not be loaded." }
    }

    /// Reread the file, which may have been edited elsewhere.
    @discardableResult
    func refresh() -> Bool {
        do {
            let text = FileManager.default.fileExists(atPath: url.path)
                ? try String(contentsOf: url, encoding: .utf8)
                : ""
            let current = ConfigFile(text: text)
            if current != file { file = current }
            failure = nil
            return true
        } catch {
            failure = "The configuration file could not be read: \(error.localizedDescription)"
            return false
        }
    }

    func options(in category: ConfigCategory) -> [ConfigOption] {
        if category == .popular {
            return ConfigCategory.popularKeys.compactMap { key in options.first { $0.key == key } }
        }
        return options.filter { ConfigCategory.category(for: $0.key) == category }
    }

    func search(_ query: String) -> [ConfigOption] {
        let query = query.trimmingCharacters(in: .whitespaces)
        func matches(_ text: String) -> Bool { text.localizedCaseInsensitiveContains(query) }
        let byName = options.filter { matches($0.key) || matches($0.title) }
        return byName + options.filter { option in
            !byName.contains { $0.key == option.key } && matches(option.docs)
        }
    }

    func isSet(_ option: ConfigOption) -> Bool { !file.values(for: option.key).isEmpty }

    /// The value in effect, assuming it isn't overridden by an included file.
    func value(_ option: ConfigOption) -> String {
        // The last value wins, and an empty one means the default.
        guard let value = file.values(for: option.key).last, !value.isEmpty else { return option.defaultValue }
        return value
    }

    /// The styles the configured font family has, for the options that take the name of one.
    func fontStyles(for option: ConfigOption) -> [String] {
        let key = option.key.replacingOccurrences(of: "font-style", with: "font-family")
        let family = file.values(for: key).first ?? file.values(for: "font-family").first ?? ""
        let members = NSFontManager.shared.availableMembers(ofFontFamily: family) ?? []
        return ["default", "false"] + members.compactMap { $0[1] as? String }
    }

    // MARK: Writing

    func set(_ value: String, for option: ConfigOption) {
        guard value != self.value(option) else {
            errors[option.key] = nil
            return
        }
        // Don't clutter the file with defaults.
        save(value.isEmpty || value == option.defaultValue ? [] : [value], for: option)
    }

    func set(_ values: [String], for option: ConfigOption) {
        save(values, for: option)
    }

    func reset(_ option: ConfigOption) {
        save([], for: option)
    }

    private func save(_ values: [String], for option: ConfigOption) {
        errors[option.key] = nil
        if let error = validate(values, for: option) {
            errors[option.key] = error
            return
        }

        // Always edit the latest contents, and never write if we don't know them.
        guard refresh() else { return }
        var updated = file
        updated.set(values, for: option.key)
        guard updated != file else { return }
        do {
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try updated.text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errors[option.key] = "Could not be saved: \(error.localizedDescription)"
            return
        }
        file = updated
        reload()
    }

    /// Returns the error Ghostty reports for the given values, if any.
    private func validate(_ values: [String], for option: ConfigOption) -> String? {
        // Relative paths are relative to the file, so included files can't be checked elsewhere.
        guard !values.isEmpty, option.key != "config-file" else { return nil }
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("ghostty-settings-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: temporary) }

        func errors(_ text: String) -> [String]? {
            guard (try? text.write(to: temporary, atomically: true, encoding: .utf8)) != nil else { return nil }
            return Ghostty.Config(at: temporary.path).errors
        }
        // Loading includes command line arguments, whose errors aren't ours.
        let unrelated = errors("") ?? []
        let lines = values.map { ConfigFile.format(option.key, $0) }
        guard let error = errors(lines.joined(separator: "\n") + "\n")?.first(where: { !unrelated.contains($0) })
        else { return nil }
        return error.replacingOccurrences(of: #"^.*ghostty-settings-[^:]*:\d+:"#, with: "", options: .regularExpression)
    }

    private static func findThemes() -> [String] {
        let home = FileManager.default.homeDirectoryForCurrentUser
        let xdg = ProcessInfo.processInfo.environment["XDG_CONFIG_HOME"].map { URL(fileURLWithPath: $0) }
            ?? home.appendingPathComponent(".config")
        let directories = [
            xdg.appendingPathComponent("ghostty/themes"),
            Bundle.main.resourceURL?.appendingPathComponent("ghostty/themes"),
        ].compactMap { $0?.path }
        let names = directories.flatMap { (try? FileManager.default.contentsOfDirectory(atPath: $0)) ?? [] }
        return Set(names.filter { !$0.hasPrefix(".") }).sorted {
            $0.localizedStandardCompare($1) == .orderedAscending
        }
    }
}
