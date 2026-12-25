import SwiftUI
import UniformTypeIdentifiers
import UIKit

/// Cuenta › Cuentas: las cuentas de TorBox guardadas en el iPhone, para cambiar de una a otra.
struct AccountsView: View {
    @EnvironmentObject private var state: AppState
    @State private var adding = false
    @State private var switching: String?
    @State private var errorText: String?
    @State private var toRemove: SavedAccount?
    @State private var confirmCopyKey = false
    @State private var notice: String?

    var body: some View {
        List {
            Section {
                ForEach(state.accounts) { account in
                    Button { pick(account) } label: { row(account) }
                        .disabled(switching != nil)
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Quitar", role: .destructive) { toRemove = account }
                        }
                }
            } footer: {
                Text("Toca una cuenta para usarla. Desliza a la izquierda para quitarla del iPhone. Los ajustes, los favoritos y lo que ya bajaste al iPhone son los mismos para todas.")
            }

            Section {
                Button { adding = true } label: { Label("Agregar otra cuenta", systemImage: "person.badge.plus") }
                    .disabled(switching != nil)
            } footer: {
                Text("Los widgets, Compartir, la extensión de Safari y los avisos trabajan con la cuenta que está en uso.")
            }

            Section {
                Button { confirmCopyKey = true } label: { Label("Copiar API key", systemImage: "key") }
            } footer: {
                Text("Copia la API key de la cuenta que está en uso, para pegarla en otra app.")
            }

            if let errorText {
                Section { Label(errorText, systemImage: "exclamationmark.triangle").foregroundStyle(.orange) }
            }
        }
        .navigationTitle("Cuentas")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $adding) {
            LoginView(adding: true) { adding = false }
        }
        .confirmationDialog("¿Copiar tu API key?", isPresented: $confirmCopyKey, titleVisibility: .visible) {
            Button("Copiar") {
                UIPasteboard.general.setItems([[UTType.plainText.identifier: state.currentAPIKey ?? ""]],
                                              options: [.expirationDate: Date().addingTimeInterval(120)])
                notice = L("API key copiada. Se borra del portapapeles en 2 minutos.")
            }
        } message: {
            Text("Quien tenga tu API key puede usar tu cuenta de TorBox. Pégala solo en apps de confianza.")
        }
        .alert(notice ?? "", isPresented: Binding(get: { notice != nil }, set: { if !$0 { notice = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .confirmationDialog("¿Quitar esta cuenta? Se borra su API key del iPhone.",
                            isPresented: Binding(get: { toRemove != nil }, set: { if !$0 { toRemove = nil } }),
                            titleVisibility: .visible, presenting: toRemove) { account in
            Button("Quitar", role: .destructive) { state.removeAccount(account) }
        } message: { account in
            Text(Self.label(account))
        }
    }

    static func label(_ account: SavedAccount) -> String {
        if let email = account.email, !email.isEmpty { return email }
        return L("Cuenta sin correo")
    }

    private func row(_ account: SavedAccount) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "person.crop.circle").font(.title2).foregroundStyle(Brand.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.label(account)).foregroundStyle(.primary)
                if let plan = AccountList.planName(account.plan) {
                    Text(plan).font(.footnote).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if switching == account.key {
                ProgressView()
            } else if account.key == state.apiKey {
                Image(systemName: "checkmark").foregroundStyle(Brand.accent).accessibilityLabel(Text("En uso"))
            }
        }
        .contentShape(Rectangle())
    }

    private func pick(_ account: SavedAccount) {
        guard account.key != state.apiKey else { return }
        errorText = nil
        switching = account.key
        Task {
            errorText = await state.switchAccount(to: account)
            switching = nil
        }
    }
}
