//
//  Stage3D.swift
//  Loot Wars
//
//  The 3D world (Dec 2026), drawn by SceneKit in a view BEHIND the SpriteKit
//  view. GameScene is still the game: it runs the World, takes the touches and
//  draws the whole HUD on its transparent view. In 3D its map layer is hidden
//  and this draws the map instead, reading the World every frame the way the
//  2D renderers do. Turn it on in Settings ("3D world"); it applies from the
//  next match.
//
//  The look is the HTML mockups': the toon light and outline in ToonMesh, the
//  models in ToonModels, a Brawl Stars camera (46 degrees down, 34 degree
//  lens) following the 2D camera's position, and cast shadows on the ground
//  only. Name tags and health bars are the 2D ones, laid over the top.
//
//  Not drawn in 3D yet: trees, turrets, stink and foam bombs, poppers and
//  spikes (all withheld from the match - see withheld), night, gas, the
//  glass backdrops and most of the 2D effects.
//

import Foundation
import simd
import SceneKit
import SpriteKit
import UIKit

extension GeneratedMap {
    /// The same map with no trees: the 3D world has no tree model yet.
    var withoutTrees: GeneratedMap {
        GeneratedMap(map: map, claims: claims, trees: [], biomes: biomes, lootboxes: lootboxes,
                     arcades: arcades, baseLayouts: baseLayouts, localTeam: localTeam, seed: seed,
                     rareSites: rareSites)
    }
}

final class Stage3D {

    static let shared = Stage3D()

    /// Features a 3D match goes without, because they have no 3D model yet.
    static let withheld: Set<Feature> = [.turrets, .stinkBombs, .foamBombs, .confettiPoppers, .spikes]

    /// Whether the next match should be 3D - the Settings switch.
    static var wanted: Bool { Prefs.render3D }

    // MARK: - Camera, as the HTML had it

    // Steeper and narrower than the HTML's 46 / 34 (Dec 2026: "the angle feels
    // weird compared to 2D"). A flatter camera squashes north-south movement and
    // aiming to 72% of east-west and shows far more ahead than behind. At 60
    // degrees with a 30 degree lens it is 87%, and the player is framed so the
    // ground shown above and below them is equal, as in 2D.
    static let pitch: Float = 60 * .pi / 180
    private static let lens: CGFloat = 30
    private static let targetHeight: Float = 0.4
    /// How much of the 2D camera's height of ground to show, top to bottom.
    private static let framing: Float = 1.0

    // MARK: - State

    private weak var view: SCNView?
    private(set) var isActive = false

    private let scene = SCNScene()
    private let cameraNode = SCNNode()
    private let sun = SCNNode()
    private let ambient = SCNNode()
    private let content = SCNNode()
    private let effects = SCNNode()

    /// Name tags and health bars: GameScene puts this on its camera node.
    let overlay = SKNode()

    private var time: Double = 0

    /// What the camera can see, roughly: a circle on the ground round the
    /// spot it looks at. Anything outside is hidden, which skips it in the
    /// shadow pass and in SceneKit's own per-node work.
    private var lookX: Float = 0
    private var lookZ: Float = 0
    private var reach: Float = 18
    private var wallsDrawnFor = -1
    private var walls: [TeamID: SCNNode] = [:]
    private var wallSignatures: [TeamID: [Int]] = [:]
    private var wallBuiltAt: [TeamID: Double] = [:]
    private var wallsPending = false

    // Hand-run motion (SceneKit's actions need the view playing, which costs
    // a second render loop): burst particles, hit wobbles, falling crates.
    private struct Puff {
        let node: SCNNode
        let from: F3
        let by: F3
        let size: Float
        let life: Double
        var age: Double
    }
    private var puffs: [Puff] = []
    private var wobbles: [(node: SCNNode, age: Double)] = []
    private var falls: [(node: SCNNode, age: Double)] = []
    private var actors: [ActorID: ActorRig] = [:]
    private var items: [GroundItemID: ItemRig] = [:]
    private var boxes: [LootboxID: SCNNode] = [:]
    private var chests: [ChestID: SCNNode] = [:]
    private var arcades: [ArcadeID: SCNNode] = [:]
    private var bullets: [ProjectileID: SCNNode] = [:]
    private var bombs: [BombID: SCNNode] = [:]
    private var flags: [TeamID: (node: SCNNode, pennant: SCNNode)] = [:]
    private var ghost: SCNNode?
    private var ghostKey = ""
    private var markers: [SCNNode] = []

