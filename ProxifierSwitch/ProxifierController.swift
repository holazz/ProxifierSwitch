import AppKit
import Combine

struct ProxifierController {
    private var applications: [NSRunningApplication] {
        NSRunningApplication.runningApplications(withBundleIdentifier: AppConstants.proxifierBundleIdentifier)
    }

    func isRunning() -> Bool {
        !applications.isEmpty
    }

    // Workspace quit notifications can miss apps running only in the menu bar.
    var runningStatus: some Publisher<Bool, Never> {
        NSWorkspace.shared.publisher(for: \.runningApplications)
            .map { _ in isRunning() }
            .removeDuplicates()
    }

    func open(at path: String) async throws {
        let preferred = URL(filePath: path)
        let id = AppConstants.proxifierBundleIdentifier
        let workspace = NSWorkspace.shared
        let url = Bundle(url: preferred)?.bundleIdentifier == id
            ? preferred : workspace.urlForApplication(withBundleIdentifier: id)
        guard let url else { throw CocoaError(.fileNoSuchFile) }

        let configuration = NSWorkspace.OpenConfiguration()
        configuration.activates = false
        configuration.hides = true
        try await workspace.openApplication(at: url, configuration: configuration)
    }

    func requestTermination() {
        for app in applications { app.terminate() }
    }
}
