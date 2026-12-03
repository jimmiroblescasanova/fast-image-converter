import Foundation
import ImageCompressor

// Prueba técnica (Fase 0): convierte imágenes desde la terminal y muestra el ahorro.
// Uso: swift run convertir foto.heic otra.png [--formato webp|jpeg|ambos] [--calidad N] [--sin-perdida]

let usage = """
Uso: convertir <imagen> [<imagen> ...] [opciones]

  --formato webp|jpeg|ambos   Formato de salida (por defecto: ambos, para comparar)
  --calidad N                 0–100 (por defecto: WebP 80, JPEG 82)
  --sin-perdida               WebP sin pérdida (capturas de pantalla, gráficos)
"""

var files: [URL] = []
var formats: [OutputFormat] = [.webp, .jpeg]
var quality: Int?
var lossless = false

var args = CommandLine.arguments.dropFirst().makeIterator()
while let arg = args.next() {
    switch arg {
    case "--formato":
        switch args.next()?.lowercased() {
        case "webp": formats = [.webp]
        case "jpeg", "jpg": formats = [.jpeg]
        case "ambos": formats = [.webp, .jpeg]
        default: print(usage); exit(64)
        }
    case "--calidad":
        guard let value = args.next().flatMap(Int.init) else { print(usage); exit(64) }
        quality = value
    case "--sin-perdida":
        lossless = true
    case "-h", "--help", "--ayuda":
        print(usage); exit(0)
    default:
        files.append(URL(fileURLWithPath: (arg as NSString).expandingTildeInPath))
    }
}

guard !files.isEmpty else { print(usage); exit(64) }

func kb(_ bytes: Int) -> String {
    ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
}

var failed = false
for file in files {
    for format in formats {
        let options = CompressionOptions(format: format, quality: quality, lossless: lossless)
        let start = Date()
        do {
            let r = try ImageCompressor.compress(file, options: options)
            let ms = Int(Date().timeIntervalSince(start) * 1000)
            let label = "\(file.lastPathComponent) → \(format.rawValue.uppercased())"
            if r.wasDiscarded {
                print("\(label): descartado, pesaría \(kb(r.newBytes)) vs \(kb(r.originalBytes)) del original")
            } else {
                let pct = String(format: "%.0f", r.savingsPercent)
                print("\(label): \(kb(r.originalBytes)) → \(kb(r.newBytes)) (−\(pct) %) en \(ms) ms · \(r.output!.lastPathComponent)")
            }
        } catch {
            failed = true
            print("\(file.lastPathComponent) → \(format.rawValue.uppercased()): \(error.localizedDescription)")
        }
    }
}
exit(failed ? 1 : 0)
