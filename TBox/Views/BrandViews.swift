import SwiftUI

/// Colores de la marca, sacados del ícono.
enum Brand {
    static let mint = Color(red: 0.478, green: 0.922, blue: 0.635)      // #7AEBA2, cara de arriba
    static let green = Color(red: 0.165, green: 0.659, blue: 0.400)     // #2AA866, cara izquierda
    static let deep = Color(red: 0.106, green: 0.510, blue: 0.282)      // #1B8248, cara derecha
    static let soft = Color(red: 0.624, green: 0.851, blue: 0.706)      // #9FD9B4, textos suaves
    static let ink = Color(red: 0.020, green: 0.051, blue: 0.035)       // #050D09, fondo
    static let glass = Color(red: 0.020, green: 0.090, blue: 0.055)     // #05170E, interior del cubo de cristal
    static let light = Color(red: 0.820, green: 1.000, blue: 0.890)     // #D1FFE3, luz de la flecha
    /// Color de acento de toda la app (botones, íconos, avances): el verde de la marca, algo más claro en modo oscuro.
    static let accent = Color("AccentColor")

    /// Fondo verde oscuro con un brillo al centro.
    static var background: some View {
        RadialGradient(colors: [Color(red: 0.05, green: 0.23, blue: 0.14),
                                Color(red: 0.03, green: 0.10, blue: 0.06), ink],
                       center: UnitPoint(x: 0.5, y: 0.4), startRadius: 0, endRadius: 520)
            .ignoresSafeArea()
    }
}

/// El cubo del ícono, dibujado (no imagen) para poder animar sus partes: cristal verde con la flecha de luz adentro.
struct BrandCube: View {
    /// 0 = cubo escondido, 1 = cubo armado.
    var cube: CGFloat = 1
    /// Desplazamiento vertical de la flecha, en unidades del dibujo (160 = alto total). Negativo = más arriba.
    var arrowOffset: CGFloat = 0
    var arrowOpacity: Double = 1

    var body: some View {
        Canvas { ctx, size in
            let s = min(size.width, size.height) / 160
            func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x * s, y: y * s) }
            func poly(_ p: [(CGFloat, CGFloat)], closed: Bool = true) -> Path {
                var path = Path()
                path.addLines(p.map { pt($0.0, $0.1) })
                if closed { path.closeSubpath() }
                return path
            }
            // Cubo isométrico: seis vértices del contorno y el centro, donde se juntan las tres caras.
            let hexagon = poly([(80, 18), (138, 50), (138, 114), (80, 146), (22, 114), (22, 50)])
            let top = poly([(80, 18), (138, 50), (80, 82), (22, 50)])
            let left = poly([(22, 50), (80, 82), (80, 146), (22, 114)])
            let right = poly([(138, 50), (80, 82), (80, 146), (138, 114)])
            var front = Path()   // aristas de adelante
            for end in [(22.0, 50.0), (138.0, 50.0), (80.0, 146.0)] {
                front.move(to: pt(80, 82)); front.addLine(to: pt(end.0, end.1))
            }
            var back = Path()    // aristas de atrás, que se ven a través del cristal
            for end in [(80.0, 18.0), (22.0, 114.0), (138.0, 114.0)] {
                back.move(to: pt(80, 82)); back.addLine(to: pt(end.0, end.1))
            }
            let edge = StrokeStyle(lineWidth: 4.5 * s, lineCap: .round, lineJoin: .round)
            let thin = StrokeStyle(lineWidth: 1.2 * s, lineCap: .round)

            var c = ctx
            c.opacity = Double(cube)
            c.translateBy(x: 0, y: (1 - cube) * 30 * s)
            // Cristal: caras oscuras con un tinte verde, la de arriba con más luz.
            c.fill(top, with: .linearGradient(Gradient(colors: [Brand.mint.opacity(0.42), Brand.glass.opacity(0.92)]),
                                              startPoint: pt(40, 26), endPoint: pt(100, 78)))
            c.fill(left, with: .linearGradient(Gradient(colors: [Brand.glass.opacity(0.94), Brand.deep.opacity(0.55)]),
                                               startPoint: pt(50, 60), endPoint: pt(30, 140)))
            c.fill(right, with: .linearGradient(Gradient(colors: [Brand.glass.opacity(0.96), Brand.deep.opacity(0.4)]),
                                                startPoint: pt(110, 60), endPoint: pt(130, 140)))
            c.stroke(back, with: .color(Brand.mint.opacity(0.16)), style: thin)
            // Resplandor de los bordes y, encima, los bordes nítidos.
            var glow = c
            glow.addFilter(.blur(radius: 5 * s))
            glow.stroke(hexagon, with: .color(Brand.mint.opacity(0.7)), style: edge)
            c.stroke(front, with: .color(Brand.green), style: StrokeStyle(lineWidth: 3 * s, lineCap: .round))
            c.stroke(hexagon, with: .color(Brand.green), style: edge)
            c.stroke(hexagon, with: .color(Brand.mint), style: StrokeStyle(lineWidth: 2 * s, lineCap: .round, lineJoin: .round))
            c.stroke(front, with: .color(Brand.mint.opacity(0.85)), style: thin)

