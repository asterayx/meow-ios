import Foundation

// keep in sync with PacketTunnel/Sources/MWPreferences.h MWPrefKey* constants

/// Keys used for preferences shared via the App Group UserDefaults suite.
public enum PreferenceKey {
    public static let mixedPort = "com.meow.mixedPort"
    public static let logLevel = "com.meow.logLevel"
    public static let allowLan = "com.meow.allowLan"
    public static let onDemand = "com.meow.onDemand"
    public static let blockHTTP3 = "com.meow.blockHTTP3"
    public static let ipv6Enabled = "com.meow.ipv6Enabled"
    /// App-only NE tunnel routing flags (applied via `NETunnelProviderProtocol`
    /// in the containing app — the extension never reads these keys).
    public static let includeAllNetworks = "com.meow.includeAllNetworks"
    public static let includeAPNs = "com.meow.includeAPNs"
    public static let includeCellularServices = "com.meow.includeCellularServices"
    public static let pendingIntent = "com.meow.pendingIntent"
    public static let selectedProfileID = "com.meow.selectedProfileID"
    /// App-only bookkeeping for `DailyTrafficAccumulator` — the extension
    /// never reads or writes this key. Lives in the App Group (rather than
    /// the app's local `UserDefaults.standard`) purely for durability
    /// alongside the rest of the shared state; no cross-process meaning.
    public static let trafficAccumulatorBaseline = "com.meow.trafficAccumulatorBaseline"
}

public enum PreferenceDefaults {
    public static let mixedPort: Int = 7890
    public static let logLevel: String = "info"
    public static let allowLan: Bool = false
    public static let onDemand: Bool = false
    public static let blockHTTP3: Bool = false
    public static let ipv6Enabled: Bool = false
    /// Full-tunnel kill-switch style routing. Off by default — enabling can
    /// increase PacketTunnel reclaim rate on iOS (see VpnManager notes).
    public static let includeAllNetworks: Bool = false
    /// When `includeAllNetworks` is on: APNs goes through the tunnel (UI
    /// "include APNs" = true → `excludeAPNs = false`). Default on.
    public static let includeAPNs: Bool = true
    /// When `includeAllNetworks` is on: cellular services (VoLTE / IMS / …)
    /// go through the tunnel. Default off → `excludeCellularServices = true`.
    public static let includeCellularServices: Bool = false
}

public struct Preferences: Sendable {
    public var mixedPort: Int
    public var logLevel: String
    public var allowLan: Bool
    public var onDemand: Bool
    public var blockHTTP3: Bool
    public var ipv6Enabled: Bool
    public var includeAllNetworks: Bool
    public var includeAPNs: Bool
    public var includeCellularServices: Bool

    public init(
        mixedPort: Int = PreferenceDefaults.mixedPort,
        logLevel: String = PreferenceDefaults.logLevel,
        allowLan: Bool = PreferenceDefaults.allowLan,
        onDemand: Bool = PreferenceDefaults.onDemand,
        blockHTTP3: Bool = PreferenceDefaults.blockHTTP3,
        ipv6Enabled: Bool = PreferenceDefaults.ipv6Enabled,
        includeAllNetworks: Bool = PreferenceDefaults.includeAllNetworks,
        includeAPNs: Bool = PreferenceDefaults.includeAPNs,
        includeCellularServices: Bool = PreferenceDefaults.includeCellularServices,
    ) {
        self.mixedPort = mixedPort
        self.logLevel = logLevel
        self.allowLan = allowLan
        self.onDemand = onDemand
        self.blockHTTP3 = blockHTTP3
        self.ipv6Enabled = ipv6Enabled
        self.includeAllNetworks = includeAllNetworks
        self.includeAPNs = includeAPNs
        self.includeCellularServices = includeCellularServices
    }

    public static func load(from defaults: UserDefaults) -> Preferences {
        var prefs = Preferences()
        if defaults.object(forKey: PreferenceKey.mixedPort) != nil {
            prefs.mixedPort = defaults.integer(forKey: PreferenceKey.mixedPort)
        }
        prefs.logLevel = defaults.string(forKey: PreferenceKey.logLevel) ?? PreferenceDefaults.logLevel
        if defaults.object(forKey: PreferenceKey.allowLan) != nil {
            prefs.allowLan = defaults.bool(forKey: PreferenceKey.allowLan)
        }
        if defaults.object(forKey: PreferenceKey.onDemand) != nil {
            prefs.onDemand = defaults.bool(forKey: PreferenceKey.onDemand)
        }
        if defaults.object(forKey: PreferenceKey.blockHTTP3) != nil {
            prefs.blockHTTP3 = defaults.bool(forKey: PreferenceKey.blockHTTP3)
        }
        if defaults.object(forKey: PreferenceKey.ipv6Enabled) != nil {
            prefs.ipv6Enabled = defaults.bool(forKey: PreferenceKey.ipv6Enabled)
        }
        if defaults.object(forKey: PreferenceKey.includeAllNetworks) != nil {
            prefs.includeAllNetworks = defaults.bool(forKey: PreferenceKey.includeAllNetworks)
        }
        if defaults.object(forKey: PreferenceKey.includeAPNs) != nil {
            prefs.includeAPNs = defaults.bool(forKey: PreferenceKey.includeAPNs)
        }
        if defaults.object(forKey: PreferenceKey.includeCellularServices) != nil {
            prefs.includeCellularServices = defaults.bool(forKey: PreferenceKey.includeCellularServices)
        }
        return prefs
    }

    public func save(to defaults: UserDefaults) {
        defaults.set(mixedPort, forKey: PreferenceKey.mixedPort)
        defaults.set(logLevel, forKey: PreferenceKey.logLevel)
        defaults.set(allowLan, forKey: PreferenceKey.allowLan)
        defaults.set(onDemand, forKey: PreferenceKey.onDemand)
        defaults.set(blockHTTP3, forKey: PreferenceKey.blockHTTP3)
        defaults.set(ipv6Enabled, forKey: PreferenceKey.ipv6Enabled)
        defaults.set(includeAllNetworks, forKey: PreferenceKey.includeAllNetworks)
        defaults.set(includeAPNs, forKey: PreferenceKey.includeAPNs)
        defaults.set(includeCellularServices, forKey: PreferenceKey.includeCellularServices)
    }
}
