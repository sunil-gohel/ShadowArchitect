import SwiftUI
import UIKit

/// App colors. Each has a light and a dark ("night") version and follows the system appearance.
enum Theme {
    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> UIColor {
        UIColor(red: r, green: g, blue: b, alpha: 1)
    }
    private static func dynamic(_ light: UIColor, _ dark: UIColor) -> UIColor {
        UIColor { $0.userInterfaceStyle == .dark ? dark : light }
    }

    static let accent = Color(red: 0.96, green: 0.55, blue: 0.26)
    static let inkUI = dynamic(rgb(0.16, 0.15, 0.22), rgb(0.93, 0.91, 0.96))
    static let paperUI = dynamic(rgb(0.98, 0.95, 0.90), rgb(0.11, 0.10, 0.14))
    static let ink = Color(uiColor: inkUI)
    static let paper = Color(uiColor: paperUI)
    /// Raised cards and buttons (white on paper; a lifted grey at night). Usually used with opacity.
    static let surface = Color(uiColor: dynamic(.white, rgb(0.22, 0.21, 0.28)))

    /// Light-mode ink and paper, for artwork that stays the same in both modes (the logo).
    static let fixedInk = Color(uiColor: rgb(0.16, 0.15, 0.22))
    static let fixedPaper = Color(uiColor: rgb(0.98, 0.95, 0.90))

    /// The live shadow on the wall (darker than the wall in both modes).
    static let shadowFill = dynamic(UIColor(red: 0.12, green: 0.10, blue: 0.18, alpha: 0.62),
                                    UIColor(red: 0.03, green: 0.02, blue: 0.07, alpha: 0.78))

    /// Per-world sky colors (top, bottom): pastel by day, deep at night.
    static func sky(world: Int) -> (UIColor, UIColor) {
        switch world {
        case 1: return (dynamic(rgb(1.00, 0.88, 0.78), rgb(0.38, 0.25, 0.22)), dynamic(rgb(0.99, 0.96, 0.91), rgb(0.13, 0.11, 0.14)))
        case 2: return (dynamic(rgb(0.78, 0.90, 1.00), rgb(0.18, 0.27, 0.40)), dynamic(rgb(0.96, 0.98, 1.00), rgb(0.10, 0.12, 0.17)))
        case 3: return (dynamic(rgb(0.98, 0.76, 0.80), rgb(0.38, 0.20, 0.29)), dynamic(rgb(0.98, 0.92, 0.88), rgb(0.14, 0.10, 0.14)))
        default: return (dynamic(rgb(0.82, 0.80, 0.98), rgb(0.27, 0.23, 0.44)), dynamic(rgb(0.95, 0.94, 1.00), rgb(0.11, 0.10, 0.18)))
        }
    }

    static func worldColor(_ world: Int) -> Color {
        Color(uiColor: sky(world: world).0)
    }

    /// Piece colors: distinguishable for common color-vision deficiencies (also differ in lightness).
    static let pieceColors: [UIColor] = [
        UIColor(red: 0.20, green: 0.47, blue: 0.85, alpha: 1), // blue
        UIColor(red: 0.95, green: 0.62, blue: 0.16, alpha: 1), // orange
        UIColor(red: 0.55, green: 0.30, blue: 0.70, alpha: 1), // purple
    ]

    /// Names matching `pieceColors`, for hints.
    static let pieceNames = ["blue", "orange", "purple"]

    static let wall = dynamic(rgb(0.97, 0.95, 0.91), rgb(0.33, 0.33, 0.41))
    static let floor = dynamic(rgb(0.88, 0.84, 0.78), rgb(0.21, 0.20, 0.26))
    /// Target outline (high contrast against both wall and shadow).
    static let target = dynamic(rgb(0.90, 0.25, 0.35), rgb(1.00, 0.45, 0.52))
    static let targetMatched = dynamic(rgb(0.18, 0.65, 0.45), rgb(0.33, 0.82, 0.60))
}

/// Centers its content vertically when it fits and scrolls when it doesn't (large text sizes).
struct CenteredScrollView<Content: View>: View {
    @ViewBuilder let content: Content

    var body: some View {
        GeometryReader { geo in
            ScrollView {
                content
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
            }
            .scrollBounceBehavior(.basedOnSize)
        }
    }
}

struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: 320)
            .background(Theme.accent, in: .capsule)
            .opacity(configuration.isPressed ? 0.8 : 1)
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.97 : 1)
    }
}

struct SecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .multilineTextAlignment(.center)
            .foregroundStyle(Theme.ink)
            .padding(.horizontal, 20)
            .padding(.vertical, 14)
            .frame(maxWidth: 320)
            .background(Theme.surface.opacity(0.8), in: .capsule)
            .overlay(Capsule().stroke(Theme.ink.opacity(0.12)))
            .opacity(configuration.isPressed ? 0.8 : 1)
    }
}

struct StarsView: View {
    let count: Int
    var size: CGFloat = 14
    /// Stars grow with Dynamic Type, up to 1.8x.
    @ScaledMetric(relativeTo: .body) private var scale: CGFloat = 1

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<3, id: \.self) { i in
                Image(systemName: i < count ? "star.fill" : "star")
                    .font(.system(size: size * min(scale, 1.8), weight: .semibold))
                    .foregroundStyle(i < count ? Theme.accent : Theme.ink.opacity(0.25))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) of 3 stars")
    }
}
