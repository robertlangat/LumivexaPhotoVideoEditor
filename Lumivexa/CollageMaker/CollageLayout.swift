import Foundation

struct CollageLayout: Identifiable, Equatable { let id: String; let rects: [UnitRect]; var count: Int { rects.count } }

/// Every layout is a gap-free tiling of the unit square, built from rows, columns and a feature cell.
enum CollageLibrary {
    static let all: [CollageLayout] = {
        var out: [CollageLayout] = [], seen = Set<String>()
        func add(_ rects: [UnitRect]) {
            let key = rects.map { [$0.x, $0.y, $0.w, $0.h].map { String(Int(($0 * 1000).rounded())) }.joined(separator: ",") }.sorted().joined(separator: ";")
            if seen.insert(key).inserted { out.append(CollageLayout(id: "n\(rects.count)-\(out.filter { $0.count == rects.count }.count + 1)", rects: rects)) }
        }
        for n in 2...20 {
            add(grid([Int](repeating: 1, count: n > 5 ? 0 : n), rows: true, n)); add(grid([Int](repeating: 1, count: n > 5 ? 0 : n), rows: false, n))
            for lines in 2...5 where n >= lines && (n + lines - 1) / lines <= 5 {
                let base = n / lines, extra = n % lines
                let front = (0..<lines).map { base + ($0 < extra ? 1 : 0) }
                add(grid(front, rows: true, n)); add(grid(front, rows: false, n))
                if extra > 0 { add(grid(front.reversed(), rows: true, n)); add(grid(front.reversed(), rows: false, n)) }
            }
            if n <= 11 {
                // One large picture with the rest along one or two edges.
                let side = n - 1, deep = side > 5 ? 2 : 1, big = side > 5 ? 0.56 : 0.66
                add(feature(big, side, deep, vertical: true, first: true)); add(feature(big, side, deep, vertical: false, first: true))
                add(feature(big, side, deep, vertical: true, first: false)); add(feature(big, side, deep, vertical: false, first: false))
            }
            if n == 2 { add(pair(0.38, true)); add(pair(0.38, false)) }
            if n == 5 { add(pinwheel()) }
        }
        return out
    }()
    static func layouts(for count: Int) -> [CollageLayout] { all.filter { $0.count == count } }
    static subscript(_ id: String?) -> CollageLayout? { all.first { $0.id == id } }

    private static func grid(_ lines: [Int], rows: Bool, _ n: Int) -> [UnitRect] {
        guard !lines.isEmpty, lines.reduce(0, +) == n else { return n <= 5 ? [] : grid([n / 2, n - n / 2], rows: rows, n) }
        var out: [UnitRect] = []; let h = 1 / Double(lines.count)
        for (i, c) in lines.enumerated() { for j in 0..<c { let a = Double(j) / Double(c), b = Double(i) * h, w = 1 / Double(c); out.append(rows ? UnitRect(x: a, y: b, w: w, h: h) : UnitRect(x: b, y: a, w: h, h: w)) } }
        return out
    }
    private static func feature(_ big: Double, _ rest: Int, _ deep: Int, vertical: Bool, first: Bool) -> [UnitRect] {
        // `vertical`: feature on the left/right, others stacked in `deep` columns beside it.
        var out = [UnitRect(x: first ? 0 : 1 - big, y: 0, w: big, h: 1)]; let w = (1 - big) / Double(deep); var left = rest
        for d in 0..<deep { let k = (left + (deep - d) - 1) / (deep - d); left -= k; for j in 0..<k { out.append(UnitRect(x: (first ? big : 0) + Double(d) * w, y: Double(j) / Double(k), w: w, h: 1 / Double(k))) } }
        return vertical ? out : out.map { UnitRect(x: $0.y, y: $0.x, w: $0.h, h: $0.w) }
    }
    private static func pair(_ k: Double, _ rows: Bool) -> [UnitRect] { rows ? [UnitRect(x: 0, y: 0, w: 1, h: k), UnitRect(x: 0, y: k, w: 1, h: 1 - k)] : [UnitRect(x: 0, y: 0, w: k, h: 1), UnitRect(x: k, y: 0, w: 1 - k, h: 1)] }
    private static func pinwheel() -> [UnitRect] { let t = 1.0 / 3; return [UnitRect(x: 0, y: 0, w: 2 * t, h: t), UnitRect(x: 2 * t, y: 0, w: t, h: 2 * t), UnitRect(x: t, y: 2 * t, w: 2 * t, h: t), UnitRect(x: 0, y: t, w: t, h: 2 * t), UnitRect(x: t, y: t, w: t, h: t)] }