    private init() {
        let camera = SCNCamera()
        camera.fieldOfView = Stage3D.lens
        camera.zNear = 0.3
        camera.zFar = 300
        cameraNode.camera = camera
        scene.rootNode.addChildNode(cameraNode)

        // Lambert on the ground: ambient (the shadow tint) plus the sun, whose
        // colour is chosen so the two together give back the ground's own colour
        // in the light, and only the tint where a shadow falls - the HTML's
        // mix(base * tint, base, shadow).
        let L = Toon.norm(Toon.lightDirection)
        func lin(_ c: Float) -> Float { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        func enc(_ c: Float) -> Float { c <= 0.0031308 ? c * 12.92 : 1.055 * pow(c, 1 / 2.4) - 0.055 }
        let tint = Toon.shadowTint
        let sunColour = F3(enc(min(1, (1 - lin(tint.x)) / L.y)),
                           enc(min(1, (1 - lin(tint.y)) / L.y)),
                           enc(min(1, (1 - lin(tint.z)) / L.y)))

        let light = SCNLight()
        light.type = .directional
        light.color = UIColor(red: CGFloat(sunColour.x), green: CGFloat(sunColour.y), blue: CGFloat(sunColour.z), alpha: 1)
        light.castsShadow = true
        light.shadowMode = .forward
        light.shadowColor = UIColor.black
        light.shadowMapSize = CGSize(width: 2048, height: 2048)
        light.shadowSampleCount = 4
        light.shadowRadius = 1.5
        light.automaticallyAdjustsShadowProjection = true
        light.maximumShadowDistance = 30
        sun.light = light
        sun.position = SCNVector3(L.x * 20, L.y * 20, L.z * 20)
        sun.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(sun)

        let fill = SCNLight()
        fill.type = .ambient
        fill.color = UIColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
        ambient.light = fill
        scene.rootNode.addChildNode(ambient)

        scene.rootNode.addChildNode(content)
        scene.rootNode.addChildNode(effects)
        overlay.zPosition = -20
    }

    /// The SceneKit view, made by GameViewController behind the SpriteKit one.
    func attach(_ view: SCNView) {
        self.view = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.backgroundColor = RenderPalette.background
        view.antialiasingMode = .multisampling4X
        // Drawn at 2x even on a 3x screen: outlined toon shapes look the same
        // and it is less than half the pixels to shade.
        view.contentScaleFactor = min(UIScreen.main.scale, 2)
        view.preferredFramesPerSecond = 60
        // Drawn when the scene changes - once per game frame, as GameScene
        // updates it - rather than on its own clock racing the game's. Nothing
        // here uses SceneKit's actions or animations; Stage3D moves everything.
        view.isPlaying = false
        view.rendersContinuously = false
        view.showsStatistics = Stage3D.showsStatistics
        view.isHidden = true
        view.isUserInteractionEnabled = false
    }

    /// SceneKit's frame rate, draw call and triangle counter along the bottom
    /// of the screen. For checking performance on a phone.
    static let showsStatistics = false

    // MARK: - A match

    func begin(map: TileMap, biomes: BiomeMap, claims: [TeamID: BaseClaim]) {
        reset()
        content.addChildNode(ground(map: map, biomes: biomes, claims: claims))
        Stage3D.prepareModels()
        isActive = true
        time = 0
        view?.isHidden = false
    }

    func end() {
        guard isActive else { return }
        isActive = false
        reset()
        view?.isHidden = true
    }

    private func reset() {
        for child in content.childNodes { child.removeFromParentNode() }
        for child in effects.childNodes { child.removeFromParentNode() }
        overlay.removeAllChildren()
        overlay.removeFromParent()
        walls.removeAll()
        wallSignatures.removeAll()
        actors.removeAll()
        items.removeAll()
        boxes.removeAll()
        chests.removeAll()
        arcades.removeAll()
        bullets.removeAll()
        bombs.removeAll()
        flags.removeAll()
        markers.removeAll()
        puffs.removeAll()
        wobbles.removeAll()
        falls.removeAll()
        wallBuiltAt.removeAll()
        ghost = nil
        ghostKey = ""
        wallsDrawnFor = -1
    }

    /// The 2D map picture - one pixel a tile, the checker, the darker edge -
    /// with each base's claim tint laid on, as one nearest-filtered plane.
    private func ground(map: TileMap, biomes: BiomeMap, claims: [TeamID: BaseClaim]) -> SCNNode {
        let o = TileMapRenderer.overhang
        let width = map.width + o * 2, height = map.height + o * 2
        let base = TileMapRenderer().bakeImage(of: map, biomes: biomes)

        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        let picture = UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
            context.cgContext.interpolationQuality = .none
            base.draw(in: CGRect(x: 0, y: 0, width: width, height: height))
            for (team, claim) in claims {
                context.cgContext.setFillColor(RenderPalette.colour(for: team)
                    .withAlphaComponent(ClaimRenderer.tintAlpha).cgColor)
                context.cgContext.fill(CGRect(x: claim.origin.col + o,
                                              y: map.height + o - claim.origin.row - claim.size,
                                              width: claim.size, height: claim.size))
            }
        }

        let plane = SCNPlane(width: CGFloat(width), height: CGFloat(height))
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = picture
        material.diffuse.magnificationFilter = .nearest
        material.diffuse.minificationFilter = .nearest
        material.diffuse.mipFilter = .none
        material.locksAmbientWithDiffuse = true
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.position = SCNVector3(Float(map.width) / 2, 0, -Float(map.height) / 2)
        node.castsShadow = false
        return node
    }

    /// Every model a match can show, built now - under the black intro cover -
    /// rather than on the frame it first turns up, which was a hitch each time.
    private static var prepared = false

