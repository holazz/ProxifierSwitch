import Foundation
import OSLog

@MainActor
final class Diagnostics {
    static let shared = Diagnostics()

    private let logger = Logger(subsystem: AppConstants.appBundleIdentifier, category: "default")
    private var entries: [String] = []
    var isEnabled = true

    private init() {}

    func log(_ makeMessage: @autoclosure () -> String) {
        guard isEnabled else { return }
        let message = makeMessage()
        logger.info("\(message, privacy: .private)")
        append("INFO", message)
    }

    func error(_ makeMessage: @autoclosure () -> String) {
        guard isEnabled else { return }
        let message = makeMessage()
        logger.error("\(message, privacy: .private)")
        append("ERROR", message)
    }

    func diagnosticReport(
        currentSSID: String,
        proxifierStatus: String,
        automationStatus: String,
        settingsStore: SettingsStore
    ) -> String {
        let recentEntries = entries.joined(separator: "\n")
        let targetSSID = settingsStore.targetSSID.isEmpty ? "None" : settingsStore.targetSSID
        return """
        Proxifier Switch Diagnostics
        Generated: \(Date().ISO8601Format())
        Automation: \(automationStatus)
        Current Wi-Fi: \(currentSSID)
        Proxifier: \(proxifierStatus)
        Target SSID: \(targetSSID)
        Proxifier Path: \(settingsStore.proxifierApplicationPath)
        Launch At Login: \(settingsStore.launchAtLogin)
        Notifications: \(settingsStore.showNotifications)
        Debounce Seconds: \(settingsStore.debounceSeconds)
        Diagnostic Logging: \(settingsStore.diagnosticLoggingEnabled)

        Recent Events:
        \(recentEntries.isEmpty ? "No recent events" : recentEntries)
        """
    }

    private func append(_ level: String, _ message: String) {
        entries.append("[\(Date().ISO8601Format())] \(level): \(message)")
        if entries.count > 100 {
            entries.removeFirst(entries.count - 100)
        }
    }
}
