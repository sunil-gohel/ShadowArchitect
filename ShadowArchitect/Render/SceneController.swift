import RealityKit
import ShadowCore
import SwiftUI
import UIKit

/// Owns the RealityKit view for one level: floor, walls, pieces, lights and an orbit camera.
///
/// Wall shadows are drawn from the exact masks the game scores (not the GPU shadow map),
/// so what the player sees always matches whether the puzzle counts as solved.
@MainActor
final class SceneController: NSObject {
    let arView: ARView
    private let level: Level
    private let root = AnchorEntity(world: .zero)
    private let camera = PerspectiveCamera()
    private var pieces: [Entity] = []
    /// See-through copies of each piece, shown at the previewed rotation.
    private var ghosts: [Entity] = []
    private var cubeMaterials: [(selected: any RealityKit.Material, idle: any RealityKit.Material)] = []
    /// Colored squares on the floor under the selected piece (shows which piece and where it is in depth).
    private let footprint = Entity()
    private let footprintMesh = MeshResource.generatePlane(width: 0.86, depth: 0.86, cornerRadius: 0.12)
    private var overlays: [ModelEntity] = []
    // Kept so their colors can follow light/dark mode.
    private var floorEntity: ModelEntity?
    private var padEntity: ModelEntity?
    private var backWall: ModelEntity?
    private var leftWall: ModelEntity?
    private weak var lastModel: GameModel?

    /// For each adjustable light: a sun and a few light rays showing where the light comes from.
    private var sunRigs: [Int: (sun: ModelEntity, rays: [ModelEntity])] = [:]
    private var lastPresets: [Int] = []
    private var keyLight = DirectionalLight()

    private var lastRevision = -1
    private var lastBlocked = 0
    private var lastSelected = -1
    private var lastPreview = 0

    // Orbit camera state (radians).
    private var yaw: Float
    private var pitch: Float = 0.42
    private var zoom: Float = 1
    private let defaultYaw: Float
    private static let defaultPitch: Float = 0.42
    private var lastCameraReset = 0
    private var panStart: (yaw: Float, pitch: Float)?
    private var pinchStart: Float = 1
    private let yawRange: ClosedRange<Float>

    var onSelectPiece: ((Int) -> Void)?
    /// Called with a one-cell step when the player drags a piece.
    var onDragStep: ((Int3) -> Void)?
    /// Called when a two-finger twist should roll the selected piece (true = counterclockwise, "Roll left").
    var onTwistRoll: ((Bool) -> Void)?
    /// Twist angle already turned into rolls during the current gesture.
    private var twistConsumed: CGFloat = 0

    // Drag-to-move state.
    private struct Drag {
        /// Screen-space vector of one cell along each allowed board axis.
        var axes: [(step: Int3, screen: CGVector)]
        /// Finger travel already turned into moves.
        var consumed: CGVector = .zero
    }
    private var drag: Drag?
    private var canDrag = true
    private var depthAllowed = false
    private var selectedPiece = 0
    /// Called with true when the camera leaves its default view, false when it returns.
    var onCameraMovedChange: ((Bool) -> Void)?

    private var hasLeftWall: Bool { level.lights.contains { $0.wall == .left } }
    private var size: SIMD3<Float> { SIMD3(Float(level.board.size.x), Float(level.board.size.y), Float(level.board.size.z)) }

    init(level: Level) {
        self.level = level
        let left = level.lights.contains { $0.wall == .left }
        yaw = left ? 0.72 : 0.35
        defaultYaw = yaw
        yawRange = left ? 0.15...1.35 : -0.75...0.95
        arView = SceneARView(frame: .zero, cameraMode: .nonAR, automaticallyConfigureSession: false)
        super.init()
        restoreCameraPose()
        (arView as? SceneARView)?.onLayout = { [weak self] in self?.updateCamera() }
        setUpView()
        buildScene()
        applyPalette()
        // The view only learns its real appearance once it's on screen, and the player can switch modes.
        arView.registerForTraitChanges([UITraitUserInterfaceStyle.self]) { [weak self] (_: ARView, _: UITraitCollection) in
            self?.applyPalette()
        }
        installGestures()
    }

