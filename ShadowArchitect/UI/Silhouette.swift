import ShadowCore
import SwiftUI

/// A level's target shadow drawn as a small grid of squares (one per cell), for level tiles.
struct SilhouetteView: View {
    /// Rows top to bottom; true = part of the shadow.
    let cells: [[Bool]]
    var color: Color = Theme.ink.opacity(0.75)

    var body: some View {
        Canvas { ctx, size in
            let rows = cells.count, cols = cells.map(\.count).max() ?? 0
            guard rows > 0, cols > 0 else { return }
            let side = min(size.width / CGFloat(cols), size.height / CGFloat(rows))
            let ox = (size.width - side * CGFloat(cols)) / 2
            let oy = (size.height - side * CGFloat(rows)) / 2
            let gap = max(0.6, side * 0.08)
            for (r, row) in cells.enumerated() {
                for (c, filled) in row.enumerated() where filled {
                    let rect = CGRect(x: ox + CGFloat(c) * side + gap / 2, y: oy + CGFloat(r) * side + gap / 2,
                                      width: side - gap, height: side - gap)
                    ctx.fill(Path(roundedRect: rect, cornerRadius: side * 0.18), with: .color(color))
                }
            }
        }
        .aspectRatio(CGFloat(cells.map(\.count).max() ?? 1) / CGFloat(max(cells.count, 1)), contentMode: .fit)
        .accessibilityHidden(true)
    }
}

/// Target silhouettes per level, worked out once (projecting the solution is cheap but not free).
@MainActor
enum SilhouetteCache {
    private static var store: [String: [[[Bool]]]] = [:]

    /// One grid per wall (Twin Suns levels have two).
    static func silhouettes(for level: Level) -> [[[Bool]]] {
        if let cached = store[level.id] { return cached }
        let grids = zip(level.targetMasks(), level.lights).map { mask, light in
            mask.cellRows(filled: "#", empty: ".", mirrored: light.wall == .left)
                .map { $0.map { $0 == "#" } }
        }
        store[level.id] = grids
        return grids
    }
}
