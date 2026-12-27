import SwiftUI
import CoreImage

struct ShareItem: Identifiable { let url: URL; var id: URL { url } }

/// Finished-export screen shared by photos and videos.
struct ExportDoneView: View {
    let url: URL; let preview: UIImage?; let isVideo: Bool; let bytes: Int64; let detail: String
    var onDone: () -> Void
    @State private var saved = false; @State private var saving = false; @State private var toFiles = false; @State private var error: AppError?; @State private var pop = false
    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                if let preview { Image(uiImage: preview).resizable().scaledToFit().frame(maxHeight: 340).clipShape(RoundedRectangle(cornerRadius: 22)).shadow(color: Theme.purple.opacity(0.35), radius: 24, y: 10).scaleEffect(pop ? 1 : 0.85).accessibilityLabel("Exported result") }
                VStack(spacing: 4) { Text("Ready to shine").font(Theme.title(26)); Text("\(detail) · \(bytes.fileSize)").font(.subheadline).foregroundStyle(.secondary) }
                GradientButton(title: saved ? "Saved to Photos" : "Save to Photos", symbol: saved ? "checkmark" : "square.and.arrow.down") {
                    saving = true
                    Task { do { try await PhotoLibrary.save(url, isVideo: isVideo); saved = true; Haptics.success() } catch { self.error = error.asAppError }; saving = false }
                }.disabled(saved || saving).accessibilityIdentifier("save-photos")
                HStack(spacing: 12) {
                    ShareLink(item: url) { secondary("Share", "square.and.arrow.up") }
                    Button { toFiles = true } label: { secondary("Save to Files", "folder") }
                }.buttonStyle(PressStyle())
                Text("Share opens WhatsApp, Instagram, Messages, Mail, AirDrop and any other app you have installed.").font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                Button("Done", action: onDone).font(.headline).padding(.vertical, 6).accessibilityIdentifier("export-done")
                AdBanner()
            }.padding(Theme.Space.l).frame(maxWidth: 520).frame(maxWidth: .infinity)
        }
        .onAppear { withAnimation(.spring(response: 0.5, dampingFraction: 0.65)) { pop = true }; Haptics.success() }
        .fileExporter(isPresented: $toFiles, document: FileCopy(url: url), contentType: .item, defaultFilename: url.lastPathComponent) { if case .failure(let e) = $0 { error = e.asAppError } }
        .errorAlert($error)
    }
    private func secondary(_ t: LocalizedStringKey, _ s: String) -> some View { Label(t, systemImage: s).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 48).background(Theme.card, in: RoundedRectangle(cornerRadius: 16)).foregroundStyle(.primary) }
}

import UniformTypeIdentifiers
struct FileCopy: FileDocument {
    static var readableContentTypes: [UTType] { [.item] }
    let url: URL
    init(url: URL) { self.url = url }
    init(configuration: ReadConfiguration) throws { throw AppError.unsupportedFormat }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { try FileWrapper(url: url) }
}

struct PhotoExportView: View {
    let title: String
    let render: () async throws -> CIImage
    @Environment(\.dismiss) private var dismiss
    @Environment(AppSettings.self) private var settings
    @State private var image: CIImage?; @State private var thumb: UIImage?; @State private var seeThrough = false
    @State private var format = PhotoFormat.jpeg; @State private var quality = 92.0; @State private var longSide: Int?; @State private var custom = ""
    @State private var estimate: Int64?; @State private var busy = false; @State private var error: AppError?; @State private var result: (URL, Int64, String)?
    @State private var task: Task<Void, Never>?

