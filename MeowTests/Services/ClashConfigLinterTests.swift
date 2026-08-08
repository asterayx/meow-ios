import Foundation
@testable import meow_ios
import Testing

@Suite("ClashConfigLinter")
struct ClashConfigLinterTests {
    @Test
    func `IP-ASN and SRC-IP-ASN are recognized rule types`() {
        let yaml = """
        rules:
          - IP-ASN,9808,DIRECT
          - SRC-IP-ASN,15169,PROXY,no-resolve
          - MATCH,DIRECT
        """
        let diags = ClashConfigLinter.lint(yaml)
        #expect(diags.isEmpty, "unexpected: \(diags.map(\.message))")
    }

    @Test
    func `unknown rule type still warns`() {
        let yaml = """
        rules:
          - NOT-A-REAL-RULE,x,DIRECT
        """
        let diags = ClashConfigLinter.lint(yaml)
        #expect(diags.contains { $0.message.contains("unknown rule type") })
    }

    @Test
    func `anytls is a recognized proxy type`() {
        let yaml = """
        proxies:
          - name: jp
            type: anytls
            server: 1.2.3.4
            port: 443
            password: secret
        """
        let diags = ClashConfigLinter.lint(yaml)
        #expect(!diags.contains { $0.message.contains("unknown proxy type") })
        #expect(!diags.contains { $0.message.contains("requires 'server'") })
    }

    @Test
    func `vless vmess snell are flagged as unknown engine types`() {
        let yaml = """
        proxies:
          - { name: a, type: vless, server: 1.1.1.1, port: 443, uuid: x }
          - { name: b, type: vmess, server: 1.1.1.1, port: 443, uuid: x, alterId: 0, cipher: auto }
          - { name: c, type: snell, server: 1.1.1.1, port: 44016, psk: x }
        """
        let diags = ClashConfigLinter.lint(yaml)
        #expect(diags.count(where: { $0.message.contains("unknown proxy type") }) == 3)
    }

    @Test
    func `AND OR NOT NETWORK logic rules are recognized`() {
        let yaml = """
        rules:
          - AND,((NETWORK,UDP),(DST-PORT,500),(IP-CIDR,208.54.0.0/16)),DIRECT
          - AND,((NETWORK,UDP),(DST-PORT,4500),(IP-CIDR,208.54.0.0/16)),DIRECT
          - OR,((DOMAIN-SUFFIX,example.com),(DST-PORT,443)),PROXY
          - NOT,((GEOIP,CN)),PROXY
          - NETWORK,tcp,PROXY
          - MATCH,DIRECT
        """
        let diags = ClashConfigLinter.lint(yaml)
        #expect(
            !diags.contains { $0.message.contains("unknown rule type") },
            "unexpected: \(diags.map(\.message))",
        )
    }

    @Test
    func `include-all bool keys are validated`() {
        let bad = """
        proxy-groups:
          - name: g
            type: select
            include-all: tru
            proxies: [DIRECT]
        """
        let diags = ClashConfigLinter.lint(bad)
        #expect(diags.contains { $0.message.contains("include-all") })

        let good = """
        proxy-groups:
          - name: g
            type: select
            include-all: true
            include-all-proxies: false
            proxies: [DIRECT]
        """
        let goodDiags = ClashConfigLinter.lint(good)
        #expect(!goodDiags.contains { $0.message.contains("include-all") })
    }
}
