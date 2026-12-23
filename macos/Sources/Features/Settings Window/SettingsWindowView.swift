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
            if isAdding {
                SettingsValueEditor(model: model, option: option, value: "", isWide: true) { new in
                    guard !new.isEmpty else { return }
                    model.set(values + [new], for: option)
                    if model.errors[option.key] == nil { isAdding = false }
                }
            } else {
                Button { isAdding = true } label: { Label("Add", systemImage: "plus") }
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

        case .fraction:
            SettingsSlider(title: option.title, value: value, commit: commit)

        case .color:
            HStack {
                SettingsColorWell(title: option.title, value: value, commit: commit)
                field
            }

        case .theme:
            HStack {
                field
                SettingsChooser(title: "Choose Theme", choices: model.themes, commit: commit)
            }

        case .font:
            HStack {
                field
                SettingsChooser(title: "Choose Font", choices: model.fonts, commit: commit)
            }

        case .text:
            field
        }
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

/// A button that shows a searchable list of values.
private struct SettingsChooser: View {
    let title: String
    let choices: [String]
    let commit: (String) -> Void

    @State private var isPresented = false
    @State private var query = ""

    private var filtered: [String] {
        query.isEmpty ? choices : choices.filter { $0.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        Button { isPresented = true } label: { Image(systemName: "chevron.up.chevron.down") }
            .help(title)
            .accessibilityLabel(title)
            .popover(isPresented: $isPresented, arrowEdge: .bottom) {
                VStack(spacing: 0) {
                    TextField("Search", text: $query)
                        .textFieldStyle(.roundedBorder)
                        .padding(8)
                    List(filtered, id: \.self) { choice in
                        Button { commit(choice) } label: {
                            Text(choice)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .frame(width: 280, height: 340)
            }
    }
}