            // Flecha de luz, flotando al centro del cubo.
            var arrow = Path(roundedRect: CGRect(x: 72 * s, y: 50 * s, width: 16 * s, height: 36 * s), cornerRadius: 3 * s)
            arrow.addPath(poly([(58, 80), (102, 80), (80, 108)]))
            var a = ctx
            a.opacity = arrowOpacity * Double(cube)
            a.translateBy(x: 0, y: (arrowOffset + (1 - cube) * 30) * s)
            var halo = a
            halo.addFilter(.blur(radius: 7 * s))
            halo.fill(arrow, with: .color(Brand.mint.opacity(0.8)))
            a.fill(arrow, with: .linearGradient(Gradient(colors: [Brand.light, Brand.mint]),
                                                startPoint: pt(80, 50), endPoint: pt(80, 108)))
        }
        .aspectRatio(1, contentMode: .fit)
        .accessibilityLabel("T-Box")
    }
}

/// Firma "Creado por maniac75" con su web debajo (solo texto: la pantalla de carga dura poco).
struct MadeBy: View {
    var body: some View {
        VStack(spacing: 3) {
            HStack(spacing: 4) {
                Text("Creado por").foregroundStyle(Brand.soft.opacity(0.8))
                Text(verbatim: "maniac75").fontWeight(.bold).foregroundStyle(Brand.mint)
            }
            Text(verbatim: "maniac75.com").font(.caption2).foregroundStyle(Brand.soft.opacity(0.6))
        }
        .font(.footnote)
    }
}

/// Pantalla mientras carga la biblioteca por primera vez: el cubo respira y la flecha cae.
/// No agrega espera: desaparece apenas llegan los datos.
struct LibraryLoadingView: View {
    @State private var breathe = false
    @State private var spin = false
    @State private var step = 0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let messages = ["Conectando con TorBox…", "Cargando tu biblioteca…", "Casi listo…"]

    var body: some View {
        ZStack {
            Brand.background
            VStack(spacing: 28) {
                ZStack {
                    Circle()
                        .trim(from: 0, to: 0.25)
                        .stroke(Brand.mint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        .background(Circle().stroke(Brand.mint.opacity(0.12), lineWidth: 2.5))
                        .rotationEffect(.degrees(spin ? 360 : 0))
                        .frame(width: 140, height: 140)
                    TimelineView(.animation(paused: reduceMotion)) { tl in
                        let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 1.2) / 1.2
                        let a = reduceMotion ? (offset: CGFloat(0), opacity: 1.0) : arrowPhase(t)
                        BrandCube(cube: 1, arrowOffset: a.offset, arrowOpacity: a.opacity)
                    }
                    .frame(width: 90, height: 90)
                    .scaleEffect(breathe ? 1.04 : 1)
                    .offset(y: breathe ? -5 : 0)
                    .shadow(color: Brand.mint.opacity(breathe ? 0.6 : 0.25), radius: breathe ? 26 : 12)
                }
                VStack(spacing: 8) {
                    Text(verbatim: "T-Box").font(.title.bold())
                    Text(LocalizedStringKey(messages[step]))
                        .font(.subheadline)
                        .foregroundStyle(Brand.soft)
                        .id(step)
                        .transition(.opacity.combined(with: .move(edge: .bottom)))
                }
            }
            VStack {
                Spacer()
                MadeBy().padding(.bottom, 24)
            }
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(L("Cargando tu biblioteca…"))
        .task {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1).repeatForever(autoreverses: true)) { breathe = true }
            withAnimation(.linear(duration: 1.1).repeatForever(autoreverses: false)) { spin = true }
            while !Task.isCancelled, step < messages.count - 1 {
                try? await Task.sleep(nanoseconds: 1_400_000_000)
                withAnimation(.easeOut(duration: 0.3)) { step += 1 }
            }
        }
    }

    /// La flecha baja desde arriba, se queda un momento y se hunde en el cubo.
    private func arrowPhase(_ t: Double) -> (offset: CGFloat, opacity: Double) {
        switch t {
        case ..<0.3: return (CGFloat(-18 + 18 * t / 0.3), t / 0.3)
        case ..<0.75: return (0, 1)
        default:
            let k = (t - 0.75) / 0.25
            return (CGFloat(10 * k), 1 - k)
        }
    }
}
