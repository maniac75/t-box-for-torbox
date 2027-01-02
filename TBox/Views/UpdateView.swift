import SwiftUI
import UIKit

extension Sideloader {
    /// Las tiendas que están en este iPhone, según iOS.
    @MainActor static var installed: Set<Sideloader> {
        #if DEBUG
        if Demo.isOn { return Demo.stores }
        #endif
        return Set(allCases.filter { UIApplication.shared.canOpenURL($0.probe) })
    }

    /// Ícono propio, dibujado con símbolos del sistema: los logotipos son de cada tienda.
    var symbol: String {
        switch self {
        case .feather: return "leaf.fill"
        case .sidestore: return "arrow.triangle.branch"
        case .altstore: return "diamond.fill"
        case .flarestore: return "hexagon"
        case .esign: return "signature"
        }
    }

    var colors: [Color] {
        switch self {
        case .feather: return [Color(red: 0.76, green: 0.64, blue: 0.90), Color(red: 0.47, green: 0.35, blue: 0.64)]
        case .sidestore: return [Color(red: 0.05, green: 0.70, blue: 0.95), Color(red: 0.66, green: 0.10, blue: 0.86)]
        case .altstore: return [Color(red: 0.24, green: 0.60, blue: 0.62), Color(red: 0.03, green: 0.42, blue: 0.45)]
        case .flarestore: return [Color(white: 0.10), .black]
        case .esign: return [Color(red: 0.36, green: 0.62, blue: 1.0), Color(red: 0.11, green: 0.33, blue: 0.80)]
        }
    }
}

/// Ventana para elegir con qué instalar o actualizar T-Box. Se abre sola una vez por versión nueva, y desde Cuenta cuando se quiera.
struct UpdateView: View {
    @ObservedObject private var updates = UpdateChecker.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var scenePhase
    @State private var installed = Sideloader.installed
    @State private var openFailed = false

    var body: some View {
        ScrollView {
            VStack(spacing: 9) {
                VStack(spacing: 6) {
                    BrandCube().frame(width: 60, height: 60)
                    Text(updates.updateAvailable ? "Actualizar T-Box" : "Instalar o actualizar T-Box").font(.title.bold())
                    Text(verbatim: status)
                        .foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
                .padding(.bottom, 8)

                ForEach(Sideloader.ordered(installed: installed), id: \.rawValue) { store in
                    let isInstalled = installed.contains(store)
                    row(name: store.name,
                        detail: isInstalled ? String(format: L("Continuar en %@"), store.name) : L("No instalada"),
                        symbol: store.symbol, colors: store.colors) { open(store.link(version: version)) }
                        .disabled(!isInstalled)
                        .opacity(isInstalled ? 1 : 0.45)
                }
                Divider().padding(.vertical, 4)
                row(name: L("Bajar la IPA"), detail: L("Para instalarla a mano"),
                    symbol: "arrow.down.to.line", colors: [Color(white: 0.60), Color(white: 0.48)]) {
                    open(Sideloader.ipaURL(version: version))
                }

                help.padding(.top, 4)

                HStack {
                    Link("Ver qué hay de nuevo", destination: updates.releaseURL).frame(minHeight: 44)
                    Spacer()
                    Button(updates.updateAvailable ? "Más tarde" : "Cerrar") { dismiss() }.foregroundStyle(.secondary).frame(minHeight: 44)
                }
            }
            .padding(.horizontal, 20)
            .padding(.top, 26)
            .padding(.bottom, 12)
            // En iPad los botones no se estiran de borde a borde.
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDragIndicator(.visible)
        .tint(Brand.accent)
        .alert("No se pudo abrir. Prueba con otra opción de la lista.", isPresented: $openFailed) {
            Button("OK", role: .cancel) {}
        }
        // Pudo instalar una tienda y volver.
        .onChange(of: scenePhase) { _, phase in if phase == .active { installed = Sideloader.installed } }
    }

    private var version: String {
        UpdatePrompt.version(available: updates.updateAvailable, latest: updates.latestVersion, current: updates.current)
    }

    /// Solo dice que es la última si se pudo consultar.
    private var status: String {
        if updates.updateAvailable { return String(format: L("Tienes la %1$@ · Nueva: %2$@"), updates.currentLabel, updates.latestLabel) }
        if updates.isConfirmed { return L("Tienes la última versión") + " · " + updates.currentLabel }
        let mine = String(format: L("Tienes la %@"), updates.currentLabel)
        return updates.lastCheckFailed ? mine + " · " + L("No se pudo revisar si hay una más nueva") : mine
    }

    /// Qué pasa después de tocar, solo para las tiendas que tiene.
    private var help: some View {
        VStack(alignment: .leading, spacing: 6) {
            if installed.contains(.feather) { Text("Feather la deja en Biblioteca › Importadas: tócala y fírmala como siempre.") }
            if installed.contains(where: \.usesSource) { Text("SideStore, AltStore y ESign abren la fuente de T-Box: actualízala desde ahí.") }
            Text("Si firmas con otra app, baja la IPA y ábrela con ella.")
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func open(_ url: URL) {
        openURL(url) { accepted in if accepted { dismiss() } else { openFailed = true } }
    }

    private func row(name: String, detail: String, symbol: String, colors: [Color], action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 14) {
                Image(systemName: symbol)
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(symbol == "hexagon" ? Color(red: 1, green: 0.28, blue: 0.38) : .white)
                    .frame(width: 48, height: 48)
                    .background(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing),
                                in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(verbatim: name).font(.headline).foregroundStyle(Color.primary)
                    Text(verbatim: detail).font(.subheadline).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.leading)
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(.tertiary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 12).padding(.vertical, 10)
            .background(Color(uiColor: .secondarySystemFill), in: RoundedRectangle(cornerRadius: 18))
            .contentShape(RoundedRectangle(cornerRadius: 18))
        }
        .buttonStyle(.plain)
    }
}
