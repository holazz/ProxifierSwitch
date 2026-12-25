import Foundation
import Security

enum ExtensionProcess {
    static let identifier = "com.initex.proxifier.v3.macos.ProxifierExtension"
    static let requirement = """
        anchor apple generic and identifier "\(identifier)" and certificate leaf[subject.OU] = "NXELXU5YLW"
        """

    static func isExtensionPath(_ path: String) -> Bool {
        guard path.hasPrefix("/Library/SystemExtensions/") else { return false }
        let parts = path.split(separator: "/")
        return parts.count == 7 && parts[0] == "Library" && parts[1] == "SystemExtensions"
            && UUID(uuidString: String(parts[2])) != nil
            && parts[3] == "\(identifier).systemextension" && parts[4] == "Contents"
            && parts[5] == "MacOS" && parts[6] == identifier
    }

    private static func isOfficialExtension(_ pid: pid_t) -> Bool {
        var code: SecCode?
        var rule: SecRequirement?
        let attributes = [kSecGuestAttributePid as String: pid] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attributes, [], &code) == errSecSuccess, let code,
              SecRequirementCreateWithString(requirement as CFString, [], &rule) == errSecSuccess,
              let rule else { return false }
        return SecCodeCheckValidity(code, [], rule) == errSecSuccess
    }

    static func cleanup() -> (Bool, String) {
        guard geteuid() == 0 else { return (false, "辅助程序未获授权") }
        let size = proc_listpids(UInt32(PROC_UID_ONLY), 0, nil, 0)
        guard size > 0 else { return (false, "无法读取进程列表") }
        let capacity = Int(size) / MemoryLayout<pid_t>.stride + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        let bytes = pids.withUnsafeMutableBytes {
            proc_listpids(UInt32(PROC_UID_ONLY), 0, $0.baseAddress, Int32($0.count))
        }
        let count = Int(bytes) / MemoryLayout<pid_t>.stride
        guard count > 0, count < capacity else { return (false, "进程列表不完整") }

        var buffer = [CChar](repeating: 0, count: Int(4 * MAXPATHLEN))
        func path(of pid: pid_t) -> String? {
            guard proc_pidpath(pid, &buffer, UInt32(buffer.count)) > 0 else { return nil }
            return String(cString: buffer)
        }

        for pid in pids.prefix(count) where pid > 1 {
            guard let originalPath = path(of: pid), isExtensionPath(originalPath) else { continue }
            guard isOfficialExtension(pid) else { return (false, "无法验证 Proxifier 扩展签名") }

            // Watch just this instance. A replacement launched by macOS must be left alone.
            let exited = DispatchSemaphore(value: 0)
            let source = DispatchSource.makeProcessSource(identifier: pid, eventMask: .exit, queue: .global())
            source.setEventHandler { exited.signal() }
            source.activate()
            defer { source.cancel() }

            guard path(of: pid) == originalPath else { return (true, "扩展已退出") }
            if kill(pid, SIGKILL) != 0 {
                if errno == ESRCH { return (true, "扩展已退出") }
                return (false, "系统拒绝结束扩展（错误码 \(errno)）")
            }
            if exited.wait(timeout: .now() + .milliseconds(500)) == .timedOut,
               path(of: pid) == originalPath {
                return (false, "扩展尚未退出")
            }
            return (true, "已清理 Proxifier 扩展")
        }
        return (true, "没有残留的 Proxifier 扩展")
    }
}
