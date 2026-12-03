import AppKit
import ImageCompressor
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
/// Lo declara `NSServices` en Info.plist; usa el mismo flujo que arrastrar y soltar,
/// pero antes pregunta el formato en una hoja sobre la ventana (JPEG por defecto).
final class ServiceProvider: NSObject {
    @objc func comprimirConLiviana(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let urls = pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
        guard !urls.isEmpty else {
            error.pointee = "No se recibió ninguna imagen." as NSString
            return
        }
        // Se responde ya a Finder y se pregunta después, para no dejarlo esperando.
        DispatchQueue.main.async { Self.askFormat(for: urls) }
    }

    /// Muestra la pregunta como hoja sobre la ventana de Liviana. Si la app acaba de
    /// arrancar, abre la ventana y espera a que exista; si no aparece en ~3 s, convierte a JPEG.
    private static func askFormat(for urls: [URL], attempt: Int = 0) {
        NSApp.activate(ignoringOtherApps: true)
        guard let window = NSApp.windows.first(where: { $0.canBecomeMain && $0.isVisible }) else {
            // Cuando macOS lanza la app solo para el servicio, SwiftUI no abre la ventana:
            // se la pedimos como si se pulsara el icono del Dock (evento «reopen»).
            if attempt == 0 {
                NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: .init())
            }
            if attempt < 30 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { askFormat(for: urls, attempt: attempt + 1) }
            } else {
                convert(urls, .jpeg)
            }
            return
        }
        window.makeKeyAndOrderFront(nil)

        let alert = NSAlert()
        let count = urls.count
        alert.messageText = count == 1 ? "¿A qué formato quieres convertir 1 imagen?" : "¿A qué formato quieres convertir \(count) imágenes?"
        alert.informativeText = "Se guardan junto a los originales con el sufijo -converted. Esta elección no cambia el formato de la ventana."
        alert.addButton(withTitle: "JPEG")   // predeterminado: Intro
        alert.addButton(withTitle: "WebP")
        alert.addButton(withTitle: "Cancelar").keyEquivalent = "\u{1b}" // Esc
        alert.beginSheetModal(for: window) { response in
            switch response {
            case .alertFirstButtonReturn: convert(urls, .jpeg)
            case .alertSecondButtonReturn: convert(urls, .webp)
            default: break
            }
        }
        #if DEBUG
        autoAnswerForTesting(alert, on: window)
        #endif
    }

    private static func convert(_ urls: [URL], _ format: OutputFormat) {
        MainActor.assumeIsolated { ConverterModel.shared.add(urls, format: format) }
    }

    #if DEBUG
    /// Solo en Debug, para probar el servicio sin tocar la interfaz:
    /// `defaults write com.jimmirobles.Liviana servicioRespuesta jpeg|webp|cancelar`
    /// y, opcionalmente, `servicioCaptura /ruta.png` para guardar la ventana con la hoja.
    private static func autoAnswerForTesting(_ alert: NSAlert, on window: NSWindow) {
        let defaults = UserDefaults.standard
        guard let answer = defaults.string(forKey: "servicioRespuesta") else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
            if let path = defaults.string(forKey: "servicioCaptura") {
                snapshot(window: window, sheet: alert.window, to: path)
            }
            NSLog("DIAG botones: %@", alert.buttons.map { "\($0.title)=\($0.keyEquivalent.unicodeScalars.map { $0.value })" }.joined(separator: ", "))
            // Pulsa el botón como lo haría el usuario.
            let index = ["jpeg": 0, "webp": 1][answer] ?? 2
            alert.buttons[index].performClick(nil)
        }
    }

    /// Dibuja la ventana y encima la hoja, cada una desde sus capas.
    private static func snapshot(window: NSWindow, sheet: NSWindow, to path: String) {
        guard let frameView = window.contentView?.superview, let layer = frameView.layer,
              let sheetFrameView = sheet.contentView?.superview else { return }
        sheetFrameView.wantsLayer = true
        sheetFrameView.layoutSubtreeIfNeeded()
        sheetFrameView.displayIfNeeded()
        guard let sheetLayer = sheetFrameView.layer else { return }
        let scale = window.backingScaleFactor, size = frameView.bounds.size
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
        // La hoja: fondo + su contenido, en su posición relativa a la ventana.
        let offset = NSPoint(x: sheet.frame.minX - window.frame.minX, y: sheet.frame.minY - window.frame.minY)
        ctx.saveGState()
        ctx.translateBy(x: offset.x, y: offset.y)
        let sheetRect = NSRect(origin: .zero, size: sheetFrameView.bounds.size)
        NSBezierPath(roundedRect: sheetRect, xRadius: 12, yRadius: 12).addClip()
        NSColor.windowBackgroundColor.setFill()
        sheetRect.fill()
        sheetLayer.render(in: ctx)
        ctx.restoreGState()
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
    #endif
}
