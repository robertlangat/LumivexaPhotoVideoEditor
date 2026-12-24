import Foundation

/// Object removal by multi-scale PatchMatch: the hole is rebuilt from the best-matching patches elsewhere in the
/// same picture. A classical on-device algorithm, not a generative model, and deterministic for a given input.
struct Inpainter {
    struct Bitmap { var width: Int; var height: Int; var rgba: [UInt8] }

    static let patch = 3     // half width → 7×7 patches

    /// `mask`: one byte per pixel, > 127 means "remove".
    static func fill(_ image: Bitmap, mask: [UInt8]) -> Bitmap {
        var levels = [(image, mask)]
        while min(levels.last!.0.width, levels.last!.0.height) > 48, levels.count < 7 { levels.append(half(levels.last!)) }
        var field: [Int32] = [], fw = 0, fh = 0
        var work = levels.last!.0
        prefill(&work, levels.last!.1)
        for i in levels.indices.reversed() {
            let (original, m) = levels[i], w = original.width, h = original.height
            if i != levels.count - 1 {
                // Start from the coarser answer, keep every known pixel exact.
                var up = original
                for y in 0..<h { for x in 0..<w where m[y * w + x] > 127 {
                    let sx = min(x / 2, work.width - 1), sy = min(y / 2, work.height - 1)
                    for c in 0..<3 { up.rgba[(y * w + x) * 4 + c] = work.rgba[(sy * work.width + sx) * 4 + c] }
                } }
                work = up
            }
            var next = [Int32](repeating: -1, count: w * h)
            if !field.isEmpty {
                for y in 0..<h { for x in 0..<w {
                    let v = Int(field[min(y / 2, fh - 1) * fw + min(x / 2, fw - 1)]); guard v >= 0 else { continue }
                    let sx = min(v % fw * 2 + x % 2, w - 1), sy = min(v / fw * 2 + y % 2, h - 1); next[y * w + x] = Int32(sy * w + sx)
                } }
            }
            optimise(&work, m, &next, passes: i > 1 ? 5 : (i == 1 ? 3 : 2), seed: UInt64(i + 1))
            field = next; fw = w; fh = h
        }
        return work
    }

    private static func half(_ l: (Bitmap, [UInt8])) -> (Bitmap, [UInt8]) {
        let (a, m) = l, w = (a.width + 1) / 2, h = (a.height + 1) / 2
        var out = Bitmap(width: w, height: h, rgba: [UInt8](repeating: 255, count: w * h * 4)), om = [UInt8](repeating: 0, count: w * h)
        for y in 0..<h { for x in 0..<w {
            var s = [0, 0, 0], n = 0, hole = false
            for dy in 0..<2 { for dx in 0..<2 {
                let i = min(y * 2 + dy, a.height - 1) * a.width + min(x * 2 + dx, a.width - 1)
                if m[i] > 127 { hole = true } else { n += 1; for c in 0..<3 { s[c] += Int(a.rgba[i * 4 + c]) } }
            } }
            if hole { om[y * w + x] = 255 }
            if n > 0 { for c in 0..<3 { out.rgba[(y * w + x) * 4 + c] = UInt8(s[c] / n) } }
        } }
        return (out, om)
    }

