import ShadowCore
import SwiftUI

/// Step-by-step help, worked out from the player's current position:
/// 1. which piece (or the sun) to work on, 2. the exact next move shown as a ghost, 3. the full solution.
enum HintText {
    static func general(_ move: Move, pieceCount: Int, remaining: Int) -> String {
        let away = remaining == 1 ? "You're one move away." : "You're \(remaining) moves from a solution."
        switch move {
        case let .translate(piece, _):
            return "Start by sliding \(name(piece, pieceCount)). \(away)"
        case let .rotate(piece, _, _):
            return "Start by turning \(name(piece, pieceCount)). \(away)"
        case .cycleLight:
            return "Start with the sun: try a different angle. \(away)"
        }
    }

    static func exact(_ move: Move, pieceCount: Int) -> String {
        switch move {
        case let .translate(piece, by):
            return "Slide \(name(piece, pieceCount)) \(direction(by)). The see-through piece shows where it goes."
        case let .rotate(piece, axis, positive):
            let verb = switch (axis, positive) {
            case (.x, true): "Tip \(name(piece, pieceCount)) backward"
            case (.x, false): "Tip \(name(piece, pieceCount)) forward"
            case (.y, true): "Spin \(name(piece, pieceCount)) left"
            case (.y, false): "Spin \(name(piece, pieceCount)) right"
            case (.z, true): "Roll \(name(piece, pieceCount)) left"
            case (.z, false): "Roll \(name(piece, pieceCount)) right"
            }
            return "\(verb). The see-through piece shows the result."
        case .cycleLight:
            return "Tap the sun button to change the light's angle."
        }
    }

    private static func name(_ piece: Int, _ count: Int) -> String {
        count == 1 ? "the piece" : "the \(Theme.pieceNames[piece % Theme.pieceNames.count]) piece"
    }

    private static func direction(_ d: Int3) -> String {
        if d.x < 0 { return "left" }
        if d.x > 0 { return "right" }
        if d.y > 0 { return "up" }
        if d.y < 0 { return "down" }
        return d.z < 0 ? "toward the back wall" : "toward you"
    }
}

/// The hint card under the status bar.
struct HintCard: View {
    enum Content {
        case loading
        case unavailable
        case hint(step: Int, text: String)
    }

    let content: Content
    let nextHint: () -> Void
    let watchSolution: () -> Void
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "lightbulb.fill").foregroundStyle(Theme.accent)
                Group {
                    switch content {
                    case .loading: Text("Thinking…")
                    case .unavailable: Text("No hint is available from here. Try Undo or Restart.")
                    case let .hint(_, text): Text(text)
                    }
                }
                .font(.system(.subheadline, design: .rounded))
                .foregroundStyle(Theme.ink)
                .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(action: close) { Image(systemName: "xmark").font(.caption.bold()) }
                    .foregroundStyle(Theme.ink.opacity(0.5))
                    .accessibilityLabel("Close hint")
            }
            if case let .hint(step, _) = content {
                HStack {
                    Text("Hint \(step) of 3")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Theme.ink.opacity(0.55))
                    Spacer()
                    Button(step == 1 ? "Show Next Move" : "Watch Solution",
                           action: step == 1 ? nextHint : watchSolution)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Theme.accent, in: .capsule)
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}
