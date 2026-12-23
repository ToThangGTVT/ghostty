import GhosttyKit

extension Ghostty.Config {
    /// See `macos-tabs-location`.
    enum MacOSTabsLocation: String {
        case top, left, right
    }

    /// The raw configured value, see `effectiveTabsLocation` for the one to use for windows.
    var macosTabsLocation: MacOSTabsLocation {
        guard let config else { return .left }
        var v: UnsafePointer<Int8>?
        let key = "macos-tabs-location"
        guard ghostty_config_get(config, &v, key, UInt(key.lengthOfBytes(using: .utf8))),
              let v else { return .left }
        return MacOSTabsLocation(rawValue: String(cString: v)) ?? .left
    }

    /// The tabs location after accounting for window styles that don't support tabs at all.
    var effectiveTabsLocation: MacOSTabsLocation {
        guard windowDecorations, macosTitlebarStyle != .hidden else { return .top }
        return macosTabsLocation
    }

    /// The titlebar style to use for new windows. The "tabs" style only exists to put the native
    /// tab bar in the titlebar, so with vertical tabs we use the visually closest style instead.
    var effectiveTitlebarStyle: MacOSTitlebarStyle {
        if macosTitlebarStyle == .tabs, effectiveTabsLocation != .top { return .transparent }
        return macosTitlebarStyle
    }
}
