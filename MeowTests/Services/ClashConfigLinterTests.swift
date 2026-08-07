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
