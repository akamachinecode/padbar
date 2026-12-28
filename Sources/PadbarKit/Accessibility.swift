import ApplicationServices

extension AXUIElement {
    /// The value of an attribute, or nil when it is not there or the app does not answer.
    func read<T>(_ name: String) -> T? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(self, name as CFString, &value) == .success else { return nil }
        return value as? T
    }

    /// In points from the top left corner of the first screen.
    var frame: CGRect? {
        guard let value: AXValue = read("AXFrame") else { return nil }
        var frame = CGRect.zero
        return AXValueGetValue(value, .cgRect, &frame) ? frame : nil
    }
}