    /// Places the document's photos into a layout, keeping pictures, order and per-photo edits.
    static func apply(_ layout: CollageLayout, to doc: inout CanvasDocument) {
        var s = doc.collage ?? CollageSettings(); s.layoutID = layout.id; s.freestyle = false; doc.collage = s
        let short = min(doc.width, doc.height), gx = s.spacing * short / doc.width, gy = s.spacing * short / doc.height
        var photos = doc.elements.filter { $0.kind == .photo }; let rest = doc.elements.filter { $0.kind != .photo }
        while photos.count < layout.count { photos.append(CanvasElement(kind: .photo)) }
        photos = Array(photos.prefix(layout.count))
        for (i, r) in layout.rects.enumerated() {
            // Outer margin equals the inner gap.
            let x0 = gx + r.x * (1 - gx), y0 = gy + r.y * (1 - gy), w = r.w * (1 - gx) - gx, h = r.h * (1 - gy) - gy
            photos[i].x = x0 + w / 2; photos[i].y = y0 + h / 2; photos[i].w = max(w, 0.01); photos[i].h = max(h, 0.01); photos[i].rotation = 0; photos[i].corner = s.corner
        }
        doc.elements = photos + rest
    }
    static func scatter(_ doc: inout CanvasDocument) {
        var s = doc.collage ?? CollageSettings(); s.freestyle = true; s.layoutID = nil; doc.collage = s
        var rng = SeededRandom(seed: 7); let idx = doc.elements.indices.filter { doc.elements[$0].kind == .photo }, n = max(idx.count, 1)
        let cols = Int(Double(n).squareRoot().rounded(.up)), rows = (n + cols - 1) / cols, side = min(1.15 / Double(cols), 1.15 / Double(rows)) * 0.86
        for (k, i) in idx.enumerated() {
            doc.elements[i].x = (Double(k % cols) + 0.5) / Double(cols) + (rng.next() - 0.5) * 0.06; doc.elements[i].y = (Double(k / cols) + 0.5) / Double(rows) + (rng.next() - 0.5) * 0.06
            doc.elements[i].w = side; doc.elements[i].h = side * doc.width / doc.height; doc.elements[i].rotation = (rng.next() - 0.5) * 22; doc.elements[i].borderWidth = 0.012; doc.elements[i].corner = 0.04
        }
    }
}

struct SocialPreset: Identifiable { let id: String; let w: Double; let h: Double; let symbol: String
    static let all: [SocialPreset] = [
        .init(id: "Instagram Post", w: 1080, h: 1350, symbol: "square"), .init(id: "Instagram Square", w: 1080, h: 1080, symbol: "square"), .init(id: "Instagram Story", w: 1080, h: 1920, symbol: "rectangle.portrait"), .init(id: "Instagram Reel", w: 1080, h: 1920, symbol: "play.rectangle"),
        .init(id: "Facebook Post", w: 1200, h: 1200, symbol: "square"), .init(id: "Facebook Story", w: 1080, h: 1920, symbol: "rectangle.portrait"), .init(id: "WhatsApp Status", w: 1080, h: 1920, symbol: "rectangle.portrait"), .init(id: "TikTok", w: 1080, h: 1920, symbol: "play.rectangle"),
        .init(id: "YouTube Thumbnail", w: 1280, h: 720, symbol: "rectangle"), .init(id: "YouTube Shorts", w: 1080, h: 1920, symbol: "play.rectangle"), .init(id: "Pinterest", w: 1000, h: 1500, symbol: "rectangle.portrait"), .init(id: "Phone Wallpaper", w: 1290, h: 2796, symbol: "iphone"),
    ] }
