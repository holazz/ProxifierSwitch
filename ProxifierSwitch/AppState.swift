import AppKit
import Combine
import CoreLocation
import UserNotifications

@MainActor
final class AppState: ObservableObject {
    @Published private var connection: WiFiConnection = .unknown
    @Published private(set) var locationAuthorization: CLAuthorizationStatus
    @Published private var proxifierIsRunning: Bool

    let extensionCleanup = ExtensionCleanup()
    private let settingsStore: SettingsStore
    private let wiFiMonitor = WiFiMonitor()
    private let proxifier = ProxifierController()
    private let diagnostics = Diagnostics.shared
    private var debounceTask: Task<Void, Never>?
    private var waitingForWiFi = false
    private var switching = false
    private var pendingReason: String?
    private var cancellables = Set<AnyCancellable>()

    init(settingsStore: SettingsStore) {
        self.settingsStore = settingsStore
        locationAuthorization = wiFiMonitor.locationAuthorization
        proxifierIsRunning = proxifier.isRunning()
        wiFiMonitor.onNetworkChange = { [weak self] addressOnly in
            self?.scheduleCheck(reason: "网络变化", addressOnly: addressOnly)
        }
        wiFiMonitor.onAuthorizationChange = { [weak self] status in
            guard let self, locationAuthorization != status else { return }
            locationAuthorization = status
            scheduleCheck(reason: "定位权限变化")
        }
        wiFiMonitor.start()
        observeSettingsChanges()
        proxifier.runningStatus.dropFirst()
            .sink { [weak self] running in self?.proxifierDidChange(running: running) }
            .store(in: &cancellables)
        scheduleCheck(reason: "启动")
    }

    deinit {
        debounceTask?.cancel()
        wiFiMonitor.stop()
    }

    var automationStatusText: String {
        guard settingsStore.automationEnabled else { return "已暂停" }
        return settingsStore.targetSSID.isEmpty ? "未配置" : "已启用"
    }

    var currentSSIDText: String {
        switch connection {
        case .connected(let ssid): return ssid
        case .disconnected: return "未连接"
        case .unknown: return locationAuthorization == .authorizedAlways ? "未获取到名称" : "需定位授权"
        }
    }

    var proxifierStatusText: String {
        proxifierIsRunning ? "运行中" : "未运行"
    }

    func requestLocationAuthorization() {
        wiFiMonitor.requestLocationAuthorization()
    }

    func diagnosticReport() -> String {
        diagnostics.diagnosticReport(
            currentSSID: currentSSIDText,
            proxifierStatus: proxifierStatusText,
            automationStatus: automationStatusText,
            settingsStore: settingsStore
        )
    }

    private func scheduleCheck(reason: String, addressOnly: Bool = false) {
        // DHCP and IPv6 updates share an already scheduled Wi-Fi or settings check.
        if addressOnly && waitingForWiFi { return }
        let needsDecision = !addressOnly || pendingReason != nil
        debounceTask?.cancel()
        pendingReason = nil
        waitingForWiFi = needsDecision
        let delay = settingsStore.debounceSeconds
        debounceTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay), tolerance: .milliseconds(10)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            let network = await wiFiMonitor.currentConnection()
            guard !Task.isCancelled else { return }
            debounceTask = nil
            waitingForWiFi = false
            // An IP-only change on the same Wi-Fi must not undo a manual quit.
            guard needsDecision || connection != network else { return }
            if connection != network { connection = network }
            diagnostics.log("\(reason)：Wi-Fi \(currentSSIDText)，Proxifier \(proxifierStatusText)，自动控制\(automationStatusText)")
            guard settingsStore.automationEnabled, !settingsStore.targetSSID.isEmpty else { return }
            await applyLatestNetwork(reason: reason)
        }
    }

    // A launch already submitted to macOS cannot be undone by cancelling the debounce.
    // Keep only the latest settled change and apply it after the current operation.
    private func applyLatestNetwork(reason: String) async {
        pendingReason = reason
        guard !switching else { return }
        switching = true
        defer { switching = false }
        while let reason = pendingReason {
            pendingReason = nil
            await switchIfNeeded(reason: reason)
        }
    }

    private func switchIfNeeded(reason: String) async {
        let shouldRun: Bool
        switch connection {
        case .connected(let ssid): shouldRun = ssid == settingsStore.targetSSID
        case .disconnected: shouldRun = false
        case .unknown: return
        }
        guard shouldRun != proxifier.isRunning() else { return }

        if shouldRun {
            do {
                try await proxifier.open(at: settingsStore.proxifierApplicationPath)
            } catch {
                diagnostics.error("打开 Proxifier 失败：\(error.localizedDescription)")
                return
            }
        } else if !(await closeProxifier()) {
            diagnostics.error("Proxifier 未能正常退出")
            return
        }

        guard settingsStore.automationEnabled, pendingReason == nil, debounceTask == nil else { return }
        let title = shouldRun ? "已打开 Proxifier" : "已关闭 Proxifier"
        diagnostics.log(title)
        guard settingsStore.showNotifications else { return }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = "\(reason)：\(currentSSIDText)"
        let request = UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)
        do {
            try await UNUserNotificationCenter.current().add(request)
        } catch {
            diagnostics.error("发送通知失败：\(error.localizedDescription)")
        }
    }

    private func closeProxifier() async -> Bool {
        proxifier.requestTermination()
        let exit = $proxifierIsRunning
            .first { [proxifier] running in !running && !proxifier.isRunning() }
            .timeout(.seconds(5), scheduler: DispatchQueue.main)
        for await _ in exit.values { return true }
        return !proxifier.isRunning()
    }

    private func observeSettingsChanges() {
        settingsStore.$automationEnabled.dropFirst()
            .sink { [weak self] enabled in
                if enabled {
                    self?.scheduleCheck(reason: "启用自动控制")
                } else {
                    self?.pendingReason = nil
                    self?.extensionCleanup.cancel()
                }
            }
            .store(in: &cancellables)

        settingsStore.$targetSSID.dropFirst()
            .sink { [weak self] _ in self?.scheduleCheck(reason: "目标 Wi-Fi 已更新") }
            .store(in: &cancellables)

        settingsStore.$proxifierApplicationPath.dropFirst()
            .sink { [weak self] _ in self?.scheduleCheck(reason: "Proxifier 路径已更新") }
            .store(in: &cancellables)
    }

    private func proxifierDidChange(running: Bool) {
        proxifierIsRunning = running
        diagnostics.log("Proxifier 运行状态变化: \(proxifierStatusText)")
        // Manual and automated quits share this one confirmed exit event.
        guard !running, settingsStore.automationEnabled else {
            extensionCleanup.cancel()
            return
        }
        extensionCleanup.schedule { [weak self] in
            guard let self else { return false }
            return settingsStore.automationEnabled && !proxifier.isRunning()
        }
    }
}
