import AppKit

extension NSAlert {
    /// Ask for a single line of text. The completion is only called if the user confirms and the
    /// text isn't blank.
    static func promptForText(
        message: String,
        informativeText: String = "",
        button: String,
        value: String,
        in window: NSWindow,
        completion: @escaping (String) -> Void
    ) {
        let alert = NSAlert()
        alert.messageText = message
        alert.informativeText = informativeText
        alert.addButton(withTitle: button)
        alert.addButton(withTitle: "Cancel")

        let textField = NSTextField(frame: NSRect(x: 0, y: 0, width: 250, height: 24))
        textField.stringValue = value
        alert.accessoryView = textField
        alert.window.initialFirstResponder = textField

        alert.beginSheetModal(for: window) { response in
            let text = textField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
            guard response == .alertFirstButtonReturn, !text.isEmpty else { return }
            completion(text)
        }
    }
}
