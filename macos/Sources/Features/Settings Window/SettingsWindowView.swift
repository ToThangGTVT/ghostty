import SwiftUI

struct SettingsWindowView: View {
    @ObservedObject var model: SettingsModel
    @State private var category: ConfigCategory = .popular
    @State private var query = ""

    private var isSearching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }
    private var options: [ConfigOption] {
        isSearching ? model.search(query) : model.options(in: category)
    }

    var body: some View {
        NavigationSplitView {
            List(ConfigCategory.allCases, selection: Binding(
                get: { isSearching ? nil : category },
                set: { selected in
                    guard let selected else { return }
                    category = selected
                    query = ""
                }
            )) { category in
                Label(category.rawValue, systemImage: category.symbol).tag(category)
            }
            .navigationSplitViewColumnWidth(min: 200, ideal: 215, max: 260)
        } detail: {
            detail
                .navigationTitle(isSearching ? "Search Results" : category.rawValue)
                .toolbar {
                    Button { openFile() } label: {
                        Label("Open Config File", systemImage: "doc.text")
                    }
                    .help("Open \(model.url.path) in a text editor")
                }
        }
        .searchable(text: $query, placement: .toolbar, prompt: "Search all settings")
        .task { await model.loadOptions() }
    }

    @ViewBuilder private var detail: some View {
        if model.options.isEmpty, model.failure == nil {
            ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Form {
                if let failure = model.failure {
                    Label(failure, systemImage: "exclamationmark.triangle.fill").foregroundColor(.red)
                }
                if model.file.keys.contains("config-file") {
                    Label("Your configuration includes other files. Their values override the ones shown here.",
                          systemImage: "info.circle")
                        .foregroundColor(.secondary)
                }
                Section {
                    ForEach(options) { SettingsRow(model: model, option: $0) }
                    if options.isEmpty {
                        Text("No settings found.").foregroundColor(.secondary)
                    }
                }
            }
            .formStyle(.grouped)
            // Start at the top and drop unsaved field contents when switching.
            .id(isSearching ? "search" : category.rawValue)
        }
    }

    private func openFile() {
        let editor = NSWorkspace.shared.urlForApplication(toOpen: .plainText)
            ?? URL(fileURLWithPath: "/System/Applications/TextEdit.app")
        NSWorkspace.shared.open([model.url], withApplicationAt: editor, configuration: NSWorkspace.OpenConfiguration())
    }
}

private struct SettingsRow: View {
    @ObservedObject var model: SettingsModel
    let option: ConfigOption

    @State private var showsDocs = false

    private var isList: Bool { option.isList || model.file.values(for: option.key).count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        Text(option.title)
                        Button { showsDocs.toggle() } label: { Image(systemName: "questionmark.circle") }
                            .buttonStyle(.plain)
                            .foregroundColor(.secondary)
                            .accessibilityLabel("Documentation for \(option.title)")
                            .popover(isPresented: $showsDocs, arrowEdge: .trailing) { docs }
                    }
                    Text(option.key)
                        .font(.caption.monospaced())
                        .foregroundColor(.secondary)
                        .textSelection(.enabled)
                }
                Spacer(minLength: 16)
                if model.isSet(option) {
                    Button { model.reset(option) } label: { Image(systemName: "arrow.uturn.backward") }
                        .buttonStyle(.plain)
                        .foregroundColor(.secondary)
                        .help("Reset to Default")
                        .accessibilityLabel("Reset \(option.title) to Default")
                }
                if !isList {
                    SettingsValueEditor(
                        model: model,
                        option: option,
                        value: model.value(option),
                        commit: { model.set($0, for: option) })
                }
            }
            if isList { SettingsListEditor(model: model, option: option) }
            if !option.summary.isEmpty {
                Text(option.summary)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(2)
            }
            if let error = model.errors[option.key] {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundColor(.red)
            }
        }
        .padding(.vertical, 2)
    }

    private var docs: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(option.docs)
                if !option.defaults.isEmpty {
                    Text("Default:\n" + option.defaults.joined(separator: "\n"))
                }
            }
            .font(.system(size: 12, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .frame(width: 620, height: 360)
    }
}

/// Edits all values of an option that can be set multiple times.
private struct SettingsListEditor: View {
    @ObservedObject var model: SettingsModel
    let option: ConfigOption