    // MARK: - Setup

    private func setUpView() {
        arView.renderOptions.formUnion([.disableMotionBlur, .disableDepthOfField, .disableCameraGrain, .disableFaceMesh])
        arView.scene.addAnchor(root)
    }

    private func buildScene() {
        let s = size
        let wallHeight = s.y + 1.5
        let minX: Float = hasLeftWall ? 0 : -s.z - 1
        let maxX: Float = s.x + s.z + 1
        let floorDepth = s.z + 2.5

        // Floor.
        let floor = ModelEntity(mesh: .generatePlane(width: maxX - minX, depth: floorDepth),
                                materials: [SimpleMaterial(color: Theme.floor, roughness: 0.95, isMetallic: false)])
        floor.position = SIMD3((minX + maxX) / 2, 0, floorDepth / 2)
        root.addChild(floor)
        floorEntity = floor

        // Play-area tile so the player can see where pieces can go.
        let pad = ModelEntity(mesh: .generatePlane(width: s.x, depth: s.z, cornerRadius: 0.15),
                              materials: [SimpleMaterial(color: Theme.floor.darker(0.06), roughness: 0.9, isMetallic: false)])
        pad.position = SIMD3(s.x / 2, 0.005, s.z / 2)
        root.addChild(pad)
        padEntity = pad
        root.addChild(footprint)

        // Back wall (plane z = 0, facing +z).
        let back = ModelEntity(mesh: .generatePlane(width: maxX - minX, height: wallHeight),
                               materials: [SimpleMaterial(color: Theme.wall, roughness: 1, isMetallic: false)])
        back.position = SIMD3((minX + maxX) / 2, wallHeight / 2, 0)
        root.addChild(back)
        backWall = back

        // Left wall (plane x = 0, facing +x).
        if hasLeftWall {
            let left = ModelEntity(mesh: .generatePlane(width: floorDepth, height: wallHeight),
                                   materials: [SimpleMaterial(color: Theme.wall.darker(0.03), roughness: 1, isMetallic: false)])
            left.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
            left.position = SIMD3(0, wallHeight / 2, floorDepth / 2)
            root.addChild(left)
            leftWall = left
        }

        buildSunRigs()

        // Shadow + target overlays, one per light, in the exact sampled region of its wall.
        for light in level.lights {
            let mask = ShadowProjector.emptyMask(board: level.board, wall: light.wall)
            let w = Float(mask.sizeU), h = Float(mask.sizeV)
            let overlay = ModelEntity(mesh: .generatePlane(width: w, height: h))
            let cu = Float(mask.originU) + w / 2, cv = Float(mask.originV) + h / 2
            switch light.wall {
            case .back:
                overlay.position = SIMD3(cu, cv, 0.01)
            case .left:
                overlay.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
                overlay.position = SIMD3(0.01, cv, cu)
            }
            root.addChild(overlay)
            overlays.append(overlay)
        }

        // Pieces: one entity per piece; cubes placed at local cell centers.
        let cubeMesh = MeshResource.generateBox(size: 0.92, cornerRadius: 0.1)
        for (i, shape) in level.shapes.enumerated() {
            let color = Theme.pieceColors[i % Theme.pieceColors.count]
            // Selected: full color with a soft glow of its own color, so it stands out from the others.
            var selected = PhysicallyBasedMaterial()
            selected.baseColor = .init(tint: color)
            selected.roughness = 0.35
            selected.emissiveColor = .init(color: color)
            selected.emissiveIntensity = 0.35
            let idle = SimpleMaterial(color: color.desaturated(0.45), roughness: 0.6, isMetallic: false)
            cubeMaterials.append((selected, idle))
            let piece = Entity()
            piece.name = "piece-\(i)"
            for c in shape.cells {
                let cube = ModelEntity(mesh: cubeMesh, materials: [idle])
                cube.position = SIMD3(Float(c.x) + 0.5, Float(c.y) + 0.5, Float(c.z) + 0.5)
                cube.generateCollisionShapes(recursive: false)
                piece.addChild(cube)
            }
            root.addChild(piece)
            pieces.append(piece)

            // Ghost: no collision shapes, so taps still select the real piece.
            var ghostMaterial = PhysicallyBasedMaterial()
            ghostMaterial.baseColor = .init(tint: color)
            ghostMaterial.roughness = 0.4
            ghostMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.38))
            let ghost = Entity()
            for c in shape.cells {
                let cube = ModelEntity(mesh: cubeMesh, materials: [ghostMaterial])
                cube.position = SIMD3(Float(c.x) + 0.5, Float(c.y) + 0.5, Float(c.z) + 0.5)
                ghost.addChild(cube)
            }
            ghost.isEnabled = false
            root.addChild(ghost)
            ghosts.append(ghost)
        }

        // Lighting: a key light from the camera side and a soft fill so faces read clearly.
        keyLight.light.intensity = 2600
        keyLight.look(at: SIMD3(s.x / 2, 0, s.z / 2), from: SIMD3(s.x * 1.2, s.y * 2.5, s.z + 6), relativeTo: nil)
        root.addChild(keyLight)
        let fill = DirectionalLight()
        fill.light.intensity = 900
        fill.look(at: SIMD3(s.x / 2, 0, s.z / 2), from: SIMD3(-s.x, s.y * 1.5, s.z + 4), relativeTo: nil)
        root.addChild(fill)

        root.addChild(camera)
        updateCamera()
    }

    // MARK: - Sun and light rays

    private func buildSunRigs() {
        var rayMaterial = UnlitMaterial(color: UIColor(red: 1.0, green: 0.85, blue: 0.35, alpha: 1))
        rayMaterial.blending = .transparent(opacity: .init(floatLiteral: 0.32))
        let sunMaterial = UnlitMaterial(color: UIColor(red: 1.0, green: 0.80, blue: 0.22, alpha: 1))
        for (k, light) in level.lights.enumerated() where light.isAdjustable {
            let sun = ModelEntity(mesh: .generateSphere(radius: 0.38), materials: [sunMaterial])
            let rays = (0..<3).map { _ in
                ModelEntity(mesh: .generateBox(width: 0.07, height: 0.07, depth: 1), materials: [rayMaterial])
            }
            root.addChild(sun)
            rays.forEach { root.addChild($0) }
            sunRigs[k] = (sun, rays)
            layoutSunRig(k, preset: light.start, animated: false)
        }
    }

    /// Places light `k`'s sun up-stream of the board and stretches its rays from the sun to the wall.
    private func layoutSunRig(_ k: Int, preset: Int, animated: Bool) {
        guard let rig = sunRigs[k] else { return }
        let light = level.lights[k]
        let v = light.presets[preset]
        let d = simd_normalize(SIMD3(Float(v.x), Float(v.y), Float(v.z))) // direction the light travels
        let s = size

        // Ray start points spread across the top half of the board, on the side facing away from the wall.
        let starts: [SIMD3<Float>]
        switch light.wall {
        case .back:
            starts = [0.2, 0.5, 0.8].map { SIMD3(s.x * $0, s.y * 0.8, s.z + 1.6) }
        case .left:
            starts = [0.2, 0.5, 0.8].map { SIMD3(s.x + 1.6, s.y * 0.8, s.z * $0) }
        }
        func wallHit(_ p: SIMD3<Float>) -> SIMD3<Float> {
            let t: Float = light.wall == .back ? -p.z / d.z : -p.x / d.x
            return p + d * max(t, 0)
        }
        let align = simd_quatf(from: SIMD3(0, 0, 1), to: d)

        var targets: [(ModelEntity, Transform)] = []
        for (ray, start) in zip(rig.rays, starts) {
            let end = wallHit(start)
            let length = simd_length(end - start)
            targets.append((ray, Transform(scale: SIMD3(1, 1, length), rotation: align, translation: (start + end) / 2)))
        }
        let middle = starts[1]
        targets.append((rig.sun, Transform(scale: .one, rotation: simd_quatf(), translation: middle - d * 1.2)))

        for (entity, t) in targets {
            if animated && !UIAccessibility.isReduceMotionEnabled {
                entity.move(to: t, relativeTo: root, duration: 0.3, timingFunction: .easeInOut)
            } else {
                entity.transform = t
            }
        }
    }

    // MARK: - Appearance

    private var isDark: Bool { arView.traitCollection.userInterfaceStyle == .dark }

    /// Colors for the sky, floor and walls in the current appearance (day or night palette).
    private func applyPalette() {
        let traits = arView.traitCollection
        func c(_ color: UIColor) -> UIColor { color.resolvedColor(with: traits) }
        arView.environment.background = .color(c(Theme.sky(world: level.world).0))
        floorEntity?.model?.materials = [SimpleMaterial(color: c(Theme.floor), roughness: 0.95, isMetallic: false)]
        padEntity?.model?.materials = [SimpleMaterial(color: c(Theme.floor).darker(0.06), roughness: 0.9, isMetallic: false)]
        backWall?.model?.materials = [SimpleMaterial(color: c(Theme.wall), roughness: 1, isMetallic: false)]
        leftWall?.model?.materials = [SimpleMaterial(color: c(Theme.wall).darker(0.03), roughness: 1, isMetallic: false)]
        if let lastModel { updateOverlays(lastModel) }
    }

    // MARK: - Camera

    private func updateCamera() {
        let s = size
        let bounds = arView.bounds.size
        let aspect = bounds.height > 0 ? Float(bounds.width / bounds.height) : 0.6
        let vfov: Float = 38 * .pi / 180
        camera.camera.fieldOfViewInDegrees = 38
        let hfov = 2 * atan(tan(vfov / 2) * aspect)
        // Radius of the content we want framed: the board plus the shadow region on the walls.
        let span = hasLeftWall ? max(s.x, s.z) + 2.5 : s.x + s.z * 1.2
        let radius = max(span, s.y + 1) * 0.62
        let distance = radius / sin(min(hfov, vfov) / 2) * zoom
        let target = SIMD3<Float>(hasLeftWall ? s.x * 0.45 : s.x / 2, s.y * 0.42, hasLeftWall ? s.z * 0.45 : s.z * 0.3)
        let dir = SIMD3<Float>(sin(yaw) * cos(pitch), sin(pitch), cos(yaw) * cos(pitch))
        camera.look(at: target, from: target + dir * distance, relativeTo: nil)
    }

    /// The player's last view of each level, so reopening it doesn't reset the camera.
    private struct CameraPose: Codable {
        var yaw: Float
        var pitch: Float
        var zoom: Float
    }

    static let cameraKeyPrefix = "camera."
    private var cameraKey: String { Self.cameraKeyPrefix + level.id }

    private func restoreCameraPose() {
        guard let data = UserDefaults.standard.data(forKey: cameraKey),
              let pose = try? JSONDecoder().decode(CameraPose.self, from: data) else { return }
        yaw = min(max(pose.yaw, yawRange.lowerBound), yawRange.upperBound)
        pitch = min(max(pose.pitch, 0.12), 1.15)
        zoom = min(max(pose.zoom, 0.6), 1.5)
    }

    private var isDefaultView: Bool {
        abs(yaw - defaultYaw) < 0.01 && abs(pitch - Self.defaultPitch) < 0.01 && abs(zoom - 1) < 0.01
    }

    func reportCamera() {
        onCameraMovedChange?(!isDefaultView)
    }

    /// Back to the level's starting view, forgetting the saved one.
    func resetCamera() {
        yaw = defaultYaw
        pitch = Self.defaultPitch
        zoom = 1
        UserDefaults.standard.removeObject(forKey: cameraKey)
        if UIAccessibility.isReduceMotionEnabled {
            updateCamera()
        } else {
            let from = camera.transform
            updateCamera()
            let to = camera.transform
            camera.transform = from
            camera.move(to: to, relativeTo: camera.parent, duration: 0.35, timingFunction: .easeInOut)
        }
        reportCamera()
    }

    private func saveCameraPose() {
        reportCamera()
        guard !level.id.hasPrefix(LevelGenerator.dailyIDPrefix) else { return } // a new level every day
        guard let data = try? JSONEncoder().encode(CameraPose(yaw: yaw, pitch: pitch, zoom: zoom)) else { return }
        UserDefaults.standard.set(data, forKey: cameraKey)
    }

    private func installGestures() {
        arView.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap(_:))))
        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan(_:)))
        pan.maximumNumberOfTouches = 1
        arView.addGestureRecognizer(pan)
        let pinch = UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:)))
        let twist = UIRotationGestureRecognizer(target: self, action: #selector(handleTwist(_:)))
        // Pinch (zoom) and twist (roll) can happen in the same two-finger gesture.
        pinch.delegate = self
        twist.delegate = self
        arView.addGestureRecognizer(pinch)
        arView.addGestureRecognizer(twist)
    }

    @objc private func handleTap(_ g: UITapGestureRecognizer) {
        var e = arView.entity(at: g.location(in: arView))
        while let current = e {
            if current.name.hasPrefix("piece-"), let i = Int(current.name.dropFirst(6)) {
                onSelectPiece?(i)
                return
            }
            e = current.parent
        }
    }

    /// The piece under a screen point, if any.
    private func piece(at point: CGPoint) -> Int? {
        var e = arView.entity(at: point)
        while let current = e {
            if current.name.hasPrefix("piece-"), let i = Int(current.name.dropFirst(6)) { return i }
            e = current.parent
        }
        return nil
    }

    /// Starts dragging piece `i`: measures how far one cell along each board axis moves on screen.
    private func beginDrag(piece i: Int) {
        let center = pieces[i].visualBounds(relativeTo: nil).center
        guard let origin = arView.project(center) else { return }
        var steps = [Int3(1, 0, 0), Int3(0, 1, 0)]
        if depthAllowed { steps.append(Int3(0, 0, 1)) }
        let axes: [(step: Int3, screen: CGVector)] = steps.compactMap { step in
            let world = center + SIMD3(Float(step.x), Float(step.y), Float(step.z))
            guard let p = arView.project(world) else { return nil }
            let v = CGVector(dx: p.x - origin.x, dy: p.y - origin.y)
            // Axes that barely move on screen (pointing at the camera) can't be dragged reliably.
            return hypot(v.dx, v.dy) > 8 ? (step, v) : nil
        }
        drag = Drag(axes: axes)
    }

    /// Turns finger travel into whole-cell moves along whichever axis it follows best.
    private func continueDrag(translation t: CGPoint) {
        guard var d = drag else { return }
        for _ in 0..<6 { // a fast flick can cover a few cells at once
            let rx = t.x - d.consumed.dx, ry = t.y - d.consumed.dy
            var best: (index: Int, cells: CGFloat)?
            for (k, axis) in d.axes.enumerated() {
                let v = axis.screen
                let cells = (rx * v.dx + ry * v.dy) / (v.dx * v.dx + v.dy * v.dy)
                if abs(cells) > abs(best?.cells ?? 0) { best = (k, cells) }
            }
            guard let b = best, abs(b.cells) >= 0.6 else { break }
            let sign: CGFloat = b.cells > 0 ? 1 : -1
            let axis = d.axes[b.index]
            d.consumed.dx += axis.screen.dx * sign
            d.consumed.dy += axis.screen.dy * sign
            let s = Int(sign)
            onDragStep?(Int3(axis.step.x * s, axis.step.y * s, axis.step.z * s))
        }
        drag = d
    }

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
        // A pan that starts on a piece moves it; anywhere else it orbits the camera.
        if g.state == .began, canDrag, let i = piece(at: g.location(in: arView)) {
            if i != selectedPiece { onSelectPiece?(i) }
            beginDrag(piece: i)
            return
        }
        if drag != nil {
            if g.state == .changed {
                continueDrag(translation: g.translation(in: arView))
            } else if g.state != .began {
                drag = nil
            }
            return
        }
        switch g.state {
        case .began:
            panStart = (yaw, pitch)
        case .changed:
            guard let start = panStart else { return }
            let t = g.translation(in: arView)
            yaw = min(max(start.yaw - Float(t.x) * 0.008, yawRange.lowerBound), yawRange.upperBound)
            pitch = min(max(start.pitch + Float(t.y) * 0.006, 0.12), 1.15)
            updateCamera()
        default:
            if panStart != nil { saveCameraPose() }
            panStart = nil
        }
    }

    /// Each quarter turn of two-finger twist rolls the selected piece a quarter turn the same way.
    /// A roll fires at 54° past the last one (not 45°), so a finger resting near the threshold
    /// can't flip the piece back and forth.
    @objc private func handleTwist(_ g: UIRotationGestureRecognizer) {
        switch g.state {
        case .began:
            twistConsumed = 0
        case .changed:
            guard canDrag else { return }
            let quarter = CGFloat.pi / 2, trigger = CGFloat.pi * 0.3
            while g.rotation - twistConsumed >= trigger {
                twistConsumed += quarter
                onTwistRoll?(false) // clockwise on screen = "Roll right"
            }
            while g.rotation - twistConsumed <= -trigger {
                twistConsumed -= quarter
                onTwistRoll?(true)  // counterclockwise = "Roll left"
            }
        default:
            twistConsumed = 0
        }
    }

    @objc private func handlePinch(_ g: UIPinchGestureRecognizer) {
        switch g.state {
        case .began: pinchStart = zoom
        case .changed:
            zoom = min(max(pinchStart / Float(g.scale), 0.6), 1.5)
            updateCamera()
        case .ended, .cancelled: saveCameraPose()
        default: break
        }
    }

    // MARK: - Sync with game state

    func sync(with model: GameModel) {
        lastModel = model
        canDrag = !model.solved && !model.isDemo
        depthAllowed = model.showsDepthControls
        selectedPiece = model.selected
        let state = model.state
        let animated = lastRevision >= 0

        if model.revision != lastRevision {
            lastRevision = model.revision
            for (i, piece) in pieces.enumerated() {
                let t = transform(for: state.placements[i], shape: level.shapes[i])
                if animated, piece.transform != t, !UIAccessibility.isReduceMotionEnabled {
                    piece.move(to: t, relativeTo: root, duration: 0.16, timingFunction: .easeInOut)
                } else {
                    piece.transform = t
                }
            }
            if model.selected != lastSelected {
                lastSelected = model.selected
                for (i, piece) in pieces.enumerated() {
                    let m = i == model.selected ? cubeMaterials[i].selected : cubeMaterials[i].idle
                    for case let cube as ModelEntity in piece.children { cube.model?.materials = [m] }
                }
            }
            updateFootprint(model)
            updateOverlays(model)
            if state.lightPresets != lastPresets {
                let animated = !lastPresets.isEmpty
                for k in sunRigs.keys { layoutSunRig(k, preset: state.lightPresets[k], animated: animated) }
                lastPresets = state.lightPresets
            }
        }

        if model.previewRevision != lastPreview {
            lastPreview = model.previewRevision
            updateGhosts(model)
            updateOverlays(model)
        }

        if model.cameraResetRevision != lastCameraReset {
            lastCameraReset = model.cameraResetRevision
            resetCamera()
        }

        if model.blockedRevision != lastBlocked {
            lastBlocked = model.blockedRevision
            shake(pieces[model.selected])
        }
    }

    private func transform(for p: Placement, shape: Polycube) -> Transform {
        let m = p.orientation.m.map(Float.init)
        let rot = simd_float3x3(rows: [SIMD3(m[0], m[1], m[2]), SIMD3(m[3], m[4], m[5]), SIMD3(m[6], m[7], m[8])])
        let t = shape.renderTranslation(p)
        return Transform(scale: .one, rotation: simd_quatf(rot), translation: SIMD3(Float(t.x), Float(t.y), Float(t.z)))
    }

    private func updateFootprint(_ model: GameModel) {
        footprint.children.removeAll()
        let i = model.selected
        let color = Theme.pieceColors[i % Theme.pieceColors.count]
        var material = UnlitMaterial(color: color)
        material.blending = .transparent(opacity: .init(floatLiteral: 0.4))
        // One square per occupied floor cell (x, z), whatever the piece's height.
        var seen = Set<[Int]>()
        for c in model.state.cells(ofPiece: i) where seen.insert([c.x, c.z]).inserted {
            let square = ModelEntity(mesh: footprintMesh, materials: [material])
            square.position = SIMD3(Float(c.x) + 0.5, 0.012, Float(c.z) + 0.5)
            footprint.addChild(square)
        }
    }

    private func updateGhosts(_ model: GameModel) {
        for (i, ghost) in ghosts.enumerated() {
            if let placements = model.preview?.placements, i == model.selected {
                ghost.transform = transform(for: placements[i], shape: level.shapes[i])
                ghost.isEnabled = true
            } else {
                ghost.isEnabled = false
            }
        }
    }

    private func updateOverlays(_ model: GameModel) {
        let matched = model.scores.map { $0 >= MatchEvaluator.solvedThreshold }
        for (k, overlay) in overlays.enumerated() {
            let light = level.lights[k]
            guard let image = MaskRenderer.image(current: model.masks[k], ghost: model.preview?.masks?[k],
                                                 target: model.targets[k],
                                                 matched: matched[k], mirrored: light.wall == .left, dark: isDark),
                  let texture = try? TextureResource(image: image, options: .init(semantic: .color))
            else { continue }
            var material = UnlitMaterial()
            material.color = .init(tint: .white, texture: .init(texture))
            material.blending = .transparent(opacity: .init(floatLiteral: 1))
            overlay.model?.materials = [material]
        }
    }

    private func shake(_ piece: Entity) {
        // Reduce Motion: a quick dim pulse instead of a sideways shake.
        if UIAccessibility.isReduceMotionEnabled {
            piece.components.set(OpacityComponent(opacity: 0.35))
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(160))
                piece.components.remove(OpacityComponent.self)
            }
            return
        }
        let base = piece.transform
        var nudged = base
        nudged.translation += SIMD3(0.12, 0, 0)
        piece.move(to: nudged, relativeTo: root, duration: 0.05)
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(60))
            piece.move(to: base, relativeTo: root, duration: 0.08)
        }
    }
}

