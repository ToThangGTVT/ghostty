import AppKit

extension NSWindow {
    /// True if this window shows its tabs in a sidebar instead of the native tab bar. The native
    /// tab bar still exists in the view hierarchy, but it is hidden and must not be used.
    var usesVerticalTabs: Bool {
        guard let container = contentView as? VerticalTabsContainer else { return false }
        return container.location != .top
    }
}

extension TerminalWindow {
    /// Hide the native tab bar if we show the tabs in a sidebar. The tab group itself is unaffected.
    /// Returns true if this window uses the sidebar.
    @discardableResult
    func hideNativeTabBarIfNeeded() -> Bool {
        guard usesVerticalTabs else { return false }
        for accessory in titlebarAccessoryViewControllers where isTabBar(accessory) && !accessory.isHidden {
            accessory.isHidden = true
        }
        return true
    }

    /// "Show/Hide Tab Bar" in the View menu controls the sidebar instead.
    override func toggleTabBar(_ sender: Any?) {
        guard usesVerticalTabs else {
            super.toggleTabBar(sender)
            return
        }
        VerticalTabsSettings.shared.toggleVisible()
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        guard usesVerticalTabs, item.action == #selector(toggleTabBar(_:)) else {
            return super.validateMenuItem(item)
        }
        item.title = VerticalTabsSettings.shared.isVisible ? "Hide Tab Bar" : "Show Tab Bar"
        return true
    }
}
