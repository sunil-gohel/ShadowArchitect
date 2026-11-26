import Foundation

/// A rigid polycube: a set of unit cells, normalized so the minimum corner is at the origin.
public struct Polycube: Hashable, Sendable {
    public let cells: [Int3]

    public init(_ cells: [Int3]) {
        self.cells = Polycube.normalized(cells)
    }

    public static func normalized(_ cells: [Int3]) -> [Int3] {
        guard let first = cells.first else { return [] }
        let mn = cells.reduce(first) { $0.componentMin($1) }
        return cells.map { $0 - mn }.sorted()
    }

    /// Cells rotated by `o` about cell centers, *before* normalization, plus the min corner.
    public func rotated(_ o: Orientation) -> (cells: [Int3], minCorner: Int3) {
        let rotated = cells.map { c -> Int3 in
            // Work in doubled coordinates so cell centers stay integral.
            let r = o.apply(Int3(2 * c.x + 1, 2 * c.y + 1, 2 * c.z + 1))
            return Int3((r.x - 1) / 2, (r.y - 1) / 2, (r.z - 1) / 2)
        }
        let mn = rotated.reduce(rotated[0]) { $0.componentMin($1) }
        return (rotated, mn)
    }

    /// Size of the bounding box after rotating by `o`.
    public func extent(_ o: Orientation) -> Int3 {
        let r = rotated(o)
        let mx = r.cells.reduce(r.cells[0]) { $0.componentMax($1) }
        return mx - r.minCorner + Int3(1, 1, 1)
    }

    /// World cells occupied by this shape at the given placement.
    public func worldCells(_ p: Placement) -> [Int3] {
        let r = rotated(p.orientation)
        let offset = p.position - r.minCorner
        return r.cells.map { $0 + offset }
    }

    /// Translation that, combined with `p.orientation` applied to local cell centers
    /// `(c + 0.5)`, puts each cell center at its world cell center. Used by the renderer.
    public func renderTranslation(_ p: Placement) -> Int3 {
        p.position - rotated(p.orientation).minCorner
    }
}

extension Polycube: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self.init(try c.decode([Int3].self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(cells)
    }
}

/// Where a piece sits: its rotation and the min corner of its rotated bounding box.
public struct Placement: Hashable, Sendable, Codable {
    public var orientation: Orientation
    public var position: Int3

    public init(orientation: Orientation = .identity, position: Int3) {
        self.orientation = orientation
        self.position = position
    }

    enum CodingKeys: String, CodingKey {
        case orientation = "o"
        case position = "p"
    }
}

/// The playable volume: cells in [0, size.x) x [0, size.y) x [0, size.z).
/// The back wall is the plane z = 0, the left wall the plane x = 0, the floor y = 0.
public struct Board: Hashable, Sendable, Codable {
    public var size: Int3

    public init(size: Int3) {
        self.size = size
    }

    public func contains(_ c: Int3) -> Bool {
        c.x >= 0 && c.y >= 0 && c.z >= 0 && c.x < size.x && c.y < size.y && c.z < size.z
    }
}