/// ARView subclass that reports layout changes (rotation, iPad split view) to refit the camera.
final class SceneARView: ARView {
    var onLayout: (() -> Void)?
    override func layoutSubviews() {
        super.layoutSubviews()
        onLayout?()
    }
}

struct GameSceneView: UIViewRepresentable {
    let model: GameModel
    /// Passed explicitly so SwiftUI re-runs `updateUIView` on every game change.
    let revision: Int
    let blockedRevision: Int
    let previewRevision: Int
    let cameraResetRevision: Int

    func makeCoordinator() -> SceneController {
        SceneController(level: model.level)
    }

    func makeUIView(context: Context) -> ARView {
        let c = context.coordinator
        c.onSelectPiece = { [model] i in model.select(i) }
        c.onDragStep = { [model] step in model.translate(step.x, step.y, step.z) }
        c.onTwistRoll = { [model] left in model.rotate(.z, positive: left) }
        c.onCameraMovedChange = { [model] moved in
            // Deferred: this can fire while SwiftUI is updating the view.
            Task { @MainActor in if model.cameraMoved != moved { model.cameraMoved = moved } }
        }
        c.sync(with: model)
        c.reportCamera()
        return c.arView
    }

    func updateUIView(_ view: ARView, context: Context) {
        context.coordinator.sync(with: model)
    }
}

extension UIColor {
    func darker(_ amount: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s, brightness: max(0, b - amount), alpha: a)
    }

    func desaturated(_ amount: CGFloat) -> UIColor {
        var h: CGFloat = 0, s: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        getHue(&h, saturation: &s, brightness: &b, alpha: &a)
        return UIColor(hue: h, saturation: s * (1 - amount), brightness: min(1, b * 0.95 + 0.05), alpha: a)
    }
}

extension SceneController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        (g is UIPinchGestureRecognizer && other is UIRotationGestureRecognizer)
            || (g is UIRotationGestureRecognizer && other is UIPinchGestureRecognizer)
    }
}
