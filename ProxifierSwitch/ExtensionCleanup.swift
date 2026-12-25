import AppKit
import os

@MainActor
final class ExtensionCleanup: ObservableObject {
    @Published private(set) var status = HelperInstallation.status
    @Published private(set) var isChanging = false
    @Published private(set) var message: String?
    private var pending: Task<Void, Never>?

    func offerInstallationIfNeeded() {
        let key = "hasOfferedExtensionCleanup"
        guard status == .missing, !UserDefaults.standard.bool(forKey: key) else { return }
        UserDefaults.standard.set(true, forKey: key)
        let alert = NSAlert()
        alert.messageText = "安装退出清理辅助程序？"
        alert.informativeText = "开启自动控制时，Proxifier 退出 1 秒后，辅助程序会强制结束残留的网络扩展进程，现有连接可能中断。安装需要管理员授权，也可以稍后在设置中安装。"
        alert.addButton(withTitle: "安装…")
        alert.addButton(withTitle: "稍后")
        NSApp.activate()
        if alert.runModal() == .alertFirstButtonReturn {
            Task { await changeInstallation(install: true) }
        }
    }

    func changeInstallation(install: Bool) async {
        guard !isChanging else { return }
        cancel()
        isChanging = true
        message = nil
        defer {
            status = HelperInstallation.status
            isChanging = false
        }
        do {
            try await HelperInstallation.change(install: install)
        } catch {
            Diagnostics.shared.error("Helper setup: \(error.localizedDescription)")
            message = "操作取消或失败，请重新授权"
        }
    }

    func cancel() {
        pending?.cancel()
        pending = nil
    }

    func schedule(afterExitIf shouldClean: @escaping @MainActor () -> Bool) {
        cancel()
        guard status == .installed, !isChanging else { return }
        pending = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(1), tolerance: .milliseconds(10)) } catch { return }
            guard let self, shouldClean() else { return }
            let (success, result) = await Self.request()
            if success {
                Diagnostics.shared.log(result)
            } else {
                Diagnostics.shared.error(result)
            }
            if !Task.isCancelled { message = result }
        }
    }

    private static func request() async -> (Bool, String) {
        let connection = NSXPCConnection(machServiceName: CleanupService.name, options: .privileged)
        connection.remoteObjectInterface = NSXPCInterface(with: ExtensionCleanupProtocol.self)
        connection.resume()
        var timeout: Task<Void, Never>?
        defer {
            timeout?.cancel()
            connection.invalidate()
        }

        return await withCheckedContinuation { continuation in
            // XPC failure, reply and timeout can race. Only the first resumes the caller.
            let pending = OSAllocatedUnfairLock(initialState: Optional(continuation))
            let finish: (Bool, String) -> Void = { success, message in
                let reply = pending.withLock { value in
                    defer { value = nil }
                    return value
                }
                reply?.resume(returning: (success, message))
            }
            let remote = connection.remoteObjectProxyWithErrorHandler { _ in
                finish(false, "无法连接辅助程序，请检查后台权限或重新安装")
            }
            guard let service = remote as? ExtensionCleanupProtocol else {
                finish(false, "辅助程序接口不可用")
                return
            }
            service.cleanupProxifierExtension(reply: finish)
            timeout = Task {
                do { try await Task.sleep(for: .seconds(5)) } catch { return }
                finish(false, "等待辅助程序响应超时")
            }
        }
    }
}