    private static func prepareModels() {
        guard !prepared else { return }
        prepared = true
        for tier in HelmetTier.allCases { _ = ToonModels.figureBody(tier) }
        for helmet in [false, true] {
            _ = ToonModels.eyeWhites(helmet: helmet)
            _ = ToonModels.pupils(helmet: helmet, lookRight: true)
            _ = ToonModels.pupils(helmet: helmet, lookRight: false)
        }
        for tier in BlasterTier.allCases {
            _ = ToonModels.heldGun(tier)
            _ = ToonModels.pickup(.blaster(tier))
        }
        for tier in HelmetTier.allCases where tier != .none { _ = ToonModels.pickup(.helmet(tier)) }
        for perk in Perk.allCases { _ = ToonModels.pickup(.perk(perk)) }
        let others: [ItemType] = [.bomb, .fireworks, .bandage, .medkit, .chest, .arcade(.full), .arcade(.mini)]
        for type in others {
            _ = ToonModels.pickup(type)
            _ = ToonModels.glow(type.rarity)
        }
        for kind in [ToonModels.EskyKind.ordinary, .rare, .supply] { _ = ToonModels.eskyNode(kind) }
        _ = ToonModels.chestNode()
        _ = ToonModels.ticketNode()
        _ = ToonModels.projectileNode()
        _ = ToonModels.arcadeNode(scale: arcadeScale(.full))
        _ = ToonModels.arcadeNode(scale: arcadeScale(.mini))
        for team in TeamID.all { _ = ToonModels.teamRing(team) }
    }

    // MARK: - Every frame

    /// Brings the 3D world up to date with the World. Called by GameScene once
    /// its own camera has been aimed, so this one follows the same spot.
    func sync(world: World,
              dt: TimeInterval,
              scene sk: SKScene,
              camera: SKCameraNode,
              shake: CGPoint,
              ghost wanted: (type: ItemType, origin: GridPoint, valid: Bool)?,
              markers shown: [(tile: GridPoint, alpha: CGFloat, scale: CGFloat)]) {
        guard isActive else { return }
        time += dt

        aim(camera: camera, shake: shake, screenHeight: sk.size.height)
        syncWalls(world)
        syncActors(world, dt: dt)
        syncItems(world)
        syncBoxes(world)
        syncChests(world)
        syncArcades(world)
        syncBullets(world)
        syncBombs(world)
        syncFlags(world)
        syncGhost(wanted)
        syncMarkers(shown)
        syncTags(world, scene: sk, dt: dt)
        runMotion(dt)
    }

    private func aim(camera: SKCameraNode, shake: CGPoint, screenHeight: CGFloat) {
        let focus = GridGeometry.position(for: camera.position)
        let jolt = GridGeometry.position(for: shake)
        var target = F3(Float(focus.x - jolt.x), Stage3D.targetHeight, -Float(focus.y - jolt.y))
        let tilesTall = Float(screenHeight * camera.yScale / GridGeometry.length(ofTiles: 1))
        let p = Stage3D.pitch
        let half = Float(Stage3D.lens) * .pi / 360

        // Far enough back to show the same height of ground as the 2D camera.
        let distance = max(6, tilesTall * Stage3D.framing * sin(p) / (2 * tan(half)))

        // Perspective shows more ground beyond the target than before it. Aim a
        // little behind the player (south) so the two are equal, as in 2D.
        let rise = sin(p), back = cos(p)
        let ahead = rise / tan(p - half) - back
        let behind = back - rise / tan(p + half)
        let shift = (ahead - behind) / 2 * distance
        let playerZ = target.z
        target.z += shift

        cameraNode.position = SCNVector3(target.x, target.y + distance * sin(p), target.z + distance * cos(p))
        cameraNode.eulerAngles = SCNVector3(-p, 0, 0)
        lookX = target.x
        lookZ = playerZ
        reach = max(12, tilesTall * 1.6)
    }

    /// A stick pushed in a direction on screen, as the direction on the ground
    /// that LOOKS like it under the 3D camera. The camera tilts the ground away,
    /// so a push straight up-right would otherwise walk and shoot noticeably
    /// further north than your thumb pointed. Same length, new direction.
    func groundDirection(_ v: Vec2) -> Vec2 {
        let length = v.length
        guard isActive, length > 0.0001 else { return v }
        let squash = Double(sin(Stage3D.pitch))
        let w = Vec2(x: v.x, y: v.y / squash)
        let wl = w.length
        return Vec2(x: w.x / wl * length, y: w.y / wl * length)
    }

    private func inView(_ v: Vec2, pad: Float = 0) -> Bool {
        let dx: Float = Float(v.x) - lookX
        let dz: Float = -Float(v.y) - lookZ
        let r: Float = reach + pad
        return dx * dx + dz * dz < r * r
    }

    private static func spot(_ v: Vec2, _ y: Float = 0) -> SCNVector3 {
        SCNVector3(Float(v.x), y, -Float(v.y))
    }

    // MARK: Walls

