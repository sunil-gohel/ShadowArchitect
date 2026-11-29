import ShadowCore
import SwiftUI

/// What the open level can do, published by GameView so the Puzzle menu and keyboard shortcuts
/// (hardware keyboard on iPad, menu bar on iPadOS 26 / Mac) can drive it.
struct GameActions {
    var canPlay: Bool
    var canUndo: Bool
    var hasDepth: Bool
    var hasSun: Bool
    var pieceCount: Int
    var move: (Int, Int, Int) -> Void
    var rotate: (ShadowCore.Axis, Bool) -> Void
    var cycleSun: () -> Void
    var selectPiece: (Int) -> Void
    var nextPiece: () -> Void
    var undo: () -> Void
    var restart: () -> Void
    var hint: () -> Void
}

struct GameActionsKey: FocusedValueKey {
    typealias Value = GameActions
}

extension FocusedValues {
    var gameActions: GameActions? {
        get { self[GameActionsKey.self] }
        set { self[GameActionsKey.self] = newValue }
    }
}

struct PuzzleCommands: Commands {
    @FocusedValue(\.gameActions) private var game

    var body: some Commands {
        // ⌘Z undoes a puzzle move instead of the (unused) text undo.
        CommandGroup(replacing: .undoRedo) {
            Button("Undo Move") { game?.undo() }
                .keyboardShortcut("z", modifiers: .command)
                .disabled(!(game?.canUndo ?? false))
        }

        CommandMenu("Puzzle") {
            let playable = game?.canPlay ?? false
            Section {
                Button("Move Left") { game?.move(-1, 0, 0) }.keyboardShortcut(.leftArrow, modifiers: [])
                Button("Move Right") { game?.move(1, 0, 0) }.keyboardShortcut(.rightArrow, modifiers: [])
                Button("Move Up") { game?.move(0, 1, 0) }.keyboardShortcut(.upArrow, modifiers: [])
                Button("Move Down") { game?.move(0, -1, 0) }.keyboardShortcut(.downArrow, modifiers: [])
                Button("Move Toward the Wall") { game?.move(0, 0, -1) }
                    .keyboardShortcut(.upArrow, modifiers: .shift)
                    .disabled(!(game?.hasDepth ?? false))
                Button("Move Toward You") { game?.move(0, 0, 1) }
                    .keyboardShortcut(.downArrow, modifiers: .shift)
                    .disabled(!(game?.hasDepth ?? false))
            }
            .disabled(!playable)

            Section {
                Button("Tip Backward") { game?.rotate(.x, true) }.keyboardShortcut("t", modifiers: [])
                Button("Tip Forward") { game?.rotate(.x, false) }.keyboardShortcut("t", modifiers: .shift)
                Button("Spin Left") { game?.rotate(.y, true) }.keyboardShortcut("s", modifiers: [])
                Button("Spin Right") { game?.rotate(.y, false) }.keyboardShortcut("s", modifiers: .shift)
                Button("Roll Left") { game?.rotate(.z, true) }.keyboardShortcut("r", modifiers: [])
                Button("Roll Right") { game?.rotate(.z, false) }.keyboardShortcut("r", modifiers: .shift)
            }
            .disabled(!playable)

            Section {
                Button("Change Sun Angle") { game?.cycleSun() }
                    .keyboardShortcut("l", modifiers: [])
                    .disabled(!playable || !(game?.hasSun ?? false))
                Button("Next Piece") { game?.nextPiece() }
                    .keyboardShortcut(.tab, modifiers: [])
                    .disabled(!playable || (game?.pieceCount ?? 0) < 2)
                ForEach(0..<3, id: \.self) { i in
                    Button("Select Piece \(i + 1)") { game?.selectPiece(i) }
                        .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")), modifiers: [])
                        .disabled(!playable || i >= (game?.pieceCount ?? 0))
                }
            }

            Section {
                Button("Hint") { game?.hint() }
                    .keyboardShortcut("h", modifiers: [])
                    .disabled(!playable)
                Button("Restart Level") { game?.restart() }
                    .keyboardShortcut("r", modifiers: .command)
                    .disabled(game == nil)
            }
        }
    }
}
