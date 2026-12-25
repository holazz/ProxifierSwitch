import CryptoKit
import Foundation
import Security

enum HelperInstallation {
    enum Status: String {
        case missing = "未安装"
        case outdated = "需要更新授权"
        case installed = "已安装"
    }

    static let binary = "/Library/PrivilegedHelperTools/\(CleanupService.name)"
    static let plist = "/Library/LaunchDaemons/\(CleanupService.name).plist"

    // Local builds are ad-hoc signed. A bundle identifier alone would allow an impersonator.
    static let clientHash: String? = {
        var code: SecCode?
        var info: CFDictionary?
        var staticCode: SecStaticCode?
        guard SecCodeCopySelf([], &code) == errSecSuccess, let code,
              SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode,
              SecCodeCopySigningInformation(staticCode, [], &info) == errSecSuccess,
              let digest = (info as? [String: Any])?[kSecCodeInfoUnique as String] as? Data,
              digest.count == 20 else { return nil }
        return digest.map { String(format: "%02x", $0) }.joined()
    }()

    static var status: Status {
        guard FileManager.default.fileExists(atPath: plist) else { return .missing }
        guard let clientHash, FileManager.default.isExecutableFile(atPath: binary),
              let data = FileManager.default.contents(atPath: plist),
              let job = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              job["ProgramArguments"] as? [String] == [binary, String(getuid()), clientHash]
        else { return .outdated }
        return .installed
    }

    static func change(install: Bool) async throws {
        try await Task.detached {
            guard let scriptURL = Bundle.main.url(forResource: "ManageHelper", withExtension: "sh"),
                  let helper = Bundle.main.url(forAuxiliaryExecutable: CleanupService.name),
                  let hash = clientHash else { throw CocoaError(.fileReadNoSuchFile) }
            let script = try String(contentsOf: scriptURL, encoding: .utf8)
            let executable = try Data(contentsOf: helper)
            var code: SecStaticCode?
            var pin: SecRequirement?
            let requirement = "cdhash H\"\(hash)\"" as CFString
            let flags = SecCSFlags(rawValue: kSecCSCheckNestedCode)
            guard SecRequirementCreateWithString(requirement, [], &pin) == errSecSuccess, let pin,
                  SecStaticCodeCreateWithPath(Bundle.main.bundleURL as CFURL, [], &code) == errSecSuccess,
                  let code, SecStaticCodeCheckValidity(code, flags, pin) == errSecSuccess,
                  try String(contentsOf: scriptURL, encoding: .utf8) == script,
                  try Data(contentsOf: helper) == executable
            else { throw CocoaError(.executableLoad) }
            let digest = SHA256.hash(data: executable).map { String(format: "%02x", $0) }.joined()

            // Pass even paths with quotes as data. The system handles authentication.
            let command = """
            on run argv
                set cmd to "/usr/bin/env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin /bin/sh -c "
                repeat with arg in argv
                    set cmd to cmd & quoted form of (contents of arg) & " "
                end repeat
                do shell script cmd with administrator privileges
            end run
            """
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            process.arguments = ["-e", command, script, "ManageHelper", install ? "install" : "uninstall",
                                 helper.path, digest, String(getuid()), hash]
            let errors = Pipe()
            process.standardError = errors
            try process.run()
            let output = errors.fileHandleForReading.readDataToEndOfFile()
            process.waitUntilExit()
            guard process.terminationStatus == 0 else {
                let message = String(decoding: output, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
                throw NSError(domain: CleanupService.name, code: Int(process.terminationStatus),
                              userInfo: [NSLocalizedDescriptionKey: message.isEmpty ? "授权操作失败" : message])
            }
        }.value
    }
}