    /// True while there is a new row that has no value yet.
    @State private var isAdding = false

    var body: some View {
        let values = model.file.values(for: option.key)
        VStack(alignment: .leading, spacing: 4) {
            ForEach(Array(values.enumerated()), id: \.offset) { index, value in
                HStack {
                    SettingsValueEditor(model: model, option: option, value: value, isWide: true) { new in
                        var values = values
                        guard values.indices.contains(index), values[index] != new else { return }
                        values[index] = new
                        model.set(values, for: option)
                    }
                    Button {
                        var values = values
                        values.remove(at: index)
                        model.set(values, for: option)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundColor(.secondary)
                    .accessibilityLabel("Remove \(value)")
                }
            }
            if isAdding || (values.isEmpty && option.kind == .font) {
                SettingsValueEditor(model: model, option: option, value: "", isWide: true) { new in
                    guard !new.isEmpty else { return }
                    model.set(values + [new], for: option)
                    if model.errors[option.key] == nil { isAdding = false }
                }
            } else {
                Button { isAdding = true } label: {
                    Label(option.kind == .font ? "Add Fallback Font" : "Add", systemImage: "plus")
                }
                    .controlSize(.small)
                    .accessibilityLabel("Add \(option.title)")
            }
        }
    }
}

/// The control for a single value.
private struct SettingsValueEditor: View {
    let model: SettingsModel
    let option: ConfigOption
    let value: String
    var isWide = false
    let commit: (String) -> Void

    @State private var isCustom = false

    var body: some View {
        switch option.kind {
        case .toggle:
            Toggle(option.title, isOn: Binding(
                get: { value == "true" },
                set: { commit($0 ? "true" : "false") }))
                .labelsHidden()
                .toggleStyle(.switch)

        case .choice(let choices):
            choice(choices)

        case .fraction:
            SettingsSlider(title: option.title, value: value, commit: commit)

        case .color:
            HStack {
                SettingsColorWell(title: option.title, value: value, commit: commit)
                field
            }

        case .theme:
            SettingsChooser(title: "Choose Theme", value: value, choices: model.themes, commit: commit)
                .frame(maxWidth: 260)

        case .font:
            SettingsChooser(
                title: "Choose Font",
                value: value,
                choices: model.fonts,
                preferred: option.key == "window-title-font-family" ? nil : ("Monospaced only", model.monospacedFonts),
                previewsFont: true,
                commit: commit)
                .frame(maxWidth: isWide ? .infinity : 260)

        case .fontStyle:
            choice(model.fontStyles(for: option))

        case .number:
            HStack(spacing: 4) {
                SettingsTextField(title: option.title, value: value, commit: commit)
                    .frame(width: 80)
                Stepper(option.title, onIncrement: { step(1) }, onDecrement: { step(-1) })
                    .labelsHidden()
                    // Some of these also accept other formats, such as two values.
                    .disabled(Double(value) == nil)
            }

        case .text:
            field
        }
    }

    @ViewBuilder private func choice(_ choices: [String]) -> some View {
        if isCustom {
            field
        } else {
            Picker(option.title, selection: Binding(
                get: { value },
                set: { $0 == Self.customTag ? (isCustom = true) : commit($0) }
            )) {
                if value.isEmpty { Text("Default").tag("") }
                ForEach(choices, id: \.self) { Text($0).tag($0) }
                if !value.isEmpty, !choices.contains(value) { Text(value).tag(value) }
                Divider()
                Text("Custom…").tag(Self.customTag)
            }
            .labelsHidden()
            .fixedSize()
        }
    }

    private func step(_ amount: Double) {
        guard let number = Double(value) else { return }
        commit(String(format: "%g", max(0, number + amount)))
    }

    private static let customTag = "\u{0}custom"

    private var field: some View {
        SettingsTextField(title: option.title, value: value, commit: commit)
            .frame(maxWidth: isWide ? .infinity : option.kind == .color ? 90 : 220)
    }
}

/// A text field that commits when pressing return or leaving the field.
private struct SettingsTextField: View {
    let title: String
    let value: String
    let commit: (String) -> Void

