import SwiftUI

/// Créditos: las piezas de otros autores que T-Box incluye, con su licencia y su código.
struct LicensesView: View {
    var body: some View {
        List {
            Section {
                ForEach(Credits.items(.player)) { row($0) }
            } header: {
                Text("Reproductor de video")
            } footer: {
                Text("El reproductor de MKV usa AetherEngine y FFmpeg, que son software libre. Puedes ver su código y cambiarlo: cada fila lleva al código exacto de la versión incluida.")
            }
            Section("Otras piezas") {
                ForEach(Credits.items(.app)) { row($0) }
            }
            Section {
                Link(destination: AppConfig.repoURL) {
                    Label("Código fuente de T-Box", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            } footer: {
                Text("T-Box es de código abierto (licencia MIT).")
            }
        }
        .navigationTitle("Créditos y licencias")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ credit: Credit) -> some View {
        NavigationLink { LicenseDetailView(credit: credit) } label: {
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: credit.name)
                Text(verbatim: credit.version.isEmpty ? credit.license : "\(credit.version) · \(credit.license)")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

/// El texto de la licencia de una pieza y el enlace a su código.
struct LicenseDetailView: View {
    let credit: Credit

    var body: some View {
        List {
            Section {
                Link(destination: credit.source) {
                    Label("Ver el código", systemImage: "chevron.left.forwardslash.chevron.right")
                }
            }
            ForEach(credit.files, id: \.self) { file in
                Section {
                    // Los textos legales vienen con saltos de línea fijos: se muestran tal cual, con desplazamiento lateral.
                    ScrollView(.horizontal) {
                        Text(verbatim: Credits.text(file) ?? "")
                            .font(.system(size: 10, design: .monospaced))
                            .fixedSize(horizontal: true, vertical: true)
                            .textSelection(.enabled)
                    }
                } header: {
                    Text(verbatim: file)
                }
            }
        }
        .navigationTitle(Text(verbatim: credit.name))
        .navigationBarTitleDisplayMode(.inline)
    }
}
