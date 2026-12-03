import AppIntents
import SwiftUI
import WidgetKit

/// Botón para el Centro de Control (iOS 18 o superior): abre T-Box en la hoja Agregar
/// con el enlace o magnet que haya en el portapapeles.
@available(iOS 18.0, *)
struct AddControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "io.github.maniac75.tbox.add") {
            ControlWidgetButton(action: AddFromClipboardIntent()) {
                Label("Agregar a TorBox", systemImage: "plus.circle")
            }
        }
        .displayName("Agregar a TorBox")
        .description("Abre T-Box para agregar el enlace o magnet que tengas copiado.")
    }
}
