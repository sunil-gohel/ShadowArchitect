import Foundation

public struct Level: Hashable, Sendable, Codable, Identifiable {
    public var id: String
    /// 1-based world number.
    public var world: Int
    /// 1-based index within its world.
    public var index: Int
    /// 1-based position in the whole game.
    public var number: Int
    public var name: String
    public var board: Board
    public var shapes: [Polycube]
    public var lights: [LightSpec]
    public var start: [Placement]
    public var solution: [Placement]
    /// Move count for three stars.
    public var par: Int
    /// Optional tutorial hint shown on early levels.
    public var hint: String?

    public init(id: String, world: Int, index: Int, number: Int, name: String, board: Board,
                shapes: [Polycube], lights: [LightSpec], start: [Placement], solution: [Placement],
                par: Int, hint: String? = nil) {
        self.id = id
        self.world = world
        self.index = index
        self.number = number
        self.name = name
        self.board = board
        self.shapes = shapes
        self.lights = lights
        self.start = start
        self.solution = solution
        self.par = par
        self.hint = hint
    }

    /// Translation axes that can change at least one shadow. Sliding a piece along any
    /// other axis only moves it toward/away from walls whose light hits head-on.
    public var shadowAxes: Set<Axis> {
        var axes: Set<Axis> = []
        for l in lights {
            switch l.wall {
            case .back:
                axes.formUnion([.x, .y])
                if l.presets.contains(where: { $0.x != 0 || $0.y != 0 }) { axes.insert(.z) }
            case .left:
                axes.formUnion([.z, .y])
                if l.presets.contains(where: { $0.z != 0 || $0.y != 0 }) { axes.insert(.x) }
            }
        }
        return axes
    }

    /// The silhouette the player must match on each light's wall.
    public func targetMasks() -> [ShadowMask] {
        let cells = zip(shapes, solution).flatMap { $0.worldCells($1) }
        return lights.map { l in
            ShadowProjector.project(cells: cells, direction: l.presets[l.solution], wall: l.wall, board: board)
        }
    }
}

public struct WorldInfo: Hashable, Sendable, Identifiable {
    public let number: Int
    public let name: String
    public let subtitle: String
    public var id: Int { number }
}

public enum LevelCatalog {
    public static let worlds: [WorldInfo] = [
        WorldInfo(number: 1, name: "Dawn", subtitle: "One piece, one light"),
        WorldInfo(number: 2, name: "Noon", subtitle: "Pieces work together"),
        WorldInfo(number: 3, name: "Dusk", subtitle: "Turn the sun"),
        WorldInfo(number: 4, name: "Twin Suns", subtitle: "Two walls, two shadows"),
    ]

    public enum LoadError: Error {
        case missingResource
    }

    public static func loadBundled() throws -> [Level] {
        guard let url = Bundle.module.url(forResource: "levels", withExtension: "json") else {
            throw LoadError.missingResource
        }
        return try decode(Data(contentsOf: url))
    }

    public static func decode(_ data: Data) throws -> [Level] {
        try JSONDecoder().decode([Level].self, from: data).sorted { $0.number < $1.number }
    }
}
