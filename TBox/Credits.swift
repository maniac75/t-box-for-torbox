import Foundation

/// Una pieza de terceros que viaja dentro de T-Box: qué es, bajo qué licencia y dónde está el código exacto que se usó.
struct Credit: Identifiable, Equatable {
    enum Group { case player, app }

    let name: String
    /// Versión exacta incluida; vacía cuando la pieza no la fija.
    let version: String
    let license: String
    let group: Group
    /// Textos de licencia que la acompañan (archivos de TBox/Licenses, sin la extensión .txt).
    let files: [String]
    /// El código de esa versión.
    let source: URL

    var id: String { name }
}

/// Lo que T-Box incluye de otros autores. Las versiones del reproductor están fijadas en project.yml:
/// si cambian allá, cambian aquí (hay una prueba que lo exige).
enum Credits {
    static let engineVersion = "7.86.0"
    static let ffmpegBuildVersion = "4.2.2"
    static let dolbyVisionVersion = "2.2.0"

    static let all: [Credit] = [
        Credit(name: "AetherEngine", version: engineVersion, license: "LGPL-3.0", group: .player,
               files: ["AetherEngine.LGPL-3.0", "GPL-3.0"],
               source: URL(string: "https://github.com/superuser404notfound/AetherEngine/tree/\(engineVersion)")!),
        Credit(name: "FFmpeg", version: "9.1 (FFmpegBuild \(ffmpegBuildVersion))", license: "LGPL-2.1", group: .player,
               files: ["FFmpeg.LGPL-2.1"],
               source: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/\(ffmpegBuildVersion)")!),
        Credit(name: "dav1d", version: "1.5.5", license: "BSD-2-Clause", group: .player,
               files: ["dav1d.BSD-2-Clause"],
               source: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/\(ffmpegBuildVersion)")!),
        Credit(name: "zimg", version: "3.0.6", license: "WTFPL", group: .player,
               files: ["zimg.WTFPL"],
               source: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/\(ffmpegBuildVersion)")!),
        Credit(name: "libzvbi", version: "0.2.46", license: "LGPL-2.1 · MIT", group: .player,
               files: ["FFmpeg.LGPL-2.1", "libzvbi-ure.MIT"],
               source: URL(string: "https://github.com/superuser404notfound/FFmpegBuild/tree/\(ffmpegBuildVersion)")!),
        Credit(name: "libdovi", version: "LibDovi \(dolbyVisionVersion)", license: "MIT", group: .player,
               files: ["LibDovi.MIT"],
               source: URL(string: "https://github.com/superuser404notfound/LibDovi/tree/\(dolbyVisionVersion)")!),
        Credit(name: "Anime4K", version: "", license: "MIT", group: .player,
               files: ["Anime4K.MIT"],
               source: URL(string: "https://github.com/bloc97/Anime4K")!),
        Credit(name: "ZIPFoundation", version: "", license: "MIT", group: .app,
               files: ["ZIPFoundation.MIT"],
               source: URL(string: "https://github.com/weichsel/ZIPFoundation")!),
    ]

    static func items(_ group: Credit.Group) -> [Credit] { all.filter { $0.group == group } }

    /// Todos los archivos de licencia que la app debe traer, sin repetir.
    static var files: [String] {
        var seen: [String] = []
        for file in all.flatMap(\.files) where !seen.contains(file) { seen.append(file) }
        return seen
    }

    /// El texto de una licencia incluida en la app.
    static func text(_ file: String, in bundle: Bundle = .main) -> String? {
        guard let url = bundle.url(forResource: file, withExtension: "txt") else { return nil }
        return try? String(contentsOf: url, encoding: .utf8)
    }
}
