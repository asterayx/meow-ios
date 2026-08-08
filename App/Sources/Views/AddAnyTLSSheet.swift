import SwiftUI

/// Form for adding a Clash `type: anytls` outbound to the selected profile
/// (or a local generated profile when nothing is selected).
struct AddAnyTLSSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(SubscriptionService.self) private var service
    @Binding var error: String?

    @State private var name = ""
    @State private var server = ""
    @State private var port = "443"
    @State private var password = ""
    @State private var sni = ""
    // Empty default matches mihomo configs that omit `alpn:`.
    @State private var alpn = ""
    @State private var skipCertVerify = false
    @State private var udp = true
    @State private var submitting = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("anytlsAdd.field.name", text: $name)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("anytlsAdd.nameField")
                    TextField("anytlsAdd.field.server", text: $server)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .accessibilityIdentifier("anytlsAdd.serverField")
                    TextField("anytlsAdd.field.port", text: $port)
                        .keyboardType(.numberPad)
                        .accessibilityIdentifier("anytlsAdd.portField")
                    SecureField("anytlsAdd.field.password", text: $password)
                        .textContentType(.password)
                        .accessibilityIdentifier("anytlsAdd.passwordField")
                    Toggle("anytlsAdd.toggle.udp", isOn: $udp)
                        .accessibilityIdentifier("anytlsAdd.udpToggle")
                } header: {
                    Text("anytlsAdd.section.server")
                } footer: {
                    Text("anytlsAdd.footer.profile")
                }

                Section {
                    TextField("anytlsAdd.field.sni", text: $sni)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("anytlsAdd.sniField")
                    TextField("anytlsAdd.field.alpn", text: $alpn)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .accessibilityIdentifier("anytlsAdd.alpnField")
                    Toggle("anytlsAdd.toggle.skipCertVerify", isOn: $skipCertVerify)
                        .accessibilityIdentifier("anytlsAdd.skipCertVerifyToggle")
                } header: {
                    Text("anytlsAdd.section.tls")
                } footer: {
                    Text("anytlsAdd.footer.tls")
                }
            }
            .navigationTitle("anytlsAdd.nav.title")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("common.cancel") { dismiss() }
                        .accessibilityIdentifier("anytlsAdd.cancelButton")
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(LocalizedStringKey(
                        submitting ? "anytlsAdd.button.adding" : "anytlsAdd.button.add",
                    )) {
                        save()
                    }
                    .disabled(builtServer == nil || submitting)
                    .accessibilityIdentifier("anytlsAdd.addButton")
                }
            }
        }
    }

    private var builtServer: AnyTLSServer? {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedServer = server.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedPassword = password
        let trimmedSNI = sni.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, !trimmedServer.isEmpty, !trimmedPassword.isEmpty,
              let portValue = Int(port.trimmingCharacters(in: .whitespacesAndNewlines)),
              portValue > 0, portValue <= 65535
        else {
            return nil
        }
        let alpnList = alpn
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
            .map { String($0) }
        return AnyTLSServer(
            name: trimmedName,
            server: trimmedServer,
            port: portValue,
            password: trimmedPassword,
            sni: trimmedSNI.isEmpty ? nil : trimmedSNI,
            skipCertVerify: skipCertVerify,
            alpn: alpnList,
            udp: udp,
        )
    }

    private func save() {
        guard let server = builtServer else { return }
        submitting = true
        defer { submitting = false }
        do {
            _ = try service.addAnyTLS(server)
            dismiss()
        } catch {
            self.error = error.localizedDescription
        }
    }
}
