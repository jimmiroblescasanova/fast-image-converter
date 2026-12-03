import AppKit
import SwiftUI

@main
struct LivianaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        // `Window` (no `WindowGroup`): una sola ventana aunque se abran archivos desde el Dock.
        Window("Liviana", id: "main") {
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

    /// Se registra antes de terminar de arrancar, para atender también el servicio
    /// que hace que macOS lance la app.
    func applicationWillFinishLaunching(_ notification: Notification) {
        NSApp.servicesProvider = ServiceProvider()
    }

    #if DEBUG
    /// Solo en Debug, para la captura del README:
    /// `"Liviana" -captura /ruta/salida.png` guarda la ventana a los 30 s.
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


/// Servicio de macOS «Comprimir con Liviana» (Finder: clic derecho → Servicios).
/// Lo declara `NSServices` en Info.plist; usa el mismo flujo que arrastrar y soltar.
final class ServiceProvider: NSObject {
    @objc func comprimirConLiviana(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "No se recibió ninguna imagen." as NSString
            return
        }
        NSApp.activate(ignoringOtherApps: true)
        NSApp.windows.first { $0.canBecomeMain }?.makeKeyAndOrderFront(nil)
        MainActor.assumeIsolated { ConverterModel.shared.add(urls) }
    }
}
