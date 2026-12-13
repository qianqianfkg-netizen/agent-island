import ServiceManagement

func setLogin(_ enabled: Bool) throws {
    let service = SMAppService.mainApp
    if enabled {
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems(); return }
        if service.status != .enabled { try service.register() }
        if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
    } else if service.status == .enabled || service.status == .requiresApproval {
        try service.unregister()
    }
}
