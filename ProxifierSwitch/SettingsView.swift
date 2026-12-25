import AppKit
import Combine
import CoreLocation
import SwiftUI

struct SettingsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var settingsStore: SettingsStore
    @State private var availableSSIDs: [String] = []
    @State private var isScanningWiFi = false
    @State private var isShowingInvalidPathAlert = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            settingsRow("自动控制") {
                HStack(spacing: 18) {
                    Toggle("启用", isOn: $settingsStore.automationEnabled)
                    Toggle("开机启动", isOn: $settingsStore.launchAtLogin)
                }
            }
            Divider()

            settingsRow("目标 Wi-Fi") {
                EditableComboBox(
                    text: settingsStore.targetSSID,
                    items: availableSSIDs,
                    placeholder: "输入或选择 Wi-Fi",
                    onCommit: settingsStore.setTargetSSID,
                    onWillPopUp: { await refreshAvailableSSIDs(scan: true) }
                )
                .frame(width: 300, height: 26)
            }
            Divider()

            settingsRow("定位权限") {
                HStack(spacing: 12) {
                    switch appState.locationAuthorization {
                    case .authorizedAlways:
                        Text("已授权 · 当前 Wi-Fi：\(appState.currentSSIDText)")
                            .lineLimit(1)
                    case .notDetermined:
                        Text("读取 Wi-Fi 名称需要定位权限")
                        Button("请求授权") {
                            appState.requestLocationAuthorization()
                        }
                    default:
                        Text("请在定位服务中允许读取 Wi-Fi 名称")
                        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
                            Link("打开系统设置", destination: url)
                        }
                    }
                }
            }
            Divider()

            settingsRow("Proxifier") {
                HStack(spacing: 12) {
                    Text(settingsStore.proxifierApplicationPath)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .textSelection(.enabled)
                    Button("选择...") {
                        chooseProxifierApp()
                    }
                }
            }
            Divider()

            settingsRow("退出清理") {
                CleanupControls(cleanup: appState.extensionCleanup)
            }
            Divider()

            settingsRow("切换延迟") {
                Picker("切换延迟", selection: $settingsStore.debounceSeconds) {
                    ForEach(1...5, id: \.self) { seconds in
                        Text("\(seconds) 秒")
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .frame(width: 112)
            }
            Divider()

            settingsRow("通知与日志") {
                HStack(spacing: 18) {
                    Toggle("状态通知", isOn: $settingsStore.showNotifications)
                    Toggle("诊断日志", isOn: $settingsStore.diagnosticLoggingEnabled)
                }
            }
            Divider()

            settingsRow("诊断") {
                Button("复制诊断信息") {
                    copyDiagnostics()
                }
            }
        }
        .padding(24)
        .frame(width: 620)
        .alert("所选应用不是 Proxifier", isPresented: $isShowingInvalidPathAlert) {
            Button("好", role: .cancel) {}
        } message: {
            Text("请选择 bundle id 为 \(AppConstants.proxifierBundleIdentifier) 的 Proxifier.app。")
        }
        .task(id: appState.locationAuthorization) {
            await refreshAvailableSSIDs(scan: false)
        }
    }

    private func chooseProxifierApp() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.applicationBundle]

        if panel.runModal() == .OK, let url = panel.url {
            let bundleID = Bundle(url: url)?.bundleIdentifier
            if bundleID == AppConstants.proxifierBundleIdentifier {
                settingsStore.proxifierApplicationPath = url.path
            } else {
                isShowingInvalidPathAlert = true
            }
        }
    }

    private func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(appState.diagnosticReport(), forType: .string)
    }

    private func refreshAvailableSSIDs(scan: Bool) async {
        if appState.locationAuthorization != .authorizedAlways {
            availableSSIDs = []
            return
        }
        guard !isScanningWiFi else { return }
        isScanningWiFi = true
        defer { isScanningWiFi = false }
        let names = await WiFiMonitor.availableSSIDs(scan: scan)
        guard !Task.isCancelled, appState.locationAuthorization == .authorizedAlways else { return }
        availableSSIDs = names
    }

    private func settingsRow<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .center, spacing: 18) {
            Text(title)
                .fontWeight(.semibold)
                .frame(width: 108, alignment: .leading)

            content()
                .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .frame(minHeight: 44)
    }
}

private struct CleanupControls: View {
    @ObservedObject var cleanup: ExtensionCleanup

    var body: some View {
        HStack(spacing: 10) {
            Text(cleanup.isChanging ? "等待管理员授权…" : cleanup.message ?? cleanup.status.rawValue)
                .foregroundStyle(.secondary)
                .lineLimit(2)
            if cleanup.status != .installed {
                Button(cleanup.status == .missing ? "安装辅助程序…" : "更新授权…") {
                    Task { await cleanup.changeInstallation(install: true) }
                }
            }
            if cleanup.status != .missing {
                Button("卸载辅助程序…") {
                    Task { await cleanup.changeInstallation(install: false) }
                }
            }
        }
        .disabled(cleanup.isChanging)
        .help("自动控制开启时，Proxifier 退出后等待 1 秒，强制结束残留的官方网络扩展进程。")
    }
}

private struct EditableComboBox: NSViewRepresentable {
    let text: String
    let items: [String]
    let placeholder: String
    let onCommit: (String) -> Void
    let onWillPopUp: () async -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSComboBox {
        let comboBox = NSComboBox()
        comboBox.delegate = context.coordinator
        comboBox.completes = true
        comboBox.numberOfVisibleItems = 8
        comboBox.placeholderString = placeholder
        comboBox.addItems(withObjectValues: SSIDNormalizer.normalizedList(items + [text]))
        return comboBox
    }

    func updateNSView(_ comboBox: NSComboBox, context: Context) {
        let previous = context.coordinator.parent
        context.coordinator.parent = self
        if previous.items != items || previous.text != text {
            comboBox.removeAllItems()
            comboBox.addItems(withObjectValues: SSIDNormalizer.normalizedList(items + [text]))
        }

        // AppKit owns the draft until Return, focus loss or a list selection.
        if comboBox.currentEditor() == nil, comboBox.stringValue != text {
            comboBox.stringValue = text
        }
    }

    final class Coordinator: NSObject, NSComboBoxDelegate, NSControlTextEditingDelegate {
        var parent: EditableComboBox
        private var windowClose: AnyCancellable?

        init(_ parent: EditableComboBox) {
            self.parent = parent
        }

        func controlTextDidBeginEditing(_ notification: Notification) {
            guard let comboBox = notification.object as? NSComboBox, let window = comboBox.window else { return }
            // A settings window can close while its field editor still owns the draft.
            windowClose = NotificationCenter.default.publisher(for: NSWindow.willCloseNotification, object: window)
                .sink { [weak window] _ in window?.makeFirstResponder(nil) }
        }

        func controlTextDidEndEditing(_ notification: Notification) {
            windowClose = nil
            guard let comboBox = notification.object as? NSComboBox else { return }
            parent.onCommit(comboBox.stringValue)
        }

        func comboBoxSelectionDidChange(_ notification: Notification) {
            guard let comboBox = notification.object as? NSComboBox else { return }
            if let selectedValue = comboBox.objectValueOfSelectedItem as? String {
                comboBox.stringValue = selectedValue
                parent.onCommit(selectedValue)
            }
        }

        func comboBoxWillPopUp(_ notification: Notification) {
            Task { await parent.onWillPopUp() }
        }
    }
}
