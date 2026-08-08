import Foundation
import Yams

struct LintDiagnostic {
    let line: Int
    let message: String
}

enum ClashConfigLinter {
    static func lint(_ yaml: String) -> [LintDiagnostic] {
        guard let node = try? Yams.compose(yaml: yaml) else {
            return []
        }
        guard let root = node.mapping else { return [] }
        var diags: [LintDiagnostic] = []
        checkScalarTypos(node, into: &diags)
        checkProxies(root, into: &diags)
        checkProxyGroups(root, into: &diags)
        checkRules(root, into: &diags)
        return diags
    }

    // MARK: - Boolean typo detection (recursive)

    private static let validBools: Set<String> = [
        "true", "false", "yes", "no",
        "True", "False", "Yes", "No",
        "TRUE", "FALSE", "YES", "NO",
        "on", "off", "On", "Off", "ON", "OFF",
    ]

    private static let boolLike: Set<String> = [
        "tru", "ture", "treu", "trie", "reu",
        "fals", "flase", "fasle", "fale",
        "ye", "ys", "yse",
        "non", "noo",
    ]

    private static let knownBoolKeys: Set<String> = [
        "allow-lan", "ipv6", "geodata-mode",
        "enable", "store-fake-ip", "store-selected",
        "use-hosts", "use-system-hosts",
        "sniffing", "force-dns-mapping",
        "parse-pure-ip", "override-destination",
        "skip-cert-verify", "udp", "tls", "xudp",
        // Proxy-group mihomo shorthands (expanded by meow_patch_config).
        "include-all", "include-all-proxies", "include-all-providers",
    ]

    private static let knownIntKeys: Set<String> = [
        "port", "socks-port", "redir-port", "tproxy-port", "mixed-port",
        "keep-alive-interval", "keep-alive-idle",
        "interval", "tolerance", "timeout",
        "mtu", "up", "down",
        "recv-window-conn", "recv-window",
    ]

    private static func checkScalarTypos(
        _ node: Node,
        into diags: inout [LintDiagnostic],
    ) {
        guard let mapping = node.mapping else { return }
        for (keyNode, valNode) in mapping {
            if let scalar = valNode.scalar {
                let val = scalar.string
                let key = keyNode.scalar?.string ?? ""
                let line = valNode.mark?.line ?? 0
                if knownBoolKeys.contains(key), !validBools.contains(val) {
                    diags.append(LintDiagnostic(
                        line: line,
                        message: "'\(key)' expects true/false, got '\(val)'",
                    ))
                } else if boolLike.contains(val.lowercased()) {
                    diags.append(LintDiagnostic(
                        line: line,
                        message: "'\(val)' looks like a typo for true/false",
                    ))
                }
                if knownIntKeys.contains(key),
                   !val.isEmpty,
                   Int(val) == nil
                {
                    diags.append(LintDiagnostic(
                        line: line,
                        message: "'\(key)' expects an integer, got '\(val)'",
                    ))
                }
            }
            if valNode.mapping != nil {
                checkScalarTypos(valNode, into: &diags)
            }
            if let seq = valNode.sequence {
                for child in seq where child.mapping != nil {
                    checkScalarTypos(child, into: &diags)
                }
            }
        }
    }

    // MARK: - Proxy checks

    /// Types the engine is built to load (see meow-ios-ffi Cargo features).
    /// Kept narrower than full Clash Meta so the YAML editor flags nodes the
    /// PacketTunnel will drop (vless / vmess / snell / tuic / …).
    private static let validProxyTypes: Set<String> = [
        "ss", "trojan", "socks5", "http",
        "hysteria2", "anytls", "direct", "reject",
    ]

