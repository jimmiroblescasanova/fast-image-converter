import AppKit
import ImageCompressor
import SwiftUI
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var model: ConverterModel

    @AppStorage(Prefs.format) private var formatRaw = OutputFormat.webp.rawValue
    @AppStorage(Prefs.quality) private var quality = Double(OutputFormat.webp.defaultQuality)
    @AppStorage(Prefs.lossless) private var lossless = false
    @State private var showAdvanced = false
    @State private var isTargeted = false

    private var format: OutputFormat { OutputFormat(rawValue: formatRaw) ?? .webp }
    private var losslessActive: Bool { format == .webp && lossless }

    var body: some View {
        VStack(spacing: 12) {
            settings
            dropZone
            if !model.items.isEmpty { results }
        }
        .padding(16)
        .frame(minWidth: 420, minHeight: 360)
    }

    // MARK: - Ajustes

    private var settings: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Formato", selection: $formatRaw) {
                Text("WebP").tag(OutputFormat.webp.rawValue)
                Text("JPEG").tag(OutputFormat.jpeg.rawValue)
            }
            .pickerStyle(.segmented)
            .onChange(of: formatRaw) { _, newValue in
                quality = Double((OutputFormat(rawValue: newValue) ?? .webp).defaultQuality)
            }

            HStack {
                Text("Calidad")
                Slider(value: $quality, in: 0...100, step: 1)
                Text("\(Int(quality))")
                    .monospacedDigit()
                    .frame(width: 32, alignment: .trailing)
            }
            .disabled(losslessActive)
            .help(losslessActive ? "En WebP sin pérdida no se usa la calidad." : "")

            DisclosureGroup("Avanzado", isExpanded: $showAdvanced) {
                Toggle("WebP sin pérdida (capturas de pantalla, gráficos)", isOn: $lossless)
                    .disabled(format != .webp)
                    .padding(.top, 4)
            }
        }
    }

    // MARK: - Zona de arrastre

    private var dropZone: some View {
        // Con resultados en la lista, la zona se compacta para dejarles sitio.
        let compact = !model.items.isEmpty
        return Group {
            if compact {
                HStack(spacing: 10) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .foregroundStyle(.secondary)
                    Text("Arrastra más imágenes aquí")
                    Spacer()
                    Button("Elegir…", action: choose)
                }
                .padding(.horizontal, 12)
                .frame(maxWidth: .infinity, minHeight: 44)
            } else {
                VStack(spacing: 8) {
                    Image(systemName: "photo.on.rectangle.angled")
                        .font(.system(size: 28))
                        .foregroundStyle(.secondary)
                    Text("Arrastra imágenes aquí")
                        .font(.headline)
                    Text("También carpetas, o suéltalas sobre el icono del Dock")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Button("Elegir…", action: choose)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(style: StrokeStyle(lineWidth: 1.5, dash: [6]))
                .foregroundStyle(isTargeted ? Color.accentColor : .secondary.opacity(0.5))
                .background(RoundedRectangle(cornerRadius: 10).fill(isTargeted ? Color.accentColor.opacity(0.08) : .clear))
        )
        .dropDestination(for: URL.self) { urls, _ in
            model.add(urls)
            return true
        } isTargeted: { isTargeted = $0 }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowsMultipleSelection = true
        panel.canChooseDirectories = true
        panel.canChooseFiles = true
        panel.allowedContentTypes = [.image, .folder]
        panel.prompt = "Convertir"
        if panel.runModal() == .OK { model.add(panel.urls) }
    }

    // MARK: - Resultados

    private var results: some View {
        VStack(alignment: .leading, spacing: 4) {
            List(model.items) { item in
                ResultRow(item: item)
            }
            .listStyle(.bordered(alternatesRowBackgrounds: true))
            .frame(minHeight: 100, maxHeight: .infinity)

            HStack {
                Spacer()
                Button("Limpiar lista", action: model.clearFinished)
                    .disabled(!model.hasFinished)
            }
        }
    }
}

struct ResultRow: View {
    let item: ConversionItem

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(item.input.lastPathComponent)
                    .lineLimit(1)
                    .truncationMode(.middle)
                detail
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            status
            Button {
                NSWorkspace.shared.activateFileViewerSelecting([item.revealURL])
            } label: {
                Image(systemName: "magnifyingglass")
            }
            .buttonStyle(.borderless)
            .help("Mostrar en Finder")
        }
        .padding(.vertical, 2)
    }

    @ViewBuilder private var detail: some View {
        switch item.status {
        case .queued: Text("En cola")
        case .processing: Text("Procesando…")
        case .done(let r): Text("\(size(r.originalBytes)) → \(size(r.newBytes))")
        case .discarded(let r): Text("Descartado: pesaría \(size(r.newBytes)) (original \(size(r.originalBytes)))")
        case .failed(let message): Text(message)
        }
    }

    @ViewBuilder private var status: some View {
        switch item.status {
        case .queued:
            Image(systemName: "clock").foregroundStyle(.secondary)
        case .processing:
            ProgressView().controlSize(.small)
        case .done(let r):
            Text("−\(Int(r.savingsPercent.rounded())) %")
                .monospacedDigit()
                .foregroundStyle(.green)
        case .discarded:
            Image(systemName: "arrow.uturn.backward.circle").foregroundStyle(.orange).help("Descartado porque pesaría más")
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red).help("Error")
        }
    }

    private func size(_ bytes: Int) -> String {
        ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
    }
}
