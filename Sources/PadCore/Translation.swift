import Foundation

/// The text in the language of the Mac. English is the key, and the other languages are in Resources.
public func tr(_ text: String.LocalizationValue) -> String { String(localized: text) }
