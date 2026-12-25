import UIKit
import UniformTypeIdentifiers

/// Selector de archivos del sistema en modo "copia": el iPhone copia el archivo elegido y entrega la copia.
/// Reemplaza a `.fileImporter`, que pide leer el archivo en su lugar y en algunos iPhone no responde al tocar "Abrir".
/// Se presenta con UIKit sobre la pantalla que esté al frente, igual que lo haría el sistema.
final class TorrentFilePicker: NSObject, UIDocumentPickerDelegate {
    static let torrentType = UTType("org.bittorrent.torrent") ?? UTType(filenameExtension: "torrent") ?? .data

    /// El selector no retiene a su delegado: se guarda aquí mientras esté abierto.
    private static var current: TorrentFilePicker?
    private let onPick: ([URL]) -> Void

    private init(onPick: @escaping ([URL]) -> Void) { self.onPick = onPick }

    /// Abre el selector. Devuelve false si no hay una pantalla sobre la cual presentarlo.
    @MainActor @discardableResult
    static func present(types: [UTType] = [torrentType, .data], multiple: Bool = true,
                        onPick: @escaping ([URL]) -> Void) -> Bool {
        guard let top = topController() else { return false }
        let handler = TorrentFilePicker(onPick: onPick)
        let picker = UIDocumentPickerViewController(forOpeningContentTypes: types, asCopy: true)
        picker.allowsMultipleSelection = multiple
        picker.delegate = handler
        current = handler
        top.present(picker, animated: true)
        return true
    }

    @MainActor
    private static func topController() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.filter { $0.activationState == .foregroundActive }.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let next = top?.presentedViewController { top = next }
        return top
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        Self.current = nil
        onPick(urls)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        Self.current = nil
    }
}
