import ServiceManagement

/// Opening Padbar when the Mac starts. macOS keeps the answer, so it is not in the config.
enum LoginItem {
    static var isOn: Bool {
        get { SMAppService.mainApp.status == .enabled }
        set {
            do {
                if newValue { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            } catch { log("login item: \(error.localizedDescription)") }
        }
    }
}
