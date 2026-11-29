import ShadowCore
import SwiftUI

// The game screen's control panel: piece and sun buttons, Undo, the move pad and the rotate pad.

// MARK: - Controls

struct ControlPanel: View {
    let game: GameModel
    @Environment(\.dynamicTypeSize) private var typeSize
    @ScaledMetric(relativeTo: .body) private var dotScaled: CGFloat = 26
    private var dot: CGFloat { min(dotScaled, 36) }
    @ScaledMetric(relativeTo: .body) private var padScaled: CGFloat = PadMetrics.base
    @State private var panelWidth: CGFloat = 0

    /// Width the move and rotate pads need side by side (3 buttons each, plus depth buttons).
    private var sideBySideWidth: CGFloat {
        let s = PadMetrics.clamp(padScaled)
        let move = 3 * s + 8 + (game.showsDepthControls ? s + 8 : 0)
        let rotate = 3 * s + 8
        return move + 12 + rotate
    }
    private var stacked: Bool { panelWidth > 0 && panelWidth < sideBySideWidth }

    var body: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                    if game.pieceCount > 1 {
                        ForEach(0..<game.pieceCount, id: \.self) { i in
                            Button { game.select(i) } label: {
                                Circle()
                                    .fill(Color(uiColor: Theme.pieceColors[i % Theme.pieceColors.count]))
                                    .frame(width: dot, height: dot)
                                    .overlay(Circle().stroke(.white, lineWidth: game.selected == i ? 3 : 0))
                                    .shadow(color: .black.opacity(game.selected == i ? 0.3 : 0), radius: 3)
                                    .frame(width: max(44, dot + 12), height: max(44, dot + 12))
                            }
                            .accessibilityLabel("Select piece \(i + 1)")
                            .accessibilityAddTraits(game.selected == i ? .isSelected : [])
                        }
                    }
                    Spacer(minLength: 0)
                    ForEach(Array(game.level.lights.enumerated()), id: \.offset) { k, light in
                        if light.isAdjustable {
                            Button { game.cycleLight(k) } label: {
                                Label("Sun \(sunLabel(game.state.lightPresets[k], of: light.presets.count))",
                                      systemImage: "sun.max.fill")
                                    .labelStyle(CompactLabelStyle(iconOnly: typeSize.isAccessibilitySize))
                                    .font(.system(.subheadline, design: .rounded, weight: .semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(Color.yellow.opacity(0.35), in: .capsule)
                            }
                            .foregroundStyle(Theme.ink)
                            .accessibilityLabel("Change light angle")
                        }
                    }
                    Button { game.undo() } label: {
                        Label("Undo", systemImage: "arrow.uturn.backward")
                            .labelStyle(CompactLabelStyle(iconOnly: typeSize.isAccessibilitySize))
                            .font(.system(.subheadline, design: .rounded, weight: .semibold))
                            .padding(.horizontal, 14)
                            .frame(minHeight: 44)
                            .background(Theme.surface.opacity(0.85), in: .capsule)
                    }
                    .foregroundStyle(Theme.ink)
                    .disabled(!game.state.canUndo)
                    .opacity(game.state.canUndo ? 1 : 0.45)
                    .buttonRepeatBehavior(.enabled)
                    .accessibilityLabel("Undo")
            }

            // Side by side when there's room; stacked with large text or narrow screens.
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(alignment: .center, spacing: 12))
            layout {
                MovePad(game: game).tutorialAnchor(.movePad)
                if !stacked { Spacer(minLength: 0) }
                RotatePad(game: game).tutorialAnchor(.rotatePad)
            }
            .frame(maxWidth: .infinity)
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { panelWidth = $0 }
        }
        .padding(12)
        .background(.ultraThinMaterial, in: .rect(cornerRadius: 22))
        .disabled(game.solved)
    }

    private func sunLabel(_ preset: Int, of count: Int) -> String {
        // Presets run left -> center -> right.
        count == 3 ? ["◀︎", "●", "▶︎"][preset] : "\(preset + 1)"
    }
}