    private func syncWalls(_ world: World) {
        if world.mapRevision != wallsDrawnFor {
            wallsDrawnFor = world.mapRevision
            wallsPending = true
        }
        guard wallsPending else { return }
        wallsPending = false
        let mine = world.localPlayer?.team

        // Only the teams whose blocks actually changed are rebuilt: a wall going
        // up is one team's business, and rebuilding all six for it would hitch.
        let map = world.map
        var owned: [TeamID: [Int]] = [:]
        for row in 0..<map.height {
            for col in 0..<map.width {
                if let owner = map[GridPoint(col: col, row: row)].blockOwner {
                    owned[owner, default: []].append(row * map.width + col)
                }
            }
        }
        for team in TeamID.all {
            let signature = owned[team] ?? []
            guard wallSignatures[team] != signature else { continue }
            // Yours at once; everybody else's at most a few times a second, so
            // five bots building at the same time is not five rebuilds a frame.
            if team != mine, let last = wallBuiltAt[team], time - last < 0.3 {
                wallsPending = true
                continue
            }
            wallBuiltAt[team] = time
            wallSignatures[team] = signature
            walls[team]?.removeFromParentNode()
            walls[team] = nil
            guard let node = ToonModels.walls(of: team, in: map) else { continue }
            content.addChildNode(node)
            walls[team] = node
        }
    }

    // MARK: Figures

    private final class ActorRig {
        let holder = SCNNode()
        let lift = SCNNode()
        let turn = SCNNode()
        let figure = SCNNode()
        var body = SCNNode()
        let eyes = SCNNode()
        var whites = SCNNode()
        let pupilTurn = SCNNode()
        let pupilBlink = SCNNode()
        var pupils = SCNNode()
        let gunPivot = SCNNode()
        var gun = SCNNode()
        var tier: HelmetTier?
        var blaster: BlasterTier?
        var lookRight = true
        var walkPhase: Double = 0
        var stillness: Double = 1
        var lastPosition: Vec2?
        let phase: Double

        // The 2D tag and bar over the head.
        let tag = SKNode()
        let name = SKNode()
        let bar: SKNode
        let fill: SKShapeNode
        var lastName: String?
        var lastFraction: Double = -1

        init(team: TeamID, phase: Double) {
            self.phase = phase
            let full = GridGeometry.length(ofTiles: 1)
            let made = BarArt.make(full: full, colour: RenderPalette.healthColour(at: 1))
            bar = made.node
            fill = made.fill

            holder.addChildNode(ToonModels.teamRing(team))
            holder.addChildNode(lift)
            lift.addChildNode(turn)
            turn.addChildNode(figure)
            let s = ToonModels.figureScale
            figure.scale = SCNVector3(s, s, s)
            figure.addChildNode(eyes)
            figure.addChildNode(pupilTurn)
            pupilTurn.addChildNode(pupilBlink)
            lift.addChildNode(gunPivot)

            bar.alpha = 0
            tag.addChild(bar)
            tag.addChild(name)
        }

        func dress(_ tier: HelmetTier) {
            guard tier != self.tier else { return }
            let hadHelmet = self.tier.map { $0 != .none }
            self.tier = tier
            body.removeFromParentNode()
            body = ToonModels.figureBody(tier)
            figure.addChildNode(body)

            let helmet = tier != .none
            guard hadHelmet != helmet else { return }
            let ey = ToonModels.eyeY(helmet: helmet)
            eyes.position = SCNVector3(0, ey, 0)
            pupilBlink.position = SCNVector3(0, ey, 0)
            whites.removeFromParentNode()
            whites = ToonModels.eyeWhites(helmet: helmet)
            eyes.addChildNode(whites)
            pupils.removeFromParentNode()
            pupils = ToonModels.pupils(helmet: helmet, lookRight: lookRight)
            pupilBlink.addChildNode(pupils)
        }

        func look(right: Bool) {
            guard right != lookRight else { return }
            lookRight = right
            pupils.removeFromParentNode()
            pupils = ToonModels.pupils(helmet: (tier ?? .none) != .none, lookRight: right)
            pupilBlink.addChildNode(pupils)
        }

        func arm(_ blaster: BlasterTier) {
            guard blaster != self.blaster else { return }
            self.blaster = blaster
            gun.removeFromParentNode()
            gun = ToonModels.heldGun(blaster)
            let s = ToonModels.heldGunScale
            gun.scale = SCNVector3(s, s, s)
            gun.position = SCNVector3(0.16, 0, 0)
            gunPivot.addChildNode(gun)
        }
    }

    /// The HTML's idle look-around: a slow wander left and right that holds at each side.
    private static func lookYaw(_ t: Double) -> Double {
        let s = sin(t * 0.55) + 0.45 * sin(t * 1.37 + 1)
        let sign: Double = s < 0 ? -1 : 1
        return 0.4 * sign * pow(min(1, abs(s)), 0.3)
    }

    private static func smoothstep(_ a: Double, _ b: Double, _ x: Double) -> Double {
        let t = max(0, min(1, (x - a) / (b - a)))
        return t * t * (3 - 2 * t)
    }

    private static func blink(_ t: Double) -> Double {
        let p = t.truncatingRemainder(dividingBy: 3.4)
        return 1 - 0.92 * (smoothstep(3.1, 3.2, p) - smoothstep(3.2, 3.32, p))
    }

