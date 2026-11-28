// Generates the bundled level pack deterministically.
// Usage: swift run -c release LevelGen <output levels.json>
import Foundation
import ShadowCore

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "levels.json"
var rng = SplitMix64(state: 0x5_4AD0_A7C4)
var levels: [Level] = []
var number = 1
for world in 1...4 {
    for index in 1...15 {
        guard let l = LevelGenerator.generate(world: world, index: index, number: number, rng: &rng) else {
            fatalError("Could not generate level \(world)-\(index)")
        }
        print("\(l.id)\t#\(l.number)\t\(l.name)\tpieces=\(l.shapes.count)\tpar=\(l.par)")
        levels.append(l)
        number += 1
    }
}
let enc = JSONEncoder()
enc.outputFormatting = [.sortedKeys]
try enc.encode(levels).write(to: URL(fileURLWithPath: out))
print("Wrote \(levels.count) levels to \(out)")
