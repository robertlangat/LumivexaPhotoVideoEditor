import CoreImage
import UIKit
import Photos

enum PhotoFormat: String, CaseIterable, Identifiable, Codable { case jpeg = "JPEG", png = "PNG", heic = "HEIC"
    var id: String { rawValue }
    var ext: String { self == .jpeg ? "jpg" : rawValue.lowercased() }
    var supportsQuality: Bool { self != .png }
}

enum PhotoExporter {
    static func encode(_ image: CIImage, format: PhotoFormat, quality: Double) throws -> Data {
        let img = image.atOrigin(), space = RenderContext.sRGB
        let options = [CIImageRepresentationOption(rawValue: kCGImageDestinationLossyCompressionQuality as String): quality]
        let data: Data? = switch format {
        case .jpeg: RenderContext.shared.jpegRepresentation(of: img.composited(over: .solid("FFFFFF", img.extent)), colorSpace: space, options: options)
        case .png: RenderContext.shared.pngRepresentation(of: img, format: .RGBA8, colorSpace: space)
        case .heic: RenderContext.shared.heifRepresentation(of: img, format: .RGBA8, colorSpace: space, options: options)
        }
        if let data { return data }
        // Some simulators and older chips have no HEIF encoder.
        guard format == .heic, let cg = RenderContext.cgImage(img), let h = UIImage(cgImage: cg).heicData() else { throw AppError.exportFailed(format == .heic ? String(localized: "HEIC isn't available on this device. Choose JPEG or PNG.") : "") }
        return h
    }
    static func write(_ data: Data, ext: String) throws -> URL {
        try Files.requireSpace(Int64(data.count)); let u = Files.temp(ext); try data.write(to: u); return u
    }
    /// Highest JPEG/HEIC quality that fits the target, reducing dimensions only if the lowest useful quality is still too big.
    static func encode(_ image: CIImage, format: PhotoFormat, targetBytes: Int) throws -> Data {
        var img = image.atOrigin()
        for _ in 0..<8 {
            if format == .png { let d = try encode(img, format: .png, quality: 1); if d.count <= targetBytes { return d } }
            else {
                var lo = 0.3, hi = 0.98, best: Data?
                for _ in 0..<7 { let q = (lo + hi) / 2, d = try encode(img, format: format, quality: q); if d.count <= targetBytes { best = d; lo = q } else { hi = q } }
                if let best { return best }
            }
            img = img.fitted(longSide: max(img.extent.width, img.extent.height) * 0.75)
        }
        return try encode(img, format: format, quality: 0.3)
    }
}

enum PhotoLibrary {
    static func save(_ url: URL, isVideo: Bool) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw AppError.permissionDenied(String(localized: "your photo library")) }
        do { try await PHPhotoLibrary.shared().performChanges { let r = PHAssetCreationRequest.forAsset(); r.addResource(with: isVideo ? .video : .photo, fileURL: url, options: nil) } }
        catch { throw AppError.exportFailed(error.localizedDescription) }
    }
}
