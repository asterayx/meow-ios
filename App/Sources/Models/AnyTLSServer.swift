import Foundation

/// Clash `type: anytls` outbound fields supported by meow-rs when the
/// `anytls` Cargo feature is enabled (server / port / password required;
/// sni + skip-cert-verify optional).
struct AnyTLSServer: Equatable {
    var name: String
    var server: String
    var port: Int
    var password: String
    var sni: String?
    var skipCertVerify: Bool
    /// Clash `alpn:` list (e.g. `["h2", "http/1.1"]`). Empty = omit.
    var alpn: [String]
    /// Enable UDP-over-TCP v2 (`udp: true`). Default on to match mihomo.
    var udp: Bool

    init(
        name: String,
        server: String,
        port: Int,
        password: String,
        sni: String? = nil,
        skipCertVerify: Bool = false,
        // Empty by default — many AnyTLS servers reject or mis-route clients
        // that advertise `h2` only. Users can still set ALPN in the add sheet.
        alpn: [String] = [],
        udp: Bool = true,
    ) {
        self.name = name
        self.server = server
        self.port = port
        self.password = password
        self.sni = sni
        self.skipCertVerify = skipCertVerify
        self.alpn = alpn
        self.udp = udp
    }

    /// YAML fragment for one `proxies:` list entry.
    func yamlFragment() -> String {
        var lines = [
            "  - name: \(yamlQuoted(name))",
            "    type: anytls",
            "    server: \(yamlQuoted(server))",
            "    port: \(port)",
            "    password: \(yamlQuoted(password))",
            "    udp: \(udp ? "true" : "false")",
        ]
        if let sni, !sni.isEmpty {
            lines.append("    sni: \(yamlQuoted(sni))")
        }
        if !alpn.isEmpty {
            lines.append("    alpn:")
            for proto in alpn {
                lines.append("      - \(yamlQuoted(proto))")
            }
        }
        if skipCertVerify {
            lines.append("    skip-cert-verify: true")
        }
        return lines.joined(separator: "\n")
    }

    private func yamlQuoted(_ value: String) -> String {
        // Prefer double quotes so emoji / spaces / special chars stay intact.
        let escaped = value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
