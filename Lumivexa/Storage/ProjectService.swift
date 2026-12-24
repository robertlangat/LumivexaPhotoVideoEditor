import SwiftData
import SwiftUI
import CoreImage

enum ProjectKind: String, Codable, CaseIterable { case photo, video, collage, template
    var title: String { switch self { case .photo: String(localized: "Photo"); case .video: String(localized: "Video"); case .collage: String(localized: "Collage"); case .template: String(localized: "Template") } }
    var symbol: String { switch self { case .photo: "photo"; case .video: "film"; case .collage: "square.grid.2x2"; case .template: "wand.and.stars" } }
}

@Model final class ProjectRecord {
    @Attribute(.unique) var id: UUID
    var name: String
    var kindRaw: String
    var createdAt: Date
    var modifiedAt: Date
    init(id: UUID = UUID(), name: String, kind: ProjectKind, date: Date = .now) { self.id = id; self.name = name; kindRaw = kind.rawValue; createdAt = date; modifiedAt = date }
    var kind: ProjectKind { ProjectKind(rawValue: kindRaw) ?? .photo }
}

/// Projects = a SwiftData row for listing + a folder holding the media and the editing recipe.
@MainActor @Observable
final class ProjectService {
    let container: ModelContainer
    @ObservationIgnored let root: URL
    /// Bumped on every save so thumbnails refresh.
    private(set) var revision = 0
    private var context: ModelContext { container.mainContext }

    init(inMemory: Bool = false, root: URL = Files.projects) {
        self.root = root
        try? FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let schema = Schema([ProjectRecord.self])
        if let c = try? ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: inMemory)) { container = c }
        else { container = try! ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true)) }   // damaged store: keep the app usable
    }

    func media(_ id: UUID) -> MediaStore { MediaStore(folder: root.appendingPathComponent(id.uuidString, isDirectory: true)) }
    func thumbnailURL(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString).appendingPathComponent("thumb.jpg") }

    func all() -> [ProjectRecord] { (try? context.fetch(FetchDescriptor<ProjectRecord>(sortBy: [SortDescriptor(\.modifiedAt, order: .reverse)]))) ?? [] }
    func project(_ id: UUID) -> ProjectRecord? { try? context.fetch(FetchDescriptor<ProjectRecord>(predicate: #Predicate { $0.id == id })).first }

    @discardableResult func create(_ kind: ProjectKind, name: String? = nil) throws -> ProjectRecord {
        let stamp = Date.now.formatted(.dateTime.day().month(.abbreviated).hour().minute())
        let p = ProjectRecord(name: name ?? "\(kind.title) \(stamp)", kind: kind)
        _ = media(p.id); context.insert(p); try context.save(); revision += 1; return p
    }
    func save<T: Encodable>(_ payload: T, for id: UUID, thumbnail: CGImage? = nil) {
        guard let p = project(id), let data = try? JSONEncoder().encode(payload) else { return }
        try? media(id).write(data, as: "project.json")
        p.modifiedAt = .now; try? context.save(); revision += 1
        if let thumbnail { saveThumbnail(thumbnail, for: id) }
    }
    func saveThumbnail(_ image: CGImage, for id: UUID) {
        guard let p = project(id), let jpg = UIImage(cgImage: image).preparingThumbnail(of: Self.fit(image, 480))?.jpegData(compressionQuality: 0.8) else { return }
        try? media(id).write(jpg, as: "thumb.jpg"); p.modifiedAt = .now; try? context.save(); revision += 1
    }
    private static func fit(_ i: CGImage, _ side: CGFloat) -> CGSize { let k = min(1, side / CGFloat(max(i.width, i.height))); return CGSize(width: CGFloat(i.width) * k, height: CGFloat(i.height) * k) }

    func load<T: Decodable>(_ type: T.Type, _ id: UUID) -> T? { (try? Data(contentsOf: media(id).url("project.json"))).flatMap { try? JSONDecoder().decode(type, from: $0) } }

    func rename(_ p: ProjectRecord, to name: String) { let n = name.trimmingCharacters(in: .whitespacesAndNewlines); guard !n.isEmpty else { return }; p.name = n; p.modifiedAt = .now; try? context.save(); revision += 1 }
    @discardableResult func duplicate(_ p: ProjectRecord) throws -> ProjectRecord {
        let copy = ProjectRecord(name: String(localized: "\(p.name) copy"), kind: p.kind)
        try FileManager.default.copyItem(at: root.appendingPathComponent(p.id.uuidString), to: root.appendingPathComponent(copy.id.uuidString))
        context.insert(copy); try context.save(); revision += 1; return copy
    }
    func delete(_ p: ProjectRecord) { try? FileManager.default.removeItem(at: root.appendingPathComponent(p.id.uuidString)); context.delete(p); try? context.save(); revision += 1 }
    func deleteAll() { all().forEach(delete) }
    /// Folders left behind by a crash between file and database writes.
    func removeOrphans() {
        let known = Set(all().map(\.id.uuidString))
        for f in (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? [] where !known.contains(f.lastPathComponent) { try? FileManager.default.removeItem(at: f) }
    }
    var usedBytes: Int64 { Files.size(root) }
}
