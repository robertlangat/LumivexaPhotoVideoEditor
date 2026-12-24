import CoreImage
import UIKit
import AVFoundation

/// One project's folder. Files are referred to by name only, so projects survive app updates moving the container.
struct MediaStore: Sendable {
    let folder: URL
    private static let cache: NSCache<NSURL, CIImage> = { let c = NSCache<NSURL, CIImage>(); c.countLimit = 24; return c }()

    init(folder: URL) {
        self.folder = folder
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true, attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    }
    func url(_ name: String) -> URL { folder.appendingPathComponent(name) }
    func exists(_ name: String) -> Bool { FileManager.default.fileExists(atPath: url(name).path) }

    /// Upright picture for a stored file or a bundled sample ("sample:sunset").
    func image(_ name: String?) -> CIImage? {
        guard let name else { return nil }
        let u = name.hasPrefix("sample:") ? Bundle.main.url(forResource: "sample_" + name.dropFirst(7), withExtension: "jpg") : url(name)
        guard let u else { return nil }
        if let hit = Self.cache.object(forKey: u as NSURL) { return hit }
        if ["mov", "mp4", "m4v"].contains(u.pathExtension.lowercased()) {
            let g = AVAssetImageGenerator(asset: AVURLAsset(url: u)); g.appliesPreferredTrackTransform = true; g.maximumSize = CGSize(width: 1280, height: 1280)
            guard let cg = try? g.copyCGImage(at: .zero, actualTime: nil) else { return nil }
            let poster = CIImage(cgImage: cg); Self.cache.setObject(poster, forKey: u as NSURL); return poster
        }
        guard let img = CIImage(contentsOf: u, options: [.applyOrientationProperty: true, .colorSpace: RenderContext.sRGB])?.atOrigin() else { return nil }
        Self.cache.setObject(img, forKey: u as NSURL); return img
    }
    func write(_ data: Data, as name: String) throws {
        do { try data.write(to: url(name), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication]) }
        catch let e as NSError where e.code == NSFileWriteOutOfSpaceError { throw AppError.insufficientStorage }
        Self.cache.removeObject(forKey: url(name) as NSURL)
    }
    func writePNG(_ image: CIImage, as name: String) throws {
        guard let cg = RenderContext.cgImage(image), let data = UIImage(cgImage: cg).pngData() else { throw AppError.unreadableMedia }
        try write(data, as: name)
    }
    func writeJPEG(_ image: CIImage, as name: String, quality: CGFloat = 0.95) throws {
        guard let cg = RenderContext.cgImage(image), let data = UIImage(cgImage: cg).jpegData(compressionQuality: quality) else { throw AppError.unreadableMedia }
        try write(data, as: name)
    }
    /// Copies a picture in untouched. Unreadable data is refused rather than stored.
    func importImage(_ data: Data) throws -> String {
        guard let probe = CIImage(data: data), probe.extent.width > 0 else { throw AppError.unreadableMedia }
        let name = "photo-\(UUID().uuidString).img"; try write(data, as: name); return name
    }
    func importFile(_ source: URL, prefix: String) throws -> String {
        let ext = source.pathExtension.isEmpty ? "mov" : source.pathExtension.lowercased()
        let name = "\(prefix)-\(UUID().uuidString).\(ext)"
        do { try FileManager.default.copyItem(at: source, to: url(name)) } catch let e as NSError { throw e.code == NSFileWriteOutOfSpaceError ? AppError.insufficientStorage : AppError.unreadableMedia }
        return name
    }
}

enum Files {
    static var support: URL { FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0] }
    static var projects: URL { support.appendingPathComponent("Projects", isDirectory: true) }
    static var temporary: URL {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("Lumivexa", isDirectory: true)
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true); return u
    }
    static func temp(_ ext: String) -> URL { temporary.appendingPathComponent("Lumivexa-\(UUID().uuidString.prefix(8)).\(ext)") }
    static func size(_ url: URL) -> Int64 {
        var total: Int64 = 0
        let keys: Set<URLResourceKey> = [.fileSizeKey, .isDirectoryKey]
        if let v = try? url.resourceValues(forKeys: keys), v.isDirectory != true { return Int64(v.fileSize ?? 0) }
        for case let f as URL in FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys)) ?? .init() { total += Int64((try? f.resourceValues(forKeys: keys).fileSize) ?? 0) }
        return total
    }
    static func clearTemporary() { try? FileManager.default.removeItem(at: temporary) }
    static var freeSpace: Int64 { (try? support.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage) ?? .max }
    static func requireSpace(_ bytes: Int64) throws { if freeSpace < bytes + 50_000_000 { throw AppError.insufficientStorage } }
}

extension Int64 { var fileSize: String { ByteCountFormatter.string(fromByteCount: self, countStyle: .file) } }
