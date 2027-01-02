import SwiftUI

/// Un archivo de TorBox que el usuario quiere ver en un Chromecast.
struct CastRequest: Identifiable {
    let id = UUID()
    let url: URL
    let title: String
    let fileName: String
}

/// Elegir un Chromecast y controlar lo que reproduce. Con `request` parte eligiendo equipo para ese archivo;
/// sin él muestra los controles de lo que ya se está reproduciendo.
struct CastView: View {
    var request: CastRequest?
    @ObservedObject private var cast = CastManager.shared
    @Environment(\.dismiss) private var dismiss
    @State private var started = false
    @State private var scrub: Double?
    @State private var dragging = false
    @State private var askIP = false
    @State private var ipText = ""
    @State private var badIP = false

    private var picking: Bool { request != nil && !started }

    var body: some View {
        NavigationStack {
            Group {
                if picking { picker } else { controller }
            }
            .navigationTitle("Chromecast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cerrar") { dismiss() } }
            }
        }
        .presentationDetents([.medium, .large])
        .onAppear {
            if picking { cast.startBrowsing() }
            cast.resume()
        }
        .onDisappear {
            cast.stopBrowsing()
            cast.sheetClosed()
        }
        .alert("Dirección IP del equipo", isPresented: $askIP) {
            TextField("192.168.1.20", text: $ipText)
                .keyboardType(.numbersAndPunctuation)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
            Button("Conectar") {
                if let device = CastDevice.manual(ipText) { start(on: device) } else { badIP = true }
            }
            Button("Cancelar", role: .cancel) {}
        } message: {
            Text("Está en la app Google Home, en los ajustes del equipo.")
        }
    }

    // MARK: Elegir equipo

    private var picker: some View {
        List {
            Section {
                if cast.devices.isEmpty {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text("Buscando equipos…").foregroundStyle(.secondary)
                    }
                }
                ForEach(cast.devices) { device in
                    Button { start(on: device) } label: {
                        Label { Text(device.name).foregroundStyle(Color.primary) } icon: { Image(systemName: "tv") }
                    }
                }
            } header: {
                Text("Equipos en tu red")
            } footer: {
                if cast.browseBlocked {
                    Text("T-Box no tiene permiso para buscar equipos. Actívalo en Ajustes › T-Box › Red local.")
                        .foregroundStyle(.orange)
                } else {
                    Text("El iPhone y el equipo tienen que estar en la misma red wifi. La primera vez, el iPhone pregunta si T-Box puede buscar equipos en tu red.")
                }
            }

            Section {
                Button("Escribir la dirección IP…") { badIP = false; askIP = true }
                if badIP {
                    Label("Esa dirección IP no es válida. Escribe solo los números, por ejemplo 192.168.1.20.",
                          systemImage: "exclamationmark.triangle")
                        .font(.footnote).foregroundStyle(.orange)
                }
            } footer: {
                Text("El equipo baja el video directo desde TorBox. Reproduce bien MP4 y WebM; con MKV depende de cada equipo.")
            }
        }
    }

    private func start(on device: CastDevice) {
        guard let request else { return }
        cast.stopBrowsing()
        started = true
        cast.cast(url: request.url, title: request.title, fileName: request.fileName, to: device)
    }

    // MARK: Controles

    @ViewBuilder
    private var controller: some View {
        switch cast.phase {
        case .connecting:
            waiting(String(format: L("Conectando con %@…"), cast.deviceName))
        case .loading:
            waiting(String(format: L("Abriendo el video en %@…"), cast.deviceName))
        case .failed(let message):
            VStack(spacing: 16) {
                Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.orange)
                Text(message).multilineTextAlignment(.center)
                if cast.canRetry {
                    Button("Reintentar") { cast.resume() }
                        .buttonStyle(.borderedProminent)
                }
                // Si el equipo ya no está, así se quita el aviso y el ícono de la biblioteca.
                if cast.canRetry, request == nil {
                    Button("Desconectar", role: .destructive) { cast.dismissFailure(); dismiss() }
                        .buttonStyle(.bordered)
                }
                if request != nil {
                    Button("Elegir otro equipo") {
                        cast.dismissFailure()
                        started = false
                        cast.startBrowsing()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        case .idle:
            ContentUnavailableView("No hay nada reproduciéndose", systemImage: "tv",
                                   description: Text("Abre un video de tu biblioteca y elige «Enviar a Chromecast»."))
        case .playing:
            playing
        }
    }

    private func waiting(_ text: String) -> some View {
        VStack(spacing: 16) {
            ProgressView().controlSize(.large)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
            Button("Cancelar", role: .cancel) { cast.stop(); dismiss() }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    /// Manda al equipo el punto elegido con la barra, una sola vez.
    private func commitScrub() {
        guard let target = scrub else { return }
        scrub = nil
        cast.seek(to: target)
    }

    private var playing: some View {
        let length = max(cast.duration, 1)
        let now = (dragging ? scrub : nil) ?? min(cast.position, length)
        let isPlaying = cast.playerState == "PLAYING" || cast.playerState == "BUFFERING"
        return VStack(spacing: 18) {
            VStack(spacing: 4) {
                Text(cast.title).font(.headline).multilineTextAlignment(.center).lineLimit(3)
                Label(cast.finished ? String(format: L("Terminó en %@"), cast.deviceName)
                      : cast.reconnecting ? String(format: L("Reconectando con %@…"), cast.deviceName)
                                    : String(format: L("Reproduciendo en %@"), cast.deviceName),
                      systemImage: "tv")
                    .font(.footnote).foregroundStyle(.secondary)
                if cast.mayLackAudio && !cast.finished {
                    Text("¿Sin sonido? Algunos equipos no reproducen el audio de este tipo de archivo. Prueba en otro equipo.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        .padding(.top, 4)
                }
            }

            VStack(spacing: 2) {
                // El valor puede llegar antes o después del aviso de que se soltó la barra: se cubren los dos órdenes.
                Slider(value: Binding(get: { now }, set: { value in
                    if dragging { scrub = value } else { cast.seek(to: value) }
                }), in: 0...length) { editing in
                    dragging = editing
                    if !editing { commitScrub() }
                }
                // En algunos iPhone la barra no avisa que la soltaron: el gesto de levantar el dedo lo asegura.
                .simultaneousGesture(DragGesture(minimumDistance: 0)
                    .onChanged { _ in dragging = true }
                    .onEnded { _ in
                        // Un instante después, para que la barra ya haya entregado su último valor.
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                            dragging = false
                            commitScrub()
                        }
                    })
                .disabled(cast.duration <= 0 || cast.finished || cast.reconnecting)
                .accessibilityLabel(Text("Posición"))
                HStack {
                    Text(Self.clock(now))
                    Spacer()
                    Text(cast.duration > 0 ? Self.clock(cast.duration) : "--:--")
                }
                .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }

            HStack(spacing: 36) {
                Button { cast.seek(to: cast.position - 30) } label: { Image(systemName: "gobackward.30") }
                    .accessibilityLabel(Text("Retroceder 30 segundos"))
                Button { cast.togglePlay() } label: {
                    Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill").font(.system(size: 60))
                }
                .accessibilityLabel(Text(isPlaying ? L("Pausar") : L("Reproducir")))
                Button { cast.seek(to: cast.position + 30) } label: { Image(systemName: "goforward.30") }
                    .accessibilityLabel(Text("Adelantar 30 segundos"))
            }
            .font(.title)
            .disabled(cast.finished || cast.reconnecting)

            HStack(spacing: 10) {
                Image(systemName: "speaker.fill").foregroundStyle(.secondary)
                Slider(value: Binding(get: { cast.volume }, set: { cast.setVolume($0) }), in: 0...1)
                    .accessibilityLabel(Text("Volumen"))
                Image(systemName: "speaker.wave.3.fill").foregroundStyle(.secondary)
            }
            .disabled(cast.reconnecting)

            Button("Detener", role: .destructive) { if cast.stop() { dismiss() } }
                .buttonStyle(.bordered)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .tint(Brand.accent)
    }

    static func clock(_ seconds: Double) -> String {
        let total = Int(max(seconds, 0))
        let h = total / 3600, m = total % 3600 / 60, s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }
}
