import Foundation

/// Integer 3D grid coordinate. Encoded in JSON as `[x, y, z]`.
public struct Int3: Hashable, Sendable, Comparable {
    public var x: Int
    public var y: Int
    public var z: Int

    public init(_ x: Int, _ y: Int, _ z: Int) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Int3(0, 0, 0)

    public static func + (a: Int3, b: Int3) -> Int3 { Int3(a.x + b.x, a.y + b.y, a.z + b.z) }
    public static func - (a: Int3, b: Int3) -> Int3 { Int3(a.x - b.x, a.y - b.y, a.z - b.z) }

    public func componentMin(_ o: Int3) -> Int3 { Int3(Swift.min(x, o.x), Swift.min(y, o.y), Swift.min(z, o.z)) }
    public func componentMax(_ o: Int3) -> Int3 { Int3(Swift.max(x, o.x), Swift.max(y, o.y), Swift.max(z, o.z)) }

    public static func < (a: Int3, b: Int3) -> Bool {
        (a.x, a.y, a.z) < (b.x, b.y, b.z)
    }
}

extension Int3: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        x = try c.decode(Int.self)
        y = try c.decode(Int.self)
        z = try c.decode(Int.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x)
        try c.encode(y)
        try c.encode(z)
    }
}

/// Floating point 3D vector. Encoded in JSON as `[x, y, z]`.
public struct Vec3: Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(_ x: Double, _ y: Double, _ z: Double) {
        self.x = x
        self.y = y
        self.z = z
    }
}

extension Vec3: Codable {
    public init(from decoder: Decoder) throws {
        var c = try decoder.unkeyedContainer()
        x = try c.decode(Double.self)
        y = try c.decode(Double.self)
        z = try c.decode(Double.self)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.unkeyedContainer()
        try c.encode(x)
        try c.encode(y)
        try c.encode(z)
    }
}

public enum Axis: String, Codable, Sendable, CaseIterable {
    case x, y, z
}

/// One of the 24 rotations of a cube, as an integer 3x3 matrix (row-major).
public struct Orientation: Hashable, Sendable {
    public let m: [Int]

    init(_ m: [Int]) {
        precondition(m.count == 9)
        self.m = m
    }

    public static let identity = Orientation([1, 0, 0, 0, 1, 0, 0, 0, 1])
    /// +90° about X: (x, y, z) -> (x, -z, y)
    public static let rotX = Orientation([1, 0, 0, 0, 0, -1, 0, 1, 0])
    /// +90° about Y: (x, y, z) -> (z, y, -x)
    public static let rotY = Orientation([0, 0, 1, 0, 1, 0, -1, 0, 0])
    /// +90° about Z: (x, y, z) -> (-y, x, z)
    public static let rotZ = Orientation([0, -1, 0, 1, 0, 0, 0, 0, 1])

    public static func quarterTurn(_ axis: Axis, positive: Bool) -> Orientation {
        let r: Orientation
        switch axis {
        case .x: r = .rotX
        case .y: r = .rotY
        case .z: r = .rotZ
        }
        return positive ? r : r.inverse
    }

    public func apply(_ v: Int3) -> Int3 {
        Int3(
            m[0] * v.x + m[1] * v.y + m[2] * v.z,
            m[3] * v.x + m[4] * v.y + m[5] * v.z,
            m[6] * v.x + m[7] * v.y + m[8] * v.z
        )
    }

    /// Rotation that applies `self` first, then `o` (i.e. `o * self`), both in world axes.
    public func then(_ o: Orientation) -> Orientation {
        var r = [Int](repeating: 0, count: 9)
        for i in 0..<3 {
            for j in 0..<3 {
                var s = 0
                for k in 0..<3 { s += o.m[i * 3 + k] * m[k * 3 + j] }
                r[i * 3 + j] = s
            }
        }
        return Orientation(r)
    }

    public var inverse: Orientation {
        Orientation([m[0], m[3], m[6], m[1], m[4], m[7], m[2], m[5], m[8]])
    }

    /// All 24 cube rotations in a fixed, deterministic order (index 0 = identity).
    public static let all: [Orientation] = {
        var result: [Orientation] = [.identity]
        var seen: Set<Orientation> = [.identity]
        var i = 0
        while i < result.count {
            for g in [Orientation.rotX, .rotY, .rotZ] {
                let n = result[i].then(g)
                if seen.insert(n).inserted { result.append(n) }
            }
            i += 1
        }
        return result
    }()

    private static let indexTable: [Orientation: Int] = {
        var t: [Orientation: Int] = [:]
        for (i, o) in all.enumerated() { t[o] = i }
        return t
    }()

    public var index: Int { Orientation.indexTable[self]! }

    public init?(index: Int) {
        guard Orientation.all.indices.contains(index) else { return nil }
        self = Orientation.all[index]
    }
}

extension Orientation: Codable {
    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        let i = try c.decode(Int.self)
        guard let o = Orientation(index: i) else {
            throw DecodingError.dataCorruptedError(in: c, debugDescription: "Invalid orientation index \(i)")
        }
        self = o
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(index)
    }
}
