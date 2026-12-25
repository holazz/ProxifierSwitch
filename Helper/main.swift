import Foundation

final class CleanupListener: NSObject, NSXPCListenerDelegate, ExtensionCleanupProtocol {
    let user: uid_t
    let requirement: String

    init(user: uid_t, hash: String) {
        self.user = user
        requirement = "cdhash H\"\(hash)\""
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection connection: NSXPCConnection) -> Bool {
        guard connection.effectiveUserIdentifier == user else { return false }
        connection.setCodeSigningRequirement(requirement)
        connection.exportedInterface = NSXPCInterface(with: ExtensionCleanupProtocol.self)
        connection.exportedObject = self
        connection.resume()
        return true
    }

    func cleanupProxifierExtension(reply: @escaping (Bool, String) -> Void) {
        // The app invalidates its connection once it has received the reply.
        NSXPCConnection.current()?.invalidationHandler = { exit(EXIT_SUCCESS) }
        let (success, message) = ExtensionProcess.cleanup()
        reply(success, message)
    }
}

// Only the root-owned launchd plist supplies the approved user and app's code directory hash.
let args = CommandLine.arguments
guard getuid() == 0, args.count == 3, let user = uid_t(args[1]), user > 0,
      args[2].count == 40, args[2].allSatisfy(\.isHexDigit) else { exit(EXIT_FAILURE) }

let delegate = CleanupListener(user: user, hash: args[2])
let listener = NSXPCListener(machServiceName: CleanupService.name)
listener.delegate = delegate
listener.resume()
// Bound the lifetime even if a client disappears without sending a request.
DispatchQueue.main.asyncAfter(deadline: .now() + 10) { exit(EXIT_SUCCESS) }
dispatchMain()
