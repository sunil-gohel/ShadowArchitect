import Foundation

public enum Wall: String, Codable, Sendable, CaseIterable {
    /// Plane z = 0; wall coordinates (u, v) = (x, y). Light must travel toward -z.
    case back
    /// Plane x = 0; wall coordinates (u, v) = (z, y). Light must travel toward -x.
    case left
}

/// A directional light that casts shadows onto one wall. `presets` are the
/// directions the player can cycle through (a single preset = fixed light).
public struct LightSpec: Hashable, Sendable, Codable {
    public var wall: Wall
    public var presets: [Vec3]
    public var start: Int
    public var solution: Int

    public init(wall: Wall, presets: [Vec3], start: Int = 0, solution: Int = 0) {
        self.wall = wall
        self.presets = presets
        self.start = start
        self.solution = solution
    }

    public var isAdjustable: Bool { presets.count > 1 }
}

/// A sampled shadow on a wall. Sample (i, j) is centered at wall coordinates
/// `(originU + (i + 0.5) / resolution, originV + (j + 0.5) / resolution)`.
public struct ShadowMask: Hashable, Sendable {
    public let width: Int
    public let height: Int
    public let originU: Double
    public let originV: Double
    public let resolution: Int
    public var bits: [Bool]

    public init(width: Int, height: Int, originU: Double, originV: Double, resolution: Int) {
        self.width = width
        self.height = height
        self.originU = originU
        self.originV = originV
        self.resolution = resolution
        self.bits = Array(repeating: false, count: width * height)
    }

    public subscript(i: Int, j: Int) -> Bool {
        get { bits[j * width + i] }
        set { bits[j * width + i] = newValue }
    }

    public var filledCount: Int { bits.reduce(0) { $0 + ($1 ? 1 : 0) } }

    /// Sample-space bounding box of filled samples, or nil when empty.
    public var filledBounds: (minI: Int, minJ: Int, maxI: Int, maxJ: Int)? {
        var minI = Int.max, minJ = Int.max, maxI = Int.min, maxJ = Int.min
        for j in 0..<height {
            for i in 0..<width where self[i, j] {
                minI = min(minI, i); maxI = max(maxI, i)
                minJ = min(minJ, j); maxJ = max(maxJ, j)
            }
        }
        return minI == Int.max ? nil : (minI, minJ, maxI, maxJ)
    }

    /// Wall-space extent of the sampled region.
    public var sizeU: Double { Double(width) / Double(resolution) }
    public var sizeV: Double { Double(height) / Double(resolution) }
}

public enum ShadowProjector {
    /// Samples per grid unit along each wall axis.
    public static let resolution = 4

    /// Wall-space region (origin and size, in grid units) sampled for a wall.
    /// Generous enough to contain every shadow cast by a light with |lateral| <= 1 per unit of depth.
    public static func region(board: Board, wall: Wall) -> (u0: Int, v0: Int, uSize: Int, vSize: Int) {
        let s = board.size
        switch wall {
        case .back: return (-s.z, -s.z, s.x + 2 * s.z, s.y + 2 * s.z)
        case .left: return (-s.x, -s.x, s.z + 2 * s.x, s.y + 2 * s.x)
        }
    }

    public static func emptyMask(board: Board, wall: Wall) -> ShadowMask {
        let r = region(board: board, wall: wall)
        return ShadowMask(
            width: r.uSize * resolution,
            height: r.vSize * resolution,
            originU: Double(r.u0),
            originV: Double(r.v0),
            resolution: resolution
        )
    }

