import SwiftUI

struct MenuBarView: View {
    @Environment(\.openSettings) private var openSettings
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore

    var body: some View {
        Text("自动控制：\(appState.automationStatusText)")
        Text("Wi-Fi：\(appState.currentSSIDText) · Proxifier：\(appState.proxifierStatusText)")
            .lineLimit(1)
        Divider()
        Button(settingsStore.automationEnabled ? "暂停自动控制" : "启用自动控制") {
            settingsStore.automationEnabled.toggle()
        }
        Divider()
        Button("设置...") {
            openSettings()
            // Bring the settings window forward after the menu closes.
            DispatchQueue.main.async {
                NSApp.activate()
                NSApp.mainWindow?.orderFrontRegardless()
            }
        }
        Button("退出") {
            NSApp.terminate(nil)
        }
    }
}
