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

    /// Bright orange for icons, rings, glows and outlines (not for text: too light on cream).
    static let accent = Color(red: 0.96, green: 0.55, blue: 0.26)
    /// Deep orange behind white text (buttons, badges): 5.4 : 1 contrast.
    static let accentFill = Color(uiColor: rgb(0.70, 0.29, 0.09))
    /// Orange for text and tinted text buttons: deep on cream (4.9 : 1), bright at night (7.2 : 1).
    static let accentText = Color(uiColor: dynamic(rgb(0.70, 0.29, 0.09), rgb(0.96, 0.55, 0.26)))
    static let inkUI = dynamic(rgb(0.16, 0.15, 0.22), rgb(0.93, 0.91, 0.96))
    static let paperUI = dynamic(rgb(0.98, 0.95, 0.90), rgb(0.11, 0.10, 0.14))
    static let ink = Color(uiColor: inkUI)
    /// Captions and secondary labels (at least 5.2 : 1 in both modes).
    static let secondaryText = Color(uiColor: inkUI).opacity(0.7)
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
    /// Four clearly different hues so worlds are easy to tell apart:
    /// Dawn gold (41°), Noon sky blue (208°), Dusk magenta-coral (331°), Twin Suns mint (146°).
    static func sky(world: Int) -> (UIColor, UIColor) {
        switch world {
        case 1: return (dynamic(rgb(1.00, 0.86, 0.55), rgb(0.42, 0.31, 0.12)), dynamic(rgb(0.99, 0.96, 0.88), rgb(0.13, 0.11, 0.10)))
        case 2: return (dynamic(rgb(0.72, 0.87, 1.00), rgb(0.14, 0.27, 0.42)), dynamic(rgb(0.95, 0.98, 1.00), rgb(0.10, 0.12, 0.17)))
        case 3: return (dynamic(rgb(0.99, 0.70, 0.84), rgb(0.40, 0.16, 0.30)), dynamic(rgb(0.99, 0.93, 0.95), rgb(0.14, 0.10, 0.14)))
        default: return (dynamic(rgb(0.70, 0.93, 0.80), rgb(0.13, 0.34, 0.25)), dynamic(rgb(0.94, 0.99, 0.96), rgb(0.09, 0.13, 0.12)))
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

    /// The display font (Righteous, SIL Open Font License) for titles and world names.
    /// It has a single weight, so don't add .bold (that would fake it). Scales with Dynamic Type.
    static func display(_ size: CGFloat, relativeTo style: Font.TextStyle) -> Font {
        .custom("Righteous-Regular", size: size, relativeTo: style)
    }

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
            .background(Theme.accentFill, in: .capsule)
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
