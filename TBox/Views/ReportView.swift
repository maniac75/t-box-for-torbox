import SwiftUI

/// Elegir el motivo, agregar un comentario y confirmar. No se envía nada sin la confirmación.
struct ReportSheet: View {
    let item: Torrent
    let onSent: () -> Void

    @EnvironmentObject private var state: AppState
    @Environment(\.dismiss) private var dismiss
    @State private var reason: ReportReason?
    @State private var comment = ""
    @State private var confirming = false
    @State private var sending = false
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    ForEach(ReportReason.allCases) { option in
                        Button { reason = option } label: {
                            HStack {
                                Text(option.title).foregroundStyle(Color.primary)
                                Spacer()
                                if reason == option {
                                    Image(systemName: "checkmark").foregroundStyle(Brand.accent)
                                }
                            }
                        }
                        .accessibilityAddTraits(reason == option ? .isSelected : [])
                    }
                } header: {
                    Text("¿Qué pasa con esta descarga?")
                } footer: {
                    Text(item.name).lineLimit(2)
                }
                Section {
                    TextField("Comentario (opcional)", text: $comment, axis: .vertical)
                        .lineLimit(3...6)
                        .onChange(of: comment) { _, new in
                            let clipped = ReportRules.clip(new)
                            if clipped != new { comment = clipped }
                        }
                } footer: {
                    Text("El reporte le llega al equipo de seguridad de TorBox, no a T-Box. Si puedes, escribe el comentario en inglés; TorBox quita las tildes y los emojis.")
                }
                if let errorText {
                    Section {
                        Text(errorText).font(.footnote).foregroundStyle(.red)
                    }
                }
            }
            .disabled(sending)
            .navigationTitle("Reportar un problema")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancelar") { dismiss() }.disabled(sending)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if sending {
                        ProgressView()
                    } else {
                        Button("Enviar") { confirming = true }.disabled(reason == nil)
                    }
                }
            }
            .alert("¿Enviar el reporte a TorBox?", isPresented: $confirming) {
                Button("Cancelar", role: .cancel) {}
                Button("Enviar") { Task { await submit() } }
            } message: {
                Text(reason?.title ?? "")
            }
        }
        .interactiveDismissDisabled(sending)
        #if DEBUG
        .onAppear { if Demo.isOn { reason = .missingFiles } }
        #endif
    }

    private func submit() async {
        guard let reason, !sending else { return }
        sending = true
        errorText = nil
        defer { sending = false }
        do {
            try await state.api.report(item.kind, id: item.id, reason: reason, comment: comment)
            onSent()
            dismiss()
        } catch {
            errorText = ReportRules.message(for: error)
        }
    }
}