    private func syncActors(_ world: World, dt: TimeInterval) {
        for id in actors.keys where world.actors[id] == nil {
            actors[id]?.holder.removeFromParentNode()
            actors[id]?.tag.removeFromParent()
            actors[id] = nil
        }
        for (id, actor) in world.actors {
            let rig: ActorRig
            if let held = actors[id] {
                rig = held
            } else {
                rig = ActorRig(team: actor.team, phase: Double(id.raw) * 1.7)
                content.addChildNode(rig.holder)
                overlay.addChild(rig.tag)
                actors[id] = rig
            }
            rig.dress(actor.helmet)
            rig.arm(actor.blaster)
            rig.look(right: !actor.facesLeft)

            let mine = id == world.localPlayerID
            let shown = actor.isAlive && !actor.isOut && (mine || !actor.isHidden) && inView(actor.feet, pad: 1)
            rig.holder.isHidden = !shown
            rig.holder.opacity = actor.isHidden && mine ? 0.4 : 1
            rig.holder.position = Stage3D.spot(actor.feet)

            // The walk and the idle, cross-faded as the 2D figure does.
            let moved = rig.lastPosition.map { (actor.position - $0).length } ?? 0
            rig.lastPosition = actor.position
            if moved < 1.05 { rig.walkPhase += moved * .pi / 1.05 }
            let still: Double = moved > 0.0004 ? 0 : 1
            rig.stillness += (still - rig.stillness) * min(1, dt * 5)

            let t = time + rig.phase
            let s = rig.stillness
            let hop = abs(sin(rig.walkPhase)) * 0.075 * (1 - s)
            let hover = (0.05 + 0.05 * sin(t * 2)) * s
            rig.lift.position = SCNVector3(0, Float(hop + hover), 0)
            rig.lift.scale = SCNVector3(1, Float(1 + 0.015 * sin(t * 2 + 1.2) * s), 1)

            let yaw = Stage3D.lookYaw(t) * s
            let lead = Stage3D.lookYaw(t + 0.25) * s
            let facing: Double = actor.facesLeft ? -0.21 : 0.21
            rig.turn.eulerAngles = SCNVector3(0, Float(facing + yaw), 0)
            rig.pupilTurn.eulerAngles = SCNVector3(0, Float((lead - yaw) * 0.9), 0)
            let b = Float(Stage3D.blink(t))
            rig.eyes.scale = SCNVector3(1, b, 1)
            rig.pupilBlink.scale = SCNVector3(1, b, 1)

            // The blaster points where you aim, held at the side you aim to.
            let aim = actor.aim
            let side: Float = aim.x < 0 ? -1 : 1
            rig.gunPivot.position = SCNVector3(side * 0.28, 0.56, 0.1)
            rig.gunPivot.eulerAngles = SCNVector3(0, Float(atan2(aim.y, aim.x)), 0)
        }
    }

    // MARK: Pickups

    private final class ItemRig {
        let holder = SCNNode()
        let sway = SCNNode()
        let tilt = SCNNode()
        var glow: SCNNode?
        let phase: Double
        let ticket: Bool

        init(_ pickup: Pickup, phase: Double) {
            self.phase = phase
            if case .token = pickup { ticket = true } else { ticket = false }
            holder.addChildNode(sway)
            sway.addChildNode(tilt)
            switch pickup {
            case .token:
                tilt.simdTransform = Toon.X(F3(0, 0, 0), F3(-18, 0, 0), 1)
                tilt.addChildNode(ToonModels.ticketNode())
            case .item(let type):
                let model = ToonModels.pickup(type)
                tilt.simdTransform = Toon.X(F3(0, 0, 0), F3(-24, 0, 0), model.scale)
                tilt.addChildNode(model.node)
                let size = max(0.8, min(1.1, model.scale * 1.25))
                let glow = ToonModels.glow(type.rarity)
                glow.scale = SCNVector3(size, 1, size)
                holder.addChildNode(glow)
                self.glow = glow
            }
        }
    }

    private func syncItems(_ world: World) {
        for id in items.keys where world.groundItems[id] == nil {
            items[id]?.holder.removeFromParentNode()
            items[id] = nil
        }
        for (id, item) in world.groundItems {
            let rig: ItemRig
            if let held = items[id] {
                rig = held
            } else {
                rig = ItemRig(item.pickup, phase: Double(id.raw) * 0.9)
                content.addChildNode(rig.holder)
                items[id] = rig
            }
            rig.holder.position = Stage3D.spot(item.position)
            rig.holder.isHidden = !inView(item.position)
            if rig.holder.isHidden { continue }
            let t = time + rig.phase
            let bob = 0.06 + 0.07 * sin(2.2 * t)
            rig.sway.position = SCNVector3(0, Float((rig.ticket ? 0.36 : 0.22) + bob), 0)
            rig.sway.eulerAngles = SCNVector3(0, Float(0.35 * sin(1.3 * t)), 0)
            rig.glow?.opacity = CGFloat(0.82 + 0.18 * sin(time * 3.2 + rig.phase * 2))
        }
    }

