import SwiftUI

/// A short burst of confetti from the top of the screen (about two seconds, then nothing).
/// Callers skip it when Reduce Motion is on.
struct ConfettiView: View {
    private struct Piece {
        let x: CGFloat        // start, as a fraction of the width
        let vx: CGFloat       // points per second
        let vy: CGFloat
        let spin: Double      // degrees per second
        let size: CGSize
        let color: Color
        let delay: Double
    }

    @State private var pieces: [Piece] = (0..<70).map { _ in
        let colors: [Color] = [Theme.accent] + Theme.pieceColors.map { Color(uiColor: $0) }
            + [Color(uiColor: Theme.targetMatched), .yellow]
        return Piece(x: .random(in: 0.25...0.75),
                     vx: .random(in: -170...170),
                     vy: .random(in: -520 ... -260),
                     spin: .random(in: -540...540),
                     size: CGSize(width: .random(in: 6...10), height: .random(in: 10...16)),
                     color: colors.randomElement()!,
                     delay: .random(in: 0...0.15))
    }
    @State private var start = Date()
    private let duration = 2.2
    private let gravity: CGFloat = 900

    var body: some View {
        TimelineView(.animation(paused: Date().timeIntervalSince(start) > duration)) { timeline in
            Canvas { ctx, size in
                let elapsed = timeline.date.timeIntervalSince(start)
                guard elapsed < duration else { return }
                for p in pieces {
                    let t = CGFloat(max(0, elapsed - p.delay))
                    let x = p.x * size.width + p.vx * t
                    let y = size.height * 0.18 + p.vy * t + 0.5 * gravity * t * t
                    let fade = min(1, max(0, (duration - elapsed) / 0.6))
                    var piece = ctx
                    piece.opacity = fade
                    piece.translateBy(x: x, y: y)
                    piece.rotate(by: .degrees(p.spin * Double(t)))
                    let rect = CGRect(x: -p.size.width / 2, y: -p.size.height / 2, width: p.size.width, height: p.size.height)
                    piece.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(p.color))
                }
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