    @State private var text = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(title, text: $text, prompt: Text("Default"))
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .multilineTextAlignment(.leading)
            .focused($isFocused)
            .onAppear { text = value }
            .onChange(of: value) { text = $0 }
            .onSubmit { commitIfChanged() }
            .onChange(of: isFocused) { if !$0 { commitIfChanged() } }
    }

    private func commitIfChanged() {
        if text != value { commit(text) }
    }
}

private struct SettingsSlider: View {
    let title: String
    let value: String
    let commit: (String) -> Void

    @State private var number = 0.0

    var body: some View {
        HStack {
            Slider(value: $number, in: 0...1) { Text(title) } onEditingChanged: { isEditing in
                if !isEditing { commit(String(format: "%g", (number * 100).rounded() / 100)) }
            }
            .labelsHidden()
            .frame(width: 160)
            Text(number, format: .percent.precision(.fractionLength(0)))
                .monospacedDigit()
                .frame(width: 42, alignment: .trailing)
        }
        .onAppear { number = Double(value) ?? 1 }
        .onChange(of: value) { number = Double($0) ?? 1 }
    }
}

private struct SettingsColorWell: View {
    let title: String
    let value: String
    let commit: (String) -> Void

    @State private var pending: DispatchWorkItem?
    @State private var picked: Color?

    var body: some View {
        ColorPicker(title, selection: Binding(
            get: { picked ?? NSColor(hex: value).map { Color($0) } ?? .clear },
            set: { color in
                // The color panel updates continuously, so wait until it settles before saving.
                picked = color
                pending?.cancel()
                let work = DispatchWorkItem {
                    picked = nil
                    if let hex = NSColor(color).hexString { commit(hex.lowercased()) }
                }
                pending = work
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
            }), supportsOpacity: false)
            .labelsHidden()
    }
}

/// Shows the value as a button that opens a searchable list to choose another one.
private struct SettingsChooser: View {
    let title: String
    let value: String
    let choices: [String]
    /// A subset of the choices to show by default and the name of the checkbox for it.
    var preferred: (title: String, choices: [String])?
    var previewsFont = false
    let commit: (String) -> Void

    @State private var isPresented = false
    @State private var onlyPreferred = true
    @State private var query = ""

    private var trimmedQuery: String { query.trimmingCharacters(in: .whitespaces) }
    private var filtered: [String] {
        let available = onlyPreferred ? preferred?.choices ?? choices : choices
        return trimmedQuery.isEmpty
            ? available
            : available.filter { $0.localizedCaseInsensitiveContains(trimmedQuery) }
    }

    var body: some View {
        Button { isPresented = true } label: {
            HStack {
                Text(value.isEmpty ? "\(title)…" : value)
                    .font(font(value))
                    .lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down").foregroundColor(.secondary)
            }
        }
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .popover(isPresented: $isPresented, arrowEdge: .bottom) { list }
    }

    private var list: some View {
        VStack(spacing: 0) {
            VStack(alignment: .leading) {
                TextField("Search", text: $query, prompt: Text("Search"))
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { if let first = filtered.first { choose(first) } }
                if let preferred {
                    Toggle(preferred.title, isOn: $onlyPreferred)
                }
            }
            .padding(10)
            Divider()
            ScrollViewReader { proxy in
                List {
                    ForEach(filtered, id: \.self) { row($0, text: $0) }
                    // Anything else that is valid, such as the path of a theme.
                    if !trimmedQuery.isEmpty, !choices.contains(trimmedQuery) {
                        row(trimmedQuery, text: "Use “\(trimmedQuery)”")
                    }
                }
                .onAppear { proxy.scrollTo(value, anchor: .center) }
            }
        }
        .frame(width: 320, height: 400)
    }

    private func row(_ choice: String, text: String) -> some View {
        Button { choose(choice) } label: {
            HStack {
                Text(text).font(font(choice)).lineLimit(1)
                Spacer()
                if choice == value { Image(systemName: "checkmark").foregroundColor(.accentColor) }
            }
            .padding(.vertical, 3)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .id(choice)
    }

    private func font(_ name: String) -> Font? {
        previewsFont && choices.contains(name) ? .custom(name, size: 13) : nil
    }

    private func choose(_ choice: String) {
        isPresented = false
        query = ""
        commit(choice)
    }
}