struct PadButton: View {
    let symbol: String
    let label: LocalizedStringKey
    var text: LocalizedStringKey?
    var axis: ShadowCore.Axis?
    var hint: LocalizedStringKey?
    let action: () -> Void
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }

    var body: some View {
        Button(action: action) {
            Group {
                if let text {
                    Text(text)
                        .font(.system(.caption, design: .rounded, weight: .bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .padding(.horizontal, 2)
                } else if let axis {
                    RotationGlyph(symbol: symbol, axis: axis, size: size)
                } else {
                    Image(systemName: symbol).font(.system(size: size * 0.39, weight: .semibold))
                }
            }
            .frame(width: size, height: size)
            .background(Theme.surface.opacity(0.85), in: .rect(cornerRadius: 12))
            .foregroundStyle(Theme.ink)
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(label)
        .accessibilityHint(hint ?? "")
    }
}

/// Pad button size: grows with Dynamic Type, capped so both pads still fit on a phone.
enum PadMetrics {
    static let base: CGFloat = 46
    static func clamp(_ scaled: CGFloat) -> CGFloat { min(max(scaled, base), 62) }
}

/// Text and icon normally; icon only when space is tight (VoiceOver still reads the title).
struct CompactLabelStyle: LabelStyle {
    let iconOnly: Bool

    func makeBody(configuration: Configuration) -> some View {
        if iconOnly {
            configuration.icon
        } else {
            HStack(spacing: 6) {
                configuration.icon
                configuration.title
            }
        }
    }
}

/// A rotation arrow drawn around its axis, as seen from the front:
/// Tip turns around a left–right axis, Spin around a vertical axis, Roll around the axis pointing at you.
struct RotationGlyph: View {
    let symbol: String
    let axis: ShadowCore.Axis
    var size: CGFloat = PadMetrics.base

    var body: some View {
        let glyph = size * 0.65
        ZStack {
            switch axis {
            case .x:
                Capsule().fill(Theme.accent).frame(width: glyph, height: 2.5)
            case .y:
                Capsule().fill(Theme.accent).frame(width: 2.5, height: glyph)
            case .z:
                Circle().fill(Theme.accent).frame(width: 6, height: 6)
            }
            Image(systemName: symbol)
                .font(.system(size: size * 0.43, weight: .semibold))
                .scaleEffect(x: axis == .x ? 0.5 : 1, y: axis == .y ? 0.5 : 1)
        }
        .frame(width: glyph, height: glyph)
    }
}

struct MovePad: View {
    let game: GameModel
    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }

    var body: some View {
        HStack(spacing: 8) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    Color.clear.frame(width: size, height: size)
                    PadButton(symbol: "arrow.up", label: "Move up") { game.translate(0, 1, 0) }
                    Color.clear.frame(width: size, height: size)
                }
                GridRow {
                    PadButton(symbol: "arrow.left", label: "Move left") { game.translate(-1, 0, 0) }
                    PadButton(symbol: "arrow.down", label: "Move down") { game.translate(0, -1, 0) }
                    PadButton(symbol: "arrow.right", label: "Move right") { game.translate(1, 0, 0) }
                }
            }
            if game.showsDepthControls {
                VStack(spacing: 4) {
                    PadButton(symbol: "arrow.up.left", label: "Move toward the back wall", text: "Back") { game.translate(0, 0, -1) }
                    PadButton(symbol: "arrow.down.right", label: "Move toward you", text: "Front") { game.translate(0, 0, 1) }
                }
            }
        }
    }
}

struct RotatePad: View {
    let game: GameModel
    @AppStorage("tips.rotatePreviewUsed") private var previewUsed = false

