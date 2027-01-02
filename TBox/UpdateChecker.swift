import Foundation

/// Revisa en GitHub si hay una versión más nueva de T-Box, o una compilación más nueva de la misma versión.
/// Una consulta pública a api.github.com, sin cuenta ni datos personales; como máximo una vez por hora (cada 5 minutos al entrar a Cuenta).
final class UpdateChecker: ObservableObject {
    static let shared = UpdateChecker()

    @Published private(set) var latestVersion: String?
    /// Número de compilación de la última versión publicada (viene en sus notas: "Build 56 · …").
    @Published private(set) var latestBuild: Int?
    @Published private(set) var releaseURL = URL(string: "https://github.com/maniac75/t-box-for-torbox/releases/latest")!

    var current: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "0"
    }

    var currentBuild: Int {
        Int(Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "") ?? 0
    }

    /// Hay actualización si la última publicada es una versión mayor, o la misma versión con una compilación más nueva
    /// (una corrección publicada sin cambiar el número).
    var updateAvailable: Bool {
        guard let latestVersion else { return false }
        return Self.isUpdate(latest: latestVersion, latestBuild: latestBuild, current: current, currentBuild: currentBuild)
    }

    /// true cuando lo nuevo es solo una compilación más reciente de la versión instalada.
    private var sameVersion: Bool { latestVersion == current }

    /// Cómo nombrar la versión publicada y la instalada: con el número de compilación cuando la versión es la misma.
    var latestLabel: String {
        guard let latestVersion else { return "" }
        if sameVersion, let latestBuild { return "\(latestVersion) (\(latestBuild))" }
        return latestVersion
    }
    var currentLabel: String { sameVersion ? "\(current) (\(currentBuild))" : current }

    /// Identifica lo publicado, para abrir la ventana de actualización una sola vez por cada novedad.
    var promptKey: String { UpdatePrompt.key(version: latestVersion ?? "", build: latestBuild) }

    /// true si la última consulta a GitHub falló.
    @Published private(set) var lastCheckFailed = false
    /// Cuándo se consultó por última vez con éxito.
    @Published private(set) var lastChecked: Date?

    /// Hay una consulta exitosa y reciente: solo entonces se puede decir «Tienes la última versión».
    var isConfirmed: Bool {
        latestVersion != nil && Self.isFresh(checkedAt: lastChecked, failed: lastCheckFailed)
    }

    /// Una consulta vale por un día, salvo que la siguiente haya fallado.
    static func isFresh(checkedAt: Date?, failed: Bool, now: Date = Date()) -> Bool {
        guard let checkedAt, !failed else { return false }
        return now.timeIntervalSince(checkedAt) < 86_400
    }

    private init() {
        let checked = UserDefaults.standard.double(forKey: "update.checkedAt")
        lastChecked = checked > 0 ? Date(timeIntervalSince1970: checked) : nil
        latestVersion = UserDefaults.standard.string(forKey: "update.latest")
        let build = UserDefaults.standard.integer(forKey: "update.latestBuild")
        latestBuild = build > 0 ? build : nil
    }

    /// `minInterval`: segundos mínimos desde la última consulta.
    /// Devuelve false si no se pudo consultar (o si se omitió por el intervalo).
    @discardableResult
    func check(minInterval: TimeInterval = 3600) async -> Bool {
        #if DEBUG
        // En modo demostración (capturas en el simulador) no se consulta nada.
        if UserDefaults.standard.bool(forKey: "demo") { return false }
        #endif
        let last = UserDefaults.standard.double(forKey: "update.checkedAt")
        if Date().timeIntervalSince1970 - last < minInterval { return false }
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/maniac75/t-box-for-torbox/releases/latest")!)
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 15
        let data: Data
        let resp: URLResponse
        do { (data, resp) = try await URLSession.shared.data(for: req) }
        catch {
            // Cerrar la pantalla que preguntaba no es una falla.
            if !(error is CancellationError), (error as? URLError)?.code != .cancelled { await failed(error.localizedDescription) }
            return false
        }
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let tag = obj["tag_name"] as? String else {
            await failed("HTTP \(status)")
            return false
        }
        let version = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        let page = (obj["html_url"] as? String).flatMap(URL.init(string:))
        let build = Self.build(inNotes: obj["body"] as? String ?? "")
        await MainActor.run {
            self.latestVersion = version
            self.latestBuild = build
            if let page { self.releaseURL = page }
            self.lastCheckFailed = false
            self.lastChecked = Date()
        }
        UserDefaults.standard.set(version, forKey: "update.latest")
        UserDefaults.standard.set(build ?? 0, forKey: "update.latestBuild")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "update.checkedAt")
        return true
    }

    private func failed(_ reason: String) async {
        Diagnostics.logNet("GET latest release", reason)
        await MainActor.run { self.lastCheckFailed = true }
    }

    /// El número de compilación que el proceso de publicación deja en las notas ("Build 56 · d45ac29").
    static func build(inNotes notes: String) -> Int? {
        guard let re = try? NSRegularExpression(pattern: #"(?m)^Build (\d+)"#),
              let m = re.firstMatch(in: notes, range: NSRange(notes.startIndex..., in: notes)),
              let r = Range(m.range(at: 1), in: notes) else { return nil }
        return Int(notes[r])
    }

    /// ¿Lo publicado es más nuevo que lo instalado? Versión mayor, o la misma con compilación mayor.
    static func isUpdate(latest: String, latestBuild: Int?, current: String, currentBuild: Int) -> Bool {
        if isNewer(latest, than: current) { return true }
        // Una compilación hecha a mano lleva el número 1: a esa no se le ofrece nada por el número de compilación.
        guard !isNewer(current, than: latest), let latestBuild, currentBuild > 1 else { return false }
        return latestBuild > currentBuild
    }

    /// Compara versiones numéricas ("0.3.10" > "0.3.9").
    static func isNewer(_ a: String, than b: String) -> Bool {
        let pa = a.split(separator: ".").map { Int($0) ?? 0 }
        let pb = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(pa.count, pb.count) {
            let x = i < pa.count ? pa[i] : 0, y = i < pb.count ? pb[i] : 0
            if x != y { return x > y }
        }
        return false
    }
}
