import Foundation
@testable import meow_ios
import Testing

@Suite("AnyTLSConfigInjector")
struct AnyTLSConfigInjectorTests {
    private let sample = AnyTLSServer(
        name: "🇯🇵DMIT AnyTLS",
        server: "jd.asterayx.com",
        port: 5432,
        password: "secret",
        sni: "jd.asterayx.com",
        skipCertVerify: false,
    )

    @Test
    func `append injects anytls under proxies`() throws {
        let base = """
        proxies: []
        proxy-groups:
          - name: PROXY
            type: select
            proxies: [DIRECT]
        rules:
          - MATCH,PROXY
        """
        let out = try AnyTLSConfigInjector.append(sample, to: base)
        #expect(out.contains("anytls"))
        #expect(out.contains("jd.asterayx.com"))
        #expect(out.contains("5432"))
        #expect(AnyTLSConfigInjector.isGenerated(out) == false)
    }

    @Test
    func `append replaces same-name entry`() throws {
        let first = try AnyTLSConfigInjector.standaloneProfile(sample)
        let updated = AnyTLSServer(
            name: sample.name,
            server: "other.example.com",
            port: 8443,
            password: "new",
        )
        let out = try AnyTLSConfigInjector.append(updated, to: first)
        #expect(out.contains("other.example.com"))
        #expect(out.contains("8443"))
        #expect(!out.contains("jd.asterayx.com"))
    }

    @Test
    func `standalone profile carries marker`() throws {
        let out = try AnyTLSConfigInjector.standaloneProfile(sample)
        #expect(AnyTLSConfigInjector.isGenerated(out))
        #expect(out.contains("anytls") || out.contains("type: anytls"))
    }
}