    private static func checkProxies(
        _ root: Node.Mapping,
        into diags: inout [LintDiagnostic],
    ) {
        guard let seq = root[Node("proxies")]?.sequence else { return }
        for entry in seq {
            guard let m = entry.mapping else { continue }
            let line = entry.mark?.line ?? 0
            guard let typeNode = m[Node("type")] else {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "proxy missing required field 'type'",
                ))
                continue
            }
            if let typeStr = typeNode.scalar?.string,
               !validProxyTypes.contains(typeStr)
            {
                diags.append(LintDiagnostic(
                    line: typeNode.mark?.line ?? line,
                    message: "unknown proxy type '\(typeStr)'",
                ))
            }
            checkProxyFields(m, line: line, into: &diags)
        }
    }

    private static func checkProxyFields(
        _ m: Node.Mapping,
        line: Int,
        into diags: inout [LintDiagnostic],
    ) {
        let typeStr = m[Node("type")]?.scalar?.string ?? ""
        let needsServer: Set = [
            "ss", "trojan", "socks5", "http",
            "hysteria2", "anytls",
        ]
        if needsServer.contains(typeStr) {
            if m[Node("server")] == nil {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "proxy type '\(typeStr)' requires 'server'",
                ))
            }
            if m[Node("port")] == nil {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "proxy type '\(typeStr)' requires 'port'",
                ))
            }
        }
    }

    // MARK: - Proxy-group checks

    private static let validGroupTypes: Set<String> = [
        "select", "url-test", "fallback", "load-balance", "relay",
    ]

    private static func checkProxyGroups(
        _ root: Node.Mapping,
        into diags: inout [LintDiagnostic],
    ) {
        guard let seq = root[Node("proxy-groups")]?.sequence else { return }
        for entry in seq {
            guard let m = entry.mapping else { continue }
            let line = entry.mark?.line ?? 0
            guard let typeNode = m[Node("type")] else {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "proxy-group missing required field 'type'",
                ))
                continue
            }
            if let typeStr = typeNode.scalar?.string,
               !validGroupTypes.contains(typeStr)
            {
                diags.append(LintDiagnostic(
                    line: typeNode.mark?.line ?? line,
                    message: "unknown proxy-group type '\(typeStr)'",
                ))
            }
            if m[Node("name")] == nil {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "proxy-group missing required field 'name'",
                ))
            }
        }
    }

    // MARK: - Rule checks

    private static let validRuleTypes: Set<String> = [
        "DOMAIN", "DOMAIN-SUFFIX", "DOMAIN-KEYWORD", "DOMAIN-REGEX",
        "GEOIP", "SRC-GEOIP", "GEOSITE",
        "IP-CIDR", "IP-CIDR6", "IP-ASN", "SRC-IP-ASN",
        "SRC-IP-CIDR", "SRC-PORT", "DST-PORT",
        "NETWORK", "IN-TYPE", "IN-USER", "IN-NAME",
        "PROCESS-NAME", "PROCESS-PATH",
        // Logical / nested rules (engine-supported; visual rule editor
        // still omits them — author via YAML).
        "AND", "OR", "NOT", "SUB-RULE",
        "RULE-SET", "SCRIPT", "MATCH",
        "DIRECT", "REJECT", "REJECT-DROP",
    ]

    private static func checkRules(
        _ root: Node.Mapping,
        into diags: inout [LintDiagnostic],
    ) {
        guard let seq = root[Node("rules")]?.sequence else { return }
        for entry in seq {
            guard let scalar = entry.scalar else { continue }
            let line = entry.mark?.line ?? 0
            // Trim so " AND,..." still matches; only the leading type token
            // is validated (AND/OR payloads contain nested commas).
            let trimmed = scalar.string.trimmingCharacters(in: .whitespaces)
            let parts = trimmed.split(separator: ",", maxSplits: 2, omittingEmptySubsequences: false)
            guard let ruleType = parts.first.map(String.init), !ruleType.isEmpty else { continue }
            if !validRuleTypes.contains(ruleType.uppercased()) {
                diags.append(LintDiagnostic(
                    line: line,
                    message: "unknown rule type '\(ruleType)'",
                ))
            }
        }
    }
}
