import Foundation

enum CleanupService {
    static let name = "com.local.ProxifierSwitch.Helper"
}

@objc(ExtensionCleanupProtocol)
protocol ExtensionCleanupProtocol {
    // The caller never supplies a process name, PID or command.
    func cleanupProxifierExtension(reply: @escaping (Bool, String) -> Void)
}
