import SwiftUI
import UIKit

enum Theme {
    static let accent = Color(red: 0.96, green: 0.55, blue: 0.26)
    static let ink = Color(red: 0.16, green: 0.15, blue: 0.22)
    static let paper = Color(red: 0.98, green: 0.95, blue: 0.90)

    /// Per-world sky colors (top, bottom).
    static func sky(world: Int) -> (UIColor, UIColor) {
        switch world {
        case 1: return (UIColor(red: 1.00, green: 0.88, blue: 0.78, alpha: 1), UIColor(red: 0.99, green: 0.96, blue: 0.91, alpha: 1))
        case 2: return (UIColor(red: 0.78, green: 0.90, blue: 1.00, alpha: 1), UIColor(red: 0.96, green: 0.98, blue: 1.00, alpha: 1))
        case 3: return (UIColor(red: 0.98, green: 0.76, blue: 0.80, alpha: 1), UIColor(red: 0.98, green: 0.92, blue: 0.88, alpha: 1))
        default: return (UIColor(red: 0.82, green: 0.80, blue: 0.98, alpha: 1), UIColor(red: 0.95, green: 0.94, blue: 1.00, alpha: 1))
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

    static let wall = UIColor(red: 0.97, green: 0.95, blue: 0.91, alpha: 1)
    static let floor = UIColor(red: 0.88, green: 0.84, blue: 0.78, alpha: 1)
    /// Target outline (high contrast against both wall and shadow).
    static let target = UIColor(red: 0.90, green: 0.25, blue: 0.35, alpha: 1)
    static let targetMatched = UIColor(red: 0.18, green: 0.65, blue: 0.45, alpha: 1)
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
            .background(.white.opacity(0.8), in: .capsule)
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