    var body: some View {
        // Tip = around the left-right axis, Spin = around the vertical axis, Roll = around the axis facing the wall.
        VStack(spacing: 4) {
            Grid(horizontalSpacing: 4, verticalSpacing: 4) {
                GridRow {
                    ForEach(Array([LocalizedStringKey("Tip"), LocalizedStringKey("Spin"), LocalizedStringKey("Roll")].enumerated()), id: \.offset) { _, name in
                        Text(name)
                            .font(.system(.caption2, design: .rounded, weight: .semibold))
                            .foregroundStyle(Theme.secondaryText)
                            .lineLimit(1)
                            .minimumScaleFactor(0.6)
                    }
                }
                GridRow {
                    RotateButton(game: game, axis: .x, positive: true, label: "Tip backward", hint: Self.tipHint) { previewUsed = true }
                    RotateButton(game: game, axis: .y, positive: true, label: "Spin left", hint: Self.spinHint) { previewUsed = true }
                    RotateButton(game: game, axis: .z, positive: true, label: "Roll left", hint: Self.rollHint) { previewUsed = true }
                }
                GridRow {
                    RotateButton(game: game, axis: .x, positive: false, label: "Tip forward", hint: Self.tipHint) { previewUsed = true }
                    RotateButton(game: game, axis: .y, positive: false, label: "Spin right", hint: Self.spinHint) { previewUsed = true }
                    RotateButton(game: game, axis: .z, positive: false, label: "Roll right", hint: Self.rollHint) { previewUsed = true }
                }
            }
            if !previewUsed {
                Text("Hold to preview")
                    .font(.system(.caption2, design: .rounded, weight: .semibold))
                    .foregroundStyle(Theme.accentText)
                    .accessibilityHidden(true)
            }
        }
    }

    private static var tipHint: LocalizedStringKey { "Turns the piece around its left-right axis" }
    private static var spinHint: LocalizedStringKey { "Turns the piece around its vertical axis" }
    private static var rollHint: LocalizedStringKey { "Turns the piece around the axis facing the wall" }
}

/// Tap to rotate right away. Press and hold to preview the result as a ghost piece and shadow:
/// release to apply, or slide off the button to cancel.
struct RotateButton: View {
    let game: GameModel
    let axis: ShadowCore.Axis
    let positive: Bool
    let label: LocalizedStringKey
    let hint: LocalizedStringKey
    let onPreviewed: () -> Void

    @State private var pressed = false
    @State private var inside = true
    @State private var held = false
    @State private var holdTask: Task<Void, Never>?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @ScaledMetric(relativeTo: .body) private var scaled: CGFloat = PadMetrics.base
    private var size: CGFloat { PadMetrics.clamp(scaled) }
    /// Finger can drift this far outside the button before the preview cancels.
    private static let slop: CGFloat = 20

    private var previewBlocked: Bool { held && inside && game.preview?.isBlocked == true }

    var body: some View {
        RotationGlyph(symbol: positive ? "arrow.counterclockwise" : "arrow.clockwise", axis: axis, size: size)
            .frame(width: size, height: size)
            .background(background, in: .rect(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(Theme.accent, lineWidth: held && inside ? 2 : 0))
            .foregroundStyle(Theme.ink)
            .scaleEffect(pressed && inside && !reduceMotion ? 0.93 : 1)
            .animation(.easeOut(duration: 0.12), value: pressed && inside)
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in changed(value.location) }
                    .onEnded { _ in ended() }
            )
            .accessibilityElement()
            .accessibilityLabel(label)
            .accessibilityHint(hint)
            .accessibilityAddTraits(.isButton)
            .accessibilityAction { game.rotate(axis, positive: positive) }
    }

    private var background: Color {
        if previewBlocked { return Color(uiColor: Theme.target).opacity(0.25) }
        return Theme.surface.opacity(pressed && inside ? 0.65 : 0.85)
    }

    private func changed(_ location: CGPoint) {
        let zone = CGRect(x: 0, y: 0, width: size, height: size).insetBy(dx: -Self.slop, dy: -Self.slop)
        let nowInside = zone.contains(location)
        if !pressed {
            pressed = true
            inside = true
            holdTask = Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(280))
                guard !Task.isCancelled, pressed, inside else { return }
                held = true
                game.beginPreview(axis, positive: positive)
                onPreviewed()
            }
            return
        }
        guard nowInside != inside else { return }
        inside = nowInside
        if !held { return }
        if nowInside {
            game.beginPreview(axis, positive: positive)
        } else {
            game.cancelPreview()
        }
    }

    private func ended() {
        holdTask?.cancel()
        holdTask = nil
        defer {
            pressed = false
            inside = true
            held = false
        }
        guard inside else {
            game.cancelPreview()
            return
        }
        if held {
            game.commitPreview()
        } else {
            game.rotate(axis, positive: positive)
        }
    }
}