    /// Projects unit cells along `direction` onto `wall` and samples the result.
    public static func project(cells: [Int3], direction d: Vec3, wall: Wall, board: Board) -> ShadowMask {
        var mask = emptyMask(board: board, wall: wall)
        let res = Double(resolution)

        // Ray from a wall point back toward the light: P + t * r, t >= 0.
        let r = Vec3(-d.x, -d.y, -d.z)
        let depth: Double
        switch wall {
        case .back: depth = d.z
        case .left: depth = d.x
        }
        precondition(depth < 0, "Light must travel toward its wall")

        for c in cells {
            // Projected bounding rectangle of the cell's 8 corners on the wall.
            var uMin = Double.infinity, uMax = -Double.infinity
            var vMin = Double.infinity, vMax = -Double.infinity
            for dx in 0...1 {
                for dy in 0...1 {
                    for dz in 0...1 {
                        let px = Double(c.x + dx), py = Double(c.y + dy), pz = Double(c.z + dz)
                        let (u, v) = projectPoint(px, py, pz, d: d, wall: wall)
                        uMin = min(uMin, u); uMax = max(uMax, u)
                        vMin = min(vMin, v); vMax = max(vMax, v)
                    }
                }
            }
            let i0 = max(0, Int(((uMin - mask.originU) * res).rounded(.down)))
            let i1 = min(mask.width - 1, Int(((uMax - mask.originU) * res).rounded(.up)))
            let j0 = max(0, Int(((vMin - mask.originV) * res).rounded(.down)))
            let j1 = min(mask.height - 1, Int(((vMax - mask.originV) * res).rounded(.up)))
            guard i0 <= i1, j0 <= j1 else { continue }

            for j in j0...j1 {
                let v = mask.originV + (Double(j) + 0.5) / res
                for i in i0...i1 where !mask[i, j] {
                    let u = mask.originU + (Double(i) + 0.5) / res
                    let p: Vec3
                    switch wall {
                    case .back: p = Vec3(u, v, 0)
                    case .left: p = Vec3(0, v, u)
                    }
                    if rayHitsCell(origin: p, dir: r, cell: c) {
                        mask[i, j] = true
                    }
                }
            }
        }
        return mask
    }

    static func projectPoint(_ x: Double, _ y: Double, _ z: Double, d: Vec3, wall: Wall) -> (Double, Double) {
        switch wall {
        case .back:
            let t = -z / d.z
            return (x + t * d.x, y + t * d.y)
        case .left:
            let t = -x / d.x
            return (z + t * d.z, y + t * d.y)
        }
    }

    /// Slab test: does the ray `origin + t * dir`, t >= 0, hit the unit box at `cell`?
    static func rayHitsCell(origin o: Vec3, dir r: Vec3, cell c: Int3) -> Bool {
        var tMin = 0.0
        var tMax = Double.infinity
        let axes: [(Double, Double, Int)] = [(o.x, r.x, c.x), (o.y, r.y, c.y), (o.z, r.z, c.z)]
        for (oa, ra, ca) in axes {
            let lo = Double(ca), hi = Double(ca + 1)
            if abs(ra) < 1e-12 {
                if oa < lo || oa > hi { return false }
            } else {
                var t1 = (lo - oa) / ra
                var t2 = (hi - oa) / ra
                if t1 > t2 { swap(&t1, &t2) }
                tMin = max(tMin, t1)
                tMax = min(tMax, t2)
                if tMax < tMin { return false }
            }
        }
        return true
    }
}

public enum MatchEvaluator {
    /// Intersection-over-union of two masks sampled on the same region.
    public static func iou(_ a: ShadowMask, _ b: ShadowMask) -> Double {
        precondition(a.width == b.width && a.height == b.height, "Masks must share a region")
        var inter = 0, union = 0
        for k in 0..<a.bits.count {
            let x = a.bits[k], y = b.bits[k]
            if x && y { inter += 1 }
            if x || y { union += 1 }
        }
        return union == 0 ? 1 : Double(inter) / Double(union)
    }

    public static let solvedThreshold = 0.97
}

extension ShadowMask {
    /// The filled shape at one-square-per-cell resolution, cropped to its bounds, top row first.
    /// A cell counts as filled when at least half of its samples are. Used for share text.
    public func cellRows(filled: String = "⬛", empty: String = "⬜", mirrored: Bool = false) -> [String] {
        let r = resolution
        let cols = width / r, rows = height / r
        var cells = Array(repeating: Array(repeating: false, count: cols), count: rows)
        for cj in 0..<rows {
            for ci in 0..<cols {
                var count = 0
                for j in cj * r..<(cj + 1) * r {
                    for i in ci * r..<(ci + 1) * r where self[i, j] { count += 1 }
                }
                cells[cj][ci] = count * 2 >= r * r
            }
        }
        let usedRows = (0..<rows).filter { cells[$0].contains(true) }
        let usedCols = (0..<cols).filter { c in cells.contains { $0[c] } }
        guard let r0 = usedRows.first, let r1 = usedRows.last,
              let c0 = usedCols.first, let c1 = usedCols.last else { return [] }
        // Rows are stored bottom-up (v points up); print top-down.
        return (r0...r1).reversed().map { row in
            let line = (c0...c1).map { cells[row][$0] ? filled : empty }
            return (mirrored ? line.reversed() : line).joined()
        }
    }
}
