import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import ImageCompressor

final class ImageCompressorTests: XCTestCase {
    var folder: URL!

    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: folder)
    }

    /// Crea un PNG "tipo foto": degradados con ruido determinista, que PNG no comprime bien
    /// (un degradado limpio lo comprime tan bien que WebP/JPEG pesarían más y se descartarían).
    /// Opcionalmente, la mitad izquierda es semitransparente.
    func makePNG(name: String, width: Int = 800, height: Int = 600, alpha: Bool = false) throws -> URL {
        let space = CGColorSpace(name: CGColorSpace.sRGB)!
        let ctx = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
                            space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let p = ctx.data!.bindMemory(to: UInt8.self, capacity: width * height * 4)
        var seed: UInt32 = 42
        func noise() -> Int { // LCG: mismo ruido en cada ejecución
            seed = seed &* 1_664_525 &+ 1_013_904_223
            return Int(seed >> 24) % 25 - 12
        }
        for y in 0..<height {
            for x in 0..<width {
                let a = alpha && x < width / 2 ? 128 : 255
                func premul(_ v: Int) -> UInt8 { UInt8(max(0, min(255, v)) * a / 255) }
                let i = (y * width + x) * 4
                p[i] = premul(x * 255 / width + noise())
                p[i + 1] = premul(y * 255 / height + noise())
                p[i + 2] = premul((x + y) * 255 / (width + height) + noise())
                p[i + 3] = UInt8(a)
            }
        }
        let url = folder.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, ctx.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    func pixelSize(_ url: URL) -> (Int, Int)? {
        guard let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any],
              let w = props[kCGImagePropertyPixelWidth] as? Int,
              let h = props[kCGImagePropertyPixelHeight] as? Int else { return nil }
        return (w, h)
    }

    func testWebPIsSmallerAndKeepsDimensions() throws {
        let png = try makePNG(name: "foto.png")
        let r = try ImageCompressor.compress(png, options: .init(format: .webp))
        let out = try XCTUnwrap(r.output)
        XCTAssertEqual(out.lastPathComponent, "foto-converted.webp")
        XCTAssertLessThan(r.newBytes, r.originalBytes)
        let size = try XCTUnwrap(pixelSize(out), "ImageIO debe poder leer el WebP generado")
        XCTAssertEqual(size.0, 800)
        XCTAssertEqual(size.1, 600)
    }

    func testJPEGIsSmallerAndHasNoMetadata() throws {
        let png = try makePNG(name: "foto.png", alpha: true)
        let r = try ImageCompressor.compress(png, options: .init(format: .jpeg))
        let out = try XCTUnwrap(r.output)
        XCTAssertEqual(out.lastPathComponent, "foto-converted.jpg")
        XCTAssertLessThan(r.newBytes, r.originalBytes)
        let src = try XCTUnwrap(CGImageSourceCreateWithURL(out as CFURL, nil))
        let props = CGImageSourceCopyPropertiesAtIndex(src, 0, nil) as? [CFString: Any] ?? [:]
        XCTAssertNil(props[kCGImagePropertyGPSDictionary])
    }

    func testLosslessWebP() throws {
        let png = try makePNG(name: "captura.png", alpha: true)
        let r = try ImageCompressor.compress(png, options: .init(format: .webp, lossless: true))
        XCTAssertNotNil(r.output.flatMap(pixelSize))
    }

    func testNeverOverwritesExistingOutput() throws {
        let png = try makePNG(name: "foto.png")
        let first = try ImageCompressor.compress(png, options: .init(format: .webp))
        let second = try ImageCompressor.compress(png, options: .init(format: .webp))
        XCTAssertEqual(first.output?.lastPathComponent, "foto-converted.webp")
        XCTAssertEqual(second.output?.lastPathComponent, "foto-converted-2.webp")
        XCTAssertTrue(FileManager.default.fileExists(atPath: png.path), "el original sigue ahí")
    }

    func testQualityIsClamped() {
        XCTAssertEqual(CompressionOptions(format: .webp, quality: 150).quality, 100)
        XCTAssertEqual(CompressionOptions(format: .jpeg).quality, 82)
        XCTAssertEqual(CompressionOptions(format: .webp).quality, 80)
    }
}
