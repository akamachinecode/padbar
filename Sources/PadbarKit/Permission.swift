import AppKit
import PadCore

/// The permission to watch the keyboard and hold the pointer. Apple has renamed it twice.
enum Permission {
    static var isGranted: Bool { AXIsProcessTrusted() }

    static var name: String {
        if #available(macOS 27.3, *) { return "System & App Protection Override" }
        if #available(macOS 27, *) { return "Device Control and Data Access" }
        return tr("Accessibility")
    }

    /// Puts Padbar on the list and shows the system's own prompt.
    static func ask() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    /// Only for the pictures of the tabs; without it they show their names.
    static var seesScreen: Bool { CGPreflightScreenCaptureAccess() }
    /// macOS asks once, and then leaves it to Settings.
    static func askForScreen() { CGRequestScreenCaptureAccess() }

    static func openSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
    }
}
