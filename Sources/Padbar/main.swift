import PadbarKit

// Top-level code runs on the main thread, but Swift 5 mode does not know it.
MainActor.assumeIsolated { Padbar.main() }
