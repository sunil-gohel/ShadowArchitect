import SwiftUI

// A short guided tour shown the first time the player opens level 1-1:
// a dimmed screen with a spotlight on one control and a callout explaining it.

enum TutorialAnchor: Hashable {
    case target, movePad, rotatePad, match
}

struct TutorialAnchorKey: PreferenceKey {
    static var defaultValue: [TutorialAnchor: Anchor<CGRect>] { [:] }

    static func reduce(value: inout [TutorialAnchor: Anchor<CGRect>], nextValue: () -> [TutorialAnchor: Anchor<CGRect>]) {
        value.merge(nextValue()) { $1 }
    }
}

extension View {
    /// Marks this view as something the tutorial can point at.
    func tutorialAnchor(_ anchor: TutorialAnchor, isActive: Bool = true) -> some View {
        anchorPreference(key: TutorialAnchorKey.self, value: .bounds) { isActive ? [anchor: $0] : [:] }
    }
}

enum TutorialStep: Int, CaseIterable {
    case target, move, rotate, match

    static let levelID = "1-1"
    static let doneKey = "tutorial.done"

    var anchor: TutorialAnchor {
        switch self {
        case .target: .target
        case .move: .movePad
        case .rotate: .rotatePad
        case .match: .match
        }
    }

    var title: String {
        switch self {
        case .target: String(localized: "Your goal")
        case .move: String(localized: "Slide the piece")
        case .rotate: String(localized: "Turn the piece")
        case .match: String(localized: "Match the shadow")
        }
    }

    var message: String {
        switch self {
        case .target: String(localized: "The outline is the shadow you need to make. The dark fill is the shadow your piece casts now.")
        case .move: String(localized: "Use these arrows to move the piece, or drag the piece itself. Try it now.")
        case .rotate: String(localized: "These turn the piece. Hold one to preview the result before you let go. You can also twist two fingers on the screen to roll it. Try one now.")
        case .match: String(localized: "This ring shows how well your shadow matches. Reach 100% to solve the level, in par moves or fewer for three stars.")
        }
    }

    /// Steps that wait for the player to try the control (they can still tap Next).
    var waitsForAction: Bool { self == .move || self == .rotate }

    var next: TutorialStep? { TutorialStep(rawValue: rawValue + 1) }
}

struct TutorialOverlay: View {
    let step: TutorialStep
    let anchors: [TutorialAnchor: Anchor<CGRect>]
    let next: () -> Void
    let skip: () -> Void

    var body: some View {
        GeometryReader { geo in
            if let anchor = anchors[step.anchor] {
                let spot = geo[anchor].insetBy(dx: -8, dy: -8)
                let above = spot.midY > geo.size.height / 2
                ZStack(alignment: above ? .bottom : .top) {
                    // Dim everything except the spotlight; touches pass through so the control can be used.
                    Path { p in
                        p.addRect(CGRect(origin: .zero, size: geo.size).insetBy(dx: -200, dy: -200))
                        p.addRoundedRect(in: spot, cornerSize: CGSize(width: 16, height: 16))
                    }
                    .fill(Color.black.opacity(0.45), style: FillStyle(eoFill: true))
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)

                    RoundedRectangle(cornerRadius: 16)
                        .stroke(Theme.accent, lineWidth: 3)
                        .frame(width: spot.width, height: spot.height)
                        .position(x: spot.midX, y: spot.midY)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)

                    callout
                        .padding(.horizontal, 16)
                        .padding(above ? .bottom : .top, above ? geo.size.height - spot.minY + 12 : spot.maxY + 12)
                }
                .frame(width: geo.size.width, height: geo.size.height)
            }
        }
    }

    private var callout: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(step.title)
                    .font(.system(.headline, design: .rounded))
                Spacer()
                Text("\(step.rawValue + 1) of \(TutorialStep.allCases.count)")
                    .font(.system(.caption, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(Theme.secondaryText)
            }
            Text(step.message)
                .font(.system(.subheadline, design: .rounded))
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Skip Tutorial", action: skip)
                    .foregroundStyle(Theme.secondaryText)
                Spacer()
                Button(step.next == nil ? String(localized: "Got It") : String(localized: "Next"), action: next)
                    .fontWeight(.semibold)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
                    .background(Theme.accentFill, in: .capsule)
                    .foregroundStyle(.white)
            }
            .font(.system(.subheadline, design: .rounded))
            .padding(.top, 2)
        }
        .foregroundStyle(Theme.ink)
        .padding(16)
        .frame(maxWidth: 360)
        .background(Theme.paper, in: .rect(cornerRadius: 18))
        .shadow(color: .black.opacity(0.2), radius: 16, y: 6)
        .accessibilityElement(children: .contain)
    }
}
