import ShadowCore
import SwiftUI

/// Step-by-step help, worked out from the player's current position:
/// 1. which piece (or the sun) to work on, 2. the exact next move shown as a ghost, 3. the full solution.
enum HintText {
    static func general(_ move: Move, pieceCount: Int, remaining: Int) -> String {
        let away = remaining == 1
            ? String(localized: "You're one move away.")
            : String(localized: "You're \(remaining) moves from a solution.")
        let start: String = switch move {
        case let .translate(piece, _):
            String(localized: "Start by sliding \(name(piece, pieceCount)).")
        case let .rotate(piece, _, _):
            String(localized: "Start by turning \(name(piece, pieceCount)).")
        case .cycleLight:
            String(localized: "Start with the sun: try a different angle.")
        }
        return start + " " + away
    }

    static func exact(_ move: Move, pieceCount: Int) -> String {
        switch move {
        case let .translate(piece, by):
            let p = name(piece, pieceCount)
            let action: String
            if by.x < 0 { action = String(localized: "Slide \(p) left.") }
            else if by.x > 0 { action = String(localized: "Slide \(p) right.") }
            else if by.y > 0 { action = String(localized: "Slide \(p) up.") }
            else if by.y < 0 { action = String(localized: "Slide \(p) down.") }
            else if by.z < 0 { action = String(localized: "Slide \(p) toward the back wall.") }
            else { action = String(localized: "Slide \(p) toward you.") }
            return action + " " + String(localized: "The see-through piece shows where it goes.")
        case let .rotate(piece, axis, positive):
            let p = name(piece, pieceCount)
            let action: String = switch (axis, positive) {
            case (.x, true): String(localized: "Tip \(p) backward.")
            case (.x, false): String(localized: "Tip \(p) forward.")
            case (.y, true): String(localized: "Spin \(p) left.")
            case (.y, false): String(localized: "Spin \(p) right.")
            case (.z, true): String(localized: "Roll \(p) left.")
            case (.z, false): String(localized: "Roll \(p) right.")
            }
            return action + " " + String(localized: "The see-through piece shows the result.")
        case .cycleLight:
            return String(localized: "Tap the sun button to change the light's angle.")
        }
    }

    /// "the piece", or "the blue piece" when there are several (whole phrases, for translation).
    private static func name(_ piece: Int, _ count: Int) -> String {
        if count == 1 { return String(localized: "the piece") }
        switch piece % 3 {
        case 0: return String(localized: "the blue piece")
        case 1: return String(localized: "the orange piece")
        default: return String(localized: "the purple piece")
        }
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
                    .foregroundStyle(Theme.secondaryText)
                    .accessibilityLabel("Close hint")
            }
            if case let .hint(step, _) = content {
                HStack {
                    Text("Hint \(step) of 3")
                        .font(.system(.caption, design: .rounded))
                        .foregroundStyle(Theme.secondaryText)
                    Spacer()
                    Button(step == 1 ? String(localized: "Show Next Move") : String(localized: "Watch Solution"),
                           action: step == 1 ? nextHint : watchSolution)
                        .font(.system(.subheadline, design: .rounded, weight: .semibold))
                        .padding(.horizontal, 14)
                        .padding(.vertical, 6)
                        .background(Theme.accentFill, in: .capsule)
                        .foregroundStyle(.white)
                }
            }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 14))
        .accessibilityElement(children: .contain)
    }
}
