import CoreLocation
import CoreWLAN
import Dispatch
import Foundation
import SystemConfiguration

enum WiFiConnection: Equatable {
    case connected(String)
    case disconnected
    case unknown
}

final class WiFiMonitor: NSObject, CLLocationManagerDelegate {
    var onNetworkChange: (@MainActor (_ addressOnly: Bool) -> Void)?
    var onAuthorizationChange: (@MainActor (CLAuthorizationStatus) -> Void)?
    private let locationManager = CLLocationManager()
    private var dynamicStore: SCDynamicStore?
    private var runLoopSource: CFRunLoopSource?

    var locationAuthorization: CLAuthorizationStatus {
        locationManager.authorizationStatus
    }

    func requestLocationAuthorization() {
        locationManager.requestWhenInUseAuthorization()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
            guard let self else { return }
            onAuthorizationChange?(locationAuthorization)
        }
    }

    @MainActor
    func start() {
        dispatchPrecondition(condition: .onQueue(.main))
        guard dynamicStore == nil else { return }
        locationManager.delegate = self

        // The source runs on the main loop and is removed before the monitor is released.
        let callback: SCDynamicStoreCallBack = { _, changedKeys, info in
            guard let info else { return }
            let monitor = Unmanaged<WiFiMonitor>.fromOpaque(info).takeUnretainedValue()
            let keys = changedKeys as? [String] ?? []
            let addressOnly = !keys.isEmpty && keys.allSatisfy(WiFiMonitor.addressKeys.contains)
            Task { @MainActor [weak monitor] in
                monitor?.onNetworkChange?(addressOnly)
            }
        }

        var context = SCDynamicStoreContext(
            version: 0,
            info: Unmanaged.passUnretained(self).toOpaque(),
            retain: nil,
            release: nil,
            copyDescription: nil
        )

        guard let dynamicStore = SCDynamicStoreCreate(nil, "ProxifierSwitch" as CFString, callback, &context) else {
            Diagnostics.shared.error("Failed to create SCDynamicStore")
            return
        }

        let interfaceName = CWWiFiClient.shared().interface()?.interfaceName
        let keys = Self.notificationKeys(for: interfaceName) as CFArray

        guard SCDynamicStoreSetNotificationKeys(dynamicStore, keys, nil) else {
            Diagnostics.shared.error("Failed to set SCDynamicStore notification keys")
            return
        }

        guard let runLoopSource = SCDynamicStoreCreateRunLoopSource(nil, dynamicStore, 0) else {
            Diagnostics.shared.error("Failed to create SCDynamicStore run loop source")
            return
        }

        self.dynamicStore = dynamicStore
        self.runLoopSource = runLoopSource
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
    }

    func stop() {
        dispatchPrecondition(condition: .onQueue(.main))
        locationManager.delegate = nil
        if let runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), runLoopSource, .commonModes)
        }
        runLoopSource = nil
        dynamicStore = nil
    }

    func currentConnection() async -> WiFiConnection {
        guard let interface = CWWiFiClient.shared().interface() else { return .unknown }
        if let ssid = interface.ssid(), !ssid.isEmpty { return .connected(ssid) }

        // A missing name alone can mean location access was denied.
        guard let name = interface.interfaceName else { return .unknown }
        let link = SCDynamicStoreCopyValue(nil, Self.linkKey(for: name)) as? [String: Any]
        let active = link?[kSCPropNetLinkActive as String] as? Bool
        return active == false ? .disconnected : .unknown
    }

    // Populate the settings field from cache. Only opening the list needs a fresh scan.
    static func availableSSIDs(scan: Bool) async -> [String] {
        guard let interface = CWWiFiClient.shared().interface() else { return [] }
        var names = interface.cachedScanResults()?.compactMap(\.ssid) ?? []
        if let current = interface.ssid() { names.append(current) }
        if scan, let networks = try? interface.scanForNetworks(withName: nil) {
            names += networks.compactMap(\.ssid)
        }
        return names
    }

    private static func linkKey(for interfaceName: String) -> CFString {
        SCDynamicStoreKeyCreateNetworkInterfaceEntity(
            nil, kSCDynamicStoreDomainState, interfaceName as CFString, kSCEntNetLink
        )
    }

    private static let addressKeys = ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"]

    private static func notificationKeys(for interfaceName: String?) -> [CFString] {
        var keys = addressKeys
        if let interfaceName, !interfaceName.isEmpty {
            keys.append(linkKey(for: interfaceName) as String)
            keys.append("State:/Network/Interface/\(interfaceName)/AirPort")
            keys.append("Setup:/Network/Interface/\(interfaceName)/AirPort")
        }

        return keys.map { $0 as CFString }
    }
}
