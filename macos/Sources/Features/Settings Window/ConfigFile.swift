import Foundation

/// The text of a configuration file, editable one option at a time. Everything that isn't part of
/// an edited option (comments, blank lines, ordering, other options) is preserved as is.
struct ConfigFile: Equatable {
    private(set) var lines: [String]

    init(text: String) {
        lines = text.components(separatedBy: "\n")
    }

    var text: String { lines.joined(separator: "\n") }

    /// All values set for an option in the order they appear.
    func values(for key: String) -> [String] {
        lines.compactMap(Self.parse).filter { $0.key == key }.map(\.value)
    }

    /// All options that are set.
    var keys: Set<String> { Set(lines.compactMap(Self.parse).map(\.key)) }

    /// Replace all values of an option. An empty list removes it, restoring the default.
    mutating func set(_ values: [String], for key: String) {
        var remaining = values[...]
        var result: [String] = []
        var insertAt: Int?
        for line in lines {
            guard let entry = Self.parse(line), entry.key == key else {
                result.append(line)
                continue
            }
            guard let value = remaining.popFirst() else { continue }
            result.append(value == entry.value ? line : Self.format(key, value))
            insertAt = result.count
        }

        let added = remaining.map { Self.format(key, $0) }
        if let insertAt {
            result.insert(contentsOf: added, at: insertAt)
        } else if !added.isEmpty {
            // Append, keeping exactly one trailing newline.
            while let last = result.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
                result.removeLast()
            }
            result += added + [""]
        }
        lines = result
    }

    /// This must match `LineIterator` in `src/cli/args.zig`.
    private static func parse(_ line: String) -> (key: String, value: String)? {
        let line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !line.isEmpty, !line.hasPrefix("#") else { return nil }
        guard let equals = line.firstIndex(of: "=") else { return (line, "true") }
        let key = line[..<equals].trimmingCharacters(in: .whitespaces)
        var value = line[line.index(after: equals)...].trimmingCharacters(in: .whitespaces)
        if value.count >= 2, value.hasPrefix("\""), value.hasSuffix("\"") {
            value = String(value.dropFirst().dropLast())
        }
        return (key, value)
    }

    static func format(_ key: String, _ value: String) -> String {
        let value = value.components(separatedBy: .newlines).joined(separator: " ")
        // Quotes are only required if parsing would otherwise change the value.
        let plain = "\(key) = \(value)"
        return parse(plain)?.value == value ? plain : "\(key) = \"\(value)\""
    }
}
