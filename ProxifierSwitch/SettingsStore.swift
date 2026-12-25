import Combine
import Foundation
import ServiceManagement
import UserNotifications

@MainActor
final class SettingsStore: ObservableObject {
    @Published var automationEnabled: Bool {
        didSet { defaults.set(automationEnabled, forKey: Keys.automationEnabled) }
    }

    @Published private(set) var targetSSID: String

    @Published var proxifierApplicationPath: String {
        didSet { defaults.set(proxifierApplicationPath, forKey: Keys.proxifierApplicationPath) }
    }

    @Published var launchAtLogin: Bool {
        didSet {
            defaults.set(launchAtLogin, forKey: Keys.launchAtLogin)
            configureLaunchAtLogin()
        }
    }

    @Published var showNotifications: Bool {
        didSet {
            defaults.set(showNotifications, forKey: Keys.showNotifications)
            if showNotifications {
                requestNotificationAuthorization()
            }
        }
    }

    @Published var debounceSeconds: Int {
        didSet { defaults.set(debounceSeconds, forKey: Keys.debounceSeconds) }
    }

    @Published var diagnosticLoggingEnabled: Bool {
        didSet {
            defaults.set(diagnosticLoggingEnabled, forKey: Keys.diagnosticLoggingEnabled)
            diagnostics.isEnabled = diagnosticLoggingEnabled
        }
    }

    private let defaults = UserDefaults.standard
    private let diagnostics = Diagnostics.shared

    init() {
        defaults.register(defaults: [
            Keys.launchAtLogin: true,
            Keys.diagnosticLoggingEnabled: true,
        ])

        automationEnabled = defaults.bool(forKey: Keys.automationEnabled)
        targetSSID = SSIDNormalizer.normalized(defaults.string(forKey: Keys.targetSSID) ?? "")
        proxifierApplicationPath = defaults.string(forKey: Keys.proxifierApplicationPath) ?? AppConstants.defaultProxifierApplicationPath
        launchAtLogin = defaults.bool(forKey: Keys.launchAtLogin)
        showNotifications = defaults.bool(forKey: Keys.showNotifications)
        debounceSeconds = min(5, max(1, defaults.integer(forKey: Keys.debounceSeconds)))
        diagnosticLoggingEnabled = defaults.bool(forKey: Keys.diagnosticLoggingEnabled)

        diagnostics.isEnabled = diagnosticLoggingEnabled
        configureLaunchAtLogin()
        if showNotifications {
            requestNotificationAuthorization()
        }
    }

    func setTargetSSID(_ rawValue: String) {
        let normalized = SSIDNormalizer.normalized(rawValue)
        guard targetSSID != normalized else { return }
        targetSSID = normalized
        defaults.set(normalized, forKey: Keys.targetSSID)
    }

    private func configureLaunchAtLogin() {
        let service = SMAppService.mainApp
        guard launchAtLogin != (service.status == .enabled) else { return }
        do {
            if launchAtLogin {
                try service.register()
            } else {
                try service.unregister()
            }
        } catch {
            diagnostics.error("开机启动设置失败：\(error.localizedDescription)")
        }
    }

    private func requestNotificationAuthorization() {
        Task {
            do {
                let granted = try await UNUserNotificationCenter.current().requestAuthorization(options: [.alert])
                diagnostics.log("通知授权：\(granted)")
            } catch {
                diagnostics.error("通知授权失败：\(error.localizedDescription)")
            }
        }
    }

    private enum Keys {
        static let automationEnabled = "automationEnabled"
        static let targetSSID = "targetSSID"
        static let proxifierApplicationPath = "proxifierApplicationPath"
        static let launchAtLogin = "launchAtLogin"
        static let showNotifications = "showNotifications"
        static let debounceSeconds = "debounceSeconds"
        static let diagnosticLoggingEnabled = "diagnosticLoggingEnabled"
    }
}

enum SSIDNormalizer {
    static func normalized(_ value: String) -> String {
        value.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func normalizedList(_ values: [String]) -> [String] {
        Array(Set(values.map(normalized).filter { !$0.isEmpty })).sorted()
    }
}
