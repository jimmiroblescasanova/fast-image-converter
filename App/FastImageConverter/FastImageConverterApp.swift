import AppKit
import SwiftUI

@main
struct FastImageConverterApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // `Window` (no `WindowGroup`): una sola ventana aunque se abran archivos desde el Dock.
        Window("Fast Image Converter", id: "main") {
            ContentView(model: .shared)
        }
        .defaultSize(width: 440, height: 440)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Archivos o carpetas soltados sobre el icono del Dock o abiertos con «Abrir con».
    func application(_ application: NSApplication, open urls: [URL]) {
        Task { @MainActor in ConverterModel.shared.add(urls) }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    #if DEBUG
    /// Solo en Debug, para la captura del README:
    /// `"Fast Image Converter" -captura /ruta/salida.png` guarda la ventana a los 30 s.
    func applicationDidFinishLaunching(_ notification: Notification) {
        guard let path = UserDefaults.standard.string(forKey: "captura") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) {
            guard let window = NSApp.windows.first(where: { $0.isVisible }),
                  let view = window.contentView?.superview, let layer = view.layer else { return }
            let scale = window.backingScaleFactor
            let size = view.bounds.size
            guard let rep = NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
            ), let ctx = NSGraphicsContext(bitmapImageRep: rep)?.cgContext else { return }
            ctx.scaleBy(x: scale, y: scale)
            NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: false)
            NSColor.windowBackgroundColor.setFill()
            NSRect(origin: .zero, size: size).fill()
            layer.render(in: ctx)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
        }
    }
    #endif
}
