import ShadowCore
import SwiftUI

struct WinView: View {
    let level: Level
    let moves: Int
    let stars: Int
    let replay: () -> Void
    @Environment(AppModel.self) private var app

    var body: some View {
        let next = app.next(after: level)
        VStack(spacing: 16) {
            Text("Solved!")
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .foregroundStyle(Theme.ink)
            StarsView(count: stars, size: 34)
            Text("\(moves) moves · par \(level.par)")
                .font(.system(.body, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(Theme.ink.opacity(0.65))
            if stars < 3 {
                Text("Solve it in \(level.par) moves for three stars.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            VStack(spacing: 10) {
                if let next {
                    switch app.lockState(next) {
                    case .needsPurchase:
                        Button {
                            app.showStore = true
                        } label: {
                            Label("Unlock More Levels", systemImage: "lock.open.fill")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    default:
                        Button {
                            if !app.path.isEmpty { app.path.removeLast() }
                            app.open(next)
                        } label: {
                            Label("Next Level", systemImage: "arrow.right")
                        }
                        .buttonStyle(PrimaryButtonStyle())
                    }
                } else {
                    Text("You finished every level. Thanks for playing!")
                        .font(.headline)
                        .multilineTextAlignment(.center)
                }
                Button("Replay", action: replay)
                    .buttonStyle(SecondaryButtonStyle())
                Button("All Levels") {
                    app.path = [.levels]
                }
                .buttonStyle(SecondaryButtonStyle())
            }
            .padding(.top, 6)
        }
        .padding(24)
        .frame(maxWidth: 360)
        .background(Theme.paper, in: .rect(cornerRadius: 28))
        .shadow(color: .black.opacity(0.2), radius: 24, y: 10)
        .padding(24)
    }
}