    // MARK: Crates, chests, machines

    /// A model in a holder: the holder is what moves and wobbles, the model keeps its own scale.
    private func held(_ model: SCNNode, scale: Float = 1) -> SCNNode {
        let holder = SCNNode()
        model.scale = SCNVector3(scale, scale, scale)
        holder.addChildNode(model)
        return holder
    }

    private func syncBoxes(_ world: World) {
        for id in boxes.keys where world.lootboxes[id] == nil {
            boxes[id]?.removeFromParentNode()
            boxes[id] = nil
        }
        for (id, box) in world.lootboxes {
            if let node = boxes[id] {
                node.isHidden = !inView(box.position, pad: 1)
                continue
            }
            let kind: ToonModels.EskyKind = box.supply ? .supply : (box.rare ? .rare : .ordinary)
            let node = held(ToonModels.eskyNode(kind), scale: ToonModels.eskyScale)
            node.position = Stage3D.spot(box.position)
            content.addChildNode(node)
            boxes[id] = node
            // A supply drop falls in from the sky.
            if box.supply, time > 0.5 {
                let model = node.childNodes[0]
                model.position = SCNVector3(0, 7, 0)
                falls.append((node: model, age: 0))
            }
        }
    }

    private func syncChests(_ world: World) {
        for id in chests.keys where world.chests[id] == nil {
            chests[id]?.removeFromParentNode()
            chests[id] = nil
        }
        for (id, chest) in world.chests {
            if let node = chests[id] {
                node.isHidden = !inView(chest.position, pad: 1)
                continue
            }
            let node = held(ToonModels.chestNode())
            node.position = Stage3D.spot(chest.position)
            content.addChildNode(node)
            chests[id] = node
        }
    }

    private static func arcadeScale(_ kind: ArcadeKind) -> Float {
        kind == .full ? 1.7 : 1.3
    }

    private func syncArcades(_ world: World) {
        for id in arcades.keys where world.arcades[id] == nil {
            arcades[id]?.removeFromParentNode()
            arcades[id] = nil
        }
        for (id, machine) in world.arcades {
            if let node = arcades[id] {
                node.isHidden = !inView(machine.centre, pad: 3)
                continue
            }
            let s = Stage3D.arcadeScale(machine.kind)
            let node = held(ToonModels.arcadeNode(scale: s), scale: s)
            node.position = Stage3D.spot(machine.centre)
            content.addChildNode(node)
            arcades[id] = node
        }
    }

    // MARK: Things in the air

    private func syncBullets(_ world: World) {
        var live = Set<ProjectileID>()
        for shot in world.projectiles {
            live.insert(shot.id)
            let node: SCNNode
            if let held = bullets[shot.id] {
                node = held
            } else {
                node = ToonModels.projectileNode()
                content.addChildNode(node)
                bullets[shot.id] = node
            }
            node.position = Stage3D.spot(shot.position, 0.56)
            node.isHidden = !inView(shot.position)
        }
        for id in bullets.keys where !live.contains(id) {
            bullets[id]?.removeFromParentNode()
            bullets[id] = nil
        }
    }

