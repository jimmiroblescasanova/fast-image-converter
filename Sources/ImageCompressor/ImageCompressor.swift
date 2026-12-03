import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import libwebp

/// Formato de salida soportado.
public enum OutputFormat: String, CaseIterable, Sendable {
    case jpeg
    case webp

    var fileExtension: String {
        switch self {
        case .jpeg: return "jpg"
        case .webp: return "webp"
        }
    }

    /// Calidad por defecto (0–100) acordada en el plan.
    public var defaultQuality: Int {
        switch self {
        case .jpeg: return 82
        case .webp: return 80
        }
    }
}

public struct CompressionOptions: Sendable {
    public var format: OutputFormat
    /// Calidad 0–100. Se ignora en WebP sin pérdida.
    public var quality: Int
    /// Solo WebP: compresión sin pérdida (útil para capturas y gráficos).
    public var lossless: Bool
    /// Sufijo que se añade al nombre del archivo de salida.
    public var suffix: String

    public init(format: OutputFormat, quality: Int? = nil, lossless: Bool = false, suffix: String = "-converted") {
        self.format = format
        self.quality = min(max(quality ?? format.defaultQuality, 0), 100)
        self.lossless = lossless
        self.suffix = suffix
    }
}

public struct CompressionResult: Sendable {
    public let input: URL
    /// `nil` cuando el resultado se descartó por pesar más que el original.
    public let output: URL?
    public let originalBytes: Int
    public let newBytes: Int

    public var wasDiscarded: Bool { output == nil }

    /// Porcentaje ahorrado (positivo = más ligero).
    public var savingsPercent: Double {
        guard originalBytes > 0 else { return 0 }
        return (1 - Double(newBytes) / Double(originalBytes)) * 100
    }
}

public enum CompressionError: LocalizedError {
    case cannotRead(URL)
    case cannotDecode(URL)
    case encodingFailed(String)
    case cannotWrite(URL)

    public var errorDescription: String? {
        switch self {
        case .cannotRead(let url): return "No se pudo leer \(url.lastPathComponent)."
        case .cannotDecode(let url): return "\(url.lastPathComponent) no es una imagen que macOS pueda abrir."
        case .encodingFailed(let reason): return "Falló la codificación: \(reason)."
        case .cannotWrite(let url): return "No se pudo guardar \(url.lastPathComponent)."
        }
    }
}

public enum ImageCompressor {

    /// Convierte una imagen y guarda el resultado junto al original
    /// (p. ej. `foto.heic` → `foto-converted.webp`). Nunca sobrescribe el original.
    /// Si el resultado pesa más que el original, se descarta.
    public static func compress(_ input: URL, options: CompressionOptions) throws -> CompressionResult {
        let originalBytes = try fileSize(input)
        let image = try decode(input)

        let data: Data
        switch options.format {
        case .jpeg: data = try encodeJPEG(image, quality: options.quality)
        case .webp: data = try encodeWebP(image, quality: options.quality, lossless: options.lossless)
        }

        guard data.count < originalBytes else {
            return CompressionResult(input: input, output: nil, originalBytes: originalBytes, newBytes: data.count)
        }

        let output = outputURL(for: input, options: options)
        do {
            try data.write(to: output, options: .withoutOverwriting)
        } catch {
            throw CompressionError.cannotWrite(output)
        }
        return CompressionResult(input: input, output: output, originalBytes: originalBytes, newBytes: data.count)
    }

    /// `carpeta/foto-converted.webp`, o `foto-converted-2.webp` si ya existe.
    public static func outputURL(for input: URL, options: CompressionOptions) -> URL {
        let folder = input.deletingLastPathComponent()
        let base = input.deletingPathExtension().lastPathComponent + options.suffix
        let ext = options.format.fileExtension
        var candidate = folder.appendingPathComponent(base).appendingPathExtension(ext)
        var n = 2
        while FileManager.default.fileExists(atPath: candidate.path) {
            candidate = folder.appendingPathComponent("\(base)-\(n)").appendingPathExtension(ext)
            n += 1
        }
        return candidate
    }

    // MARK: - Decodificación

