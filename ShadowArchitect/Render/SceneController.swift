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
    private var cubeMaterials: [(selected: SimpleMaterial, idle: SimpleMaterial)] = []
    private var overlays: [ModelEntity] = []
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
        installGestures()
    }

    // MARK: - Setup

    private func setUpView() {
        let sky = Theme.sky(world: level.world).0
        arView.environment.background = .color(sky)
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

        // Play-area tile so the player can see where pieces can go.
        let pad = ModelEntity(mesh: .generatePlane(width: s.x, depth: s.z, cornerRadius: 0.15),
                              materials: [SimpleMaterial(color: Theme.floor.darker(0.06), roughness: 0.9, isMetallic: false)])
        pad.position = SIMD3(s.x / 2, 0.005, s.z / 2)
        root.addChild(pad)

        // Back wall (plane z = 0, facing +z).
        let back = ModelEntity(mesh: .generatePlane(width: maxX - minX, height: wallHeight),
                               materials: [SimpleMaterial(color: Theme.wall, roughness: 1, isMetallic: false)])
        back.position = SIMD3((minX + maxX) / 2, wallHeight / 2, 0)
        root.addChild(back)

        // Left wall (plane x = 0, facing +x).
        if hasLeftWall {
            let left = ModelEntity(mesh: .generatePlane(width: floorDepth, height: wallHeight),
                                   materials: [SimpleMaterial(color: Theme.wall.darker(0.03), roughness: 1, isMetallic: false)])
            left.orientation = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 1, 0))
            left.position = SIMD3(0, wallHeight / 2, floorDepth / 2)
            root.addChild(left)
        }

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
            let selected = SimpleMaterial(color: color, roughness: 0.35, isMetallic: false)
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
        arView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch(_:))))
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

    @objc private func handlePan(_ g: UIPanGestureRecognizer) {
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
            updateOverlays(model)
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
                                                 matched: matched[k], mirrored: light.wall == .left),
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