    private func syncBombs(_ world: World) {
        var live = Set<BombID>()
        for bomb in world.bombs {
            live.insert(bomb.id)
            let node: SCNNode
            if let held = bombs[bomb.id] {
                node = held
            } else {
                let type: ItemType = bomb.kind == .firework ? .fireworks : .bomb
                let model = ToonModels.pickup(type)
                let spin = SCNNode()
                spin.addChildNode(model.node)
                model.node.position = SCNVector3(0, -0.45, 0)
                node = held(spin, scale: model.scale * 0.7)
                content.addChildNode(node)
                bombs[bomb.id] = node
            }
            node.position = Stage3D.spot(bomb.position, 0.45)
            node.isHidden = !inView(bomb.position, pad: 1)
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(-time * 7))
        }
        for id in bombs.keys where !live.contains(id) {
            bombs[id]?.removeFromParentNode()
            bombs[id] = nil
        }
    }

    // MARK: Flags

    private func syncFlags(_ world: World) {
        for team in TeamID.all {
            let state = world.flags[team]
            let up = (state?.placed ?? false) && (state?.standing ?? false)
            guard up, let at = world.flagPosition(of: team) else {
                flags[team]?.node.removeFromParentNode()
                flags[team] = nil
                continue
            }
            if flags[team] == nil {
                let made = ToonModels.flag(team)
                content.addChildNode(made.node)
                flags[team] = made
            }
            flags[team]?.node.position = Stage3D.spot(at)
            flags[team]?.node.isHidden = !inView(at, pad: 1)
            flags[team]?.pennant.scale = SCNVector3(Float(1 + 0.06 * sin(time * 5 + Double(team.raw))), 1, 1)
        }
    }

    // MARK: Placing things

    private func syncGhost(_ wanted: (type: ItemType, origin: GridPoint, valid: Bool)?) {
        guard let wanted, let size = PlacementSystem.footprint(of: wanted.type) else {
            ghost?.removeFromParentNode()
            ghost = nil
            ghostKey = ""
            return
        }
        let key = "\(wanted.type)-\(wanted.valid)"
        if key != ghostKey {
            ghost?.removeFromParentNode()
            let holder = SCNNode()
            let tint = wanted.valid ? UIColor(red: 0.3, green: 0.85, blue: 0.4, alpha: 0.4)
                                    : UIColor(red: 1, green: 0.3, blue: 0.35, alpha: 0.4)
            let square = ToonModels.groundSquare(tint)
            square.position = SCNVector3(0, 0.01, 0)
            square.scale = SCNVector3(Float(size.width), 1, Float(size.height))
            holder.addChildNode(square)
            var model: SCNNode?
            switch wanted.type {
            case .chest: model = held(ToonModels.chestNode())
            case .arcade(let kind):
                let s = Stage3D.arcadeScale(kind)
                model = held(ToonModels.arcadeNode(scale: s), scale: s)
            default: model = nil
            }
            if let model {
                model.opacity = 0.55
                holder.addChildNode(model)
            }
            content.addChildNode(holder)
            ghost = holder
            ghostKey = key
        }
        ghost?.position = SCNVector3(Float(wanted.origin.col) + Float(size.width) / 2, 0,
                                     -(Float(wanted.origin.row) + Float(size.height) / 2))
    }

    private func syncMarkers(_ shown: [(tile: GridPoint, alpha: CGFloat, scale: CGFloat)]) {
        while markers.count < shown.count {
            let node = ToonModels.groundSquare(UIColor(white: 0, alpha: 1))
            content.addChildNode(node)
            markers.append(node)
        }
        for (index, node) in markers.enumerated() {
            guard index < shown.count else {
                node.isHidden = true
                continue
            }
            let marker = shown[index]
            node.isHidden = false
            node.opacity = marker.alpha
            let s = Float(marker.scale) * 0.8
            node.scale = SCNVector3(s, 1, s)
            node.position = SCNVector3(Float(marker.tile.col) + 0.5, 0.008, -(Float(marker.tile.row) + 0.5))
        }
    }

    // MARK: Name tags and bars

    private func syncTags(_ world: World, scene sk: SKScene, dt: TimeInterval) {
        guard let view, let parent = overlay.parent else { return }
        let full = GridGeometry.length(ofTiles: 1)
        let headY: Float = ToonModels.figureScale * (ToonModels.domeY + 1) + 0.2
        for (id, rig) in actors {
            guard let actor = world.actors[id], !rig.holder.isHidden else {
                rig.tag.isHidden = true
                continue
            }
            let mine = id == world.localPlayerID

            if rig.lastName != actor.name {
                rig.lastName = actor.name
                ActorRenderer.dress(rig.name, with: actor.name, team: actor.team, mine: mine)
            }

            let fraction = Double(actor.health) / Double(max(1, actor.maxHealth))
            if abs(fraction - rig.lastFraction) > 0.001 {
                rig.lastFraction = fraction
                let filled = max(BarArt.height, full * CGFloat(max(0, min(1, fraction))))
                rig.fill.path = BarArt.path(full: full, filled: filled)
                rig.fill.fillColor = RenderPalette.healthColour(at: fraction)
            }
            if mine || actor.secondsSinceHit < 3 {
                rig.bar.alpha = 1
            } else if rig.bar.alpha > 0 {
                rig.bar.alpha = max(0, rig.bar.alpha - CGFloat(dt / 0.4))
            }

            let feet = actor.feet
            let head = view.projectPoint(SCNVector3(Float(feet.x), headY + rig.lift.position.y, -Float(feet.y)))
            let side = view.projectPoint(SCNVector3(Float(feet.x) + 1, headY + rig.lift.position.y, -Float(feet.y)))
            guard head.z > 0, head.z < 1 else {
                rig.tag.isHidden = true
                continue
            }
            rig.tag.isHidden = false
            let perTile = CGFloat(hypot(side.x - head.x, side.y - head.y))
            let scale = perTile / full
            let at = parent.convert(sk.convertPoint(fromView: CGPoint(x: CGFloat(head.x), y: CGFloat(head.y))), from: sk)
            rig.tag.position = CGPoint(x: at.x, y: at.y + 6 * scale)
            rig.tag.setScale(scale)
            rig.tag.alpha = CGFloat(rig.holder.opacity)
            rig.name.position = CGPoint(x: 0, y: (BarArt.height / 2 + 3 + 8) * rig.bar.alpha)
        }
    }

    // MARK: - Touch and HUD helpers

    /// Where a point on the view meets the ground, in tiles.
    func groundPoint(viewPoint p: CGPoint) -> Vec2? {
        guard let view else { return nil }
        let a = view.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 0))
        let b = view.unprojectPoint(SCNVector3(Float(p.x), Float(p.y), 1))
        let dy = b.y - a.y
        guard abs(dy) > 1e-6 else { return nil }
        let t = -a.y / dy
        guard t > 0 else { return nil }
        return Vec2(x: Double(a.x + (b.x - a.x) * t), y: Double(-(a.z + (b.z - a.z) * t)))
    }

    /// Where a spot on the map, raised by `height` tiles, is on the view.
    func viewPoint(of position: Vec2, height: Double = 0) -> CGPoint? {
        guard let view else { return nil }
        let p = view.projectPoint(Stage3D.spot(position, Float(height)))
        return CGPoint(x: CGFloat(p.x), y: CGFloat(p.y))
    }

    /// Whether a tap that met the ground at `point` was on this figure: the
    /// figure stands up towards the camera, so its head lands on the ground
    /// behind its feet.
    func isFigure(_ actor: Actor, at point: Vec2) -> Bool {
        let dx = point.x - actor.feet.x, dy = point.y - actor.feet.y
        return abs(dx) < 0.45 && dy > -0.3 && dy < 1.8
    }

    // MARK: - Effects

    func play(_ events: [WorldEvent]) {
        guard isActive else { return }
        let warm = [Col(1, 0.91, 0.55), IC3.orange, IC3.pink, IC3.yellow]
        for event in events {
            switch event {
            case .blast(let at):
                burst(at, warm, count: 16, speed: 1.7, lift: 0.5, size: 1.6)
            case .fireworks(let at):
                burst(at, RenderPalette.confetti.map { Toon.col($0) }, count: 26, speed: 2.4, lift: 1.6, size: 1)
            case .confetti(let at):
                burst(at, RenderPalette.confetti.map { Toon.col($0) }, count: 16, speed: 1.4, lift: 1, size: 0.8)
            case .kill(_, _, let at, _, _):
                burst(at, [Col(0.92, 0.93, 0.96), Col(0.78, 0.8, 0.86)], count: 12, speed: 1.2, lift: 0.6, size: 1.3)
            case .supplyDropOpened(let at), .jackpot(let at):
                burst(at, [Toon.col(RenderPalette.treasure), IC3.yellow], count: 14, speed: 1.4, lift: 1, size: 0.9)
            case .wallHit(_, let at):
                burst(at, [Col(0.85, 0.85, 0.8)], count: 3, speed: 0.6, lift: 0.4, size: 0.6, life: 0.35)
            case .machineHit(let id, _):
                if let node = arcades[id] { wobble(node) }
            case .chestHit(let id, _):
                if let node = chests[id] { wobble(node) }
            default:
                break
            }
        }
    }

    private enum IC3 {
        static let orange = Toon.h("#FFB347")
        static let pink = Toon.h("#FF5C8A")
        static let yellow = Toon.h("#FFC45E")
    }

    private func burst(_ at: Vec2, _ colours: [Col], count: Int, speed: Float, lift: Float, size: Float,
                       life: TimeInterval = 0.55) {
        guard !colours.isEmpty else { return }
        let from = F3(Float(at.x), 0.3, -Float(at.y))
        for i in 0..<count {
            let node = ToonModels.puff(colours[i % colours.count])
            let a = Float.random(in: 0..<(2 * Float.pi))
            let r = speed * Float.random(in: 0.4...1)
            let up = lift * Float.random(in: 0.3...1) + 0.2
            let s = size * Float.random(in: 0.6...1.1)
            node.position = SCNVector3(from.x, from.y, from.z)
            node.scale = SCNVector3(s, s, s)
            effects.addChildNode(node)
            puffs.append(Puff(node: node, from: from, by: F3(cos(a) * r, up, sin(a) * r), size: s, life: life, age: 0))
        }
    }

    private func wobble(_ node: SCNNode) {
        wobbles.removeAll { $0.node === node }
        wobbles.append((node: node, age: 0))
    }

    /// Bursts fly out and shrink; hit things swell and settle; drops fall.
    private func runMotion(_ dt: TimeInterval) {
        var livePuffs: [Puff] = []
        for var puff in puffs {
            puff.age += dt
            let t = Float(min(1, puff.age / puff.life))
            if t >= 1 {
                puff.node.removeFromParentNode()
                continue
            }
            let out: Float = 1 - (1 - t) * (1 - t)
            let p: F3 = puff.from + puff.by * out
            puff.node.position = SCNVector3(p.x, p.y, p.z)
            let k: Float = puff.size * (1 - t * t)
            puff.node.scale = SCNVector3(k, k, k)
            livePuffs.append(puff)
        }
        puffs = livePuffs

        var liveWobbles: [(node: SCNNode, age: Double)] = []
        for var w in wobbles {
            w.age += dt
            let k: Double
            if w.age < 0.05 {
                k = 1 + 0.07 * (w.age / 0.05)
            } else if w.age < 0.17 {
                let t = (w.age - 0.05) / 0.12
                k = 1 + 0.07 * (1 - t) * (1 - t)
            } else {
                w.node.scale = SCNVector3(1, 1, 1)
                continue
            }
            w.node.scale = SCNVector3(Float(k), Float(k), Float(k))
            liveWobbles.append(w)
        }
        wobbles = liveWobbles

        var liveFalls: [(node: SCNNode, age: Double)] = []
        for var f in falls {
            f.age += dt
            let t = min(1, f.age / 0.55)
            f.node.position = SCNVector3(0, Float(7 * (1 - t * t)), 0)
            if t < 1 { liveFalls.append(f) }
        }
        falls = liveFalls
    }
}
