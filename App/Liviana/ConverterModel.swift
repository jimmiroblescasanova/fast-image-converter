import Foundation
import ImageCompressor
import UniformTypeIdentifiers

/// Claves de preferencias compartidas entre la vista (@AppStorage) y el modelo.
enum Prefs {
    static let format = "formato"
    static let quality = "calidad"
    static let lossless = "sinPerdida"
}

struct ConversionItem: Identifiable {
    enum Status {
        case queued
        case processing
        case done(CompressionResult)
        case discarded(CompressionResult)
        case failed(String)
    }

    let id = UUID()
    let input: URL
    let options: CompressionOptions
    var status: Status = .queued

    var isFinished: Bool {
        switch status {
        case .queued, .processing: return false
        case .done, .discarded, .failed: return true
        }
    }

    /// Lo que se muestra en Finder: el resultado si existe, si no el original.
    var revealURL: URL {
        if case .done(let r) = status, let out = r.output { return out }
        return input
    }
}

@MainActor
final class ConverterModel: ObservableObject {
    static let shared = ConverterModel()

    @Published private(set) var items: [ConversionItem] = []
    private var isProcessing = false

    var hasFinished: Bool { items.contains { $0.isFinished } }

    /// Opciones actuales, leídas de las mismas preferencias que usa la interfaz.
    /// - Parameter format: si se indica otro formato que el guardado, usa su calidad por defecto.
    func currentOptions(format requested: OutputFormat? = nil) -> CompressionOptions {
        let defaults = UserDefaults.standard
        let saved = OutputFormat(rawValue: defaults.string(forKey: Prefs.format) ?? "") ?? .webp
        let format = requested ?? saved
        guard format == saved else { return CompressionOptions(format: format) }
        let quality = defaults.object(forKey: Prefs.quality) as? Double
        let lossless = format == .webp && defaults.bool(forKey: Prefs.lossless)
        return CompressionOptions(format: format, quality: quality.map { Int($0.rounded()) }, lossless: lossless)
    }

    /// Añade archivos o carpetas (las carpetas, sin entrar en subcarpetas) y empieza a procesar.
    func add(_ urls: [URL], format: OutputFormat? = nil) {
        let options = currentOptions(format: format)
        let images = urls.flatMap(Self.expand)
        items.append(contentsOf: images.map { ConversionItem(input: $0, options: options) })
        processQueue()
    }

    func clearFinished() {
        items.removeAll { $0.isFinished }
    }

    // MARK: - Procesamiento en paralelo

    private func processQueue() {
        guard !isProcessing else { return }
        isProcessing = true
        let limit = max(1, ProcessInfo.processInfo.activeProcessorCount)

        Task {
            await withTaskGroup(of: Void.self) { group in
                var running = 0
                while true {
                    // Llena hasta `limit` tareas; los archivos que lleguen mientras tanto también entran.
                    while running < limit, let index = items.firstIndex(where: { if case .queued = $0.status { return true }; return false }) {
                        items[index].status = .processing
                        let item = items[index]
                        group.addTask {
                            let status: ConversionItem.Status
                            do {
                                let r = try ImageCompressor.compress(item.input, options: item.options)
                                status = r.wasDiscarded ? .discarded(r) : .done(r)
                            } catch {
                                status = .failed(error.localizedDescription)
                            }
                            await self.finish(item.id, status)
                        }
                        running += 1
                    }
                    if running == 0 { break }
                    await group.next()
                    running -= 1
                }
            }
            isProcessing = false
        }
    }

    private func finish(_ id: UUID, _ status: ConversionItem.Status) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].status = status
    }

    // MARK: - Archivos

    nonisolated static func expand(_ url: URL) -> [URL] {
        let keys: [URLResourceKey] = [.isDirectoryKey, .contentTypeKey]
        let values = try? url.resourceValues(forKeys: Set(keys))
        guard values?.isDirectory == true else { return [url] }
        let contents = (try? FileManager.default.contentsOfDirectory(
            at: url, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]
        )) ?? []
        return contents
            .filter { (try? $0.resourceValues(forKeys: [.contentTypeKey]).contentType)?.conforms(to: .image) == true }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }
}
