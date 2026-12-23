import AppKit

extension Ghostty.OSSurfaceView {
    /// The state of the last command run by the shell. This requires shell integration.
    enum CommandState: Equatable {
        case idle
        /// Finished while the terminal wasn't visible, and not seen by the user since.
        case finished(exitCode: Int?)
    }

    /// The exit code is negative if it is unknown.
    func commandDidFinish(exitCode: Int16) {
        // Tabs that were selected before still count as visible, so check the selection as well.
        let isVisible = window.map { $0.isVisible && $0.tabGroup?.selectedWindow ?? $0 === $0 } ?? false
        commandState = isVisible ? .idle : .finished(exitCode: exitCode < 0 ? nil : Int(exitCode))
    }

    /// The user has seen the result of the last command.
    func acknowledgeFinishedCommand() {
        guard case .finished = commandState else { return }
        commandState = .idle
    }
}
