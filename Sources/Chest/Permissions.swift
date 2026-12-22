import AppKit
import ApplicationServices

/// What Chest needs.
///
/// - Accessibility: to see where menu bar items are, and to open one from the drawer.
/// - The two protected files it changes, picked once by the user (`FileAccess`): Control
///   Center's "Allow in the Menu Bar" list and MenuBarAgent's positions. Full Disk Access
///   opens them too, so a Chest it was granted to before keeps working.
enum Permissions {
    static var hasAccessibility: Bool { AXIsProcessTrusted() }
    static func hasFile(_ file: ProtectedFile) -> Bool { FileAccess.canRead(file) }
    static var allGranted: Bool { hasAccessibility && ProtectedFile.allCases.allSatisfy(hasFile) }

    /// Asks for Accessibility (System & App Protection Override) and opens its pane of System
    /// Settings. macOS shows no prompt to an app without the assistive-technology entitlement,
    /// but the request lists Chest under Recently Requested in the pane's + menu.
    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
        openSettings("Privacy_Accessibility")
    }

    private static func openSettings(_ anchor: String) {
        let urls = [
            "x-apple.systempreferences:com.apple.preference.security?\(anchor)",
            "x-apple.systempreferences:com.apple.preference.security?Privacy",
            "x-apple.systempreferences:com.apple.preference.security",
        ]
        for string in urls {
            if let url = URL(string: string), NSWorkspace.shared.open(url) { return }
        }
    }
}
