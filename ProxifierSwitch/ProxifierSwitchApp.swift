import SwiftUI

@main
struct ProxifierSwitchApp: App {
    @StateObject private var settingsStore: SettingsStore
    @StateObject private var appState: AppState

    init() {
        let settings = SettingsStore()
        _settingsStore = StateObject(wrappedValue: settings)
        let state = AppState(settingsStore: settings)
        _appState = StateObject(wrappedValue: state)
        DispatchQueue.main.async {
            state.extensionCleanup.offerInstallationIfNeeded()
        }
    }

    var body: some Scene {
        MenuBarExtra("Proxifier Switch", image: settingsStore.automationEnabled ? "MenuBarActive" : "MenuBarPaused") {
            MenuBarView(appState: appState, settingsStore: settingsStore)
        }
        .menuBarExtraStyle(.menu)

        Settings {
            SettingsView(appState: appState, settingsStore: settingsStore)
        }
    }
}