    /// Onion-peel average, just to give the first search something sensible to compare.
    private static func prefill(_ b: inout Bitmap, _ mask: [UInt8]) {
        let w = b.width, h = b.height; var open = mask.map { $0 > 127 }
        while true {
            var ring: [(Int, [UInt8])] = []
            for y in 0..<h { for x in 0..<w where open[y * w + x] {
                var s = [0, 0, 0], n = 0
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1), (1, 1), (-1, -1), (1, -1), (-1, 1)] {
                    let qx = x + dx, qy = y + dy; guard qx >= 0, qy >= 0, qx < w, qy < h, !open[qy * w + qx] else { continue }
                    n += 1; for c in 0..<3 { s[c] += Int(b.rgba[(qy * w + qx) * 4 + c]) }
                }
                if n > 0 { ring.append((y * w + x, s.map { UInt8($0 / n) })) }
            } }
            if ring.isEmpty { return }
            for (i, c) in ring { open[i] = false; for k in 0..<3 { b.rgba[i * 4 + k] = c[k] } }
        }
    }

    private static func optimise(_ b: inout Bitmap, _ mask: [UInt8], _ field: inout [Int32], passes: Int, seed: UInt64) {
        let w = b.width, h = b.height, r = patch
        guard w > r * 2 + 2, h > r * 2 + 2 else { return }
        // Prefix sums tell in O(1) whether a source patch is free of removed pixels.
        var sum = [Int32](repeating: 0, count: (w + 1) * (h + 1))
        for y in 0..<h { var row: Int32 = 0; for x in 0..<w { row += mask[y * w + x] > 127 ? 1 : 0; sum[(y + 1) * (w + 1) + x + 1] = sum[y * (w + 1) + x + 1] + row } }
        func clean(_ x: Int, _ y: Int) -> Bool {
            guard x >= r, y >= r, x < w - r, y < h - r else { return false }
            let x0 = x - r, y0 = y - r, x1 = x + r + 1, y1 = y + r + 1
            return sum[y1 * (w + 1) + x1] - sum[y0 * (w + 1) + x1] - sum[y1 * (w + 1) + x0] + sum[y0 * (w + 1) + x0] == 0
        }
        var targets: [Int] = [], sources: [Int] = []
        for y in 0..<h { for x in 0..<w {
            if clean(x, y) { sources.append(y * w + x) }
            var near = false
            outer: for dy in -r...r { for dx in -r...r { let qx = x + dx, qy = y + dy; if qx >= 0, qy >= 0, qx < w, qy < h, mask[qy * w + qx] > 127 { near = true; break outer } } }
            if near { targets.append(y * w + x) }
        } }
        guard !sources.isEmpty, !targets.isEmpty else { return }
        var rng = SeededRandom(seed: seed), cost = [Int32](repeating: .max, count: w * h)
        for t in targets { let v = Int(field[t]); if v < 0 || !clean(v % w, v / w) { field[t] = Int32(sources[Int(rng.next() * CGFloat(sources.count)) % sources.count]) } }

        for _ in 0..<passes {
            b.rgba.withUnsafeBufferPointer { px in
                func distance(_ t: Int, _ s: Int, _ best: Int32) -> Int32 {
                    let tx = t % w, ty = t / w, sx = s % w, sy = s / w; var d: Int32 = 0
                    for dy in -r...r {
                        let ay = min(max(ty + dy, 0), h - 1), row = (sy + dy) * w + sx
                        for dx in -r...r {
                            let ax = min(max(tx + dx, 0), w - 1), i = (ay * w + ax) * 4, j = (row + dx) * 4
                            let r0 = Int32(px[i]) - Int32(px[j]), g0 = Int32(px[i + 1]) - Int32(px[j + 1]), b0 = Int32(px[i + 2]) - Int32(px[j + 2])
                            // Known pixels matter more than ones we are still inventing.
                            d += (r0 * r0 + g0 * g0 + b0 * b0) * (mask[ay * w + ax] > 127 ? 1 : 3)
                        }
                        if d >= best { return d }
                    }
                    return d
                }
                for t in targets { cost[t] = distance(t, Int(field[t]), .max) }
                for sweep in 0..<4 {
                    let forward = sweep % 2 == 0, step = forward ? 1 : -1
                    for k in 0..<targets.count {
                        let t = targets[forward ? k : targets.count - 1 - k], x = t % w, y = t / w
                        func attempt(_ sx: Int, _ sy: Int) { guard clean(sx, sy) else { return }; let s = sy * w + sx, d = distance(t, s, cost[t]); if d < cost[t] { cost[t] = d; field[t] = Int32(s) } }
                        if x - step >= 0, x - step < w, field[t - step] >= 0 { let v = Int(field[t - step]); attempt(v % w + step, v / w) }
                        if y - step >= 0, y - step < h, field[t - step * w] >= 0 { let v = Int(field[t - step * w]); attempt(v % w, v / w + step) }
                        var radius = max(w, h)
                        while radius > 1 { let v = Int(field[t]); attempt(v % w + Int((rng.next() * 2 - 1) * CGFloat(radius)), v / w + Int((rng.next() * 2 - 1) * CGFloat(radius))); radius /= 2 }
                    }
                }
            }
            // Every overlapping patch votes for each missing pixel, better matches counting more.
            var acc = [Double](repeating: 0, count: w * h * 4)
            for t in targets {
                let s = Int(field[t]), tx = t % w, ty = t / w, sx = s % w, sy = s / w, weight = 1 / (Double(cost[t]) + 60)
                for dy in -r...r { for dx in -r...r {
                    let qx = tx + dx, qy = ty + dy; guard qx >= 0, qy >= 0, qx < w, qy < h else { continue }
                    let q = qy * w + qx; guard mask[q] > 127 else { continue }
                    let j = ((sy + dy) * w + sx + dx) * 4, k = weight * weight * 1e4
                    acc[q * 4] += k * Double(b.rgba[j]); acc[q * 4 + 1] += k * Double(b.rgba[j + 1]); acc[q * 4 + 2] += k * Double(b.rgba[j + 2]); acc[q * 4 + 3] += k
                } }
            }
            for q in 0..<(w * h) where mask[q] > 127 && acc[q * 4 + 3] > 0 { for c in 0..<3 { b.rgba[q * 4 + c] = UInt8(min(max(acc[q * 4 + c] / acc[q * 4 + 3], 0), 255)) } }
        }
    }
}