    /// Decodifica cualquier formato que ImageIO entienda (JPEG, PNG, HEIC, TIFF, WebP…),
    /// aplicando la orientación EXIF a los píxeles.
    static func decode(_ url: URL) throws -> CGImage {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            throw CompressionError.cannotRead(url)
        }
        guard let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int else {
            throw CompressionError.cannotDecode(url)
        }
        // El "thumbnail" a tamaño completo es la forma estándar de obtener la imagen ya rotada.
        let thumbOptions: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: max(width, height),
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, thumbOptions as CFDictionary) else {
            throw CompressionError.cannotDecode(url)
        }
        return image
    }

    // MARK: - Píxeles sRGB

    struct RGBABuffer {
        var pixels: [UInt8]
        let width: Int
        let height: Int
        var bytesPerRow: Int { width * 4 }
    }

    /// Dibuja la imagen en un búfer sRGB RGBA de 8 bits.
    /// - Parameter background: si se da, aplana la transparencia sobre ese color (JPEG).
    static func renderSRGB(_ image: CGImage, background: CGColor? = nil) throws -> RGBABuffer {
        let width = image.width, height = image.height
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB) else {
            throw CompressionError.encodingFailed("sin espacio de color sRGB")
        }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let alphaInfo: CGImageAlphaInfo = background == nil ? .premultipliedLast : .noneSkipLast
        let drawn: Bool = pixels.withUnsafeMutableBytes { raw in
            guard let ctx = CGContext(
                data: raw.baseAddress, width: width, height: height,
                bitsPerComponent: 8, bytesPerRow: width * 4, space: sRGB,
                bitmapInfo: alphaInfo.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
            ) else { return false }
            let rect = CGRect(x: 0, y: 0, width: width, height: height)
            if let background {
                ctx.setFillColor(background)
                ctx.fill(rect)
            }
            ctx.interpolationQuality = .high
            ctx.draw(image, in: rect)
            return true
        }
        guard drawn else { throw CompressionError.encodingFailed("no se pudo crear el contexto de dibujo") }

        if background == nil {
            unpremultiply(&pixels)
        } else {
            // noneSkipLast deja el byte de alfa sin definir: lo fijamos a opaco.
            for i in stride(from: 3, to: pixels.count, by: 4) { pixels[i] = 255 }
        }
        return RGBABuffer(pixels: pixels, width: width, height: height)
    }

    /// CoreGraphics solo dibuja RGBA premultiplicado; libwebp espera RGBA "recto".
    static func unpremultiply(_ p: inout [UInt8]) {
        for i in stride(from: 0, to: p.count, by: 4) {
            let a = Int(p[i + 3])
            if a == 0 || a == 255 { continue }
            p[i]     = UInt8(min(255, (Int(p[i])     * 255 + a / 2) / a))
            p[i + 1] = UInt8(min(255, (Int(p[i + 1]) * 255 + a / 2) / a))
            p[i + 2] = UInt8(min(255, (Int(p[i + 2]) * 255 + a / 2) / a))
        }
    }

    // MARK: - JPEG (ImageIO)

    static func encodeJPEG(_ image: CGImage, quality: Int) throws -> Data {
        // JPEG no admite transparencia: se aplana sobre blanco y se convierte a sRGB.
        let white = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        var buffer = try renderSRGB(image, background: white)
        guard let sRGB = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: Data(buffer.pixels) as CFData),
              let flat = CGImage(
                width: buffer.width, height: buffer.height,
                bitsPerComponent: 8, bitsPerPixel: 32, bytesPerRow: buffer.bytesPerRow,
                space: sRGB,
                bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue),
                provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent
              ) else {
            throw CompressionError.encodingFailed("no se pudo preparar la imagen JPEG")
        }
        buffer.pixels = []

        let out = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(out as CFMutableData, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw CompressionError.encodingFailed("ImageIO no pudo crear el destino JPEG")
        }
        // Solo pasamos la calidad: no se copia ningún metadato (EXIF, GPS, XMP).
        let props: [CFString: Any] = [kCGImageDestinationLossyCompressionQuality: Double(quality) / 100]
        CGImageDestinationAddImage(dest, flat, props as CFDictionary)
        guard CGImageDestinationFinalize(dest) else {
            throw CompressionError.encodingFailed("ImageIO no pudo escribir el JPEG")
        }
        return out as Data
    }

    // MARK: - WebP (libwebp)

    static func encodeWebP(_ image: CGImage, quality: Int, lossless: Bool) throws -> Data {
        let buffer = try renderSRGB(image)

        var config = WebPConfig()
        guard WebPConfigPreset(&config, WEBP_PRESET_PHOTO, Float(quality)) != 0 else {
            throw CompressionError.encodingFailed("versión de libwebp incompatible")
        }
        config.method = 5 // 0 = rápido … 6 = más lento y más pequeño
        if lossless {
            // Nivel 3 de 0–9: en capturas de 36 MP comprime ~96 % en <1 s.
            // (Antes, method 5 + quality 75 tardaba ~18 s en una foto de 36 MP; ahora ~9 s.)
            guard WebPConfigLosslessPreset(&config, 3) != 0 else {
                throw CompressionError.encodingFailed("versión de libwebp incompatible")
            }
        }
        guard WebPValidateConfig(&config) != 0 else {
            throw CompressionError.encodingFailed("configuración WebP inválida")
        }

        var picture = WebPPicture()
        guard WebPPictureInit(&picture) != 0 else {
            throw CompressionError.encodingFailed("versión de libwebp incompatible")
        }
        defer { WebPPictureFree(&picture) }
        picture.use_argb = 1
        picture.width = Int32(buffer.width)
        picture.height = Int32(buffer.height)

        let imported = buffer.pixels.withUnsafeBufferPointer { ptr in
            WebPPictureImportRGBA(&picture, ptr.baseAddress, Int32(buffer.bytesPerRow))
        }
        guard imported != 0 else { throw CompressionError.encodingFailed("sin memoria para importar la imagen") }

        var writer = WebPMemoryWriter()
        WebPMemoryWriterInit(&writer)
        defer { WebPMemoryWriterClear(&writer) }

        let ok = withUnsafeMutablePointer(to: &writer) { writerPtr -> Int32 in
            picture.writer = WebPMemoryWrite
            picture.custom_ptr = UnsafeMutableRawPointer(writerPtr)
            return WebPEncode(&config, &picture)
        }
        guard ok != 0, let mem = writer.mem else {
            throw CompressionError.encodingFailed("libwebp devolvió el error \(picture.error_code.rawValue)")
        }
        return Data(bytes: mem, count: writer.size)
    }

    // MARK: - Utilidades

    static func fileSize(_ url: URL) throws -> Int {
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else {
            throw CompressionError.cannotRead(url)
        }
        return size
    }
}
