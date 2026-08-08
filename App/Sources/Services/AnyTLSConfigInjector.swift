import Foundation
import Yams

/// Injects a Clash `type: anytls` proxy into an existing profile YAML, or
/// builds a minimal standalone profile when none is selected.
enum AnyTLSConfigInjector {
    /// Marker comment so we can recognize profiles created solely for
    /// manually-added AnyTLS outbounds.
    static let generatedMarker = "# meow-generated-anytls-profile"

    static func isGenerated(_ yaml: String) -> Bool {
        yaml.contains(generatedMarker)
    }

    /// Append `server` under `proxies:`. If a proxy with the same name already
    /// exists it is replaced. Returns the rewritten YAML document.
    static func append(_ server: AnyTLSServer, to yaml: String) throws -> String {
        var root = try parseRoot(yaml)
        var proxies = proxyList(from: root["proxies"])
        proxies.removeAll { ($0["name"] as? String) == server.name }
        proxies.append(server.dictionary())
        root["proxies"] = proxies
        return try Yams.dump(object: root, width: -1, allowUnicode: true)
    }

    /// Minimal local profile with one AnyTLS node + select groups.
    static func standaloneProfile(_ server: AnyTLSServer) throws -> String {
        let skeleton = """
        mixed-port: 7890
        mode: rule
        log-level: warning
        proxies: []
        proxy-groups:
          - name: PROXY
            type: select
            include-all-proxies: true
            proxies:
              - DIRECT
          - name: 默认
            type: select
            proxies:
              - PROXY
              - DIRECT
        rules:
          - GEOIP,LAN,DIRECT
          - GEOIP,CN,DIRECT
          - MATCH,默认
        """
        // Yams round-trip drops comments — re-prefix the marker after dump.
        let body = try append(server, to: skeleton)
        return "\(generatedMarker)\n\(body)"
    }

    // MARK: - Private

    private static func parseRoot(_ yaml: String) throws -> [String: Any] {
        guard let loaded = try Yams.load(yaml: yaml) as? [String: Any] else {
            throw AnyTLSConfigError.notAMapping
        }
        return loaded
    }

    private static func proxyList(from value: Any?) -> [[String: Any]] {
        if let typed = value as? [[String: Any]] {
            return typed
        }
        if let anyList = value as? [Any] {
            return anyList.compactMap { $0 as? [String: Any] }
        }
        return []
    }
}

private extension AnyTLSServer {
    func dictionary() -> [String: Any] {
        var dict: [String: Any] = [
            "name": name,
            "type": "anytls",
            "server": server,
            "port": port,
            "password": password,
            "udp": udp,
        ]
        if let sni, !sni.isEmpty {
            dict["sni"] = sni
        }
        if !alpn.isEmpty {
            dict["alpn"] = alpn
        }
        if skipCertVerify {
            dict["skip-cert-verify"] = true
        }
        return dict
    }
}

enum AnyTLSConfigError: LocalizedError {
    case notAMapping

    var errorDescription: String? {
        switch self {
        case .notAMapping:
            String(localized: "anytlsAdd.error.notAMapping")
        }
    }
}