    var body: some View {
        NavigationStack {
            Group {
                if let r = result { ExportDoneView(url: r.0, preview: thumb, isVideo: false, bytes: r.1, detail: r.2) { AdService.shared.exportFinished(); dismiss() } } else { options }
            }
            .background(Theme.background).navigationTitle(result == nil ? "Export" : "").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { if result == nil { Button("Cancel") { task?.cancel(); dismiss() } } } }
        }
        .overlay { if busy { BusyOverlay(title: image == nil ? String(localized: "Rendering at full size…") : String(localized: "Exporting…"), onCancel: { task?.cancel(); busy = false; if image == nil { dismiss() } }) } }
        .errorAlert($error)
        .task {
            quality = settings.photoQuality * 100; busy = true
            do {
                let i = try await render(); let (t, clear) = await Task.detached { let t = RenderContext.uiImage(i.fitted(longSide: 1000)); return (t, Self.hasAlpha(t)) }.value
                image = i; thumb = t
                if clear { seeThrough = true; format = .png }
            } catch { self.error = error.asAppError }
            busy = false
        }
        .task(id: "\(format.rawValue)-\(Int(quality))-\(longSide ?? 0)-\(image != nil)") { await updateEstimate() }
    }
    private nonisolated static func hasAlpha(_ i: UIImage?) -> Bool { guard let i, let ci = CIImage(image: i) else { return false }; let f = CIFilter(name: "CIAreaMinimumAlpha", parameters: ["inputImage": ci, "inputExtent": CIVector(cgRect: ci.extent)])?.outputImage; var p = [UInt8](repeating: 255, count: 4); if let f { RenderContext.shared.render(f, toBitmap: &p, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1), format: .RGBA8, colorSpace: nil) }; return p[3] < 250 }
    private var target: CGSize { guard let e = image?.extent else { return .zero }; let k = longSide.map { min(1, CGFloat($0) / max(e.width, e.height)) } ?? 1; return CGSize(width: (e.width * k).rounded(), height: (e.height * k).rounded()) }

    private var options: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if let thumb { Image(uiImage: thumb).resizable().scaledToFit().background { if seeThrough { Checkerboard() } }.frame(maxHeight: 280).clipShape(RoundedRectangle(cornerRadius: 18)).frame(maxWidth: .infinity).accessibilityLabel("Preview") }
                VStack(alignment: .leading, spacing: 10) { Text("Format").font(.headline); Picker("Format", selection: $format) { ForEach(PhotoFormat.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.segmented); if seeThrough && format == .jpeg { Text("JPEG can't be see-through. Choose PNG to keep a removed background.").font(.caption).foregroundStyle(.secondary) } }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Size").font(.headline)
                    ScrollView(.horizontal, showsIndicators: false) { HStack { Chip(title: String(localized: "Original"), active: longSide == nil) { longSide = nil; custom = "" }; ForEach([4096, 2048, 1080], id: \.self) { n in Chip(title: "\(n) px", active: longSide == n) { longSide = n } } } }
                    TextField("Custom longest side, in pixels", text: $custom).keyboardType(.numberPad).textFieldStyle(.roundedBorder).onChange(of: custom) { if let n = Int(custom), n >= 16 { longSide = n } }
                }
                if format.supportsQuality { EditSlider(title: String(localized: "Quality"), value: $quality, range: 30...100, defaultValue: 92, format: { "\(Int($0))%" }) }
                HStack { info("Resolution", image == nil ? "–" : "\(Int(target.width)) × \(Int(target.height))"); Spacer(); info("Estimated size", estimate.map(\.fileSize) ?? "–") }.padding().background(Theme.card, in: RoundedRectangle(cornerRadius: 18))
                GradientButton(title: "Export photo", symbol: "arrow.down.circle.fill", action: export).disabled(image == nil || busy).accessibilityIdentifier("export-photo")
                Label("No watermark. No limits.", systemImage: "checkmark.seal").font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity)
            }.padding(Theme.Space.m).frame(maxWidth: 620).frame(maxWidth: .infinity)
        }
    }
    private func info(_ t: LocalizedStringKey, _ v: String) -> some View { VStack(alignment: .leading, spacing: 3) { Text(t).font(.caption).foregroundStyle(.secondary); Text(v).font(.headline.monospacedDigit()) } }

    /// Encodes a scaled sample and extrapolates by pixel count.
    private func updateEstimate() async {
        guard let image else { return }; try? await Task.sleep(for: .milliseconds(250)); if Task.isCancelled { return }
        let f = format, q = quality / 100, area = target.width * target.height
        estimate = await Task.detached { let s = image.fitted(longSide: 1400); guard let d = try? PhotoExporter.encode(s, format: f, quality: q) else { return nil }; return Int64(Double(d.count) * Double(area / (s.extent.width * s.extent.height)) * (area > 4_000_000 ? 0.88 : 1)) }.value
    }
    private func export() {
        guard let image else { return }; let f = format, q = quality / 100, side = longSide; busy = true
        task = Task {
            do {
                let (url, bytes, size) = try await Task.detached { let i = side.map { image.fitted(longSide: CGFloat($0)) } ?? image; let d = try PhotoExporter.encode(i, format: f, quality: q); return (try PhotoExporter.write(d, ext: f.ext), Int64(d.count), i.extent.size) }.value
                try Task.checkCancellation(); result = (url, bytes, "\(f.rawValue) · \(Int(size.width)) × \(Int(size.height))"); AdService.shared.recordExport(.photo)
            } catch { self.error = error.asAppError; if self.error != nil { Haptics.error() } }
            busy = false
        }
    }
}
