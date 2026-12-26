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
import Metal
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
    static let withheld: Set<Feature> = [.fullArcade]   // one kiosk to a base instead (Dec 2026)   // no arcades at all in 3D: kiosks (Dec 2026)   // poppers in 3D since Dec 2026

    /// Whether the next match should be 3D - the Settings switch.
    static var wanted: Bool { Prefs.render3D }

    // MARK: - Camera, as the HTML had it

    // Steeper and narrower than the HTML's 46 / 34 (Dec 2026: "the angle feels
    // weird compared to 2D"). A flatter camera squashes north-south movement and
    // aiming to 72% of east-west and shows far more ahead than behind. At 60
    // degrees with a 30 degree lens it is 87%, and the player is framed so the
    // ground shown above and below them is equal, as in 2D.
    // Dec 2026 ("elevated a bit more, and slightly more birds eye view, not
    // too much"): 64 degrees, and a longer 25 degree lens - the camera stands
    // further off and higher for the same ground, so the view is calmer and
    // flatter, with less stretch at the edges.
    static let pitch: Float = 64 * .pi / 180
    private static let lens: CGFloat = 25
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
    /// How hard the camera is being knocked about right now. It only ever
    /// dies away (Dec 2026: the screen was "permanently shaking" - overlapping
    /// blasts kept restarting a shake at full strength); see quake.
    private var quakeTrauma: Float = 0
    private var quakeFade: Float = 8
    private var lastQuake: Double = -10
    private static let quakeLife: Double = 0.34

    /// Shakes the camera for a blast at `at`, harder the closer it is to the
    /// middle of the screen.
    private func quake(at: Vec2, strength: Float, life: Double = Stage3D.quakeLife, reach: Float = 13) {
        let dx = Float(at.x) - lookX, dz = -Float(at.y) - lookZ
        let near = max(0, 1 - (dx * dx + dz * dz).squareRoot() / reach)
        guard near > 0.05 else { return }
        // A blast hard on the heels of another only tops the shake up a
        // little, so a run of bombs is felt but never piles up.
        let soon = time - lastQuake < 0.6
        lastQuake = time
        let kick = strength * near * (soon ? 0.4 : 1)
        quakeTrauma = min(0.3, max(quakeTrauma, kick))
        quakeFade = 3 / Float(max(0.1, life))
    }
    private var lastDt: Double = 1.0 / 60
    private var frameParity = false

    /// What the camera can see, roughly: a circle on the ground round the
    /// spot it looks at. Anything outside is hidden, which skips it in the
    /// shadow pass and in SceneKit's own per-node work.
    private var lookX: Float = 0
    private var lookZ: Float = 0
    private var reach: Float = 18
    private var wallsDrawnFor = -1
    /// The reinforced blocks the walls were last built with - see ReinforceSystem.
    private var reinforcedDrawn: Set<GridPoint> = []
    private var wallSignatures: [TeamID: [Int]] = [:]
    /// Walls are meshes per team per square of the map (Dec 2026, "lag
    /// spikes"): one mesh a team meant every block placed, broken or faded
    /// rebuilt the whole base - more of it every minute as bases grew, and
    /// every bot walking past its own wall did it too. Now only the squares
    /// a change touches are rebuilt.
    private static let chunkSize = 8
    private struct WallKey: Hashable { let team: TeamID; let cx: Int; let cy: Int }
    private var wallChunks: [WallKey: SCNNode] = [:]
    private var chunkBuiltAt: [WallKey: Double] = [:]
    /// Squares of other teams' wall that changed while out of sight, rebuilt
    /// when they come into view (Dec 2026, performance).
    private var staleChunks = Set<WallKey>()
    /// How many of other teams' squares are rebuilt in one frame; the rest
    /// wait for the next. Yours always go at once.
    private static let chunkBudget = 3

    /// How long each part of the last sync took, in milliseconds - for
    /// GameScene's slow-frame report (Dec 2026, lag spikes).
    private(set) var lastSyncTimes: [(String, Double)] = []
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

    /// Things easing in and out (Dec 2026: "not so instant"): props popping up
    /// when placed, blocks rising out of the ground, things shrinking away
    /// when they go, a flag running up its pole.
    private enum PopKind { case grow, rise, vanish, raise }
    private struct Pop {
        let node: SCNNode
        let kind: PopKind
        var age: Double
    }
    private var pops: [Pop] = []

    /// Hand-run effects: a node, when it starts, how long it runs, and what it
    /// does at each moment (t from 0 to 1). Removed at the end if it was made
    /// for the effect; left alone if it belongs to something (a figure part).
    private struct FX {
        let node: SCNNode
        let delay: Double
        let life: Double
        var age: Double
        let owned: Bool
        let step: (SCNNode, Double) -> Void
    }
    private var fx: [FX] = []
    private static let growTime: Double = 0.38
    private static let riseTime: Double = 0.32
    private static let vanishTime: Double = 0.22
    private static let raiseTime: Double = 0.9

    /// Blocks rising into place, per team, by map index, and when they began.
    /// They rise as part of the team's one wall, which is rebuilt as they do.
    private var growing: [TeamID: [Int: Double]] = [:]
    /// Other teams' blocks on their way up, each a block of its own that
    /// grows every frame - see syncWalls.
    private var risers: [TeamID: [Int: SCNNode]] = [:]
    /// Risers that have landed, kept a moment for the wall's square to be
    /// rebuilt with them standing, then removed.
    private var landedRisers: [(node: SCNNode, at: Double)] = []

    private var actors: [ActorID: ActorRig] = [:]
    private var items: [GroundItemID: ItemRig] = [:]
    private var boxes: [LootboxID: SCNNode] = [:]
    private var chests: [ChestID: SCNNode] = [:]
    private var arcades: [ArcadeID: SCNNode] = [:]
    private var bullets: [ProjectileID: SCNNode] = [:]
    /// Where each figure's ball was seen to leave the barrel - see fired.
    private var ballStart: [ProjectileID: (dx: Float, dz: Float, h: Double)] = [:]
    private var ballTrailAt: [ProjectileID: Double] = [:]
    private var bombs: [BombID: SCNNode] = [:]
    private var bombTrail: [BombID: Double] = [:]
    private final class FlagRig {
        let holder: SCNNode
        let swing: SCNNode
        let cloth = SCNNode()
        let outline = SCNNode()
        let colour: Col
        let phase: Double
        /// The cloth's own clock - it runs faster while the flag is being taken.
        var clock: Double = 0
        /// The capture ring, while somebody is taking it.
        var ring: SCNNode?
        var ringPieces: [SCNNode] = []
        var ringTeam: TeamID?
        var shownPieces = 0
        var share: Double = 0
        var capturer: TeamID?
        var sparkAt: Double = 0
        /// How far down the pole the flag has been pulled, eased (Dec 2026).
        var lower: Double = 0
        /// Dots flowing from the flag to whoever is taking it.
        var tether: [SCNNode] = []
        var tetherTeam: TeamID?

        init(_ team: TeamID) {
            let made = ToonModels.flag(team)
            holder = made.node
            swing = made.pennant
            colour = Toon.col(RenderPalette.vibrantColour(for: team))
            phase = Double(team.raw) * 1.3
            swing.addChildNode(cloth)
            cloth.addChildNode(outline)
            outline.castsShadow = false
        }
    }
    private var flags: [TeamID: FlagRig] = [:]
    private var ghost: SCNNode?
    /// The ghost's parts that change from frame to frame (Dec 2026).
    private var ghostPad: SCNNode?
    private var ghostModel: SCNNode?
    private var ghostArrows: [SCNNode] = []
    private var ghostValid: Bool?

    /// One of your own defences being carried, by where it stands - its model
    /// hides while the ghost carries it. Set by GameScene (3D only, Dec 2026).
    var carrying: GridPoint?
    /// The wall blocks a tap would reinforce (Dec 2026) - see GameScene's
    /// reinforce assistant. Set before sync; drawn green.
    var reinforceHints: [GridPoint] = []
    /// When you last dropped something from the bar (Dec 2026) - the item
    /// waits a beat for the picture flying out of the slot to reach you, then
    /// leaves your hands. See GameScene.flyFromSlot.
    private var localDropAt: Double = -9
    func expectDrop() { localDropAt = time }
    /// How long the item waits in your hands for the picture from the slot.
    static let dropHandOff: Double = 0.17   // 0.26 -> 0.17 (Dec 2026, quicker)

    /// Something you dropped, touching down: a squash and a small puff.
    private func landed(_ node: SCNNode, at spot: Vec2) {
        animate(node, life: 0.3, owned: false) { node, t in
            let s = Float(sin(t * .pi))
            node.scale = SCNVector3(1 + 0.18 * s, 1 - 0.25 * s, 1 + 0.18 * s)
            if t >= 1 { node.scale = SCNVector3(1, 1, 1) }
        }
        let at = Stage3D.spot(spot)
        let dust = ToonModels.puff(Col(0.9, 0.88, 0.84))
        dust.position = SCNVector3(at.x, 0.06, at.z)
        effects.addChildNode(dust)
        animate(dust, life: 0.45) { node, t in
            let k = Float(0.6 + 1.2 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, k * 0.5, k)
            node.opacity = CGFloat(0.5 * (1 - t))
        }
    }
    private var hintNodes: [GridPoint: SCNNode] = [:]
    /// The gaps a tap on a Walls item would fill (Dec 2026): see-through blocks.
    var buildHints: [GridPoint] = []
    private var buildHintNodes: [GridPoint: SCNNode] = [:]
    private var ghostKey = ""
    private var markers: [SCNNode] = []

    /// Beats a second the disco dances and its lights change to (~130 bpm).
    private static let discoBeat: Double = 2.2

    /// Spots of coloured light turning round on the ground about a figure
    /// running a disco ball, each with a beam of its colour up to the ball,
    /// changing colour on every beat.
    private final class DiscoLights {
        let holder = SCNNode()
        var spots: [SCNNode] = []
        var beams: [SCNNode] = []
        var lastBeat = -1

        init(count: Int) {
            holder.castsShadow = false
            for _ in 0..<count {
                let spot = SCNNode()
                let beam = SCNNode()
                spot.castsShadow = false
                beam.castsShadow = false
                holder.addChildNode(spot)
                holder.addChildNode(beam)
                spots.append(spot)
                beams.append(beam)
            }
        }
    }

    private final class TurretRig {
        let holder = SCNNode()
        let knock = SCNNode()
        let head: SCNNode
        let colour: Col
        var lastCooldown: Double = 0
        /// Health as a share of full, last frame - a turret that goes while
        /// damaged was shot to bits.
        var lastShare: Double = 1
        init(_ team: TeamID) {
            head = ToonModels.turretHead(team)
            colour = Toon.col(RenderPalette.colour(for: team))
            head.position = SCNVector3(0, 0.82, 0)
            knock.name = "knock"
            holder.addChildNode(knock)
            knock.addChildNode(ToonModels.turretBase(team))
            knock.addChildNode(head)
        }
    }
    private var turrets: [TurretID: TurretRig] = [:]

    private final class SpikeRig {
        let holder = SCNNode()
        let teeth = ToonModels.spikeTeeth()
        let sticky: Bool
        var biteAt: Double = -9
        init(_ team: TeamID, sticky: Bool = false, variant: Int = 0) {
            self.sticky = sticky
            if sticky {
                holder.addChildNode(ToonModels.stickyGoo(variant: variant))
            } else {
                holder.addChildNode(ToonModels.spikePlate(team))
                holder.addChildNode(teeth)
            }
        }
    }
    private var spikes: [GridPoint: SpikeRig] = [:]

    private struct Planted {
        let node: SCNNode
        let centre: Vec2
        var kind: ToonModels.Scenery = .rock
        var radius: Double = 1
        var phase: Double = 0
        var base = SCNVector3(0, 0, 0)
    }
    private var scenery: [Planted] = []

    /// Up a watchtower (Dec 2026) - set by GameScene each frame from
    /// World.atLookout. The camera draws back by lookoutZoom while it is.
    var lookout = false
    private var lookoutEase: Float = 0
    static let lookoutZoom: Float = 0.55
    /// Moss on the fort's wall. Off (Dec 2026: "the moss looks bad").
    static let fortMoss = false
    /// The gold ring on each tower's lookout spot.
    private var lookoutRings: [SCNNode] = []
    /// The windmill's sails, turning (Dec 2026).
    private var mills: [SCNNode] = []

    /// The water, beach and mountain of a round map (Dec 2026) - see
    /// WorldDressing.
    private let dressing = WorldDressing()

    /// How many How to Play pictures are alive - while any are, items are
    /// pictured in 3D there too (ItemArt).
    static private(set) var pictures = 0
    private var isPicture = false

    deinit {
        if isPicture { Stage3D.pictures -= 1 }
    }

    // MARK: Frosted, behind the menu (Dec 2026)
    //
    // Heath: "i want the blur back but it needs to be smooth". Drawing the
    // world off screen to blur it was choppy, so the live view is frosted by
    // the system instead - a blur view over the SceneKit view, composited by
    // the GPU every frame at no cost to the game loop. Its strength is set
    // by running the blur's own fade-in only part of the way (frostAmount).

    private var frostView: UIVisualEffectView?
    private var frostAnimator: UIViewPropertyAnimator?
    private var frostWatch: NSObjectProtocol?
    /// How much of the full system blur: 0 none, 1 full.
    private static let frostAmount: CGFloat = 0.22   // 0.32 was "slightly too blurred"

    private func frost(_ on: Bool) {
        frostAnimator?.stopAnimation(true)
        frostAnimator = nil
        frostView?.removeFromSuperview()
        frostView = nil
        guard on, let view else { return }
        // A paused animator can run to the end while the app is away, leaving
        // the full blur; set it again on the way back.
        if frostWatch == nil {
            frostWatch = NotificationCenter.default.addObserver(
                forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
                guard let self, self.inMenu else { return }
                self.frost(true)
            }
        }
        let effect = UIVisualEffectView(effect: nil)
        effect.frame = view.bounds
        effect.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        effect.isUserInteractionEnabled = false
        view.addSubview(effect)
        let animator = UIViewPropertyAnimator(duration: 1, curve: .linear) {
            effect.effect = UIBlurEffect(style: .light)
        }
        animator.pausesOnCompletion = true
        animator.fractionComplete = Stage3D.frostAmount
        frostView = effect
        frostAnimator = animator
    }

    /// The game's own is `shared`; How to Play makes one per picture.
    init() {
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
        light.shadowMapSize = CGSize(width: 1536, height: 1536)
        light.shadowSampleCount = 2
        light.shadowRadius = 1.5
        light.automaticallyAdjustsShadowProjection = true
        light.maximumShadowDistance = Stage3D.matchShadowReach   // the camera stands further off since the 25 degree lens
        sun.light = light
        sun.position = SCNVector3(L.x * 20, L.y * 20, L.z * 20)
        sun.look(at: SCNVector3(0, 0, 0))
        scene.rootNode.addChildNode(sun)

        let fill = SCNLight()
        fill.type = .ambient
        fill.color = UIColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
        ambient.light = fill
        sunBase = light.color as? UIColor ?? .white
        ambientBase = fill.color as? UIColor ?? .white
        scene.rootNode.addChildNode(ambient)

        scene.rootNode.addChildNode(content)
        scene.rootNode.addChildNode(effects)
        overlay.zPosition = -20
    }

    /// For a picture inside SpriteKit (How to Play, Dec 2026: "I want the how
    /// to play tutorials to be in 3D"): rendered off screen and handed to a
    /// sprite as its texture. (An SK3DNode was tried first: it drew nothing in
    /// a crop node, upside down out of one, and upset the sprites drawn after
    /// it.) No name tags there.
    /// `picture` false for the menu's backdrop: drawn the same way, but it is
    /// not a How to Play picture (item art, camera distance).
    func attach(to sprite: SKSpriteNode, size: CGSize, picture: Bool = true) {
        if picture, !isPicture {
            isPicture = true
            Stage3D.pictures += 1
        }
        if picture {
            // Its own lights to day. The toon tint is shared by every scene,
            // so it goes back to the setting's straight away, and is only
            // daylight for the moment each picture is taken - see drawPicture.
            forcedTime = .day
            applyTime()
            ToonMaterials.setTint(Stage3D.timeOfDay.tint)
        }
        guard let device = MTLCreateSystemDefaultDevice() else { return }
        let renderer = SCNRenderer(device: device, options: nil)
        renderer.scene = scene
        renderer.pointOfView = cameraNode
        renderer.autoenablesDefaultLighting = false
        pictureRenderer = renderer
        pictureSprite = sprite
        viewSize = size
    }

    private var pictureRenderer: SCNRenderer?
    private weak var pictureSprite: SKSpriteNode?

    /// Renders the picture and puts it on its sprite.
    func drawPicture(pixelsPerPoint: CGFloat = 2) {
        guard let renderer = pictureRenderer, let sprite = pictureSprite, viewSize.width > 0 else { return }
        let pixels = CGSize(width: viewSize.width * pixelsPerPoint, height: viewSize.height * pixelsPerPoint)
        let shared = ToonMaterials.tint
        if let forced = forcedTime, forced.tint != shared { ToonMaterials.setTint(forced.tint) }
        let image = renderer.snapshot(atTime: time, with: pixels, antialiasingMode: .multisampling2X)
        if ToonMaterials.tint != shared { ToonMaterials.setTint(shared) }
        sprite.texture = SKTexture(image: image)
        sprite.size = viewSize
    }

    /// The SceneKit view, made by GameViewController behind the SpriteKit one.
    func attach(_ view: SCNView) {
        self.view = view
        view.scene = scene
        view.pointOfView = cameraNode
        view.backgroundColor = RenderPalette.background
        view.antialiasingMode = .multisampling2X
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

    /// Who began it - the menu or a match (Dec 2026). Scenes come and go in
    /// either order, so one ending must not end the other's: leaving a match
    /// for the menu was blanking the menu's world.
    private weak var holder: AnyObject?
    /// Behind the menu: blurred, and not the match's camera distance.
    private(set) var inMenu = false
    /// How far back a match's camera stands, so How to Play's pictures can
    /// stand as far back and zoom in with the lens - the same perspective as
    /// the game, not a close-up's stronger one.
    private static var matchDistance: Float = 22

    func begin(map: TileMap, biomes: BiomeMap, claims: [TeamID: BaseClaim], trees: [TreePatch],
               pois: [POI] = [], river: River? = nil, by owner: AnyObject? = nil, menu: Bool = false) {
        holder = owner
        inMenu = menu
        frost(menu)
        reset()
        var shore: ToonIsland.Shore?
        if let rim = map.rim, let cove = rim.cove { shore = ToonIsland.Shore(rim: rim, cove: cove) }
        content.addChildNode(ground(map: map, biomes: biomes, claims: claims, shore: shore))
        plant(trees, biomes: biomes, shore: shore)
        buildPOIs(pois, mapSize: (map.width, map.height))
        buildBridges(river)
        dressing.build(map: map, river: river, shore: shore, shade: { Stage3D.contactShade() })
        content.addChildNode(dressing.root)
        Stage3D.prepareModels()
        isActive = true
        time = 0
        view?.isHidden = false
        applyTime()
        readyToDraw()
    }

    private static var readied = false
    /// The match's World.emptyHanded, for the figure on the results stage.
    private var emptyHanded = false

    /// Everything handed to the GPU now, under the black intro cover (Dec 2026,
    /// lag spikes). SceneKit otherwise leaves a model's upload, and building
    /// the shader for a kind of material, until the first frame it is on the
    /// screen - so the first walk up to the mountain, the beach or a new
    /// pickup was a hitch each.
    private func readyToDraw() {
        guard let view else { return }
        _ = view.prepare(content, shouldAbortBlock: nil)
        guard !Stage3D.readied else { return }
        Stage3D.readied = true
        for model in ToonModels.built { _ = view.prepare(model, shouldAbortBlock: nil) }
    }

    func end(by owner: AnyObject? = nil) {
        if let owner, let held = holder, held !== owner { return }
        guard isActive else { return }
        holder = nil
        inMenu = false
        frost(false)
        isActive = false
        reset()
        view?.isHidden = true
    }

    private func reset() {
        quakeTrauma = 0
        lastQuake = -10
        hideStage()
        for child in content.childNodes { child.removeFromParentNode() }
        for child in effects.childNodes { child.removeFromParentNode() }
        overlay.removeAllChildren()
        overlay.removeFromParent()
        damagePops.removeAll()
        wallChunks.removeAll()
        staleChunks.removeAll()
        chunkBuiltAt.removeAll()
        wallSignatures.removeAll()
        actors.removeAll()
        items.removeAll()
        boxes.removeAll()
        chests.removeAll()
        arcades.removeAll()
        bullets.removeAll()
        ballStart.removeAll()
        ballTrailAt.removeAll()
        bombs.removeAll()
        bombTrail.removeAll()
        treasureGlint.removeAll()
        flags.removeAll()
        markers.removeAll()
        turrets.removeAll()
        chestRim = nil
        chestPointer = nil
        rimmed = nil
        chestLids.removeAll()
        clouds.removeAll()
        openChest = nil
        propBars.removeAll()
        darkProps.removeAll()
        darkCopies.removeAll()
        arcadeTops.removeAll()
        ticketSpurt.removeAll()
        // Times on the last match's clock, which starts again from nought.
        emitTimers.removeAll()
        paidOutAt.removeAll()
        lastDispense.removeAll()
        spikes.removeAll()
        scenery.removeAll()
        dressing.clear()
        kiosks.removeAll()
        guideNode = nil
        guide = nil
        kioskLit = nil
        kioskBounceAt = -9
        kioskRim = nil
        kioskPointer = nil
        puffs.removeAll()
        wobbles.removeAll()
        falls.removeAll()
        pops.removeAll()
        growing.removeAll()
        risers.removeAll()
        landedRisers.removeAll()
        fade.removeAll()
        builtLevels.removeAll()
        fx.removeAll()
        ghost = nil
        ghostKey = ""
        wallsDrawnFor = -1
        reinforcedDrawn = []
        hintNodes = [:]
        buildHintNodes = [:]
    }

    /// The 2D map picture - one pixel a tile, the checker, the darker edge -
    /// with each base's claim tint laid on, as one nearest-filtered plane.
    private func ground(map: TileMap, biomes: BiomeMap, claims: [TeamID: BaseClaim], shore: ToonIsland.Shore?) -> SCNNode {
        let o = TileMapRenderer.overhang
        let width = map.width + o * 2, height = map.height + o * 2
        if Stage3D.smoothGround,
           let smooth = Stage3D.smoothGround(TileMapRenderer().bakeImage(of: map, biomes: biomes, plain: map.rim != nil), map: map, claims: claims, width: width, height: height) {
            return groundPlane(smooth, map: map, width: width, height: height, smooth: true)
        }
        return groundPlane(groundPicture(map: map, biomes: biomes, claims: claims, shore: shore),
                           map: map, width: width, height: height, smooth: false)
    }

    /// The picture on the ground: the biomes, the beach and each base's colour.
    private func groundPicture(map: TileMap, biomes: BiomeMap, claims: [TeamID: BaseClaim],
                               shore: ToonIsland.Shore?) -> UIImage {
        let o = TileMapRenderer.overhang
        let width = map.width + o * 2, height = map.height + o * 2
        let base = TileMapRenderer().bakeImage(of: map, biomes: biomes, plain: map.rim != nil,
                                                 sand: shore?.isSand)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: width, height: height), format: format).image { context in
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
    }

    /// Dec 2026 ("move from the pixel grid look ... into a more 3d friendly
    /// floor"): no checker, soft blends between biomes, a gentle mottle, and
    /// each base's ground a soft-cornered tint with a line round it. False
    /// brings back the 2D map picture.
    private static let smoothGround = false

    /// Pixels a tile in the smooth ground.
    private static let groundDetail = 8

    private static func smoothGround(_ base: UIImage, map: TileMap, claims: [TeamID: BaseClaim],
                                     width: Int, height: Int) -> UIImage? {
        guard let cg = base.cgImage else { return nil }
        // The 2D picture read back one pixel a tile, and each tile averaged
        // with its neighbours - the checker goes, the biomes stay.
        var raw = [UInt8](repeating: 0, count: width * height * 4)
        let space = CGColorSpaceCreateDeviceRGB()
        let read: Bool = raw.withUnsafeMutableBytes { bytes in
            guard let ctx = CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: width * 4, space: space,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return false }
            ctx.interpolationQuality = .none
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard read else { return nil }
        var soft = [UInt8](repeating: 255, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                var sum = (0, 0, 0), count = 0
                for dy in -1...1 {
                    for dx in -1...1 {
                        let px = min(width - 1, max(0, x + dx)), py = min(height - 1, max(0, y + dy))
                        let i = (py * width + px) * 4
                        sum.0 += Int(raw[i])
                        sum.1 += Int(raw[i + 1])
                        sum.2 += Int(raw[i + 2])
                        count += 1
                    }
                }
                let i = (y * width + x) * 4
                soft[i] = UInt8(sum.0 / count)
                soft[i + 1] = UInt8(sum.1 / count)
                soft[i + 2] = UInt8(sum.2 / count)
            }
        }
        let small: CGImage? = soft.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: width, height: height, bitsPerComponent: 8,
                      bytesPerRow: width * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }
        guard let small else { return nil }

        // A low mottle, the same every match.
        let nw = max(2, width / 3), nh = max(2, height / 3)
        var noise = [UInt8](repeating: 255, count: nw * nh * 4)
        var seed: UInt32 = 0x2F6B_1D3
        for i in 0..<(nw * nh) {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            let v = UInt8(118 + Int((seed >> 24) % 20))
            noise[i * 4] = v
            noise[i * 4 + 1] = v
            noise[i * 4 + 2] = v
        }
        let mottle: CGImage? = noise.withUnsafeMutableBytes { bytes in
            CGContext(data: bytes.baseAddress, width: nw, height: nh, bitsPerComponent: 8,
                      bytesPerRow: nw * 4, space: space,
                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)?.makeImage()
        }

        let p = CGFloat(groundDetail)
        let o = TileMapRenderer.overhang
        let size = CGSize(width: CGFloat(width) * p, height: CGFloat(height) * p)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            let gc = context.cgContext
            gc.interpolationQuality = .high
            // CGContext draws images bottom-up; UIKit's renderer context is top-down.
            gc.saveGState()
            gc.translateBy(x: 0, y: size.height)
            gc.scaleBy(x: 1, y: -1)
            gc.draw(small, in: CGRect(origin: .zero, size: size))
            if let mottle {
                gc.setBlendMode(.softLight)
                gc.setAlpha(0.5)
                gc.draw(mottle, in: CGRect(origin: .zero, size: size))
                gc.setBlendMode(.normal)
                gc.setAlpha(1)
            }
            gc.restoreGState()
            for (team, claim) in claims {
                let colour = RenderPalette.colour(for: team)
                let rect = CGRect(x: CGFloat(claim.origin.col + o) * p,
                                  y: CGFloat(map.height + o - claim.origin.row - claim.size) * p,
                                  width: CGFloat(claim.size) * p, height: CGFloat(claim.size) * p)
                let shape = UIBezierPath(roundedRect: rect, cornerRadius: p * 0.8)
                colour.withAlphaComponent(ClaimRenderer.tintAlpha).setFill()
                shape.fill()
                colour.withAlphaComponent(0.55).setStroke()
                shape.lineWidth = p * 0.14
                shape.stroke()
            }
        }
    }

    private func groundPlane(_ picture: UIImage, map: TileMap, width: Int, height: Int, smooth: Bool) -> SCNNode {
        let plane = SCNPlane(width: CGFloat(width), height: CGFloat(height))
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = picture
        material.diffuse.magnificationFilter = smooth ? .linear : .nearest
        material.diffuse.minificationFilter = smooth ? .linear : .nearest
        material.diffuse.mipFilter = smooth ? .linear : .none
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
        _ = ToonModels.figureBody()
        for tier in HelmetTier.allCases { _ = ToonModels.helmetNode(tier) }
        for helmet in [false, true] {
            _ = ToonModels.eyeWhites(helmet: helmet)
            _ = ToonModels.pupils(helmet: helmet)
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
        for team in TeamID.all {
            _ = ToonModels.teamRing(team)
            _ = ToonModels.turretBase(team)
            _ = ToonModels.turretHead(team)
            _ = ToonModels.spikePlate(team)
        }
        _ = ToonModels.spikeTeeth()
        // And everything else that turns up mid-match, built now rather than
        // on the frame it first appears (Dec 2026, lag spikes): the rest of
        // the pickups, the kiosk, the parachute, and the bits bursts are made
        // of in the colours they use.
        let more: [ItemType] = [.stink, .foam, .popper, .spikes, .turret]
        for type in more { _ = ToonModels.pickup(type) }
        _ = ToonModels.kiosk()
        _ = ToonModels.parachute()
        _ = ToonModels.pointer()
        _ = ToonModels.plus()
        let burstColours = RenderPalette.confetti.map { Toon.col($0) }
            + [Toon.col(RenderPalette.blast), Toon.col(RenderPalette.treasure), Toon.col(RenderPalette.projectile)]
        for colour in burstColours {
            _ = ToonModels.paper(colour)
            _ = ToonModels.spark(colour)
            _ = ToonModels.star(colour)
            _ = ToonModels.puff(colour)
            _ = ToonModels.chip(colour)
        }
        ToonIcons.prepare()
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
        lastDt = dt

        var times: [(String, Double)] = []
        var mark = CACurrentMediaTime()
        func lap(_ name: String) {
            let now = CACurrentMediaTime()
            times.append((name, (now - mark) * 1000))
            mark = now
        }
        aim(camera: camera, shake: shake, screenHeight: sk.size.height, world: world, dt: dt)
        syncWalls(world, dt: dt); lap("walls")
        syncActors(world, dt: dt); lap("people")
        syncItems(world); lap("items")
        syncBoxes(world)
        syncChests(world)
        syncArcades(world); lap("props")
        syncBullets(world)
        syncBombs(world); lap("shots")
        syncFlags(world); lap("flags")
        syncGas(world); lap("gas")
        syncScenery(world)
        syncKiosks(world)
        syncTurrets(world)
        syncSpikes(world); lap("scenery")
        syncGhost(wanted)
        syncReinforceHints()
        syncBuildHints()
        syncMarkers(shown)
        syncTags(world, scene: sk, dt: dt); lap("tags")
        syncAtmosphere(world)
        syncGuide()
        syncRaidMark()
        syncDamage(scene: sk)
        syncStage(dt); lap("overlay")
        runMotion(dt); lap("effects")
        lastSyncTimes = times
    }

    /// The camera as last placed, for projecting by hand. Asking SceneKit
    /// (projectPoint) waits for its render thread to let go of the scene -
    /// several times a frame, that was the game waiting on the GPU.
    private var camPos = F3(0, 10, 10)
    private var viewSize = CGSize(width: 1, height: 1)

    /// Locked on the player, who is always dead centre (Dec 2026). A camera
    /// that eased behind, leaned ahead and zoomed with the fighting was tried
    /// and made fights harder: where you are on screen has to be a constant.
    private func aim(camera: SKCameraNode, shake: CGPoint, screenHeight: CGFloat, world: World, dt: TimeInterval) {
        // On the results stage the camera is the stage's - see showStage.
        if stageRoot != nil {
            placeStageCamera()
            return
        }
        let focus = GridGeometry.position(for: camera.position)
        let jolt = GridGeometry.position(for: shake)
        var target = F3(Float(focus.x - jolt.x), Stage3D.targetHeight, -Float(focus.y - jolt.y))
        // A blast close by knocks the camera about for a moment (the 2D shake
        // moves the world layer, which a 3D match hides).
        if quakeTrauma > 0 {
            let a = quakeTrauma
            target.x += a * Float(sin(time * 71))
            target.z += a * 0.7 * Float(cos(time * 59))
            // Dies away on its own every frame, and is gone once it is tiny.
            quakeTrauma *= exp(-quakeFade * Float(dt))
            if quakeTrauma < 0.004 { quakeTrauma = 0 }
        }
        let tilesTall = Float(screenHeight * camera.yScale / GridGeometry.length(ofTiles: 1))
        let p = Stage3D.pitch
        let half = Float(Stage3D.lens) * .pi / 360

        // Far enough back to show the same height of ground as the 2D camera.
        var distance = max(6, tilesTall * Stage3D.framing * sin(p) / (2 * tan(half)))
        if isPicture {
            // How to Play (Dec 2026: "same camera perspective as the game"):
            // as far back as a match, zoomed in with the lens instead.
            distance = Stage3D.matchDistance
            let fov = 2 * atan(tilesTall * Stage3D.framing * sin(p) / (2 * distance)) * 180 / .pi
            cameraNode.camera?.fieldOfView = CGFloat(fov)
        } else if !inMenu {
            Stage3D.matchDistance = distance
        }

        // Up a watchtower: drawn back, eased in and out (Dec 2026).
        let lookoutGoal: Float = lookout && !inMenu && !isPicture ? 1 : 0
        lookoutEase += (lookoutGoal - lookoutEase) * min(1, Float(dt) * 2.5)
        if lookoutEase < 0.001 { lookoutEase = 0 }
        distance *= 1 + Stage3D.lookoutZoom * lookoutEase

        camPos = F3(target.x, target.y + distance * sin(p), target.z + distance * cos(p))
        cameraNode.position = SCNVector3(camPos.x, camPos.y, camPos.z)
        cameraNode.eulerAngles = SCNVector3(-p, 0, 0)
        if let bounds = view?.bounds.size, bounds.width > 0, bounds.height > 0 { viewSize = bounds }
        lookX = target.x
        lookZ = target.z
        reach = max(12, tilesTall * 1.6) * (1 + Stage3D.lookoutZoom * lookoutEase)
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

    /// Shown or hidden, written only when it changes: every write is a SceneKit
    /// transaction, even one that says what was already so.
    private static func show(_ node: SCNNode, _ shown: Bool) {
        if node.isHidden == shown { node.isHidden = !shown }
    }

    private static func spot(_ v: Vec2, _ y: Float = 0) -> SCNVector3 {
        SCNVector3(Float(v.x), y, -Float(v.y))
    }

    // MARK: Walls

    private func syncWalls(_ world: World, dt: TimeInterval) {
        let map = world.map
        let width = map.width
        let size = Stage3D.chunkSize
        let mine = world.localPlayer?.team
        var dirty = Set<WallKey>()
        func key(_ team: TeamID, _ index: Int) -> WallKey {
            WallKey(team: team, cx: (index % width) / size, cy: (index / width) / size)
        }
        /// A tile's own square and its neighbours' - its sides and ink depend
        /// on them - marked for rebuilding.
        func touch(_ team: TeamID, _ index: Int) {
            let col = index % width, row = index / width
            for dr in -1...1 {
                for dc in -1...1 {
                    let c = col + dc, r = row + dr
                    guard c >= 0, r >= 0, c < width, r < map.height else { continue }
                    dirty.insert(WallKey(team: team, cx: c / size, cy: r / size))
                }
            }
        }

        if world.mapRevision != wallsDrawnFor {
            wallsDrawnFor = world.mapRevision
            var owned: [TeamID: [Int]] = [:]
            for block in map.blocks { owned[block.owner, default: []].append(block.index) }
            for team in TeamID.all {
                let signature = owned[team] ?? []
                guard wallSignatures[team] != signature else { continue }
                if let old = wallSignatures[team] {
                    // Not on the first build: the walls already standing at the
                    // start of a match just are.
                    let before = Set(old), after = Set(signature)
                    var rising = growing[team] ?? [:]
                    let added = after.subtracting(before)
                    // A whole wall at once (the tutorial's raid target, a base
                    // finished for you) just stands there: dozens of blocks
                    // rising together was a hitch (Dec 2026, tutorial lag).
                    let all = added.count > 3
                    for index in added {
                        // Only rises where it can be seen (Dec 2026,
                        // performance): out of view it is just there.
                        if !all, inView(GridPoint(col: index % width, row: index / width).center, pad: 2) {
                            rising[index] = time
                            // Somebody else's: a block of its own rises every
                            // frame (Dec 2026: "when enemies build bases them
                            // walls are really low FPS building ... it looks
                            // ugly"), and the wall's square is rebuilt only
                            // when it lands - smooth, and still cheap.
                            if team != mine {
                                risers[team, default: [:]][index]?.removeFromParentNode()
                                let riser = block(team, at: index, width: width)
                                riser.scale = SCNVector3(1, 0.01, 1)
                                risers[team, default: [:]][index] = riser
                            }
                        }
                        touch(team, index)
                    }
                    for index in before.subtracting(after) {
                        rising[index] = nil
                        risers[team]?[index]?.removeFromParentNode()
                        risers[team]?[index] = nil
                        if inView(GridPoint(col: index % width, row: index / width).center, pad: 2) {
                            vanish(block(team, at: index, width: width))
                        }
                        touch(team, index)
                    }
                    growing[team] = rising.isEmpty ? nil : rising
                } else {
                    for index in signature { dirty.insert(key(team, index)) }
                }
                wallSignatures[team] = signature
            }
        }

        // Reinforced blocks (Dec 2026): a square rebuilt when one is bolted on.
        if world.reinforced != reinforcedDrawn {
            for tile in world.reinforced.symmetricDifference(reinforcedDrawn) {
                if let owner = map[tile].blockOwner { touch(owner, tile.row * width + tile.col) }
            }
            // The moment it goes on (Dec 2026: "a bit or an animation when
            // upgrading walls"): each new block slams on in turn.
            let added = world.reinforced.subtracting(reinforcedDrawn)
                .sorted { ($0.row, $0.col) < ($1.row, $1.col) }
            if time > 0.5 {
                for (index, tile) in added.enumerated() {
                    guard let owner = map[tile].blockOwner, inView(tile.center, pad: 1) else { continue }
                    reinforcePop(tile, team: owner, delay: Double(index) * 0.07)
                }
            }
            reinforcedDrawn = world.reinforced
        }

        // Landed risers go once their square has had time to be rebuilt
        // (it may wait a few frames for the build budget).
        landedRisers.removeAll { landed in
            guard time - landed.at > 0.25 else { return false }
            landed.node.removeFromParentNode()
            return true
        }

        // Rising blocks: rebuilt as they rise - yours every frame, the others'
        // a dozen times a second - and once more when they land.
        var heights: [TeamID: [GridPoint: Float]] = [:]
        for (team, rising) in growing {
            var still = rising
            for (index, start) in rising {
                let t = (time - start) / Stage3D.riseTime
                if t >= 1 {
                    still[index] = nil
                    touch(team, index)
                    if let riser = risers[team]?[index] {
                        // Swapped for the wall itself on the frame the square
                        // is rebuilt with it standing.
                        landedRisers.append((riser, time))
                        risers[team]?[index] = nil
                    }
                    continue
                }
                let tile = GridPoint(col: index % width, row: index / width)
                // Eased, with no overshoot (Dec 2026, "even more seamless"):
                // a block that sprang up past its neighbours stood proud of
                // the wall for a moment, outlined all round.
                let height = Float(max(0.01, Stage3D.cubicOut(t)))
                if team == mine {
                    heights[team, default: [:]][tile] = height
                    touch(team, index)
                } else if let riser = risers[team]?[index] {
                    // Left out of its square while it rises; its own block grows.
                    heights[team, default: [:]][tile] = 0.001
                    riser.scale = SCNVector3(1, height, 1)
                } else {
                    heights[team, default: [:]][tile] = height
                }
            }
            growing[team] = still.isEmpty ? nil : still
        }

        // Walls fading round people: only the squares whose fade changed.
        for (team, indices) in updateFade(world, dt: dt) {
            for index in indices { dirty.insert(key(team, index)) }
        }

        // Out of sight, out of the scene; and other teams' squares that
        // changed out of sight wait until they are back in it. A few of theirs
        // a frame at most - early on every bot is building at once, and each
        // square is a mesh, its outline and an upload (Dec 2026, lag spikes).
        func chunkInView(_ chunk: WallKey) -> Bool {
            inView(Vec2(x: (Double(chunk.cx) + 0.5) * Double(size), y: (Double(chunk.cy) + 0.5) * Double(size)),
                   pad: Float(size))
        }
        for (chunk, node) in wallChunks {
            let shown = chunkInView(chunk)
            if node.isHidden == shown { node.isHidden = !shown }
        }
        for chunk in staleChunks where chunkInView(chunk) {
            staleChunks.remove(chunk)
            dirty.insert(chunk)
        }
        var spent = 0
        for chunk in dirty where chunk.team != mine {
            if !chunkInView(chunk) || spent >= Stage3D.chunkBudget {
                dirty.remove(chunk)
                staleChunks.insert(chunk)
            } else {
                spent += 1
            }
        }

        guard !dirty.isEmpty else { return }
        for chunk in dirty {
            wallChunks[chunk]?.removeFromParentNode()
            wallChunks[chunk] = nil
            chunkBuiltAt[chunk] = time
            let cols = chunk.cx * size ..< (chunk.cx + 1) * size
            let rows = chunk.cy * size ..< (chunk.cy + 1) * size
            let rising = heights[chunk.team] ?? [:]
            let levels = builtLevels[chunk.team] ?? [:]

            // Solid, plus the stretch fading round people in up to three steps
            // of see-through - each its own mesh, built knowing the whole wall
            // so there is no seam between them (or between squares).
            let container = SCNNode()
            if let solid = ToonModels.walls(of: chunk.team, in: map, rising: rising, cols: cols, rows: rows,
                                            include: { levels[$0.row * width + $0.col] == nil },
                                            reinforced: world.reinforced) {
                container.addChildNode(solid)
            }
            var used = Set<Int>()
            for row in rows where row < map.height {
                for col in cols where col < width {
                    if let level = levels[row * width + col] { used.insert(level) }
                }
            }
            for level in used.sorted() {
                guard let part = ToonModels.walls(of: chunk.team, in: map, rising: rising, cols: cols, rows: rows,
                                                  include: { levels[$0.row * width + $0.col] == level },
                                                  reinforced: world.reinforced) else { continue }
                part.opacity = Stage3D.fadeOpacity[level]
                part.castsShadow = true
                container.addChildNode(part)
            }
            guard !container.childNodes.isEmpty else { continue }
            content.addChildNode(container)
            wallChunks[chunk] = container
        }
    }

    // MARK: Walls round you fade (Dec 2026)

    /// Walls you are in, or just in front of you on screen, fade see-through
    /// - on your screen only, like the bushes in Brawl Stars - so you can see
    /// yourself walk through your own wall and never lose yourself behind one.
    /// The wall is still a wall: the rules, and everybody else's view, are the same.
    private var fade: [TeamID: [Int: Float]] = [:]
    private var builtLevels: [TeamID: [Int: Int]] = [:]
    private static let fadeOpacity: [CGFloat] = [0.3, 0.5, 0.75]
    private static let fadeTo: Float = 0.3

    /// Jelly walls instead of see-through ones (Dec 2026 trial: "absorb into
    /// the base like jelly when entering and leaving ... see if this looks
    /// better"). False brings back the fade.
    static let jellyWalls = true

    private static func fadeLevel(_ value: Float) -> Int? {
        value < 0.4 ? 0 : (value < 0.62 ? 1 : (value < 0.88 ? 2 : nil))
    }

    /// Eases each nearby block towards see-through and the rest back to solid.
    /// Returns the teams whose wall needs rebuilding for it.
    private func updateFade(_ world: World, dt: TimeInterval) -> [TeamID: Set<Int>] {
        guard !Stage3D.jellyWalls else { return [:] }
        let map = world.map
        // Only a wall's OWN side makes it fade (Dec 2026: "enemy walls should
        // never go transparent when the player walks near"): each figure fades
        // its own team's wall where it is going through, and nobody else's.
        // An unseen enemy fades nothing, or the wall would give them away.
        var zone: [TeamID: Set<Int>] = [:]
        for (id, actor) in world.actors where actor.isAlive && !actor.isOut {
            guard id == world.localPlayerID || !actor.isHidden else { continue }
            // Only where the camera can see: a bot pottering round its base
            // off screen was rebuilding walls nobody could see.
            guard inView(actor.position, pad: 3) else { continue }
            let px = actor.position.x, py = actor.position.y
            let c0 = Int(floor(px - 1.3)), c1 = Int(floor(px + 1.3))
            let r0 = Int(floor(py - 1.8)), r1 = Int(floor(py + 0.7))
            for row in r0...r1 {
                for col in c0...c1 {
                    let cx = Double(col) + 0.5, cy = Double(row) + 0.5
                    // Across them, and south of them - between them and the camera.
                    guard abs(cx - px) < 1.3, cy - py < 0.7, cy - py > -1.8 else { continue }
                    if map[GridPoint(col: col, row: row)].blockOwner == actor.team {
                        zone[actor.team, default: []].insert(row * map.width + col)
                    }
                }
            }
        }

        var changed: [TeamID: Set<Int>] = [:]
        for team in TeamID.all {
            let wanted = zone[team] ?? []
            var current = fade[team] ?? [:]
            for index in wanted where current[index] == nil { current[index] = 1 }
            guard !current.isEmpty || builtLevels[team] != nil else { continue }
            var levels: [Int: Int] = [:]
            for (index, value) in current {
                let near = wanted.contains(index)
                let goal: Float = near ? Stage3D.fadeTo : 1
                let rate: Double = near ? 10 : 5
                let next = value + (goal - value) * Float(1 - exp(-dt * rate))
                if !near, next > 0.97 {
                    current[index] = nil
                    continue
                }
                current[index] = next
                if let level = Stage3D.fadeLevel(next) { levels[index] = level }
            }
            fade[team] = current.isEmpty ? nil : current
            let old = builtLevels[team] ?? [:]
            if levels != old {
                var moved = Set<Int>()
                for (index, level) in levels where old[index] != level { moved.insert(index) }
                for index in old.keys where levels[index] == nil { moved.insert(index) }
                changed[team] = moved
                builtLevels[team] = levels.isEmpty ? nil : levels
            }
        }
        return changed
    }

    /// A single block standing on its own tile.
    private func block(_ team: TeamID, at index: Int, width: Int) -> SCNNode {
        let node = ToonModels.wallBlock(team)
        let col = index % width, row = index / width
        node.position = SCNVector3(Float(col) + 0.5, 0, -(Float(row) + 0.5))
        content.addChildNode(node)
        return node
    }

    /// Pops a newly placed thing up into being.
    private func appear(_ node: SCNNode) {
        guard time > 0.5 else { return }    // not the things already there at the start
        node.scale = SCNVector3(0.001, 0.001, 0.001)
        pops.append(Pop(node: node, kind: .grow, age: 0))
    }

    /// Shrinks something away and then removes it.
    private func vanish(_ node: SCNNode) {
        pops.removeAll { $0.node === node }
        pops.append(Pop(node: node, kind: .vanish, age: 0))
    }

    // MARK: Figures

    private final class ActorRig {
        let holder = SCNNode()
        let lift = SCNNode()
        let turn = SCNNode()
        /// Squash, stretch and the side-to-side waddle, all about the feet, so
        /// the figure never dips into the ground.
        let waddle = SCNNode()
        let figure = SCNNode()
        var body = SCNNode()
        let eyes = SCNNode()
        var whites = SCNNode()
        let pupilTurn = SCNNode()
        let pupilBlink = SCNNode()
        /// Happy arches in place of the eyes while celebrating (Dec 2026).
        var happy = SCNNode()
        var beamUntil: Double = 0
        var beaming = false
        var wasGlad = false
        var cheerAt: Double = 0
        /// Jelly walls (Dec 2026): standing in your own wall, when that last
        /// changed.
        var inWall = false
        var jellyAt: Double = -9
        /// Turned to the camera until then - raids and wins (Dec 2026).
        var faceCameraUntil: Double = 0
        var pupils = SCNNode()
        let gunPivot = SCNNode()
        var gun = SCNNode()
        let floor = SCNNode()
        var helmet: SCNNode?
        /// Reactions played on top of the walk - a perk's spring, a helmet's
        /// landing - between the waddle and the figure, so nothing per-frame
        /// writes over them.
        let react = SCNNode()
        /// The power-up being run, shown as its own little model: a disco ball
        /// over the head, a candy circling.
        var badge: SCNNode?
        var badgePerk: Perk?
        var auraBeat: Int?
        var lastHealth: Int?
        /// How far into foam the figure has faded: 1 out of it.
        var foamAlpha: Double = 1
        /// Whether the outline shells are off while the figure is see-through.
        var shellsHidden = false
        /// The goo round the feet while stuck in a sticky trap.
        var goo: SCNNode?
        /// When an invisible figure last gave off a glint.
        var invisTick: Double = 0
        /// When the last poison bubble rose.
        var poisonTick: Double = 0
        var disco: Double = 0
        var discoLights: DiscoLights?
        /// Strength's bulk, eased in and out.
        var power: Double = 0
        /// Whatever a power-up hangs on the figure while it runs (the
        /// resistance bubble), and the clocks its effects keep.
        var perkFX: SCNNode?
        var perkTick: Double = 0
        /// When a runner last kicked up some dust.
        var runTick: Double = 0
        /// Speed's streak: the band itself, and where the figure has been
        /// over the last moment - see speedTrail.
        var trail: SCNNode?
        var trailPoints: [(at: SCNVector3, time: Double)] = []
        var perkPulse = -1

        var darkUntil: Double = 0
        var healUntil: Double = 0
        /// Poisoned: a sickly green while standing in stink gas.
        var sickUntil: Double = 0
        /// How sick the figure looks, eased.
        var sickness: Double = 0
        /// Which look the body and helmet have on: 0 normal, 1 hit, 2 healed.
        var look = 0
        /// While darkened: the nodes and the geometry to put back.
        var lit: [(node: SCNNode, geometry: SCNGeometry)] = []
        var tier: HelmetTier?
        var blaster: BlasterTier?
        var facing: Double?
        var walkPhase: Double = 0
        var stillness: Double = 1
        /// The blaster's own motion (Dec 2026: "doesn't even feel like the
        /// player is holding them"): where it points, which hand, how raised,
        /// the recoil left over, and the barrel's tip in the gun's own space.
        var gunYaw: Double?
        var gunSide: Double = 1
        var ready: Double = 0
        var kick: Double = 0
        var kickVel: Double = 0
        var gunYawVel: Double = 0
        var punch: Double = 0
        var lastShotAt: Double = -9
        var tip = SCNVector3(0.4, 0, 0)
        var lastPosition: Vec2?
        let phase: Double

        // The 2D tag and bar over the head.
        let tag = SKNode()
        let name = SKNode()
        let bar: SKNode
        let fill: SKShapeNode
        var lastName: String?
        var lastFraction: Double = -1

        let team: TeamID

        init(team: TeamID, phase: Double) {
            self.team = team
            self.phase = phase
            let full = GridGeometry.length(ofTiles: 1)
            let made = BarArt.make(full: full, colour: RenderPalette.healthColour(at: 1))
            bar = made.node
            fill = made.fill

            // The team circle on the floor (Dec 2026, after Brawl Stars): a
            // soft disc with a bold rim.
            floor.position = SCNVector3(0, 0.012, 0)
            floor.addChildNode(Stage3D.decal(Stage3D.floorMaterial(team), size: 1.15))
            holder.addChildNode(floor)
            holder.addChildNode(lift)
            lift.addChildNode(turn)
            turn.addChildNode(waddle)
            waddle.addChildNode(react)
            react.addChildNode(figure)
            body = ToonModels.figureBody()
            figure.addChildNode(body)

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

        /// True when it is an upgrade over what was on, for the equip animation.
        @discardableResult
        func dress(_ tier: HelmetTier) -> Bool {
            guard tier != self.tier else { return false }
            let hadHelmet = self.tier.map { $0 != .none }
            let upgraded = self.tier.map { tier > $0 } ?? false
            self.tier = tier
            helmet?.removeFromParentNode()
            helmet = ToonModels.helmetNode(tier)
            if let helmet { figure.addChildNode(helmet) }


            let wearing = tier != .none
            guard hadHelmet != wearing else { return upgraded }
            let ey = ToonModels.eyeY(helmet: wearing)
            eyes.position = SCNVector3(0, ey, 0)
            pupilBlink.position = SCNVector3(0, ey, 0)
            whites.removeFromParentNode()
            whites = ToonModels.eyeWhites(helmet: wearing)
            eyes.addChildNode(whites)
            pupils.removeFromParentNode()
            pupils = ToonModels.pupils(helmet: wearing)
            pupilBlink.addChildNode(pupils)
            happy.removeFromParentNode()
            happy = ToonModels.happyEyes(helmet: wearing)
            happy.isHidden = true
            eyes.addChildNode(happy)
            return upgraded
        }

        /// True when it is an upgrade over what was held.
        @discardableResult
        func arm(_ blaster: BlasterTier) -> Bool {
            guard blaster != self.blaster else { return false }
            let upgraded = self.blaster.map { blaster > $0 } ?? false
            self.blaster = blaster
            gun.removeFromParentNode()
            gun = ToonModels.heldGun(blaster)
            let s = ToonModels.heldGunScale
            gun.scale = SCNVector3(s, s, s)
            gun.position = SCNVector3(0.16, 0, 0)
            gunPivot.addChildNode(gun)
            tip = Stage3D.muzzle(of: gun)
            return upgraded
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
            actors[id]?.trail?.removeFromParentNode()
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
            if rig.dress(actor.helmet) { equipped(rig, item: .helmet(actor.helmet)) }
            if rig.arm(actor.blaster) { equipped(rig, item: .blaster(actor.blaster)) }
            // Empty hands until a blaster is found - see Blaster.startsEmptyHanded.
            emptyHanded = world.emptyHanded
            Stage3D.show(rig.gunPivot, world.isArmed(actor))
            syncPerk(rig, actor: actor, mine: id == world.localPlayerID)

            let mine = id == world.localPlayerID
            // How seen somebody is, eased so nobody pops in and out (Dec 2026:
            // invisibility "switching between completely visible and invis").
            // In foam somebody else fades out of sight; invisible, they are
            // gone - and only half there for a moment when hit, never solid.
            // Yours: a ghost either way.
            let invisible = actor.perk == .invisibility
            let target: Double
            if mine {
                target = actor.inFoam ? 0.45 : (actor.isHidden || invisible ? 0.4 : 1)
            } else if actor.inFoam {
                target = 0
            } else if invisible {
                target = actor.isHidden ? 0 : 0.4
            } else {
                target = actor.isHidden ? 0 : 1
            }
            rig.foamAlpha += (target - rig.foamAlpha) * min(1, lastDt * 6)
            if abs(target - rig.foamAlpha) < 0.01 { rig.foamAlpha = target }
            let shown = actor.isAlive && !actor.isOut && rig.foamAlpha > 0.02 && inView(actor.feet, pad: 1)
            rig.holder.isHidden = !shown
            rig.holder.opacity = CGFloat(rig.foamAlpha)
            // While see-through, no outline shells: a half-clear figure showed
            // its own black shell through itself, shifting as it moved
            // (Dec 2026: "rendering is a bit funky as it moves around").
            let faded = rig.foamAlpha < 0.99
            if faded != rig.shellsHidden {
                rig.shellsHidden = faded
                rig.holder.enumerateHierarchy { node, _ in
                    if node.name == "outline" { node.isHidden = faded }
                }
            }

            // Stuck in a sticky trap (Dec 2026): a puddle of goo round the
            // feet, and a struggle to get loose.
            if actor.stuck > 0, actor.isAlive {
                if rig.goo == nil {
                    let goo = ToonModels.stickyGoo(variant: Int.random(in: 0..<ToonModels.stickyVariants))
                    goo.scale = SCNVector3(0.5, 1, 0.5)
                    rig.holder.addChildNode(goo)
                    rig.goo = goo
                }
                rig.react.eulerAngles.z = Float(0.12 * sin(time * 16))
            } else if let goo = rig.goo {
                vanish(goo)
                rig.goo = nil
                rig.react.eulerAngles.z = 0
            }

            // Poisoned (Dec 2026): standing in stink gas, green bubbles rise
            // off you and pop.
            if actor.isAlive, !rig.holder.isHidden, time - rig.poisonTick >= 0.12,
               world.gasClouds.values.contains(where: { cloud in
                   cloud.kind == .stink && cloud.density > 0.25
                       && (cloud.centre - actor.position).length < cloud.radius * (0.55 + 0.33 * cloud.density)
               }) {
                rig.poisonTick = time
                rig.sickUntil = time + 0.35
                // Every other one a little skull off the head.
                if Bool.random() {
                    skullWisp(at: SCNVector3(Float.random(in: -0.25...0.25), 1.0, 0.1),
                              size: Float.random(in: 0.26...0.34), rise: 0.8, life: 1.1, in: rig.holder)
                }
                let angle = Double.random(in: 0..<(2 * .pi))
                let x = Float(cos(angle) * 0.3), z = Float(sin(angle) * 0.3)
                let start = Float.random(in: 0.2...0.8)
                let bubble = ToonModels.puff(Bool.random() ? Toon.h("#9BE38A") : Toon.h("#6FCB5E"))
                let size = Float.random(in: 0.5...0.9)
                bubble.position = SCNVector3(x, start, z)
                rig.holder.addChildNode(bubble)
                let drift = Float.random(in: -0.1...0.1)
                animate(bubble, life: 0.6) { node, t in
                    node.position = SCNVector3(x + drift * Float(t), start + Float(0.7 * t), z)
                    // Swells, then pops.
                    let k = size * Float(t < 0.8 ? 0.4 + 0.6 * t / 0.8 : max(0.001, 1 - (t - 0.8) / 0.2 * 1.0) * 1.3)
                    node.scale = SCNVector3(k, k, k)
                }
            }

            // An invisible enemy gives itself away now and then: a faint
            // glint where it is, left behind as it moves - so you know one is
            // about, not where to aim.
            if invisible, !mine, actor.isAlive, !actor.inFoam, inView(actor.feet, pad: 1) {
                let moving = rig.stillness < 0.6
                if time - rig.invisTick >= (moving ? 0.22 : 0.6) {
                    rig.invisTick = time + Double.random(in: 0...0.12)
                    let at = actor.feet
                    let x = Float(at.x) + Float.random(in: -0.25...0.25)
                    let z = -Float(at.y) + Float.random(in: -0.2...0.2)
                    let y = Float.random(in: 0.2...1.1)
                    let glint = sparkle(Bool.random() ? Toon.h("#E4E8FF") : Toon.h("#B9C2FF"),
                                        size: Float.random(in: 0.05...0.08))
                    glint.position = SCNVector3(x, y, z)
                    effects.addChildNode(glint)
                    animate(glint, life: 0.6) { node, t in
                        node.position = SCNVector3(x, y + Float(0.25 * t), z)
                        let k = Float(max(0.001, sin(t * .pi))) * 0.8
                        node.scale = SCNVector3(k, k, k)
                        node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(2 * t))
                    }
                }
            }
            // Up on the planks when crossing a bridge; the circle round the feet
            // a moment before the feet, so its edge never slides under them.
            let planks = deck(at: actor.feet)
            rig.holder.position = Stage3D.spot(actor.feet, planks)
            let circle = 0.012 + deck(at: actor.feet, round: 0.6, ramp: 0.3) - planks
            if rig.floor.position.y != circle { rig.floor.position.y = circle }

            // Off the screen, or down: kept in its place and nothing more (Dec
            // 2026, performance). Most of the six are out of sight at any
            // moment, and each was posed in full, two dozen writes a frame.
            guard actor.isAlive, inView(actor.feet, pad: 1) else {
                rig.lastPosition = actor.position
                rig.lastHealth = actor.isAlive ? actor.health : nil
                continue
            }

            let moved = rig.lastPosition.map { (actor.position - $0).length } ?? 0
            rig.lastPosition = actor.position
            if moved < 1.05 { rig.walkPhase += moved * .pi / 1.05 }
            let still: Double = moved > 0.0004 ? 0 : 1
            rig.stillness += (still - rig.stillness) * min(1, dt * 5)

            let t = time + rig.phase
            let s = rig.stillness
            let walking = 1 - s

            // Turned to face where it is shooting, or else where it is going;
            // standing still it keeps its heading and looks around from there.
            // The figure faces +z, so a heading (x, y) on the map is a turn of
            // atan2(x, -y).
            let shooting = actor.shootCooldown > 0 && actor.aim.length > 0.01
            let heading: Vec2? = shooting ? actor.aim : (actor.moveInput.length > 0.1 ? actor.moveInput : nil)
            if let heading, !(rig.beaming || time < rig.faceCameraUntil) {
                let wanted = atan2(heading.x, -heading.y)
                if let current = rig.facing {
                    var turnBy = wanted - current
                    while turnBy > .pi { turnBy -= 2 * .pi }
                    while turnBy < -.pi { turnBy += 2 * .pi }
                    rig.facing = current + turnBy * min(1, dt * 14)
                } else {
                    rig.facing = wanted
                }
            }
            // Celebrating a raid or a win: turned to face the camera, eyes
            // front (Dec 2026: "should look at the camera when celebrating").
            let posing = rig.beaming || time < rig.faceCameraUntil
            if posing, let current = rig.facing {
                var turnBy = -current
                while turnBy > .pi { turnBy -= 2 * .pi }
                while turnBy < -.pi { turnBy += 2 * .pi }
                rig.facing = current + turnBy * min(1, dt * 10)
            }
            let facing = rig.facing ?? 0
            let yaw = posing ? 0 : Stage3D.lookYaw(t) * s
            let lead = posing ? 0 : Stage3D.lookYaw(t + 0.25) * s
            rig.turn.eulerAngles = SCNVector3(0, Float(facing + yaw), 0)
            rig.pupilTurn.eulerAngles = SCNVector3(0, Float((lead - yaw) * 0.9), 0)
            // Poisoned: droopy half-shut eyes and a woozy wobble (Dec 2026:
            // "look sad/sick").
            rig.sickness += ((time < rig.sickUntil ? 1 : 0) - rig.sickness) * min(1, lastDt * 4)
            let b = Float(Stage3D.blink(t) * (1 - 0.5 * rig.sickness))
            rig.eyes.scale = SCNVector3(1, b, 1)
            rig.pupilBlink.scale = SCNVector3(1, b, 1)
            gladEyes(rig)
            if rig.sickness > 0.01 {
                rig.turn.eulerAngles.z = Float(0.07 * rig.sickness * sin(time * 2.6))
                rig.turn.eulerAngles.x = Float(0.05 * rig.sickness)
            } else {
                rig.turn.eulerAngles.z = 0
                rig.turn.eulerAngles.x = 0
            }

            // The walk: feet stay on the ground. A small, smooth bob with a
            // touch of squash as each step lands and the faintest rock - kept small (Dec 2026: the bigger
            // waddle "looks really goofy"). Standing still it hovers and
            // breathes. Always a hair off the ground so the outline is never cut.
            // Running, the same walk with a little more spring in it.
            let run = actor.sprint * walking
            let step = abs(sin(rig.walkPhase))
            let clearance = 0.04
            let hop = (0.035 + 0.025 * run) * step * walking
            let hover = (0.05 + 0.05 * sin(t * 2)) * s
            rig.lift.position = SCNVector3(0, Float(clearance + hop + hover), 0)
            let squash = 1 + (0.015 * step - 0.03 * (1 - step)) * walking
            let breathe = 1 + 0.015 * sin(t * 2 + 1.2) * s
            let tall = squash * breathe
            let wide = 1 / tall.squareRoot()
            rig.waddle.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
            // Upright: no lean into the walk (Dec 2026: Heath, "should either
            // not lean or if anything lean backwards").
            rig.waddle.eulerAngles = SCNVector3(0, 0, Float((0.025 + 0.015 * run) * sin(rig.walkPhase) * walking))
            if run > 0.6, actor.perk != .speed, mine || !actor.isHidden { kickDust(rig, at: actor.feet) }

            // Disco (Dec 2026: "dancing"): while a disco ball runs the figure
            // dances to a beat - a bounce and a squash on every beat, a sway and
            // a twist from side to side every two. Smaller on the move.
            let discoOn = actor.isAlive && (actor.perk == .overdrive || actor.perk == .ultimate || rig.beaming)
            rig.disco += ((discoOn ? 1 : 0) - rig.disco) * min(1, dt * 4)
            if rig.disco > 0.01 {
                let groove = rig.disco * (0.45 + 0.55 * s)
                let beat = (time * Stage3D.discoBeat).truncatingRemainder(dividingBy: 1)
                let kick = pow(1 - beat, 3)
                let sway = sin(time * Stage3D.discoBeat * .pi)
                rig.lift.position.y += Float(0.09 * (1 - beat) * beat * 4 * groove)
                let squashed = 1 - 0.08 * kick * groove
                let widened = 1 / squashed.squareRoot()
                let scale = rig.waddle.scale
                rig.waddle.scale = SCNVector3(scale.x * Float(widened), scale.y * Float(squashed), scale.z * Float(widened))
                rig.waddle.eulerAngles.z += Float(0.15 * sway * groove)
                rig.turn.eulerAngles.y += Float(0.35 * sway * groove)
            }

            // Strength: bulked up, throbbing like a heartbeat.
            let strong = actor.isAlive && actor.perk == .strength
            rig.power += ((strong ? 1 : 0) - rig.power) * min(1, dt * 6)
            if rig.power > 0.01 {
                let throb = 1 + 0.25 * pow(max(0, sin(time * 7)), 6)
                let wide = 1 + 0.12 * rig.power * throb, tall = 1 + 0.06 * rig.power
                let scale = rig.waddle.scale
                rig.waddle.scale = SCNVector3(scale.x * Float(wide), scale.y * Float(tall), scale.z * Float(wide))
            }

            // Hit: a flinch, and darker for a moment.
            if let before = rig.lastHealth, actor.isAlive {
                if actor.health < before { hurt(rig) }
                if actor.health > before {
                    healed(rig, share: Double(actor.health - before) / Double(max(1, actor.maxHealth)))
                }
            }
            rig.lastHealth = actor.isAlive ? actor.health : nil
            shade(rig, look: time < rig.darkUntil ? 1 : (time < rig.healUntil ? 2 : (time < rig.sickUntil ? 3 : 0)))

            if Stage3D.jellyWalls { jelly(rig, actor: actor, map: world.map) }
            holdGun(rig, actor: actor, dt: dt, t: t, walking: walking)

            // The floor circle breathes and bumps with each step.
            let thump = 0.03 * pow(abs(sin(rig.walkPhase)), 8) * walking
            let fk = Float(1 + 0.022 * sin(time * 2.4 + rig.phase) + thump)
            rig.floor.scale = SCNVector3(fk, 1, fk)
        }
    }

    /// The blaster in hand (Dec 2026). Shooting, it is raised and swings to
    /// the aim; otherwise it is carried lower, pointing the way you face. It
    /// lags the body a touch as you walk, so it reads as held rather than
    /// glued on, changes hands across the front, and kicks on every shot.
    private func holdGun(_ rig: ActorRig, actor: Actor, dt: Double, t: Double, walking: Double) {
        let aiming = actor.isAlive && time - rig.lastShotAt < 0.55
        rig.ready += ((aiming ? 1 : 0) - rig.ready) * min(1, dt * (aiming ? 18 : 3))
        // Springs, stepped in small slices so a slow frame never blows them up:
        // the recoil comes back with a little forward overshoot, and the gun
        // swings to its aim with weight, settling rather than stopping dead.
        rig.punch *= exp(-dt * 18)

        let target: Double
        if aiming, actor.aim.length > 0.01 {
            target = atan2(actor.aim.y, actor.aim.x)
        } else {
            let f = rig.facing ?? 0
            target = atan2(-cos(f), sin(f))
        }
        if rig.gunYaw == nil { rig.gunYaw = target }
        let stiff = aiming ? 520.0 : 140.0, damp = aiming ? 36.0 : 19.0
        var left = min(dt, 0.1)
        while left > 0 {
            let h = min(left, 1.0 / 120)
            left -= h
            var by = target - (rig.gunYaw ?? target)
            while by > .pi { by -= 2 * .pi }
            while by < -.pi { by += 2 * .pi }
            rig.gunYawVel += (stiff * by - damp * rig.gunYawVel) * h
            rig.gunYaw = (rig.gunYaw ?? target) + rig.gunYawVel * h
            rig.kickVel += (-330 * rig.kick - 23 * rig.kickVel) * h
            rig.kick += rig.kickVel * h
        }
        let yaw = rig.gunYaw ?? target
        let wantSide: Double = cos(yaw) < -0.15 ? -1 : (cos(yaw) > 0.15 ? 1 : rig.gunSide.sign == .minus ? -1 : 1)
        rig.gunSide += (wantSide - rig.gunSide) * min(1, dt * 9)

        let ready = rig.ready, kick = rig.kick, back = max(0, kick)
        let across = 1 - abs(rig.gunSide)                    // swinging across the front
        let step = sin(rig.walkPhase * 2 - 0.7) * walking     // a beat behind the feet
        let idle = sin(t * 2 - 0.5) * (1 - walking)
        let swing = 0.02 * sin(rig.walkPhase) * walking * (1 - ready)
        let x = rig.gunSide * (0.24 + 0.04 * ready) + swing
        let y = 0.52 + 0.04 * ready + 0.028 * step + 0.012 * idle
        let z = 0.1 + 0.16 * across
        rig.gunPivot.position = SCNVector3(Float(x), Float(y), Float(z))
        rig.gunPivot.eulerAngles = SCNVector3(0, Float(yaw), 0)

        // Carried tipped down, raised to shoot; rolls with the walk; recoil
        // slides it back along the barrel and flips the nose up.
        // Banks into a swing, like a wrist turning with it.
        let bank = max(-0.3, min(0.3, -0.012 * rig.gunYawVel))
        let pitch = -0.32 * (1 - ready) + 0.05 * step * (1 - ready) + 0.3 * kick
        let roll = 0.09 * sin(rig.walkPhase) * walking + bank
        rig.gun.position = SCNVector3(Float(0.16 - 0.11 * kick), 0, 0)
        rig.gun.eulerAngles = SCNVector3(Float(roll), 0, Float(pitch))
        // A punch through the gun as it fires: short and fat, then back.
        let g = Double(ToonModels.heldGunScale), p = rig.punch
        rig.gun.scale = SCNVector3(Float(g * (1 - 0.1 * p)), Float(g * (1 + 0.14 * p)), Float(g * (1 + 0.14 * p)))

        // The body takes a little of the kick: pushed back and squashed.
        if abs(kick) > 0.01 {
            rig.waddle.position = SCNVector3(0, 0, Float(-0.045 * back))
            let sc = rig.waddle.scale
            rig.waddle.scale = SCNVector3(sc.x * Float(1 + 0.03 * back), sc.y * Float(1 - 0.05 * back), sc.z * Float(1 + 0.03 * back))
        } else {
            rig.waddle.position = SCNVector3(0, 0, 0)
        }
    }

    /// A soft round puff in the ball's pale blue - never white.
    private static let muzzlePuff: SCNMaterial = Stage3D.wispMaterial("muzzle-puff") { g in
        let colours = [UIColor(red: 0.78, green: 0.95, blue: 1, alpha: 0.85).cgColor,
                       UIColor(red: 0.6, green: 0.88, blue: 0.98, alpha: 0).cgColor] as CFArray
        guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 1]) else { return }
        g.drawRadialGradient(fade, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                             endCenter: CGPoint(x: 64, y: 64), endRadius: 62, options: [])
    }

    // MARK: Floor circles (Dec 2026, after Brawl Stars)

    private static var floorMaterials: [String: SCNMaterial] = [:]

    /// A flat picture lying on the ground, centred on its node.
    private static func decal(_ material: SCNMaterial, size: Float) -> SCNNode {
        let plane = SCNPlane(width: CGFloat(size), height: CGFloat(size))
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.castsShadow = false
        node.renderingOrder = 30
        let holder = SCNNode()
        holder.addChildNode(node)
        return holder
    }

    /// Drawn once per team and kind, 256 px, unlit and see-through.
    private static func floorPicture(_ name: String, draw: (CGContext, UIColor) -> Void, team: TeamID) -> SCNMaterial {
        let key = "\(name)-\(team.raw)"
        if let made = floorMaterials[key] { return made }
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let colour = RenderPalette.colour(for: team)
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { context in
            draw(context.cgContext, colour)
        }
        // Lit like the ground it lies on, so shadows fall across it the same
        // way, and mipmapped so its rim doesn't shimmer when small.
        let m = SCNMaterial()
        m.lightingModel = .lambert
        m.diffuse.contents = image
        m.diffuse.mipFilter = .linear
        m.diffuse.minificationFilter = .linear
        m.diffuse.magnificationFilter = .linear
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        floorMaterials[key] = m
        return m
    }

    /// A lighter version of a colour, mixed toward white - for highlights only.
    private static func lighter(_ colour: UIColor, _ amount: CGFloat) -> UIColor {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        return UIColor(red: r + (1 - r) * amount, green: g + (1 - g) * amount, blue: b + (1 - b) * amount, alpha: 1)
    }

    /// The circle: a disc filling in toward its rim, a bold rim, a fine
    /// lighter line inside it and a soft dark edge outside so it reads on any ground.
    private static func floorMaterial(_ team: TeamID) -> SCNMaterial {
        floorPicture("floor", draw: { g, colour in
            let centre = CGPoint(x: 128, y: 128)
            let fill = [colour.withAlphaComponent(0.08).cgColor, colour.withAlphaComponent(0.34).cgColor] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: fill, locations: [0, 1]) {
                g.saveGState()
                g.addEllipse(in: CGRect(x: 22, y: 22, width: 212, height: 212))
                g.clip()
                g.drawRadialGradient(grad, startCenter: centre, startRadius: 0, endCenter: centre, endRadius: 106, options: [])
                g.restoreGState()
            }
            g.setStrokeColor(UIColor(white: 0, alpha: 0.22).cgColor)
            g.setLineWidth(6)
            g.strokeEllipse(in: CGRect(x: 9, y: 9, width: 238, height: 238))
            g.setStrokeColor(colour.cgColor)
            g.setLineWidth(15)
            g.strokeEllipse(in: CGRect(x: 19, y: 19, width: 218, height: 218))
            g.setStrokeColor(lighter(colour, 0.45).withAlphaComponent(0.7).cgColor)
            g.setLineWidth(3)
            g.strokeEllipse(in: CGRect(x: 31, y: 31, width: 194, height: 194))
        }, team: team)
    }

    // MARK: Emotes (Dec 2026: "celebrate ... eliminations, raids, and victories")

    enum Emote { case cheer, smile, elimination, raid, victory }

    /// A figure celebrating: happy eyes always, and for the bigger moments a
    /// jump, stars and confetti in its team's colours.
    func emote(_ id: ActorID, _ kind: Emote) {
        guard isActive, let rig = actors[id], !rig.holder.isHidden else { return }
        switch kind {
        case .smile:
            rig.beamUntil = max(rig.beamUntil, time + 0.6)
        case .cheer:
            rig.beamUntil = max(rig.beamUntil, time + 0.8)
            hop(rig, height: 0.16, spin: false)
            stars(rig, count: 5, reach: 0.5)
        case .elimination:
            rig.beamUntil = max(rig.beamUntil, time + 1.2)
            hop(rig, height: 0.36, spin: true)
            stars(rig, count: 10, reach: 0.85)
        case .raid:
            // The flag's own animation does the jump - see stolen.
            rig.beamUntil = max(rig.beamUntil, time + 1.8)
            rig.faceCameraUntil = time + 1.8
            stars(rig, count: 8, reach: 0.7)
            confetti(over: rig, count: 24)
        case .victory:
            rig.beaming = true
            hop(rig, height: 0.5, spin: true)
            stars(rig, count: 12, reach: 1)
            confetti(over: rig, count: 30)
        }
    }

    /// Happy arches in place of the eyes while there is something to be happy
    /// about, popping in a touch big; no blinking meanwhile. A victory keeps
    /// them, with a little confetti now and then.
    private func gladEyes(_ rig: ActorRig) {
        let glad = rig.beaming || time < rig.beamUntil
        if glad {
            rig.eyes.scale = SCNVector3(1, 1, 1)
            if !rig.wasGlad {
                animate(rig.happy, life: 0.22, owned: false) { node, t in
                    let k = Float(t < 0.4 ? 0.6 + 0.55 * t / 0.4 : 1.15 - 0.15 * (t - 0.4) / 0.6)
                    node.scale = SCNVector3(k, k, k)
                }
            }
            if rig.beaming, !rig.holder.isHidden, time - rig.cheerAt > 0.6 {
                rig.cheerAt = time
                confetti(over: rig, count: 6)
            }
        }
        rig.wasGlad = glad
        rig.whites.isHidden = glad
        rig.pupils.isHidden = glad
        rig.happy.isHidden = !glad
    }

    /// A jump for joy: a crouch, a hop (with a full turn for the big ones),
    /// a squashy landing.
    private func hop(_ rig: ActorRig, height: Double, spin: Bool) {
        animate(rig.react, life: 0.62, owned: false) { node, t in
            var y = 0.0, tall = 1.0, turn = 0.0
            if t < 0.18 {
                tall = 1 - 0.14 * sin(t / 0.18 * .pi / 2)
            } else if t < 0.78 {
                let u = (t - 0.18) / 0.6
                y = height * sin(u * .pi)
                tall = 1.08 - 0.08 * u
                if spin { turn = 2 * .pi * Stage3D.smoothstep(0, 1, u) }
            } else {
                let u = (t - 0.78) / 0.22
                tall = 1 - 0.12 * sin(u * .pi)
            }
            let wide = 1 / tall.squareRoot()
            node.position = SCNVector3(0, Float(y), 0)
            node.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
            node.eulerAngles = SCNVector3(0, Float(turn), 0)
        }
    }

    /// Stars in the team's colour and gold bursting out round the head.
    private func stars(_ rig: ActorRig, count: Int, reach: Double) {
        let team = Toon.col(RenderPalette.colour(for: rig.team))
        let gold = Toon.h("#FFD24A")
        let head = Double(ToonModels.figureScale * (ToonModels.domeY + 1))
        let holder = SCNNode()
        rig.holder.addChildNode(holder)
        for index in 0..<count {
            let star = sparkle(index % 2 == 0 ? team : gold, size: Float.random(in: 0.08...0.13))
            holder.addChildNode(star)
            let angle = Double(index) / Double(count) * 2 * .pi + Double.random(in: -0.2...0.2)
            let out = reach * Double.random(in: 0.7...1)
            let up = Double.random(in: 0.1...0.5)
            animate(star, delay: 0.12, life: 0.6) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(Float(cos(angle) * out * e), Float(head + up * e), Float(sin(angle) * out * e))
                let k = Float(max(0.001, t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8))
                node.scale = SCNVector3(k, k, k)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(3 * t))
            }
        }
        animate(holder, life: 0.8) { _, _ in }
    }

    /// Paper confetti in the team's colours and the confetti palette, thrown
    /// up from over the head and fluttering down.
    private func confetti(over rig: ActorRig, count: Int) {
        let team = Toon.col(RenderPalette.colour(for: rig.team))
        let palette = [team] + RenderPalette.confetti.map { Toon.col($0) }
        let p = rig.holder.position
        let top = F3(p.x, Float(ToonModels.figureScale * (ToonModels.domeY + 1)) + 0.2, p.z)
        for index in 0..<count {
            let piece = ToonModels.paper(palette[index % palette.count])
            let size = Float.random(in: 0.07...0.11)
            piece.scale = SCNVector3(size, size, size)
            piece.position = SCNVector3(top.x, top.y, top.z)
            effects.addChildNode(piece)
            let angle = Double.random(in: 0..<(2 * .pi))
            let out = Double.random(in: 0.4...1.2)
            let up = Double.random(in: 2...3.5)
            let spin = SCNVector3(Float.random(in: -10...10), Float.random(in: -8...8), Float.random(in: -10...10))
            let life = Double.random(in: 1.1...1.5)
            animate(piece, life: life) { node, t in
                let s = t * life
                let drag = 3.0, gravity = 4.5
                let fade = 1 - exp(-drag * s)
                let height = (up + gravity / drag) / drag * fade - gravity / drag * s
                let y = max(0.02, Double(top.y) + height)
                node.position = SCNVector3(top.x + Float(cos(angle) * out * fade), Float(y),
                                           top.z + Float(sin(angle) * out * fade))
                let turn = y <= 0.021 ? Float(0) : Float(s)
                node.eulerAngles = SCNVector3(spin.x * turn, spin.y * turn, spin.z * turn)
                node.opacity = CGFloat(t < 0.75 ? 1 : 1 - (t - 0.75) / 0.25)
            }
        }
    }

    // MARK: - The results stage (Dec 2026)
    //
    // Heath: "an immersive and beautiful game over screen, which has an
    // animation of the player celebrating". As the results come up the camera
    // glides down from the match's view to a lower, closer one on you, set to
    // the left so the results fit on the right (see ResultsNode), and you
    // dance there in the match itself. A purple stage of its own with a
    // podium was tried first: "i also wouldnt mind it still using the
    // background of the game", "the podium is a bit odd".
    //
    // You are a stand-in for the figure (hidden meanwhile), shaded smoothly
    // like the item cards - the banded toon looked "funky" this close and low.

    /// How far the camera stands from you, how far it looks down, and the
    /// height it looks at.
    private static let stageDistance: Float = 7.0
    private static let stagePitch: Float = 36 * .pi / 180
    private static let stageCentreY: Float = 0.7
    /// How long the camera takes to get there.
    private static let stageGlide: Double = 1.1

    private var stageRoot: SCNNode?
    private var stageRig: ActorRig?
    private var stageHidden: ActorID?
    private var stageAt: Double = 0
    private var stageLanded = false
    private var stageHopAt: Double = 0
    private var stageHops = 0
    private var stageWon = false
    private var stageFeet = F3(0, 0, 0)
    private var stageX: Float = 0
    private var stageFrom = F3(0, 0, 0)
    private var stageBlob: SCNNode?
    /// The sun's shadow reach in a match, put back after the stage.
    private static let matchShadowReach: CGFloat = 34

    var showingStage: Bool { stageRoot != nil }

    /// - Parameters:
    ///   - id: your figure, hidden while the stand-in dances.
    ///   - across: where you stand, as a share of the screen's width from
    ///     its middle: -0.5 is the left edge.
    func showStage(id: ActorID, team: TeamID, helmet: HelmetTier, blaster: BlasterTier, at feet: Vec2,
                   won: Bool, across: CGFloat) {
        guard isActive else { return }
        hideStage()
        let fov = Float(cameraNode.camera?.fieldOfView ?? Stage3D.lens) * .pi / 180
        let aspect = Float(viewSize.width / max(1, viewSize.height))
        stageX = Float(across) * 2 * Stage3D.stageDistance * tan(fov / 2) * aspect
        stageWon = won
        stageFeet = F3(Float(feet.x), 0, -Float(feet.y))
        stageFrom = camPos

        let root = SCNNode()
        content.addChildNode(root)
        stageRoot = root

        let rig = ActorRig(team: team, phase: 0)
        rig.dress(helmet)
        rig.arm(blaster)
        rig.gunPivot.isHidden = emptyHanded && blaster == .starting
        rig.facing = actors[id]?.facing ?? 0
        rig.beaming = won   // only a win celebrates - see syncStage
        rig.holder.position = SCNVector3(stageFeet.x, 0, stageFeet.z)
        root.addChildNode(rig.holder)
        // Its own copies of the shapes, so the smooth shading is only on it.
        rig.holder.enumerateHierarchy { node, _ in
            guard let shape = node.geometry?.copy() as? SCNGeometry else { return }
            shape.materials = shape.materials.map { ToonMaterials.smoothed($0) }
            node.geometry = shape
        }
        // No cast shadow ("the shadows while celebrating go a bit weird":
        // the shadow map, stretched over the low camera's long view, swam
        // and stepped as it danced and spun). A soft blob under it instead,
        // shrinking as it jumps, and the sun's reach pulled in so the rest
        // of the map's shadows stay crisp.
        rig.holder.enumerateHierarchy { node, _ in node.castsShadow = false }
        let blob = Stage3D.decal(Stage3D.blobMaterial, size: 0.95)
        blob.position = SCNVector3(0, 0.006, 0)
        blob.childNodes.first?.renderingOrder = 29
        rig.holder.addChildNode(blob)
        stageBlob = blob
        sun.light?.maximumShadowDistance = 16
        stageRig = rig
        stageHidden = id
        actors[id]?.holder.isHidden = true
        stageAt = time
        stageLanded = false
        stageHops = 0

        overlay.isHidden = true
    }

    func hideStage() {
        stageRoot?.removeFromParentNode()
        stageRoot = nil
        stageRig = nil
        stageHidden = nil
        stageBlob = nil
        sun.light?.maximumShadowDistance = Stage3D.matchShadowReach
        overlay.isHidden = false
    }

    /// A soft dark round shadow, for the stand-in.
    private static let blobMaterial: SCNMaterial = Stage3D.wispMaterial("stage-blob") { g in
        let colours = [UIColor(white: 0, alpha: 0.32).cgColor, UIColor(white: 0, alpha: 0.22).cgColor,
                       UIColor(white: 0, alpha: 0).cgColor] as CFArray
        guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours,
                                    locations: [0, 0.55, 1]) else { return }
        g.drawRadialGradient(fade, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                             endCenter: CGPoint(x: 64, y: 64), endRadius: 62, options: [])
    }

    /// A big jump for joy - when the results show something unlocking.
    func stageCheer() {
        guard let rig = stageRig, stageLanded else { return }
        guard stageWon else {
            // Lost, but something unlocked: a brief smile and a little hop.
            rig.beamUntil = time + 1.4
            hop(rig, height: 0.16, spin: false)
            stars(rig, count: 4, reach: 0.5)
            return
        }
        hop(rig, height: 0.55, spin: true)
        stars(rig, count: 12, reach: 1)
        confetti(over: rig, count: 26)
        stageHopAt = time
    }

    /// From the match's camera down to the stage's, eased.
    private func placeStageCamera() {
        let d = Stage3D.stageDistance
        let u = Stage3D.smoothstep(0, 1, (time - stageAt) / Stage3D.stageGlide)
        let p = Stage3D.pitch + (Stage3D.stagePitch - Stage3D.pitch) * Float(u)
        let target = F3(stageFeet.x - stageX, Stage3D.stageCentreY, stageFeet.z)
        let to = F3(target.x, target.y + d * sin(Stage3D.stagePitch), target.z + d * cos(Stage3D.stagePitch))
        camPos = stageFrom + (to - stageFrom) * Float(u)
        cameraNode.position = SCNVector3(camPos.x, camPos.y, camPos.z)
        cameraNode.eulerAngles = SCNVector3(-p, 0, 0)
        if let bounds = view?.bounds.size, bounds.width > 0, bounds.height > 0 { viewSize = bounds }
    }

    /// You on the stage: turn to the camera, a jump with a spin as the
    /// camera arrives, then the disco dance with a hop every few beats.
    private func syncStage(_ dt: TimeInterval) {
        guard let rig = stageRig else { return }
        if let id = stageHidden { actors[id]?.holder.isHidden = true }
        let age = time - stageAt

        if !stageLanded, age > Stage3D.stageGlide * 0.55 {
            stageLanded = true
            stageHopAt = time
            if stageWon {
                hop(rig, height: 0.5, spin: true)
                stars(rig, count: 12, reach: 1)
                confetti(over: rig, count: 34)
            }
        }

        // Turned to the camera, and a little toward the results.
        let facing = rig.facing ?? 0
        var by = 0.22 - facing
        while by > .pi { by -= 2 * .pi }
        while by < -.pi { by += 2 * .pi }
        rig.facing = facing + by * min(1, dt * 6)

        // Lost (Dec 2026: "when losing a game, the player shouldnt be
        // celebrating"): no dance, no jumps. Slumped a little, head hung,
        // eyes half shut, a slow look away and a sigh now and then.
        guard stageWon else {
            losing(rig, age: age)
            return
        }

        // The disco dance, as in a match - see syncActors.
        let groove = stageLanded ? 1.0 : 0
        let beat = (time * Stage3D.discoBeat).truncatingRemainder(dividingBy: 1)
        let kick = pow(1 - beat, 3)
        let sway = sin(time * Stage3D.discoBeat * .pi)
        let hover = 0.04 + 0.04 * sin(age * 2)
        rig.lift.position = SCNVector3(0, Float(hover + 0.09 * (1 - beat) * beat * 4 * groove), 0)
        let tall = 1 - 0.08 * kick * groove + 0.015 * sin(age * 2 + 1.2)
        let wide = 1 / tall.squareRoot()
        rig.waddle.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
        rig.waddle.eulerAngles = SCNVector3(0, 0, Float(0.15 * sway * groove))
        let twist = (rig.facing ?? 0) + 0.35 * sway * groove
        rig.turn.eulerAngles = SCNVector3(0, Float(twist), 0)
        gladEyes(rig)

        // The blaster carried as in a match, on the right and pointing ahead,
        // turning with the body and bobbing on the beat - kept outside it.
        let side = F3(0.24, 0, 0.1)
        let c = cos(Float(twist)), s = sin(Float(twist))
        rig.gunPivot.position = SCNVector3(side.x * c + side.z * s,
                                           Float(0.52 + 0.03 * kick * groove),
                                           -side.x * s + side.z * c)
        rig.gunPivot.eulerAngles = SCNVector3(0, Float(-Double.pi / 2 + 0.3) + Float(twist), 0)
        rig.gun.position = SCNVector3(0.16, 0, 0)
        rig.gun.eulerAngles = SCNVector3(0, 0, Float(-0.25 + 0.12 * kick * groove))

        // A hop every few beats - with a spin every other time for a win.
        if stageLanded, time - stageHopAt > (stageWon ? 2.7 : 3.6) {
            stageHopAt = time
            stageHops += 1
            let spin = stageWon && stageHops % 2 == 0
            hop(rig, height: spin ? 0.42 : 0.24, spin: spin)
            stars(rig, count: 6, reach: 0.6)
        }

        settleStage(rig)
    }

    /// The floor circle's breath and the blob shadow under the stand-in.
    private func settleStage(_ rig: ActorRig) {
        let fk = Float(1 + 0.022 * sin(time * 2.4))
        rig.floor.scale = SCNVector3(fk, 1, fk)

        // The blob shrinks and fades as you leave the ground.
        let up = max(0, Double(rig.lift.position.y + rig.react.position.y) - 0.04)
        let bk = Float(1 / (1 + 0.9 * up))
        stageBlob?.scale = SCNVector3(bk, 1, bk)
        stageBlob?.opacity = CGFloat(max(0.25, 1 - 1.2 * up))
    }

    /// Standing there having lost.
    private func losing(_ rig: ActorRig, age: Double) {
        // A sigh every 4.5 s: a slow sag and back.
        let since = (age + 1.5).truncatingRemainder(dividingBy: 4.5)
        let sigh = since < 1.4 ? sin(since / 1.4 * .pi) : 0
        rig.lift.position = SCNVector3(0, Float(0.04 + 0.015 * sin(age * 1.2)), 0)
        let tall = 0.97 - 0.05 * sigh + 0.01 * sin(age * 1.2 + 1.2)
        let wide = 1 / tall.squareRoot()
        rig.waddle.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
        rig.waddle.eulerAngles = SCNVector3(0, 0, Float(0.03 * sin(age * 0.7)))
        let look = (rig.facing ?? 0) + 0.18 * sin(age * 0.45)
        rig.turn.eulerAngles = SCNVector3(Float(0.1 + 0.05 * sigh), Float(look), 0)
        gladEyes(rig)
        if time >= rig.beamUntil {
            let b = Float(Stage3D.blink(age) * (0.5 - 0.15 * sigh))
            rig.eyes.scale = SCNVector3(1, b, 1)
            rig.pupilBlink.scale = SCNVector3(1, b, 1)
        } else {
            rig.pupilBlink.scale = SCNVector3(1, 1, 1)
        }

        // The blaster hangs low at the side.
        let side = F3(0.24, 0, 0.1)
        let c = cos(Float(look)), s = sin(Float(look))
        rig.gunPivot.position = SCNVector3(side.x * c + side.z * s, Float(0.48 - 0.02 * sigh), -side.x * s + side.z * c)
        rig.gunPivot.eulerAngles = SCNVector3(0, Float(-Double.pi / 2 + 0.3) + Float(look), 0)
        rig.gun.position = SCNVector3(0.16, 0, 0)
        rig.gun.eulerAngles = SCNVector3(0, 0, Float(-0.55 - 0.08 * sigh))

        settleStage(rig)
    }

    // MARK: Jelly walls (Dec 2026 trial)

    /// Going into your own wall like pushing into jelly: the figure squashes
    /// and wobbles as it goes in and as it comes out, and a ripple and a few
    /// blobs splash off the wall top. (Also tried: goo round the head, the
    /// blocks giving, a see-through coat, a rolled lip, a solid skin - all
    /// dropped.)
    private func jelly(_ rig: ActorRig, actor: Actor, map: TileMap) {
        let tile = GridPoint(containing: actor.feet)
        let inside = actor.isAlive && map[tile].blockOwner == actor.team
        if inside != rig.inWall {
            rig.inWall = inside
            rig.jellyAt = time
            if !rig.holder.isHidden { splash(rig, entering: inside) }
        }

        // The wobble going through: a squash that rings out.
        let age = time - rig.jellyAt
        if age < 0.75 {
            let w = Float(0.17 * exp(-age * 6) * sin(age * 27))
            let s = rig.waddle.scale
            rig.waddle.scale = SCNVector3(s.x * (1 + w), s.y * (1 - w), s.z * (1 + w))
        }
        // Nothing while inside: just the splash going in and out (Dec 2026 -
        // a goo coat round the figure was tried in several shapes and read as
        // "a weird overlay").
    }

    /// The splash as somebody goes into or out of their wall: a ripple on the
    /// wall top and a few blobs of it bouncing off.
    private func splash(_ rig: ActorRig, entering: Bool) {
        let colour = Toon.col(RenderPalette.colour(for: rig.team))
        let p = rig.holder.position
        let ring = ToonModels.flatRing(colour)
        ring.position = SCNVector3(p.x, ToonModels.wallHeight + 0.03, p.z)
        effects.addChildNode(ring)
        animate(ring, life: 0.4) { node, t in
            let k = Float(0.3 + 0.7 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, 1, k)
            node.opacity = CGFloat(0.9 * (1 - t))
        }
        for index in 0..<(entering ? 5 : 4) {
            let blob = ToonModels.puff(colour)
            let from = SCNVector3(p.x, ToonModels.wallHeight + 0.05, p.z)
            blob.position = from
            effects.addChildNode(blob)
            let angle = Double(index) / 5 * 2 * .pi + Double.random(in: -0.4...0.4)
            let out = Double.random(in: 0.35...0.6)
            let up = Double.random(in: 1.4...2.2)
            let size = Float.random(in: 0.7...1.1)
            animate(blob, life: 0.5) { node, t in
                let s = t * 0.5
                let y = max(0.05, Double(from.y) + up * s - 0.5 * 12 * s * s)
                node.position = SCNVector3(from.x + Float(cos(angle) * out * t), Float(y),
                                           from.z + Float(sin(angle) * out * t))
                let squash = Float(1 + 0.3 * sin(t * 20) * (1 - t))
                let k = size * Float(1 - t * t)
                node.scale = SCNVector3(k * squash, k / squash, k * squash)
            }
        }
    }

    /// The far end of a held gun along its barrel, in the gun's own space.
    private static func muzzle(of gun: SCNNode) -> SCNVector3 {
        var best = SCNVector3(0.4, 0, 0)
        var reach = -Float.greatestFiniteMagnitude
        gun.enumerateHierarchy { child, _ in
            guard child.geometry != nil else { return }
            let (lo, hi) = child.boundingBox
            let p = child.convertPosition(SCNVector3(hi.x, (lo.y + hi.y) / 2, (lo.z + hi.z) / 2), to: gun)
            if p.x > reach {
                reach = p.x
                best = p
            }
        }
        return best
    }

    /// A shot leaving a figure's blaster: the kick, a muzzle pop, and where
    /// the ball should be seen to start.
    private func fired(_ rig: ActorRig) -> SCNVector3 {
        rig.lastShotAt = time
        rig.kickVel = max(rig.kickVel, 0) + 26
        rig.punch = 1
        let muzzle = rig.gun.convertPosition(rig.tip, to: content)
        guard !rig.holder.isHidden, rig.foamAlpha > 0.3 else { return muzzle }
        let pop = sparkle(Toon.h("#FFE04A"), size: 0.2)
        pop.position = muzzle
        effects.addChildNode(pop)
        let spin = Float.random(in: -2...2)
        animate(pop, life: 0.16) { star, t in
            let k = Float(max(0.001, sin(min(1, t * 1.4 + 0.25) * .pi)))
            star.scale = SCNVector3(k, k, k)
            star.childNodes.first?.eulerAngles = SCNVector3(0, 0, spin * Float(t))
        }
        let yaw = Float(rig.gunYaw ?? 0)
        // Soft puffs of air out of the barrel, drifting on and up as they thin.
        for i in 0..<3 {
            let puff = Stage3D.sprite(Stage3D.muzzlePuff, size: 0.26, name: "puff")
            puff.position = muzzle
            effects.addChildNode(puff)
            let ahead = Float(0.12 + 0.13 * Double(i)) + Float.random(in: 0...0.05)
            let wobble = yaw + Float.random(in: -0.35...0.35)
            let dir = SCNVector3(cos(wobble), 0, -sin(wobble))
            let life = 0.3 + 0.07 * Double(i)
            animate(puff, delay: 0.02 * Double(i), life: life) { node, t in
                let e = Float(Stage3D.cubicOut(t))
                node.position = SCNVector3(muzzle.x + dir.x * ahead * e, muzzle.y + 0.1 * e, muzzle.z + dir.z * ahead * e)
                let k = Float(0.4 + 0.9 * e) * (1 - 0.15 * Float(i))
                node.scale = SCNVector3(k, k, k)
                node.opacity = CGFloat(0.75 * (1 - t) * (1 - t))
            }
        }
        for i in 0..<2 {
            let glint = sparkle(Toon.col(RenderPalette.projectile), size: 0.07)
            glint.position = muzzle
            effects.addChildNode(glint)
            let spread = yaw + (i == 0 ? 0.6 : -0.6) + Float.random(in: -0.2...0.2)
            let dir = SCNVector3(cos(spread), 0, -sin(spread))
            animate(glint, life: 0.25) { node, t in
                let d = Float(0.35 * Stage3D.cubicOut(t))
                node.position = SCNVector3(muzzle.x + dir.x * d, muzzle.y + Float(0.08 * t), muzzle.z + dir.z * d)
                let k = Float(max(0.001, 1 - t))
                node.scale = SCNVector3(k, k, k)
            }
        }
        return muzzle
    }

    // MARK: Pickups

    private final class ItemRig {
        let holder = SCNNode()
        let sway = SCNNode()
        let tilt = SCNNode()
        var glow: SCNNode?
        let phase: Double
        let ticket: Bool
        /// Thrown out of something (a machine paying out): where from, and when.
        var launchFrom: Vec2?
        var launchAt: Double = 0
        /// Dropped by you from the bar - see expectDrop.
        var dropped = false

        init(_ pickup: Pickup, phase: Double) {
            self.phase = phase
            if case .token = pickup { ticket = true } else { ticket = false }
            holder.addChildNode(sway)
            sway.addChildNode(tilt)
            switch pickup {
            case .token(let value):
                tilt.simdTransform = Toon.X(F3(0, 0, 0), F3(-18, 0, 0), 1)
                tilt.addChildNode(ToonModels.ticketNode(golden: value >= GameConfig.Arcade.goldenValue))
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

    /// Each machine's payout timer last frame: it jumps back up the moment the
    /// machine pays out, which is when it should pulse.
    private var emitTimers: [ArcadeID: Double] = [:]
    private var paidOutAt: [ArcadeID: Double] = [:]

    private func syncItems(_ world: World) {
        for (id, machine) in world.arcades {
            if machine.emitTimer > (emitTimers[id] ?? 0) + 0.05 { paidOutAt[id] = time }
            emitTimers[id] = machine.emitTimer
        }
        for id in items.keys where world.groundItems[id] == nil {
            if let rig = items[id] { vanish(rig.holder) }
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
                // A token a machine has just paid out comes out of that machine.
                var source = item.launchedFrom
                if source == nil, case .token = item.pickup, time > 0.5 {
                    source = world.arcades.values
                        .filter { time - (paidOutAt[$0.id] ?? -9) < 0.15 && ($0.centre - item.position).length < 3.5 }
                        .min { ($0.centre - item.position).length < ($1.centre - item.position).length }?
                        .centre
                }
                if let source, time > 0.5 {
                    // Dispensed (Dec 2026): it flies out of the machine.
                    rig.launchFrom = source
                    rig.launchAt = time
                    // Yours, from the bar: a beat later, when the picture from
                    // the slot has reached you (Dec 2026: "more obvious its
                    // coming from the inventory").
                    if time - localDropAt < 0.5, let me = world.localPlayer,
                       (me.position - source).length < 1.2 {
                        rig.launchAt = time + Stage3D.dropHandOff
                        rig.dropped = true
                    } else {
                        dispense(near: source)
                    }
                } else {
                    appear(rig.holder)
                }
            }
            // Yours fly quicker than a machine's payout (Dec 2026).
            let flight = rig.launchFrom.map { _ in (time - rig.launchAt) / (rig.dropped ? 0.34 : 0.5) } ?? 1
            if let source = rig.launchFrom, flight < 1 {
                // Waiting in your hands for the picture from the slot.
                guard flight >= 0 else {
                    rig.holder.isHidden = true
                    continue
                }
                rig.holder.isHidden = false
                let from = Stage3D.spot(source, 1.1), to = Stage3D.spot(item.position)
                let e = Float(flight)
                rig.holder.position = SCNVector3(from.x + (to.x - from.x) * e,
                                                 from.y + (to.y - from.y) * e + Float(1.2 * sin(flight * .pi)),
                                                 from.z + (to.z - from.z) * e)
                if rig.dropped {
                    // Out of your hands small, growing as it goes, turning over.
                    let k = Float(0.45 + 0.55 * Stage3D.cubicOut(flight))
                    rig.holder.scale = SCNVector3(k, k, k)
                    rig.holder.eulerAngles = SCNVector3(0, Float(flight * 2 * .pi), 0)
                }
                continue
            }
            if rig.launchFrom != nil {
                rig.launchFrom = nil
                rig.holder.eulerAngles = SCNVector3(0, 0, 0)
                if rig.dropped {
                    rig.dropped = false
                    rig.holder.scale = SCNVector3(1, 1, 1)
                    // A little bounce where it lands, and a puff of dust.
                    landed(rig.holder, at: item.position)
                }
            }
            Stage3D.show(rig.holder, inView(item.position))
            if rig.holder.isHidden { continue }
            rig.holder.position = Stage3D.spot(item.position, deck(at: item.position, round: 0.3))
            let t = time + rig.phase
            let bob = 0.06 + 0.07 * sin(2.2 * t)
            rig.sway.position = SCNVector3(0, Float((rig.ticket ? 0.36 : 0.22) + bob), 0)
            rig.sway.eulerAngles = SCNVector3(0, Float(0.35 * sin(1.3 * t)), 0)
            rig.glow?.opacity = CGFloat(0.82 + 0.18 * sin(time * 3.2 + rig.phase * 2))
            // At night, the pool and ring on the ground but not the beam
            // (Dec 2026: "At night, items do not have a glow / rarity
            // indicator. They should"). The beam is what flared over the
            // darkened item as it bobbed; on the ground it reads as rarity.
            if let glow = rig.glow, glow.childNodes.count > 2 {
                glow.childNodes[2].isHidden = shownTime == .night
            }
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
            if let node = boxes[id] { vanish(node) }
            boxes[id] = nil
        }
        for (id, box) in world.lootboxes {
            if let node = boxes[id] {
                Stage3D.show(node, inView(box.position, pad: 1))
                if !node.isHidden, box.rare || box.supply { treasure(node, id: id, supply: box.supply) }
                continue
            }
            let kind: ToonModels.EskyKind = box.supply ? .supply : (box.rare ? .rare : .ordinary)
            let node = held(ToonModels.eskyNode(kind), scale: ToonModels.eskyScale)
            node.position = Stage3D.spot(box.position)
            content.addChildNode(node)
            boxes[id] = node
            if box.rare || box.supply, let model = node.childNodes.first {
                model.addChildNode(Stage3D.aura(supply: box.supply))
            }
            if !box.supply { appear(node) }
            // A supply drop floats down on a parachute (Dec 2026), swinging
            // gently, lands with a bump, and the canopy sags and folds away.
            if box.supply, time > 0.5 {
                let model = node.childNodes[0]
                let chute = ToonModels.parachute()
                model.addChildNode(chute)
                let fall = Stage3D.chuteFall
                let swingPhase = Double(id.raw) * 0.7
                animate(model, life: fall, owned: false) { crate, t in
                    // Steady, slowing a touch before the ground.
                    let left = 1 - (t + 0.25 * t * (1 - t))
                    crate.position = SCNVector3(0, Float(9 * left), 0)
                    let swing = Float(0.2 * sin(t * fall * 2.1 + swingPhase) * left)
                    crate.eulerAngles = SCNVector3(swing * 0.4, 0, swing)
                }
                // The canopy breathes as it fills with air.
                animate(chute, life: fall, owned: false) { canopy, t in
                    let breathe = Float(1 + 0.05 * sin(t * fall * 5 + swingPhase))
                    canopy.scale = SCNVector3(breathe, 2 - breathe, breathe)
                }
                animate(node, delay: fall, life: 0.3, owned: false) { holder, t in
                    let k = 1 - sin(t * .pi) * 0.12
                    holder.scale = SCNVector3(Float(2 - k), Float(k), Float(2 - k))
                }
                // Landed: the canopy loses its air and tips over to one side,
                // its edge coming to rest just above the grass, wobbles as it
                // settles, then shrinks away into the crate. Revised (Dec
                // 2026: "falls into the ground weirdly"): it used to squash
                // flat and sink, which sent it through the ground, and fade,
                // which showed its outline through itself.
                // Not owned: an owned animation with a delay hides its node
                // until it starts, which kept the canopy hidden all the way
                // down. It removes itself when done instead.
                animate(chute, delay: fall, life: 1.6, owned: false) { canopy, t in
                    guard t < 1 else {
                        canopy.removeFromParentNode()
                        return
                    }
                    let e = Float(Stage3D.cubicOut(min(1, t / 0.6)))
                    let settle = Float(0.07 * sin(t * 16) * max(0, 1 - t / 0.75))
                    let fold = 1 - 0.14 * e
                    let gone = t < 0.72 ? 1 : Float(max(0, 1 - Stage3D.cubicOut((t - 0.72) / 0.28)))
                    canopy.scale = SCNVector3(fold * gone, (1 - 0.08 * e) * gone, fold * gone)
                    canopy.position = SCNVector3(0.3 * e, 0.12 * e, 0)
                    canopy.eulerAngles = SCNVector3(0, 0, -0.78 * e + settle)
                }
            }
        }
    }

    /// When each rare crate or supply drop last gave off a glint.
    private var treasureGlint: [LootboxID: Double] = [:]

    /// The rare crate's purple aura and the supply drop's gold one breathe,
    /// and both give off glints in their colours now and then (Dec 2026: "it
    /// should feel more rare", then "stay faithful but at least have a glow
    /// aura around them purple and gold" - new models were tried and dropped).
    private func treasure(_ node: SCNNode, id: LootboxID, supply: Bool) {
        let phase = Double(id.raw) * 0.9
        if let aura = node.childNodes.first?.childNode(withName: "aura", recursively: false) {
            aura.opacity = CGFloat(0.8 + 0.2 * sin(time * 2.4 + phase))
            let k = Float(1 + 0.05 * sin(time * 2.4 + phase))
            aura.scale = SCNVector3(k, k, k)
        }
        let every = supply ? 0.5 : 0.4
        // No glints at night (Dec 2026: "There should be no fireflies") - in
        // the dark they drifted up like fireflies.
        guard shownTime != .night else { return }
        guard time - (treasureGlint[id] ?? -9) > every else { return }
        // Not while a supply drop is still coming down.
        if supply, let model = node.childNodes.first, model.position.y > 0.05 { return }
        treasureGlint[id] = time + Double.random(in: 0...0.15)
        let p = node.position
        let colours = supply ? [Toon.h("#FFD24A"), Toon.h("#FFF1C9")] : [Toon.h("#C258FF"), Toon.h("#FF5CC8")]
        glints(from: F3(p.x, 0.5, p.z), count: 1, colours: colours)
    }

    /// A soft aura round a rare crate (purple) or a supply drop (gold): a
    /// glow facing the camera, a little behind the crate so it rings it
    /// rather than covering it, added on, never white.
    ///
    /// Revised (Dec 2026: "Supply drops and rare loot boxes should have a
    /// purple and gold glow around them"): the glow was pushed back along the
    /// camera's line, which with the camera looking down put most of it under
    /// the ground, where it was cut away. Now a wide pool of the colour lies
    /// on the ground round the crate, and the halo stands only a little
    /// behind it, never reaching the ground.
    private static func aura(supply: Bool) -> SCNNode {
        let holder = SCNNode()
        holder.name = "aura"
        holder.castsShadow = false
        let material = supply ? goldAura : purpleAura

        let pool = SCNNode(geometry: SCNPlane(width: 2.6, height: 2.6))
        pool.geometry?.firstMaterial = material
        pool.eulerAngles.x = -.pi / 2
        pool.position = SCNVector3(0, 0.015, 0)
        pool.castsShadow = false
        pool.renderingOrder = 31
        holder.addChildNode(pool)

        let halo = SCNNode()
        halo.position = SCNVector3(0, 0.55, 0)
        halo.constraints = [SCNBillboardConstraint()]
        let plane = SCNPlane(width: 1.9, height: 1.9)
        plane.firstMaterial = material
        let glow = SCNNode(geometry: plane)
        glow.position = SCNVector3(0, 0, -0.25)
        glow.castsShadow = false
        glow.renderingOrder = 35
        halo.addChildNode(glow)
        holder.addChildNode(halo)
        return holder
    }

    private static let purpleAura = auraMaterial(UIColor(red: 0.72, green: 0.38, blue: 1, alpha: 1), name: "aura-purple")
    private static let goldAura = auraMaterial(UIColor(red: 1, green: 0.74, blue: 0.16, alpha: 1), name: "aura-gold")

    private static func auraMaterial(_ colour: UIColor, name: String) -> SCNMaterial {
        let m = wispMaterial(name) { g in
            let colours = [colour.withAlphaComponent(0.75).cgColor, colour.withAlphaComponent(0.35).cgColor,
                           colour.withAlphaComponent(0).cgColor] as CFArray
            guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours,
                                        locations: [0, 0.45, 1]) else { return }
            g.drawRadialGradient(fade, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                 endCenter: CGPoint(x: 64, y: 64), endRadius: 63, options: [])
        }
        m.blendMode = .add
        return m
    }

    /// How long a supply drop takes to float down.
    private static let chuteFall: Double = 3.0

    /// Your own chest within reach, ringed in white with an arrow bobbing over
    /// it - tap it to open it (Dec 2026: in 3D there is no chest button).
    private var chestRim: SCNNode?
    private var chestPointer: SCNNode?
    private var rimmed: ChestID?

    private func markChest(_ world: World) {
        var target: Chest?
        if let me = world.localPlayer, me.isAlive,
           let chest = world.reachableChest(for: me), chest.owner == me.team {
            target = chest
        }
        if target?.id != rimmed {
            if let old = rimmed, let holder = chests[old] { holder.scale = SCNVector3(1, 1, 1) }
            chestRim?.removeFromParentNode()
            chestPointer?.removeFromParentNode()
            chestRim = nil
            chestPointer = nil
            rimmed = target?.id
            if let target, let holder = chests[target.id] {
                let rim = Stage3D.whiteRim(around: ToonModels.chestNode(), centreY: 0.31)
                holder.addChildNode(rim)
                chestRim = rim
                // No arrow over it any more: GameScene's OPEN tag stands
                // there instead (Dec 2026) - see GameScene.updateChestTag.
            }
        }
        let pulse = 0.5 + 0.5 * sin(time * 5)
        if let rim = chestRim {
            let k = Float(1.07 + 0.025 * pulse)
            rim.scale = SCNVector3(k, k, k)
            rim.opacity = CGFloat(0.7 + 0.3 * pulse)
        }
        chestPointer?.position = SCNVector3(0, Float(1.05 + 0.1 * sin(time * 4)), 0)
        // In reach, it swells a little and breathes (Dec 2026: "appear more
        // easily interactive").
        if let rimmed, let holder = chests[rimmed] {
            let k = Float(1.1 + 0.03 * pulse)
            holder.scale = SCNVector3(k, k, k)
        }
    }

    /// A white rim round a model: its outline shell again, white and a little
    /// bigger, behind the black one.
    private static var rimMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor.white
        m.cullMode = .front
        return m
    }()

    static func whiteRim(around model: SCNNode, centreY: Float) -> SCNNode {
        let holder = SCNNode()
        holder.castsShadow = false
        if let shell = model.childNode(withName: "outline", recursively: true),
           let geometry = shell.geometry, let copy = geometry.copy() as? SCNGeometry {
            copy.materials = [rimMaterial]
            let node = SCNNode(geometry: copy)
            node.position = SCNVector3(0, -centreY, 0)
            node.castsShadow = false
            holder.addChildNode(node)
        }
        holder.pivot = SCNMatrix4Identity
        holder.position = SCNVector3(0, centreY, 0)
        return holder
    }

    private func syncChests(_ world: World) {
        for id in chests.keys where world.chests[id] == nil {
            if let node = chests[id] { vanish(node) }
            chests[id] = nil
        }
        defer { markChest(world) }
        for (id, chest) in world.chests {
            if let node = chests[id] {
                Stage3D.show(node, inView(chest.position, pad: 1))
                continue
            }
            // The box, and the lid on a hinge along its back top edge.
            let model = SCNNode()
            model.addChildNode(ToonModels.chestBase())
            let hinge = SCNNode()
            hinge.position = SCNVector3(0, ToonModels.chestHeight, -ToonModels.chestDepth / 2)
            let lid = ToonModels.chestLid()
            lid.position = SCNVector3(0, -ToonModels.chestHeight, ToonModels.chestDepth / 2)
            hinge.addChildNode(lid)
            model.addChildNode(hinge)
            let node = knockable(model)
            node.position = Stage3D.spot(chest.position)
            content.addChildNode(node)
            chests[id] = node
            chestLids[id] = ChestLid(hinge: hinge)
            appear(node)
        }
        openLids(world)
    }

    private final class ChestLid {
        let hinge: SCNNode
        var open: Double = 0
        var glintAt: Double = 0
        init(hinge: SCNNode) { self.hinge = hinge }
    }
    private var chestLids: [ChestID: ChestLid] = [:]

    /// Which chest the player has open, set by GameScene each frame.
    var openChest: ChestID?

    /// The chest you have open (Dec 2026): its lid swings up and back with a
    /// little bounce, gold glints rise out of it while you are in it, and it
    /// closes when you are done.
    private func openLids(_ world: World) {
        for id in chestLids.keys where world.chests[id] == nil { chestLids[id] = nil }
        // Anybody else standing at their own chest opens it too (Dec 2026:
        // "enemies should open chests"), whether or not they take anything.
        var visited = Set<ChestID>()
        for (actorID, actor) in world.actors where actorID != world.localPlayerID && actor.isAlive {
            guard (actors[actorID]?.stillness ?? 0) > 0.5,
                  let chest = world.reachableChest(for: actor), chest.owner == actor.team else { continue }
            visited.insert(chest.id)
        }
        for (id, lid) in chestLids {
            // A raided chest stands open and empty until its base is sealed
            // again (Dec 2026) - see Chest.looted.
            let looted = world.chests[id]?.looted == true
            let wanted: Double = id == openChest || visited.contains(id) || looted ? 1 : 0
            guard wanted != 0 || lid.open > 0.001 else { continue }
            // Opening springs; closing settles.
            let rate = wanted > lid.open ? 11.0 : 9.0
            lid.open += (wanted - lid.open) * min(1, lastDt * rate)
            if wanted == 0, lid.open < 0.002 { lid.open = 0 }
            let angle = 1.85 * Stage3D.backOut(min(1, lid.open))
            lid.hinge.eulerAngles = SCNVector3(Float(-angle), 0, 0)

            if lid.open > 0.6, !looted, time - lid.glintAt >= 0.12, let holder = chests[id] {
                lid.glintAt = time
                let x = Float.random(in: -0.3...0.3), z = Float.random(in: -0.18...0.18)
                let glint = sparkle(Bool.random() ? Toon.col(RenderPalette.treasure) : Toon.h("#FFC463"),
                                    size: Float.random(in: 0.05...0.08))
                glint.position = SCNVector3(x, 0.4, z)
                holder.addChildNode(glint)
                animate(glint, life: 0.6) { node, t in
                    node.position = SCNVector3(x, Float(0.4 + 0.7 * Stage3D.cubicOut(t)), z)
                    let k = Float(max(0.001, sin(t * .pi)))
                    node.scale = SCNVector3(k, k, k)
                }
            }
        }
    }

    private static let arcadeCarpet = false
    private static var rugNode: SCNNode?

    /// An old-school arcade carpet, 1 x 1: dark navy scattered with neon
    /// squiggles, triangles, rings and dots, inside a pink border. Lit like
    /// the ground, so shadows fall on it.
    private static func arcadeRug() -> SCNNode {
        if let made = rugNode { return made.clone() }
        let side = 256
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let gc = context.cgContext
            let frame = CGRect(x: 6, y: 6, width: side - 12, height: side - 12)
            let shape = UIBezierPath(roundedRect: frame, cornerRadius: 26)
            UIColor(red: 0.16, green: 0.13, blue: 0.3, alpha: 1).setFill()
            shape.fill()
            gc.saveGState()
            shape.addClip()
            let neon: [UIColor] = [UIColor(red: 1, green: 0.32, blue: 0.62, alpha: 1),
                                   UIColor(red: 0.25, green: 0.9, blue: 0.95, alpha: 1),
                                   UIColor(red: 1, green: 0.85, blue: 0.25, alpha: 1),
                                   UIColor(red: 0.6, green: 0.45, blue: 1, alpha: 1)]
            var seed: UInt32 = 7
            func roll() -> CGFloat {
                seed = seed &* 1_103_515_245 &+ 12_345
                return CGFloat((seed >> 16) & 0x7FFF) / 32_767
            }
            for index in 0..<34 {
                let colour = neon[index % neon.count]
                let x = 16 + roll() * CGFloat(side - 32), y = 16 + roll() * CGFloat(side - 32)
                let size = 8 + roll() * 12
                colour.setStroke()
                colour.setFill()
                let path = UIBezierPath()
                switch index % 4 {
                case 0:
                    path.move(to: CGPoint(x: x - size, y: y))
                    path.addCurve(to: CGPoint(x: x + size, y: y),
                                  controlPoint1: CGPoint(x: x - size / 3, y: y - size),
                                  controlPoint2: CGPoint(x: x + size / 3, y: y + size))
                    path.lineWidth = 3
                    path.stroke()
                case 1:
                    path.move(to: CGPoint(x: x, y: y - size * 0.6))
                    path.addLine(to: CGPoint(x: x + size * 0.6, y: y + size * 0.5))
                    path.addLine(to: CGPoint(x: x - size * 0.6, y: y + size * 0.5))
                    path.close()
                    path.lineWidth = 3
                    path.stroke()
                case 2:
                    UIBezierPath(ovalIn: CGRect(x: x - size / 2, y: y - size / 2, width: size, height: size)).fill()
                    UIColor(red: 0.16, green: 0.13, blue: 0.3, alpha: 1).setFill()
                    UIBezierPath(ovalIn: CGRect(x: x - size / 4, y: y - size / 4, width: size / 2, height: size / 2)).fill()
                default:
                    UIBezierPath(ovalIn: CGRect(x: x - 3, y: y - 3, width: 6, height: 6)).fill()
                }
            }
            gc.restoreGState()
            UIColor(red: 1, green: 0.32, blue: 0.62, alpha: 1).setStroke()
            shape.lineWidth = 7
            shape.stroke()
        }
        let plane = SCNPlane(width: 1, height: 1)
        let material = SCNMaterial()
        material.lightingModel = .lambert
        material.diffuse.contents = image
        material.writesToDepthBuffer = true
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        node.castsShadow = false
        let holder = SCNNode()
        holder.addChildNode(node)
        rugNode = holder
        return holder.clone()
    }

    private var lastDispense: [ObjectIdentifier: Double] = [:]

    /// A machine paying out (Dec 2026: "arcade machines should animate and
    /// drop the tokens"): it dips and bounces as the token flies out of it.
    private func dispense(near source: Vec2) {
        let at = Stage3D.spot(source)
        var nearest: SCNNode?
        var best: Float = 2.5
        for node in arcades.values {
            let dx = node.position.x - at.x, dz = node.position.z - at.z
            let d = (dx * dx + dz * dz).squareRoot()
            if d < best {
                best = d
                nearest = node
            }
        }
        guard let node = nearest, !node.isHidden,
              let knock = node.childNode(withName: "knock", recursively: false) else { return }
        let key = ObjectIdentifier(node)
        guard time - (lastDispense[key] ?? -9) > 0.2 else { return }
        lastDispense[key] = time
        animate(knock, life: 0.45, owned: false) { n, t in
            let s = t * 0.45
            let k = exp(-7 * s) * sin(22 * s)
            n.scale = SCNVector3(Float(1 + 0.09 * k), Float(1 - 0.12 * k), Float(1 + 0.09 * k))
            n.position = SCNVector3(0, 0, 0)
            n.rotation = SCNVector4(0, 1, 0, 0)
        }
    }

    private static func arcadeScale(_ kind: ArcadeKind) -> Float {
        kind == .full ? 1.7 : 1.3
    }

    private func syncArcades(_ world: World) {
        for id in arcades.keys where world.arcades[id] == nil {
            if let node = arcades[id] {
                vanish(node)
                // A kiosk gone (one in a base, raided): its rig too.
                if kiosks.contains(where: { $0.holder === node }) {
                    kiosks.removeAll { $0.holder === node }
                    kioskLit = nil
                    kioskRim = nil
                    kioskPointer = nil
                }
            }
            arcades[id] = nil
        }
        for (id, machine) in world.arcades {
            if let node = arcades[id] {
                Stage3D.show(node, inView(machine.centre, pad: 3))
                continue
            }
            // In 3D the map's machines are token kiosks (Dec 2026: "Arcades
            // can go, lets completely replace with the kiosks, these should
            // now drop the tokens") - see syncKiosks. And so is the one you
            // put in your base: "you should be able to find kiosks to put in
            // the base to have a shop and ticket spawner".
            if Bodies.solid {
                let node = knockable(ToonModels.kiosk())
                node.position = Stage3D.spot(machine.centre)
                content.addChildNode(node)
                arcades[id] = node
                arcadeTops[id] = 1.1
                addKiosk(node, at: machine.centre, id: id)
                appear(node)
                continue
            }
            let s = Stage3D.arcadeScale(machine.kind)
            let node = knockable(ToonModels.arcadeNode(scale: s), scale: s)
            node.position = Stage3D.spot(machine.centre)
            content.addChildNode(node)
            arcades[id] = node
            arcadeTops[id] = 1.72 * s
            // The map's own machines on an arcade carpet (Dec 2026) - off for
            // now: "too aggressive and random".
            if Stage3D.arcadeCarpet, machine.owner == nil {
                let rug = Stage3D.arcadeRug()
                rug.scale = SCNVector3(Float(machine.kind.width) + 0.5, 1, Float(machine.kind.height) + 0.5)
                rug.position = SCNVector3(0, 0.012, 0)
                node.addChildNode(rug)
            }
            appear(node)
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
                // Faces the way it flies; the child rolls.
                node = SCNNode()
                let roll = SCNNode()
                roll.addChildNode(ToonModels.projectileNode())
                node.addChildNode(roll)
                content.addChildNode(node)
                bullets[shot.id] = node
                // Seen leaving the barrel: start at the muzzle and ease onto
                // the simulation's line over the first tile or so.
                if !shot.fromTurret, let rig = actors[shot.owner] {
                    let muzzle = fired(rig)
                    let at = Stage3D.spot(shot.position)
                    ballStart[shot.id] = (dx: muzzle.x - at.x, dz: muzzle.z - at.z, h: Double(muzzle.y))
                }
            }
            node.isHidden = !inView(shot.position)
            if node.isHidden { continue }

            // A ball, not a bullet: out of the barrel, down under gravity and
            // bouncing along, rolling as it goes. Only the LOOK - where it is on
            // the map and what it hits are the simulation's, at full speed.
            let travelled = max(0, GameConfig.Blaster.range - shot.distanceRemaining)
            let speed = max(0.001, shot.velocity.length)
            let r = Bodies.ballRadius
            let start = ballStart[shot.id]
            let height = r + Stage3D.bounce(after: travelled / speed, from: start?.h ?? 0.56)
            var at = Stage3D.spot(shot.position, Float(height))
            if let start {
                let left = Float(1 - Stage3D.cubicOut(min(1, travelled / 1.2)))
                at.x += start.dx * left
                at.z += start.dz * left
            }
            node.position = at
            // Squeezed out of the barrel: small and stretched along its flight,
            // rounding out within the first tile.
            let grow = Float(min(1, 0.55 + travelled / 0.35 * 0.45))
            let stretch = Float(start == nil ? 0 : max(0, 1 - travelled / 0.9))
            node.scale = SCNVector3(grow * (1 + 0.45 * stretch), grow * (1 - 0.15 * stretch), grow * (1 - 0.15 * stretch))
            // A short wake of fading dots while it is fresh out of the gun.
            if start != nil, travelled < 2.2, time - (ballTrailAt[shot.id] ?? -1) >= 0.03 {
                ballTrailAt[shot.id] = time
                let dot = Stage3D.sprite(Stage3D.muzzlePuff, size: 0.2, name: "wake")
                dot.position = at
                effects.addChildNode(dot)
                animate(dot, life: 0.22) { node, t in
                    let k = Float(max(0.001, 1 - t))
                    node.scale = SCNVector3(k, k, k)
                    node.opacity = CGFloat(0.6 * (1 - t))
                }
            }
            node.eulerAngles = SCNVector3(0, Float(atan2(shot.velocity.y, shot.velocity.x)), 0)
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(-travelled / r))
        }
        for id in bullets.keys where !live.contains(id) {
            bullets[id]?.removeFromParentNode()
            bullets[id] = nil
            ballStart[id] = nil
            ballTrailAt[id] = nil
        }
    }

    /// How high a ball's bottom is `t` seconds after it was fired: it leaves
    /// the barrel at gun height with a little lift, falls, and bounces, each
    /// bounce lower than the last.
    private static func bounce(after t: Double, from muzzle: Double = 0.56) -> Double {
        let gravity = 18.0, keep = 0.55
        var height = max(0, muzzle - Bodies.ballRadius)
        var rise = 1.2
        var left = t
        for _ in 0..<8 {
            let landing = (rise + (rise * rise + 2 * gravity * height).squareRoot()) / gravity
            if left <= landing {
                return max(0, height + rise * left - 0.5 * gravity * left * left)
            }
            left -= landing
            rise = (gravity * landing - rise) * keep
            height = 0
        }
        return 0
    }

    private func syncBombs(_ world: World) {
        var live = Set<BombID>()
        for bomb in world.bombs {
            live.insert(bomb.id)
            let node: SCNNode
            if let held = bombs[bomb.id] {
                node = held
            } else {
                let type: ItemType
                switch bomb.kind {
                case .firework: type = .fireworks
                case .popper: type = .popper
                case .stink: type = .stink
                case .foam: type = .foam
                default: type = .bomb
                }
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
            if bomb.kind == .firework {
                // A rocket (Dec 2026: "trail and dart"): nose first along its
                // flight, nosing up a touch, weaving slightly and spinning on its
                // own axis, with fire and smoke pouring off the tail.
                rocket(node, bomb)
                continue
            }
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(-time * 7))

            // A sparkly trail behind it: a glint every few hundredths of a
            // second where it has just been, twinkling out as it falls behind.
            if !node.isHidden, time - (bombTrail[bomb.id] ?? -1) >= 0.035 {
                bombTrail[bomb.id] = time
                let warm = [Toon.h("#FFE04A"), Toon.h("#FFA63D"), Toon.h("#FF8AD0"), Toon.h("#FFC463")]
                let palette: [Col]
                switch bomb.kind {
                case .firework, .popper: palette = RenderPalette.confetti.map { Toon.col($0) }
                case .stink: palette = [Toon.h("#9BE38A"), Toon.h("#C8F59A"), Toon.h("#7FCF6E")]
                case .foam: palette = [Toon.h("#FF8CC8"), Toon.h("#F7D1FF"), Toon.h("#FFB3DA")]
                default: palette = warm
                }
                let colour = palette[Int.random(in: 0..<palette.count)]
                let glint = sparkle(colour, size: Float.random(in: 0.05...0.09))
                let jitter = F3(Float.random(in: -0.08...0.08), Float.random(in: -0.06...0.06), Float.random(in: -0.08...0.08))
                let from = SCNVector3(node.position.x + jitter.x, node.position.y + jitter.y, node.position.z + jitter.z)
                glint.position = from
                effects.addChildNode(glint)
                let spin = Float.random(in: -3...3)
                animate(glint, life: 0.45) { star, t in
                    star.position = SCNVector3(from.x, from.y - Float(0.15 * t), from.z)
                    let k = Float(max(0.001, sin(min(1, t * 1.6 + 0.2) * .pi) * (1 - t * 0.5)))
                    star.scale = SCNVector3(k, k, k)
                    star.childNodes.first?.eulerAngles = SCNVector3(0, 0, spin * Float(t))
                }
            }
        }
        for id in bombs.keys where !live.contains(id) {
            bombs[id]?.removeFromParentNode()
            bombs[id] = nil
            bombTrail[id] = nil
        }
    }

    /// A firework in flight: points along its path and leaves a trail.
    private func rocket(_ node: SCNNode, _ bomb: Bomb) {
        let speed = max(0.001, bomb.velocity.length)
        let weave = 0.12 * sin(time * 22 + Double(bomb.id.raw))
        let ahead = F3(Float(bomb.velocity.x / speed), 0, Float(-bomb.velocity.y / speed))
        let side = F3(-ahead.z, 0, ahead.x)
        let dir = simd_normalize(ahead + side * Float(weave) + F3(0, 0.18, 0))
        node.position.y = Float(0.5 + 0.05 * sin(time * 17))
        node.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: dir)
        node.childNodes.first?.eulerAngles = SCNVector3(0, Float(time * 14), 0)
        guard !node.isHidden else { return }

        let tail = F3(node.position.x, node.position.y, node.position.z) - dir * 0.32
        let last = bombTrail[bomb.id] ?? -1
        guard time - last >= 0.022 else { return }
        bombTrail[bomb.id] = time
        // Fire: hot yellow to orange, shrinking fast.
        let hot = [Toon.h("#FFE04A"), Toon.h("#FFB23D"), Toon.h("#FF7A3D"), Toon.h("#FF8AD0")]
        let flame = sparkle(hot[Int.random(in: 0..<hot.count)], size: Float.random(in: 0.1...0.16))
        flame.position = SCNVector3(tail.x, tail.y, tail.z)
        effects.addChildNode(flame)
        let kick = -dir * Float.random(in: 0.15...0.3)
        animate(flame, life: 0.22) { star, t in
            let e = Float(Stage3D.cubicOut(t))
            star.position = SCNVector3(tail.x + kick.x * e, tail.y + kick.y * e, tail.z + kick.z * e)
            let k = Float(max(0.001, 1 - t))
            star.scale = SCNVector3(k, k, k)
        }
        // Smoke every other time: a soft lilac-grey puff that swells, rises and thins.
        guard Int(time / 0.022) % 2 == 0 else { return }
        let smoke = ToonModels.puff(Col(0.86, 0.84, 0.93))
        smoke.position = SCNVector3(tail.x, tail.y, tail.z)
        effects.addChildNode(smoke)
        let drift = F3(Float.random(in: -0.08...0.08), Float.random(in: 0.15...0.3), Float.random(in: -0.08...0.08))
        animate(smoke, life: 0.75) { node, t in
            let e = Float(Stage3D.cubicOut(t))
            node.position = SCNVector3(tail.x + drift.x * e, tail.y + drift.y * e, tail.z + drift.z * e)
            let k = Float(0.8 + 1.6 * e)
            node.scale = SCNVector3(k, k, k)
            node.opacity = CGFloat(0.6 * (1 - t) * (1 - t))
        }
    }

    // MARK: Gas and foam (Dec 2026)

    // Dec 2026: "the gas should look / feel similar to how it looks in the 2d
    // game" - GasRenderer's cloud, laid on the ground: a flat see-through body
    // whose edge rolls in slow lobes, and a smaller core drifting inside it,
    // both from the same outline maths, rebuilt a dozen times a second.

    private static var wispMaterials: [String: SCNMaterial] = [:]

    /// A flat, unlit sprite material from a drawing, cached by name.
    private static func wispMaterial(_ name: String, draw: (CGContext) -> Void) -> SCNMaterial {
        if let made = wispMaterials[name] { return made }
        let side: CGFloat = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            draw(context.cgContext)
        }
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = image
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        if name.hasPrefix("smoke-"), !name.hasSuffix("-white") { m.multiply.contents = Stage3D.gasShade }
        wispMaterials[name] = m
        return m
    }

    /// The gas's own green, for wisps.
    private static let wispGreen = UIColor(red: 0.78, green: 0.96, blue: 0.6, alpha: 1)

    /// The smoke skull (wide, lumpy, warped - see skullWisp), as a picture:
    /// in the gas's green, or white for the stink can's label.
    static func skullMaterial(_ variant: Int, white: Bool = false) -> SCNMaterial {
        wispMaterial("smoke-skull-wide-\(variant)\(white ? "-white" : "")", draw: { gc in
            var seed = UInt32(variant * 7919 + 17)
            func roll() -> CGFloat {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return CGFloat((seed >> 16) & 0x7FFF) / 32_767
            }
            // A warped oval: its edge swells and pinches on two slow waves.
            func warp(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ wobble: CGFloat) {
                let phase = roll() * 6
                let path = UIBezierPath()
                for i in 0..<40 {
                    let a = CGFloat(i) / 40 * 2 * .pi
                    let w = 1 + wobble * (0.6 * sin(a * 3 + phase) + 0.4 * sin(a * 5 - phase * 1.7))
                    let point = CGPoint(x: cx + cos(a) * rx * w, y: cy + sin(a) * ry * w)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.close()
                path.fill()
            }
            // Wide, with a lumpy edge of warped puffs round it and a row of
            // drips for the jaw (Dec 2026, after Heath's Brawl Stars crop).
            (white ? UIColor.white : wispGreen).setFill()
            warp(64, 56, 40, 26, 0.06)
            for k in 0..<12 {
                let a = CGFloat(k) / 12 * 2 * .pi
                let r = 13 + roll() * 4
                warp(64 + cos(a) * 44, 54 + sin(a) * 30, r, r * (0.85 + roll() * 0.3), 0.12)
            }
            for x in [44, 57, 71, 84] as [CGFloat] {
                warp(x + (roll() - 0.5) * 3, 88 + (roll() - 0.5) * 3, 9 + roll() * 3, 8 + roll() * 3, 0.12)
            }
            gc.setBlendMode(.clear)
            for eye in [44, 84] as [CGFloat] {
                warp(eye + (roll() - 0.5) * 3, 54 + (roll() - 0.5) * 3, 12 + roll() * 2, 13 + roll() * 2, 0.14)
            }
            warp(64, 72, 5, 5.5, 0.2)
            gc.setBlendMode(.normal)
        })
    }

    /// The foam's own pale pink, for its wisps.
    private static let wispPink = UIColor(red: 1, green: 0.78, blue: 0.91, alpha: 1)

    /// A question mark made of foam, in the smoke skull's style: warped puffs
    /// along a hook, a stem and a dot. Three wobbled versions.
    static func questionMaterial(_ variant: Int, white: Bool = false) -> SCNMaterial {
        wispMaterial("smoke-question-derpy-\(variant)\(white ? "-white" : "")") { _ in
            var seed = UInt32(variant * 7919 + 29)
            func roll() -> CGFloat {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return CGFloat((seed >> 16) & 0x7FFF) / 32_767
            }
            func warp(_ cx: CGFloat, _ cy: CGFloat, _ rx: CGFloat, _ ry: CGFloat, _ wobble: CGFloat) {
                let phase = roll() * 6
                let path = UIBezierPath()
                for i in 0..<40 {
                    let a = CGFloat(i) / 40 * 2 * .pi
                    let w = 1 + wobble * (0.6 * sin(a * 3 + phase) + 0.4 * sin(a * 5 - phase * 1.7))
                    let point = CGPoint(x: cx + cos(a) * rx * w, y: cy + sin(a) * ry * w)
                    if i == 0 { path.move(to: point) } else { path.addLine(to: point) }
                }
                path.close()
                path.fill()
            }
            // Derpy (Dec 2026): every one its own lopsided hook - a wider or
            // tighter curl, lumps of all sizes knocked about, a stem that
            // wanders and a dot that never quite sits under it.
            (white ? UIColor.white : wispPink).setFill()
            let curl = 21 + roll() * 9
            let cx = 64 + (roll() - 0.5) * 8, cy = 42 + (roll() - 0.5) * 6
            for degrees in [165, 130, 95, 60, 25, -10, -42] as [CGFloat] {
                let a = (degrees + (roll() - 0.5) * 16) * .pi / 180
                let r = 10 + roll() * 8
                warp(cx + cos(a) * curl + (roll() - 0.5) * 7, cy - sin(a) * curl + (roll() - 0.5) * 7,
                     r, r * (0.75 + roll() * 0.5), 0.2)
            }
            let lean = (roll() - 0.5) * 10
            warp(cx + 6 + lean * 0.5, cy + 31, 10 + roll() * 4, 10 + roll() * 4, 0.18)
            warp(cx + 2 + lean, cy + 40 + roll() * 2, 9 + roll() * 3, 9 + roll() * 3, 0.18)
            warp(cx + 1 + lean + (roll() - 0.5) * 10, cy + 70 + roll() * 3, 8 + roll() * 3, 7 + roll() * 3, 0.2)
        }
    }

    private static func sprite(_ material: SCNMaterial, size: Float, name: String) -> SCNNode {
        let plane = SCNPlane(width: CGFloat(size), height: CGFloat(size))
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.eulerAngles = SCNVector3(-Stage3D.pitch, 0, 0)
        node.castsShadow = false
        node.renderingOrder = 60
        node.name = name
        return node
    }

    /// A skull made of gas (Dec 2026, after Brawl Stars: "integrated into the
    /// smoke"): a puff swells, the skull forms out of it - drawn in the gas's
    /// own green, as a line, hollow eyes - rises, and comes apart into little
    /// puffs that drift off and fade. `size` across.
    private func skullWisp(at start: SCNVector3, size: Float, rise: Float, life: Double, in parent: SCNNode,
                           question: Bool = false) {
        // The skull is built out of puffs (Dec 2026: "skulls made of smoke",
        // after Brawl Stars): one flat gas green, a lumpy edge of round beads
        // round the head, bumps for the jaw, and bubbly eye holes, nose and
        // tooth gaps cut through. Three hand-wobbled versions, so no two look
        // machine-made ("too perfect").
        let variant = Int.random(in: 0..<(question ? 6 : 3))
        let face = question ? Stage3D.questionMaterial(variant) : Stage3D.skullMaterial(variant)
        let puffMaterial = Stage3D.wispMaterial(question ? "puff-foam" : "puff") { _ in
            (question ? Stage3D.wispPink : Stage3D.wispGreen).withAlphaComponent(0.9).setFill()
            UIBezierPath(ovalIn: CGRect(x: 8, y: 8, width: 112, height: 112)).fill()
        }
        let holder = SCNNode()
        holder.position = start
        let skull = Stage3D.sprite(face, size: size, name: "face")
        // Each one leaning its own way.
        skull.eulerAngles.z = Float.random(in: -0.3...0.3)
        holder.addChildNode(skull)
        var puffs: [(node: SCNNode, angle: Float)] = []
        for index in 0..<5 {
            let puff = Stage3D.sprite(puffMaterial, size: size * (index == 0 ? 0.7 : 0.32), name: "puff")
            puff.opacity = 0
            holder.addChildNode(puff)
            puffs.append((node: puff, angle: Float(index) * 1.57 + 0.4))
        }
        parent.addChildNode(holder)
        let sway = Double.random(in: 0..<(2 * .pi))
        animate(holder, life: life) { node, t in
            node.position = SCNVector3(start.x + Float(0.1 * sin(t * 5 + sway)), start.y + rise * Float(t), start.z)
            // Forms out of a puff...
            let form = min(1, t / 0.22)
            let shown: Double = t < 0.22 ? form : (t < 0.58 ? 1 : max(0, 1 - (t - 0.58) / 0.2))
            let grow = Float(0.45 + 0.55 * Stage3D.backOut(form))
            skull.scale = SCNVector3(grow, grow, grow)
            skull.opacity = CGFloat(shown)
            let birth = puffs[0].node
            birth.opacity = CGFloat(t < 0.3 ? 0.85 * sin(t / 0.3 * .pi) : 0)
            let b = Float(0.5 + t / 0.3 * 0.7)
            birth.scale = SCNVector3(b, b, b)
            // ...and comes apart into little puffs.
            let apart = t > 0.55 ? (t - 0.55) / 0.45 : 0
            for puff in puffs.dropFirst() {
                let out = Float(Stage3D.cubicOut(apart)) * size * 0.7
                puff.node.position = SCNVector3(cos(puff.angle) * out, sin(puff.angle) * out * 0.6, 0)
                puff.node.opacity = CGFloat(apart > 0 ? 0.85 * (1 - apart) : 0)
                let k = Float(0.6 + 0.8 * apart)
                puff.node.scale = SCNVector3(k, k, k)
            }
        }
    }

    private final class CloudRig {
        let holder = SCNNode()
        let body = SCNNode()
        let core = SCNNode()
        /// Thinner, smaller copies of the body stacked up above it, so the
        /// cloud has height and somebody walking in is IN it.
        var layers: [SCNNode] = []
        var phase: Double
        var rebuiltAt: Double = -1
        var skullAt: Double = 0
        let foam: Bool
        init(foam: Bool, phase: Double) {
            self.foam = foam
            self.phase = phase
        }
    }
    private var clouds: [GasCloudID: CloudRig] = [:]

    private static var gasMaterials: [String: SCNMaterial] = [:]

    /// A flat, unlit, see-through fill.
    private static func gasMaterial(_ colour: UIColor, alpha: CGFloat) -> SCNMaterial {
        let key = "\(colour)-\(alpha)"
        if let made = gasMaterials[key] { return made }
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = colour
        m.transparency = alpha
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        m.multiply.contents = Stage3D.gasShade
        gasMaterials[key] = m
        return m
    }

    /// The light the gas is seen in: unlit, so it would glow at night
    /// otherwise (Dec 2026: "gas shouldnt be so bright at night"). The time of
    /// day's tint, on the clouds and the skulls and question marks that come
    /// off them - not on the white ones painted on the cans.
    private static var gasShade = UIColor.white

    private func shadeGas(_ tint: F3) {
        Stage3D.gasShade = UIColor(red: CGFloat(tint.x), green: CGFloat(tint.y), blue: CGFloat(tint.z), alpha: 1)
        for (_, m) in Stage3D.gasMaterials { m.multiply.contents = Stage3D.gasShade }
        for (name, m) in Stage3D.wispMaterials
        where name.hasPrefix("smoke-") && !name.hasSuffix("-white") {
            m.multiply.contents = Stage3D.gasShade
        }
    }

    /// GasRenderer.outline on the ground: fourteen samples round a circle
    /// whose radius rises and falls with two moving waves, curved through the
    /// midpoints.
    private static func cloudShape(radius: Double, phase: Double, material: SCNMaterial) -> SCNGeometry {
        let samples = 14
        var points: [SIMD2<Double>] = []
        for index in 0..<samples {
            let angle = 2 * Double.pi * Double(index) / Double(samples)
            let wobble = 0.84 + 0.13 * sin(angle * 3 + phase * 1.15) + 0.09 * sin(angle * 5 - phase * 0.73)
            points.append(SIMD2<Double>(cos(angle) * radius * wobble, sin(angle) * radius * wobble))
        }
        var ring: [SCNVector3] = [SCNVector3(0, 0, 0)]
        for index in 0..<samples {
            let previous = points[(index + samples - 1) % samples]
            let current = points[index]
            let next = points[(index + 1) % samples]
            let from = (previous + current) / 2, to = (current + next) / 2
            for step in 0..<4 {
                let t = Double(step) / 4, u = 1 - t
                let p = from * (u * u) + current * (2 * u * t) + to * (t * t)
                ring.append(SCNVector3(Float(p.x), 0, Float(-p.y)))
            }
        }
        let n = ring.count - 1
        var indices: [UInt16] = []
        for k in 1...n {
            indices.append(0)
            indices.append(UInt16(k))
            indices.append(UInt16(k % n + 1))
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: ring)],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [material]
        return geometry
    }

    /// The stacked layers: height and size. Narrowing as it rises, like a heap
    /// of gas sitting on the ground.
    private static let cloudLayers: [(y: Float, size: Float)] = [
        (y: 0.3, size: 0.97), (y: 0.58, size: 0.9), (y: 0.86, size: 0.78), (y: 1.12, size: 0.6)
    ]

    private func syncGas(_ world: World) {
        for id in clouds.keys where world.gasClouds[id] == nil {
            if let rig = clouds[id] {
                // Thins away and spreads a little, as in 2D.
                let startScale = rig.holder.scale.x
                let startOpacity = rig.holder.opacity
                animate(rig.holder, life: 0.5) { node, t in
                    let k = startScale + (1.3 - startScale) * Float(t)
                    node.scale = SCNVector3(k, 1, k)
                    node.opacity = startOpacity * CGFloat(1 - t)
                }
            }
            clouds[id] = nil
        }
        for (id, cloud) in world.gasClouds {
            let rig: CloudRig
            if let made = clouds[id] {
                rig = made
            } else {
                rig = CloudRig(foam: cloud.kind == .foam, phase: Double(cloud.id.raw) * 1.7)
                rig.body.position = SCNVector3(0, 0.04, 0)
                rig.core.position = SCNVector3(0, 0.05, 0)
                rig.body.renderingOrder = 45
                rig.core.renderingOrder = 46
                rig.body.castsShadow = false
                rig.core.castsShadow = false
                rig.holder.addChildNode(rig.body)
                rig.holder.addChildNode(rig.core)
                for level in 1...Stage3D.cloudLayers.count {
                    let layer = SCNNode()
                    layer.position = SCNVector3(0, Stage3D.cloudLayers[level - 1].y, 0)
                    layer.renderingOrder = 46 + level
                    layer.castsShadow = false
                    rig.holder.addChildNode(layer)
                    rig.layers.append(layer)
                }
                rig.holder.position = Stage3D.spot(cloud.centre)
                content.addChildNode(rig.holder)
                clouds[id] = rig
            }
            rig.phase += lastDt * 0.55
            rig.holder.isHidden = !inView(cloud.centre, pad: Float(cloud.radius))
            guard !rig.holder.isHidden else { continue }

            if time - rig.rebuiltAt >= 0.08 {
                rig.rebuiltAt = time
                let bodyMaterial = rig.foam ? Stage3D.gasMaterial(RenderPalette.foam, alpha: 0.78)
                                            : Stage3D.gasMaterial(RenderPalette.gas, alpha: 0.42)
                let coreMaterial = rig.foam ? Stage3D.gasMaterial(RenderPalette.foamCore, alpha: 0.55)
                                            : Stage3D.gasMaterial(RenderPalette.gas, alpha: 0.3)
                rig.body.geometry = Stage3D.cloudShape(radius: cloud.radius, phase: rig.phase, material: bodyMaterial)
                rig.core.geometry = Stage3D.cloudShape(radius: cloud.radius * 0.62, phase: rig.phase * 1.35 + 2.2,
                                                       material: coreMaterial)
                let layerMaterial = rig.foam ? Stage3D.gasMaterial(RenderPalette.foam, alpha: 0.32)
                                             : Stage3D.gasMaterial(RenderPalette.gas, alpha: 0.16)
                for (level, layer) in rig.layers.enumerated() {
                    let spec = Stage3D.cloudLayers[level]
                    layer.geometry = Stage3D.cloudShape(radius: cloud.radius * Double(spec.size),
                                                        phase: rig.phase * (1 + 0.2 * Double(level + 1)) + Double(level) * 1.9,
                                                        material: layerMaterial)
                }
            }

            // Billows out as it spreads and thins as it goes, off the one number
            // the damage is gated on. Thinner round you inside your own foam.
            let density = max(0, min(1, cloud.density))
            var inside = false
            if rig.foam, let me = world.localPlayer {
                inside = (me.position - cloud.centre).length < cloud.radius * 0.9
            }
            rig.holder.opacity = CGFloat(density * (inside ? 0.6 : 1))
            let k = Float(0.62 + density * 0.38)
            rig.holder.scale = SCNVector3(k, 1, k)

            // Cartoon skulls drifting up out of stink gas, question marks out
            // of foam (Dec 2026).
            if density > 0.3, time - rig.skullAt >= 0.45 {
                rig.skullAt = time + Double.random(in: 0...0.2)
                let angle = Double.random(in: 0..<(2 * .pi))
                let reach = cloud.radius * Double(k) * Double.random(in: 0.1...0.7)
                let x = Float(cloud.centre.x + cos(angle) * reach), z = -Float(cloud.centre.y + sin(angle) * reach)
                skullWisp(at: SCNVector3(x, 0.4, z), size: Float.random(in: 0.45...0.65), rise: 1.0,
                          life: 1.8, in: effects, question: rig.foam)
            }
        }
    }

    // MARK: Flags

    private func syncFlags(_ world: World) {
        for team in TeamID.all {
            let state = world.flags[team]
            let up = (state?.placed ?? false) && (state?.standing ?? false)
            guard up, let at = world.flagPosition(of: team) else {
                if let rig = flags[team] {
                    vanish(rig.holder)
                    for dot in rig.tether { dot.removeFromParentNode() }
                }
                flags[team] = nil
                continue
            }
            let rig: FlagRig
            if let held = flags[team] {
                rig = held
            } else {
                rig = FlagRig(team)
                content.addChildNode(rig.holder)
                flags[team] = rig
                // Goes up: the pole pops in and the flag runs up it.
                if time > 0.5 {
                    appear(rig.holder)
                    rig.swing.position.y = 0.15
                    pops.append(Pop(node: rig.swing, kind: .raise, age: 0))
                }
            }
            rig.holder.position = Stage3D.spot(at)
            Stage3D.show(rig.holder, inView(at, pad: 1))

            // Being taken: the ring fills in the base's own colour (Dec 2026:
            // "the flag ring colour should match the enemy's base").
            let full = team == world.localPlayer?.team ? world.difficulty.peoplesFlagTime
                                                        : GameConfig.Flag.captureTime
            let share = full > 0 ? min(1, max(0, (state?.progress ?? 0) / full)) : 0
            rig.capturer = state?.capturer ?? rig.capturer
            captureRing(rig, share: share, owner: team)
            rig.clock += lastDt * (1 + 2.5 * share)

            // Being taken reads as being pulled down (Dec 2026: "more
            // intuitive"): the flag slides down its pole as the ring fills.
            rig.lower += (share - rig.lower) * min(1, lastDt * 6)
            if share > 0 || rig.lower > 0.0005 {
                rig.swing.position.y = Float(1.02 - 0.55 * rig.lower)
            }

            guard !rig.holder.isHidden else { continue }
            // The cloth at 30 a second is plenty for a flag and half the work.
            frameParity.toggle()
            guard frameParity || rig.cloth.geometry == nil else { continue }
            let made = ToonModels.cloth(time: rig.clock, phase: rig.phase, colour: rig.colour)
            rig.cloth.geometry = made.body
            rig.outline.geometry = made.hull
            rig.swing.eulerAngles = SCNVector3(0, Float(0.14 * sin(rig.clock * 1.1 + rig.phase)), 0)
        }
    }

    /// Pieces in the capture ring.
    private static let ringPieces = 120   // gapless, so the fill reads as one smooth band

    /// The capture ring (Dec 2026: "flags need a ring to know that they are
    /// being raided"): round the flag at the real capture radius, a faint
    /// track and a soft pool in the taker's colour, and the ring itself
    /// filling clockwise from the top, piece by piece, in their colour, with
    /// sparks flying off its leading end. The flag shakes harder the closer
    /// it is to going. Gone when nobody is taking it.
    private func captureRing(_ rig: FlagRig, share: Double, owner: TeamID) {
        rig.share = share
        guard share > 0.001, let taker = rig.capturer else {
            if let ring = rig.ring {
                vanish(ring)
                rig.ring = nil
                rig.ringPieces = []
                rig.ringTeam = nil
                rig.shownPieces = 0
            }
            rig.holder.eulerAngles = SCNVector3(0, 0, 0)
            return
        }

        let radius = Float(GameConfig.Flag.captureRadius)
        if rig.ring == nil || rig.ringTeam != taker {
            rig.ring?.removeFromParentNode()
            let colour = Toon.col(RenderPalette.colour(for: owner))
            let ring = SCNNode()
            ring.castsShadow = false
            let pool = ToonModels.flatDisc(colour)
            pool.name = "pool"
            pool.scale = SCNVector3(radius, 1, radius)
            pool.opacity = 0.14
            ring.addChildNode(pool)
            let track = ToonModels.flatRing(Col(0.2, 0.22, 0.28))
            track.scale = SCNVector3(radius, 1, radius)
            track.position = SCNVector3(0, 0.03, 0)
            track.opacity = 0.35
            ring.addChildNode(track)
            var pieces: [SCNNode] = []
            let step = 2 * Float.pi / Float(Stage3D.ringPieces)
            for index in 0..<Stage3D.ringPieces {
                let piece = ToonModels.ringPiece(colour, count: Stage3D.ringPieces)
                piece.scale = SCNVector3(radius, 1, radius)
                piece.position = SCNVector3(0, 0.05, 0)
                piece.eulerAngles = SCNVector3(0, -(1.5 * Float.pi + step * Float(index)), 0)
                piece.isHidden = true
                ring.addChildNode(piece)
                pieces.append(piece)
            }
            // A bright bead riding the leading end, so the fill reads as moving.
            let head = sparkle(colour, size: 0.2)
            head.name = "head"
            ring.addChildNode(head)
            rig.holder.addChildNode(ring)
            appear(ring)
            rig.ring = ring
            rig.ringPieces = pieces
            rig.ringTeam = taker
            rig.shownPieces = 0
        }

        let shown = min(Stage3D.ringPieces, Int((share * Double(Stage3D.ringPieces)).rounded(.up)))
        if shown != rig.shownPieces {
            for (index, piece) in rig.ringPieces.enumerated() {
                piece.isHidden = index >= shown
            }
            rig.shownPieces = shown
        }

        // The pool breathes, quicker as it fills.
        if let pool = rig.ring?.childNode(withName: "pool", recursively: false) {
            pool.opacity = CGFloat(0.12 + 0.08 * share + 0.05 * sin(time * (6 + 8 * share)))
        }

        if let head = rig.ring?.childNode(withName: "head", recursively: false) {
            let a = 1.5 * Double.pi + share * 2 * Double.pi
            head.position = SCNVector3(Float(cos(a)) * radius, 0.12, Float(sin(a)) * radius)
            let k = Float(1 + 0.25 * sin(time * 14))
            head.scale = SCNVector3(k, k, k)
        }

        // The flag shakes.
        let shake = Float(0.05 * share * sin(time * 38))
        rig.holder.eulerAngles = SCNVector3(Float(0.03 * share * sin(time * 31)), 0, shake)

        // Sparks off the leading end of the fill.
        guard !rig.holder.isHidden, time - rig.sparkAt >= 0.07 else { return }
        rig.sparkAt = time
        let angle = 1.5 * Double.pi + share * 2 * Double.pi
        let x = Float(cos(angle)) * radius, z = Float(sin(angle)) * radius
        let colour = Toon.col(RenderPalette.colour(for: owner))
        let spark = sparkle(Bool.random() ? colour : RaidArt.pow, size: Float.random(in: 0.06...0.09))
        spark.position = SCNVector3(x, 0.1, z)
        rig.holder.addChildNode(spark)
        let drift = Float.random(in: -0.15...0.15)
        animate(spark, life: 0.5) { node, t in
            node.position = SCNVector3(x + drift * Float(t), Float(0.1 + 0.6 * Stage3D.cubicOut(t)), z)
            let k = Float(max(0.001, sin(t * .pi)))
            node.scale = SCNVector3(k, k, k)
        }
    }

    /// A flag taken (Dec 2026: "more animation when they get stolen"): the
    /// ring flashes out, the camera jolts, a burst of both teams' colours
    /// goes off, the pole topples away from the taker and sinks, and the
    /// cloth tears off and flies, spinning, to the taker - who jumps for it.
    private func stolen(_ rig: FlagRig, by taker: ActorID) {
        let base = rig.holder.position
        let at = Vec2(x: Double(base.x), y: Double(-base.z))
        let takerRig = actors[taker]
        let theirs = rig.capturer.map { Toon.col(RenderPalette.colour(for: $0)) } ?? RaidArt.pow
        let visible = !rig.holder.isHidden

        // The ring flashes out.
        if let ring = rig.ring {
            rig.ring = nil
            animate(ring, life: 0.35) { node, t in
                let k = Float(1 + 0.4 * Stage3D.cubicOut(t))
                node.scale = SCNVector3(k, 1, k)
                node.opacity = CGFloat(1 - t)
            }
        }
        rig.holder.eulerAngles = SCNVector3(0, 0, 0)
        for dot in rig.tether { dot.removeFromParentNode() }
        rig.tether = []

        if visible {
            quake(at: at, strength: 0.13)
            // Shock rings in the taker's colour.
            for index in 0..<2 {
                let wave = ToonModels.flatRing(theirs)
                wave.position = SCNVector3(base.x, 0.06, base.z)
                effects.addChildNode(wave)
                animate(wave, delay: Double(index) * 0.08, life: 0.5) { node, t in
                    let k = Float(0.4 + 2.2 * Stage3D.cubicOut(t))
                    node.scale = SCNVector3(k, 1, k)
                    node.opacity = CGFloat(0.95 * (1 - t))
                }
            }
            // A star at the top of the pole, and a burst of both colours.
            let top = F3(base.x, 1.2, base.z)
            let star = sparkle(RaidArt.pow, size: 0.6)
            star.position = SCNVector3(top.x, top.y, top.z)
            effects.addChildNode(star)
            animate(star, life: 0.3) { node, t in
                let k = t < 0.3 ? Stage3D.backOut(t / 0.3) : 1 - Stage3D.cubicIn((t - 0.3) / 0.7)
                let size = Float(max(0.001, k))
                node.scale = SCNVector3(size, size, size)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(1.5 * t))
            }
            for index in 0..<28 {
                let piece = ToonModels.paper(index % 2 == 0 ? theirs : rig.colour)
                let size = Float.random(in: 0.08...0.13)
                piece.scale = SCNVector3(size, size, size)
                piece.position = SCNVector3(top.x, top.y, top.z)
                effects.addChildNode(piece)
                let angle = Double.random(in: 0..<(2 * .pi))
                let out = Double.random(in: 0.8...1.8)
                let up = Double.random(in: 2...4)
                let spin = SCNVector3(Float.random(in: -12...12), Float.random(in: -8...8), Float.random(in: -12...12))
                let life = Double.random(in: 1.3...1.8)
                animate(piece, life: life) { node, t in
                    let s = t * life
                    let drag = 3.0, gravity = 4.5
                    let fade = 1 - exp(-drag * s)
                    let height = (up + gravity / drag) / drag * fade - gravity / drag * s
                    let y = max(0.02, Double(top.y) + height)
                    node.position = SCNVector3(top.x + Float(cos(angle) * out * fade), Float(y),
                                               top.z + Float(sin(angle) * out * fade))
                    let turn = y <= 0.021 ? Float(0) : Float(s)
                    node.eulerAngles = SCNVector3(spin.x * turn, spin.y * turn, spin.z * turn)
                    node.opacity = CGFloat(t < 0.75 ? 1 : 1 - (t - 0.75) / 0.25)
                }
            }
        }

        // The cloth tears off and flies to the taker.
        let cloth = rig.swing
        let start = cloth.worldPosition
        let startTurn = cloth.worldOrientation
        cloth.removeFromParentNode()
        cloth.position = start
        cloth.orientation = startTurn
        effects.addChildNode(cloth)
        var target = takerRig.map { F3($0.holder.position.x, 1.9, $0.holder.position.z) } ?? F3(start.x, 3, start.z)
        let from = F3(start.x, start.y, start.z)
        // Pulled up off the pole first, then one graceful swoop and a single
        // turn over, fluttering, with a trail of sparkles in the taker's colour.
        let flight = 0.95
        var trailAt = 0.0
        animate(cloth, life: flight) { [weak self] node, t in
            if let rig = takerRig, !rig.holder.isHidden {
                target = F3(rig.holder.position.x, 1.9, rig.holder.position.z)
            }
            let pull = Float(Stage3D.backOut(min(1, t / 0.22)))
            let e = Float(Stage3D.smoothstep(0.18, 1, t))
            let arc = Float(1.3 * sin(Stage3D.smoothstep(0.18, 1, t) * .pi))
            let p = SCNVector3(from.x + (target.x - from.x) * e,
                               from.y + 0.45 * pull + (target.y - from.y - 0.45) * e + arc,
                               from.z + (target.z - from.z) * e)
            node.position = p
            node.eulerAngles = SCNVector3(Float(0.25 * sin(t * 13)), Float(2 * Double.pi * Stage3D.smoothstep(0.2, 0.95, t)),
                                          Float(0.15 * sin(t * 9 + 1)))
            let k = Float(max(0.001, t < 0.85 ? 1 + 0.12 * sin(t * 20) * (1 - t) : 1 - (t - 0.85) / 0.15))
            node.scale = SCNVector3(k, k, k)
            if let self, visible, t > 0.15, t - trailAt >= 0.035 {
                trailAt = t
                let glint = self.sparkle(Bool.random() ? theirs : RaidArt.pow, size: Float.random(in: 0.06...0.1))
                glint.position = p
                self.effects.addChildNode(glint)
                self.animate(glint, life: 0.45) { star, s in
                    star.position = SCNVector3(p.x, p.y - Float(0.2 * s), p.z)
                    let q = Float(max(0.001, sin(min(1, s * 1.5 + 0.2) * .pi) * (1 - s * 0.5)))
                    star.scale = SCNVector3(q, q, q)
                }
            }
        }

        // The taker jumps for it, and it bursts into sparkles as it lands.
        if let takerRig {
            animate(takerRig.react, delay: flight - 0.15, life: 0.5, owned: false) { node, t in
                let jump = Float(0.45 * sin(min(1, t / 0.7) * .pi))
                let squash = t > 0.7 ? Float(0.12 * sin((t - 0.7) / 0.3 * .pi)) : 0
                node.position = SCNVector3(0, jump, 0)
                node.scale = SCNVector3(1 + squash, 1 - squash, 1 + squash)
            }
            let holder = SCNNode()
            takerRig.holder.addChildNode(holder)
            for index in 0..<12 {
                let glint = sparkle(index % 2 == 0 ? rig.colour : RaidArt.pow, size: Float.random(in: 0.07...0.11))
                holder.addChildNode(glint)
                let angle = Double(index) / 12 * 2 * .pi
                let reach = Double.random(in: 0.6...1.0)
                animate(glint, delay: flight, life: 0.5) { node, t in
                    let out = reach * Stage3D.cubicOut(t)
                    node.position = SCNVector3(Float(cos(angle) * out), Float(1.6 + 0.6 * t), Float(sin(angle) * out))
                    let k = Float(max(0.001, 1 - t))
                    node.scale = SCNVector3(k, k, k)
                }
            }
            // A ring of their colour spreading round them on the ground.
            let wave = ToonModels.flatRing(theirs)
            wave.position = SCNVector3(0, 0.06, 0)
            wave.isHidden = true
            holder.addChildNode(wave)
            animate(wave, delay: flight, life: 0.55) { node, t in
                node.isHidden = false
                let k = Float(0.3 + 1.6 * Stage3D.cubicOut(t))
                node.scale = SCNVector3(k, 1, k)
                node.opacity = CGFloat(0.9 * (1 - t))
            }
            animate(holder, life: flight + 0.6) { _, _ in }
        }

        // The pole topples away from the taker, bounces and sinks.
        let pole = rig.holder
        var dx: Float = 1, dz: Float = 0
        if let takerRig {
            let tx = base.x - takerRig.holder.position.x, tz = base.z - takerRig.holder.position.z
            let length = (tx * tx + tz * tz).squareRoot()
            if length > 0.01 {
                dx = tx / length
                dz = tz / length
            }
        }
        let ax = dz, az = -dx
        animate(pole, life: 1.3) { node, t in
            let s = t * 1.3
            var angle: Double
            if s < 0.4 {
                angle = 1.45 * Stage3D.cubicIn(s / 0.4)
            } else {
                let after = s - 0.4
                angle = 1.45 - 0.18 * exp(-6 * after) * abs(sin(after * 14))
            }
            angle = min(angle, 1.45)
            node.rotation = SCNVector4(ax, 0, az, Float(angle))
            let sink = s > 0.85 ? Float((s - 0.85) / 0.45) : 0
            node.position = SCNVector3(base.x, -0.3 * sink, base.z)
            node.opacity = CGFloat(1 - sink)
        }
    }

    // MARK: Places to go (Dec 2026)

    /// The ruined fort and the watchtowers - see POI and ToonPOIs.
    private func buildPOIs(_ pois: [POI], mapSize: (width: Int, height: Int)) {
        lookoutRings = []
        mills = []
        for poi in pois {
            let holder = SCNNode()
            switch poi.kind {
            case .fort:
                if let wall = ToonModels.fortWall(poi.stones, mapWidth: mapSize.width, mapHeight: mapSize.height) {
                    holder.addChildNode(wall)
                }
                // A little detail on the smooth wall (Dec 2026: "too simple ...
                // the corner castle styled pillars and moss etc looked
                // alright"): a pillar with battlements at each corner, moss on
                // some of the wall's top, and a few stones in each fallen gap.
                func hash(_ tile: GridPoint) -> Int {
                    ((tile.col &* 73_856_093) ^ (tile.row &* 19_349_663)) & 0x7FFF_FFFF
                }
                let stones = Set(poi.stones)
                let last = poi.size - 1
                let top = ToonModels.wallHeight * 0.8
                for row in 0...last {
                    for col in 0...last where row == 0 || row == last || col == 0 || col == last {
                        let tile = GridPoint(col: poi.origin.col + col, row: poi.origin.row + row)
                        let h = hash(tile)
                        let corner = (row == 0 || row == last) && (col == 0 || col == last)
                        var piece: SCNNode?
                        if stones.contains(tile) {
                            if corner {
                                piece = ToonModels.ruinBlock(variant: 0, corner: true)
                            } else if Stage3D.fortMoss, h % 3 == 0 {
                                piece = ToonModels.ruinMossCap(variant: h, top: top)
                            }
                        } else if col != poi.size / 2, row != poi.size / 2 {
                            piece = ToonModels.rubble(variant: h)
                            piece?.eulerAngles = SCNVector3(0, Float(h % 360) * .pi / 180, 0)
                        }
                        guard let piece else { continue }
                        piece.position = SCNVector3(Float(tile.col) + 0.5, 0, -(Float(tile.row) + 0.5))
                        holder.addChildNode(piece)
                    }
                }
                // Old flagstones (Dec 2026: "more looking like tiles"), a few
                // missing so the ground shows between.
                let paving = ToonModels.flagstones(width: poi.size - 2, height: poi.size - 2,
                                                   seed: poi.origin.col &* 31 &+ poi.origin.row)
                paving.position = Stage3D.spot(poi.centre)
                holder.addChildNode(paving)
                scenery.append(Planted(node: holder, centre: poi.centre, radius: Double(poi.size)))
            case .windmill:
                let mill = ToonModels.windmill()
                mill.node.position = Stage3D.spot(poi.centre)
                holder.addChildNode(mill.node)
                mills.append(mill.sails)
                let pool = Stage3D.contactShade()
                pool.scale = SCNVector3(2.6, 1, 2.4)
                pool.position = SCNVector3(Float(poi.centre.x) + 0.8, 0.012, -Float(poi.centre.y) - 0.9)
                holder.addChildNode(pool)
                scenery.append(Planted(node: holder, centre: poi.centre, radius: 7))
            case .tower:
                let tower = ToonModels.watchtower()
                tower.position = Stage3D.spot(poi.centre)
                // Its real shadow came and went with the camera (Dec 2026:
                // "shadows on watch towers look weird in certain angles"):
                // like the trees, a soft pool of shade instead.
                tower.enumerateHierarchy { node, _ in node.castsShadow = false }
                holder.addChildNode(tower)
                let pool = Stage3D.contactShade()
                pool.scale = SCNVector3(1.7, 1, 1.55)
                pool.position = SCNVector3(Float(poi.centre.x) + 0.45, 0.012, -Float(poi.centre.y) - 0.5)
                holder.addChildNode(pool)
                for (dx, dz) in [(-0.72, -0.72), (0.72, -0.72), (-0.72, 0.72), (0.72, 0.72)] as [(Float, Float)] {
                    let foot = Stage3D.contactShade()
                    foot.scale = SCNVector3(0.32, 1, 0.32)
                    foot.position = SCNVector3(Float(poi.centre.x) + dx, 0.014, -Float(poi.centre.y) + dz)
                    holder.addChildNode(foot)
                }
                if GameConfig.POIs.lookout, let spot = poi.lookout {
                    // Gold on the ground at the ladder's foot: stand here.
                    let ring = SCNNode()
                    let edge = ToonModels.flatRing(Toon.h("#FFC84A"))
                    edge.scale = SCNVector3(0.42, 1, 0.42)
                    ring.addChildNode(edge)
                    let fill = ToonModels.flatDisc(Toon.h("#FFC84A"))
                    fill.scale = SCNVector3(0.4, 1, 0.4)
                    fill.opacity = 0.22
                    ring.addChildNode(fill)
                    ring.position = SCNVector3(Float(spot.col) + 0.5, 0.02, -(Float(spot.row) + 0.5))
                    ring.castsShadow = false
                    holder.addChildNode(ring)
                    lookoutRings.append(ring)
                }
                scenery.append(Planted(node: holder, centre: poi.centre, radius: 6))
            }
            content.addChildNode(holder)
        }
    }

    // MARK: The river's bridges (Dec 2026)

    /// The water itself, with the beach and the mountain, is WorldDressing's.
    private func buildBridges(_ river: River?) {
        decks = (river?.bridges ?? []).map { (deck: $0, wide: ToonModels.bridgeWidth) }
        if let jetty = river?.jetty { decks.append((deck: jetty, wide: ToonModels.jettyWidth)) }
        for bridge in river?.bridges ?? [] {
            let model = ToonModels.bridge(length: bridge.length)
            // Laid along x; turned when the crossing runs along the map's y.
            if abs(bridge.along.y) > 0.5 { model.eulerAngles = SCNVector3(0, Float.pi / 2, 0) }
            model.position = Stage3D.spot(bridge.centre, 0.1)
            content.addChildNode(model)
        }
    }

    /// The bridges and the jetty, and how wide each is drawn.
    private var decks: [(deck: Bridge, wide: Float)] = []

    /// How high the planks are under a point: nothing off a bridge, rising
    /// over the last `ramp` tiles before one. Anything on the ground is put
    /// down at this, or a bridge hides it (Dec 2026: "the player's player
    /// indicator hides a bit when walking over the bridge"). `round` is how
    /// wide the thing is, so a circle clears the planks before it meets them.
    private func deck(at point: Vec2, round: Double = 0, ramp: Double = 0.4) -> Float {
        for (bridge, wide) in decks {
            let d = point - bridge.centre
            let on = abs(d.x * bridge.along.x + d.y * bridge.along.y) - (bridge.length + Double(ToonModels.bridgeSpare)) / 2
            let side = abs(d.y * bridge.along.x - d.x * bridge.along.y) - Double(wide) / 2
            let out = max(on, side) - round
            if out < ramp { return ToonModels.bridgeTop * Float(1 - Stage3D.smoothstep(0, ramp, out)) }
        }
        return 0
    }

    // MARK: Trees, cacti and rocks

    /// One model per tree patch, chosen by its biome - and now and then a rock
    /// instead, picked from where the patch is so it is the same every time.
    /// On a beach they are palms.
    private func plant(_ patches: [TreePatch], biomes: BiomeMap, shore: ToonIsland.Shore?) {
        for patch in patches {
            let biome = biomes.biome(at: patch.centre)
            let roll = (((patch.origin.col &* 73_856_093) ^ (patch.origin.row &* 19_349_663)) & 0x7FFF_FFFF) % 100
            var kind: ToonModels.Scenery
            switch biome {
            // The plains: big trees, the odd rock. No berry bushes (Dec 2026).
            case .plains: kind = roll < 12 ? .rock : .tree
            case .forest: kind = roll < 10 ? .rock : (roll < 50 ? .tree : .pine)
            // Igloos were tried and taken out (Dec 2026: "remove igloos");
            // ToonModels.Scenery.igloo is still there.
            case .snow: kind = roll < 25 ? .rock : .snowPine
            case .desert: kind = roll < 35 ? .sandRock : .cactus
            }
            if let shore, kind == .tree || kind == .pine || kind == .cactus, shore.isSand(GridPoint(containing: patch.centre)) { kind = .palm }
            let model = ToonModels.scenery(kind)
            let s = Float(patch.radius) * (kind == .tree ? 1.1 : 1)
            model.scale = SCNVector3(s, s, s)
            // Palms all lean much the same way - see ToonIsland.addPalm.
            let turn = kind == .palm ? 0.6 * sin(patch.initialRotation) : patch.initialRotation
            model.eulerAngles = SCNVector3(0, Float(turn), 0)
            let holder = SCNNode()
            holder.addChildNode(model)
            if kind == .tree || kind == .pine || kind == .snowPine || kind == .palm {
                // Dec 2026 ("improve the shadows on big trees"): the crown is
                // tall, so its real shadow landed well off to one side, a big
                // blocky blob detached from the trunk. Now it casts none and
                // sits in a soft pool of shade under itself instead.
                // Then "Improve tree shadows": the pool is the crown's shape -
                // a cluster of soft lobes rather than one disc - thrown a little
                // away from the light, with a darker contact shadow where the
                // trunk meets the grass. Pines get the same, narrower and
                // thrown further (they are tall and thin), instead of their
                // hard-edged real shadows.
                model.enumerateHierarchy { node, _ in node.castsShadow = false }
                let pine = kind == .pine || kind == .snowPine
                let shade = Stage3D.treeShade()
                let w = s * (pine ? 0.78 : 1.2)
                shade.scale = SCNVector3(w, 1, w * (pine ? 1.05 : 0.95))
                shade.position = SCNVector3(s * (pine ? 0.3 : 0.24), 0.012, -s * (pine ? 0.38 : 0.28))
                holder.addChildNode(shade)
                let contact = Stage3D.contactShade()
                let c = s * (pine ? 0.3 : 0.36)
                contact.scale = SCNVector3(c, 1, c)
                contact.position = SCNVector3(s * 0.04, 0.014, -s * 0.05)
                holder.addChildNode(contact)
            }
            holder.position = Stage3D.spot(patch.centre)
            content.addChildNode(holder)
            scenery.append(Planted(node: holder, centre: patch.centre, kind: kind, radius: patch.radius,
                                   phase: Double(roll) * 0.37))
        }
    }

    private static var shadeNode: SCNNode?
    private static var contactNode: SCNNode?

    /// The crown's pool of shade, radius 1: the ground's own shadow tint,
    /// multiplied in - a cluster of overlapping soft lobes, the shape a leafy
    /// crown throws, fading out to nothing at its edge.
    private static func treeShade() -> SCNNode {
        if let made = shadeNode { return made.clone() }
        let lobes: [(x: Float, y: Float, r: Float)] = [
            (0, 0, 0.58), (0.34, 0.16, 0.4), (-0.3, 0.24, 0.38),
            (0.14, -0.36, 0.4), (-0.26, -0.28, 0.34), (0.42, -0.18, 0.28)
        ]
        let node = shadePlane(size: 128) { dx, dy in
            var k: Float = 0
            for lobe in lobes {
                let d = ((dx - lobe.x) * (dx - lobe.x) + (dy - lobe.y) * (dy - lobe.y)).squareRoot()
                k = max(k, min(1, max(0, (lobe.r - d) / 0.24 + 0.5)))
            }
            return k * 0.92
        }
        shadeNode = node
        return node.clone()
    }

    /// The darker spot where a trunk meets the grass, radius 1.
    private static func contactShade() -> SCNNode {
        if let made = contactNode { return made.clone() }
        let node = shadePlane(size: 64) { dx, dy in
            let r = (dx * dx + dy * dy).squareRoot()
            return max(0, min(1, (1 - r) / 0.6)) * 0.55
        }
        contactNode = node
        return node.clone()
    }

    /// A 2 x 2 plane of multiplied shade lying on the ground, its depth at
    /// each point given by `depth` over -1...1 (0 none, 1 the full shadow
    /// tint).
    private static func shadePlane(size: Int, _ depth: (Float, Float) -> Float) -> SCNNode {
        let tint = Toon.shadowTint
        var pixels = [UInt8](repeating: 0, count: size * size * 4)
        for y in 0..<size {
            for x in 0..<size {
                let dx = (Float(x) + 0.5) / Float(size) * 2 - 1, dy = (Float(y) + 0.5) / Float(size) * 2 - 1
                let k = depth(dx, dy)
                let i = (y * size + x) * 4
                pixels[i] = UInt8(255 * (1 - (1 - tint.x) * k))
                pixels[i + 1] = UInt8(255 * (1 - (1 - tint.y) * k))
                pixels[i + 2] = UInt8(255 * (1 - (1 - tint.z) * k))
                pixels[i + 3] = 255
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        var image: UIImage?
        pixels.withUnsafeMutableBytes { raw in
            if let context = CGContext(data: raw.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                       bytesPerRow: size * 4, space: space,
                                       bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue),
               let cg = context.makeImage() {
                image = UIImage(cgImage: cg)
            }
        }
        let plane = SCNPlane(width: 2, height: 2)
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = image ?? UIColor(white: 0.8, alpha: 1)
        material.blendMode = .multiply
        material.writesToDepthBuffer = false
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        node.castsShadow = false
        node.renderingOrder = 5
        let holder = SCNNode()
        holder.addChildNode(node)
        return holder
    }

    /// Far ones hidden. Never faded (Dec 2026): a tree is somewhere to hide,
    /// and it hides you whoever's screen it is.
    private func syncScenery(_ world: World) {
        dressing.sync(time: time)
        // The lookout spots breathe, and brighten while you stand on one.
        for sails in mills { sails.eulerAngles = SCNVector3(-0.1, 0, -Float((time * 0.55).truncatingRemainder(dividingBy: 2 * .pi))) }
        for ring in lookoutRings {
            ring.opacity = lookout ? 1 : CGFloat(0.6 + 0.3 * sin(time * 2.4))
        }
        for planted in scenery {
            // Only written when it changes (Dec 2026 performance pass) - every
            // write is a SceneKit transaction, hundreds a frame.
            let hidden = !inView(planted.centre, pad: max(2, Float(planted.radius)))
            if planted.node.isHidden != hidden { planted.node.isHidden = hidden }
            guard !hidden else { continue }
            let t = time + planted.phase
            switch planted.kind {
            case .tree, .pine, .snowPine, .palm:
                // A slow sway in the breeze, from the foot (Dec 2026).
                planted.node.eulerAngles = SCNVector3(Float(0.012 * sin(t * 0.9)), 0, Float(0.022 * sin(t * 1.3)))
            default:
                break
            }
        }
    }

    // MARK: Damage numbers (Dec 2026)
    //
    // Heath: "add damage hit mark indicators" - damage numbers, 3D only. The
    // 2D ones (EffectsRenderer.damage) are drawn on the map layer, hidden in
    // 3D. Same chunky outlined number, drawn in the overlay over the 3D world:
    // each pops up over where the hit landed, leaning to one side in turn,
    // swells and settles, floats up and fades. Bigger the harder the hit; the
    // hit that eliminates is gold and bigger still.

    private struct DamagePop {
        let node: SKSpriteNode
        let at: Vec2
        let born: Double
        let sideways: CGFloat
        let peak: CGFloat
        let lean: CGFloat
    }

    private var damagePops: [DamagePop] = []
    private var damageStep = 0
    private static var damageArt: [Int: (texture: SKTexture, size: CGSize)] = [:]
    private static let damageFan: [CGFloat] = [-10, 9, -4, 12, -13, 5]
    private static let damageLife: Double = 0.8

    /// One of your hits landing: `amount` taken, at `position`.
    func damage(at position: Vec2, amount: Int, heavy: Bool, lethal: Bool) {
        guard isActive, amount > 0 else { return }
        let art: (texture: SKTexture, size: CGSize)
        if let made = Stage3D.damageArt[amount] {
            art = made
        } else {
            art = LogoArt.make("\(amount)", size: 21, bounce: false)
            Stage3D.damageArt[amount] = art
        }
        let node = SKSpriteNode(texture: art.texture, size: art.size)
        node.zPosition = 30
        if lethal {
            node.color = SKColor(red: 1, green: 0.8, blue: 0.2, alpha: 1)
            node.colorBlendFactor = 1
        }
        node.isHidden = true
        overlay.addChild(node)
        let step = Stage3D.damageFan[damageStep % Stage3D.damageFan.count]
        damageStep += 1
        let peak: CGFloat = lethal ? 1.75 : (heavy ? 1.45 : 1.2)
        damagePops.append(DamagePop(node: node, at: position, born: time, sideways: step, peak: peak,
                                    lean: step < 0 ? 0.12 : -0.12))
    }

    private func syncDamage(scene sk: SKScene) {
        guard !damagePops.isEmpty else { return }
        guard let parent = overlay.parent else {
            for pop in damagePops { pop.node.removeFromParent() }
            damagePops.removeAll()
            return
        }
        let full = GridGeometry.length(ofTiles: 1)
        let headY: Float = ToonModels.figureScale * (ToonModels.domeY + 1) + 0.35
        damagePops.removeAll { pop in
            let age = time - pop.born
            guard age < Stage3D.damageLife else {
                pop.node.removeFromParent()
                return true
            }
            let rise = Float(0.7 * (1 - pow(1 - min(1, age / 0.7), 3)))
            let y = headY + rise
            guard let head = project(F3(Float(pop.at.x), y, -Float(pop.at.y))),
                  let side = project(F3(Float(pop.at.x) + 1, y, -Float(pop.at.y))) else {
                pop.node.isHidden = true
                return false
            }
            pop.node.isHidden = false
            let perTile = CGFloat(hypot(side.x - head.x, side.y - head.y)) / full
            let at = parent.convert(sk.convertPoint(fromView: CGPoint(x: CGFloat(head.x), y: CGFloat(head.y))), from: sk)
            let drift = pop.sideways * (1 + 0.5 * CGFloat(min(1, age / 0.7)))
            pop.node.position = CGPoint(x: at.x + drift * perTile, y: at.y)
            // In fast and big, then settles: 0.4 -> peak in 0.08 s, -> 1 by 0.18 s.
            let pop1: CGFloat
            if age < 0.08 {
                pop1 = 0.4 + (pop.peak - 0.4) * CGFloat(age / 0.08)
            } else if age < 0.18 {
                pop1 = pop.peak + (1 - pop.peak) * CGFloat((age - 0.08) / 0.1)
            } else {
                pop1 = 1
            }
            pop.node.setScale(pop1 * perTile * (pop.peak > 1.3 ? 1.15 : 1))
            pop.node.zRotation = pop.lean * CGFloat(min(1, age / 0.18))
            pop.node.alpha = age < 0.4 ? 1 : CGFloat(max(0, 1 - (age - 0.4) / 0.4))
            return false
        }
    }

    // MARK: - Time of day (Dec 2026)
    //
    // Heath: "3 modes, night, day, sunset. At night, there should be
    // fireflies and lights etc. It should look beautiful and be configurable
    // in the settings." The world's light is tinted - the toon materials
    // (ToonMaterials.setTint), the sun and the ambient that light the ground,
    // and the backdrop - white by day, warm at sunset, a dim blue at night.
    // Sunset has golden motes drifting in the air. Night has a warm glow at
    // each kiosk and a glow in its team's colour round each base's flag -
    // added light, so they shine out of the dark. (Fireflies and a lantern
    // pool round you were tried at night and taken out.) Item pictures stay in
    // daylight. From Settings; 2D is unchanged.

    enum TimeOfDay: String, CaseIterable {
        case day, sunset, night

        var title: String {
            switch self {
            case .day: return "DAY"
            case .sunset: return "SUNSET"
            case .night: return "NIGHT"
            }
        }

        var tint: F3 {
            switch self {
            case .day: return F3(1, 1, 1)
            case .sunset: return F3(1.0, 0.8, 0.66)
            case .night: return F3(0.56, 0.62, 0.9)   // 0.38, 0.44, 0.74 was too dark
            }
        }
    }

    /// The light the world is in. Not a setting any more (Dec 2026: "make
    /// the time of day random for each game rather than it be a setting"):
    /// each match rolls its own - see rollTimeOfDay - and the menu is in day.
    static var timeOfDay: TimeOfDay = .day

    /// A match's time of day: day most often, then sunset, night least
    /// ("day time should be a decent bit more common than sunset and night
    /// with night being least common").
    static func rollTimeOfDay() -> TimeOfDay {
        let roll = Double.random(in: 0..<1)
        if roll < 0.55 { return .day }
        if roll < 0.85 { return .sunset }
        return .night
    }

    private var shownTime: TimeOfDay = .day
    /// How to Play's pictures are always in daylight (Dec 2026: "it should
    /// always be in day mode too"), whatever the setting - see attach.
    private var forcedTime: TimeOfDay?
    private var sunBase = UIColor.white
    private var ambientBase = UIColor.white
    /// Fireflies, motes and the night's pools of light - kept apart from
    /// content so a reset can clear them on purpose.
    private let atmosphere = SCNNode()
    private struct Mote {
        let node: SCNNode
        var home: F3
        let phase: Double
        let speed: Double
    }
    private var motes: [Mote] = []
    private var nightPools: [String: SCNNode] = [:]

    /// Puts the setting's time of day on the world - from begin, and from
    /// Settings when it changes.
    func applyTime() {
        let when = forcedTime ?? Stage3D.timeOfDay
        shownTime = when
        let t = when.tint
        ToonMaterials.setTint(t)
        func scaled(_ colour: UIColor) -> UIColor {
            var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
            colour.getRed(&r, green: &g, blue: &b, alpha: &a)
            return UIColor(red: r * CGFloat(t.x), green: g * CGFloat(t.y), blue: b * CGFloat(t.z), alpha: a)
        }
        sun.light?.color = scaled(sunBase)
        ambient.light?.color = scaled(ambientBase)
        dressing.setLight(t)
        if dressing.isOn {
            view?.backgroundColor = dressing.backdrop(t)
        } else {
            view?.backgroundColor = scaled(RenderPalette.background)
        }
        shadeGas(t)
        resetAtmosphere()
    }

    private func resetAtmosphere() {
        for child in atmosphere.childNodes { child.removeFromParentNode() }
        motes.removeAll()
        nightPools.removeAll()
        if atmosphere.parent == nil { scene.rootNode.addChildNode(atmosphere) }

        // Golden motes at sunset only. Night's fireflies and the lantern
        // light round you went (Dec 2026: "remove the light on the player and
        // also the fireflies"); the kiosk and flag glows stay.
        guard shownTime == .sunset else { return }
        let count = 16
        let material = Stage3D.moteMaterial
        for index in 0..<count {
            let holder = SCNNode()
            holder.constraints = [SCNBillboardConstraint()]
            holder.castsShadow = false
            let plane = SCNPlane(width: 0.2, height: 0.2)
            plane.firstMaterial = material
            let glow = SCNNode(geometry: plane)
            glow.renderingOrder = 45
            glow.castsShadow = false
            holder.addChildNode(glow)
            atmosphere.addChildNode(holder)
            motes.append(Mote(node: holder, home: F3(.infinity, 0, 0),
                              phase: Double(index) * 2.399, speed: Double.random(in: 0.6...1.2)))
        }

    }

    /// The air and the lights, every frame.
    private func syncAtmosphere(_ world: World) {
        guard shownTime != .day else { return }
        let night = shownTime == .night

        for index in motes.indices {
            var mote = motes[index]
            // Somewhere in view, re-homed when the camera leaves it behind.
            if abs(mote.home.x - lookX) > 11 || abs(mote.home.z - lookZ) > 8 {
                mote.home = F3(lookX + Float.random(in: -10...10),
                               Float.random(in: 0.6...2.2),
                               lookZ + Float.random(in: -7...7))
                motes[index] = mote
            }
            let t = time * mote.speed + mote.phase
            let x = mote.home.x + Float(0.9 * sin(t * 0.37) + 0.4 * sin(t * 0.91))
            let y = mote.home.y + Float(0.25 * sin(t * 0.73 + 1))
            let z = mote.home.z + Float(0.7 * cos(t * 0.31) + 0.3 * sin(t * 1.13))
            mote.node.position = SCNVector3(x, y, z)
            mote.node.opacity = CGFloat(0.35 + 0.25 * sin(t * 0.9))
        }

        guard night else { return }
        // A warm glow at each kiosk, and a glow in its team's colour round
        // each base's flag while it stands.
        for (id, machine) in world.arcades where machine.owner == nil {
            let key = "kiosk-\(id.raw)"
            guard nightPools[key] == nil else { continue }
            let pool = Stage3D.lightPool(Stage3D.lanternMaterial, size: 4)
            let p = Stage3D.spot(machine.centre)
            pool.position = SCNVector3(p.x, 0.02, p.z)
            atmosphere.addChildNode(pool)
            nightPools[key] = pool
        }
        for team in world.claims.keys {
            let key = "flag-\(team.raw)"
            let standing = world.hasFlag(team)
            if let pool = nightPools[key] {
                pool.isHidden = !standing
                continue
            }
            guard standing, let at = world.flagPosition(of: team) else { continue }
            let pool = Stage3D.lightPool(Stage3D.flagLight(team), size: 4.2)
            let p = Stage3D.spot(at)
            pool.position = SCNVector3(p.x, 0.025, p.z)
            atmosphere.addChildNode(pool)
            nightPools[key] = pool
        }
        for (key, pool) in nightPools {
            let k = Float(1 + 0.04 * sin(time * 1.7 + Double(key.count)))
            pool.scale = SCNVector3(k, 1, k)
        }
    }

    /// A round pool of added light lying on the ground.
    private static func lightPool(_ material: SCNMaterial, size: CGFloat) -> SCNNode {
        let plane = SCNPlane(width: size, height: size)
        plane.firstMaterial = material
        let node = SCNNode(geometry: plane)
        node.eulerAngles = SCNVector3(-Float.pi / 2, 0, 0)
        node.castsShadow = false
        node.renderingOrder = 31
        let holder = SCNNode()
        holder.addChildNode(node)
        return holder
    }

    private static func glowMaterial(_ name: String, _ colour: UIColor, core: CGFloat, edge: CGFloat) -> SCNMaterial {
        let m = wispMaterial(name) { g in
            let colours = [colour.withAlphaComponent(core).cgColor, colour.withAlphaComponent(core * 0.45).cgColor,
                           colour.withAlphaComponent(edge).cgColor] as CFArray
            guard let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours,
                                        locations: [0, 0.35, 1]) else { return }
            g.drawRadialGradient(fade, startCenter: CGPoint(x: 64, y: 64), startRadius: 0,
                                 endCenter: CGPoint(x: 64, y: 64), endRadius: 63, options: [])
        }
        m.blendMode = .add
        return m
    }

    private static let moteMaterial = glowMaterial("mote", UIColor(red: 1, green: 0.82, blue: 0.5, alpha: 1),
                                                   core: 0.8, edge: 0)
    private static let lanternMaterial = glowMaterial("lantern", UIColor(red: 1, green: 0.74, blue: 0.4, alpha: 1),
                                                      core: 0.42, edge: 0)
    private static var flagLights: [Int: SCNMaterial] = [:]

    private static func flagLight(_ team: TeamID) -> SCNMaterial {
        if let made = flagLights[team.raw] { return made }
        let made = glowMaterial("flag-light-\(team.raw)", RenderPalette.colour(for: team), core: 0.38, edge: 0)
        flagLights[team.raw] = made
        return made
    }

    // MARK: The raid marker (Dec 2026)

    /// The enemy wall square a bomb in your bag could open from where you
    /// stand, and where that is - set by GameScene each frame, nil for none.
    /// Heath: "when a player has a bomb in their inventory, when going near a
    /// base, an indicator to tap to raid the base without having to press the
    /// bomb button should appear ... it should look beautiful on the map and
    /// make sense". A soft purple target turning on the wall top, and a dotted
    /// throw arc flowing from your hand to it - the path the bomb will take.
    /// The "TAP TO RAID" tag over it is GameScene's (RaidTagNode).
    var raidMark: (tile: GridPoint, from: Vec2)?

    /// The same kind of marker on the ground, for where a stink or foam bomb
    /// is worth throwing (Dec 2026: "add assistance for foam and stink bombs,
    /// similar to raids ... when feels necessary") - set by GameScene, nil
    /// for none. Green for stink, pink for foam.
    var throwMark: (spot: Vec2, from: Vec2, foam: Bool)?

    /// One target ring and its dotted throw arc - see syncMark.
    private final class MarkRig {
        let holder = SCNNode()
        let target = SCNNode()
        let spin = SCNNode()
        var dots: [SCNNode] = []
        var at: F3?
        var tint: Int = -1
    }
    private var raidRig: MarkRig?
    private var throwRig: MarkRig?

    private static let raidDotCount = 11

    private func syncRaidMark() {
        let raid = raidMark.map { mark -> (F3, Vec2) in
            (F3(Float(mark.tile.center.x), ToonModels.wallHeight + 0.05, -Float(mark.tile.center.y)), mark.from)
        }
        syncMark(&raidRig, to: raid, ring: Stage3D.raidRingMaterial, dot: Stage3D.raidDotMaterial, tint: 0)
        let thrown = throwMark.map { mark -> (F3, Vec2) in
            (F3(Float(mark.spot.x), 0.04, -Float(mark.spot.y)), mark.from)
        }
        let foam = throwMark?.foam == true
        syncMark(&throwRig, to: thrown,
                 ring: foam ? Stage3D.foamRingMaterial : Stage3D.stinkRingMaterial,
                 dot: foam ? Stage3D.foamDotMaterial : Stage3D.stinkDotMaterial,
                 tint: foam ? 2 : 1)
    }

    /// A soft target turning and breathing at `target`, and a dotted throw
    /// arc flowing to it from the hand of whoever stands at `from`. Glides
    /// between spots rather than jumping.
    private func syncMark(_ rig: inout MarkRig?, to mark: (target: F3, from: Vec2)?,
                          ring: SCNMaterial, dot: SCNMaterial, tint: Int) {
        guard let mark else {
            if let rig { vanish(rig.holder) }
            rig = nil
            return
        }
        if let made = rig, made.tint != tint {
            vanish(made.holder)
            rig = nil
        }
        if rig == nil {
            let made = MarkRig()
            made.tint = tint
            made.spin.addChildNode(Stage3D.lightPool(ring, size: 1.45))
            made.target.addChildNode(made.spin)
            made.holder.addChildNode(made.target)
            for _ in 0..<Stage3D.raidDotCount {
                let node = SCNNode(geometry: SCNSphere(radius: 1))
                node.geometry?.firstMaterial = dot
                node.castsShadow = false
                node.renderingOrder = 32
                made.holder.addChildNode(node)
                made.dots.append(node)
            }
            content.addChildNode(made.holder)
            appear(made.target)
            rig = made
        }
        guard let rig else { return }
        var at = rig.at ?? mark.target
        let ease = Float(min(1, lastDt * 14))
        at = F3(at.x + (mark.target.x - at.x) * ease, mark.target.y, at.z + (mark.target.z - at.z) * ease)
        rig.at = at
        rig.target.position = SCNVector3(at.x, at.y, at.z)
        rig.spin.eulerAngles = SCNVector3(0, Float(time * 0.9), 0)
        let breathe = Float(1 + 0.07 * sin(time * 4))
        rig.spin.scale = SCNVector3(breathe, 1, breathe)

        let hand = F3(Float(mark.from.x), 0.7, -Float(mark.from.y))
        let span = simd_length(F3(at.x - hand.x, 0, at.z - hand.z))
        let peak = 0.55 + 0.16 * span
        let flow = Float((time * 0.8).truncatingRemainder(dividingBy: 1))
        for (i, node) in rig.dots.enumerated() {
            let t = (Float(i) + flow) / Float(Stage3D.raidDotCount)
            let p = hand + (at - hand) * t
            let lift = peak * 4 * t * (1 - t)
            node.position = SCNVector3(p.x, p.y + lift, p.z)
            let r = 0.065 * Float(sqrt(max(0, sin(Double(t) * .pi))))
            node.scale = SCNVector3(r, r, r)
        }
    }

    private static func ringMaterial(_ name: String, _ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> SCNMaterial {
        wispMaterial(name) { c in
            c.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.95).cgColor)
            c.setLineWidth(8)
            c.strokeEllipse(in: CGRect(x: 14, y: 14, width: 100, height: 100))
            c.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.5).cgColor)
            c.setLineWidth(4)
            c.strokeEllipse(in: CGRect(x: 36, y: 36, width: 56, height: 56))
            c.setStrokeColor(UIColor(red: r, green: g, blue: b, alpha: 0.95).cgColor)
            c.setLineWidth(7)
            c.setLineCap(.round)
            for (a, b) in [(CGPoint(x: 64, y: 4), CGPoint(x: 64, y: 22)), (CGPoint(x: 64, y: 106), CGPoint(x: 64, y: 124)),
                           (CGPoint(x: 4, y: 64), CGPoint(x: 22, y: 64)), (CGPoint(x: 106, y: 64), CGPoint(x: 124, y: 64))] {
                c.move(to: a)
                c.addLine(to: b)
            }
            c.strokePath()
        }
    }
    private static let stinkRingMaterial = ringMaterial("stink-ring", 0.5, 0.85, 0.42)
    private static let foamRingMaterial = ringMaterial("foam-ring", 1, 0.55, 0.82)

    private static func dotMaterial(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: r, green: g, blue: b, alpha: 1)
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = false
        return m
    }
    private static let stinkDotMaterial = dotMaterial(0.78, 0.95, 0.66)
    private static let foamDotMaterial = dotMaterial(1, 0.8, 0.92)

    private static let raidRingMaterial: SCNMaterial = wispMaterial("raid-ring") { g in
        // A target: a soft purple ring, a fainter one inside, and four ticks.
        g.setStrokeColor(UIColor(red: 0.66, green: 0.52, blue: 1, alpha: 0.95).cgColor)
        g.setLineWidth(8)
        g.strokeEllipse(in: CGRect(x: 14, y: 14, width: 100, height: 100))
        g.setStrokeColor(UIColor(red: 0.8, green: 0.72, blue: 1, alpha: 0.55).cgColor)
        g.setLineWidth(4)
        g.strokeEllipse(in: CGRect(x: 36, y: 36, width: 56, height: 56))
        g.setStrokeColor(UIColor(red: 0.66, green: 0.52, blue: 1, alpha: 0.95).cgColor)
        g.setLineWidth(7)
        g.setLineCap(.round)
        for (a, b) in [(CGPoint(x: 64, y: 4), CGPoint(x: 64, y: 22)), (CGPoint(x: 64, y: 106), CGPoint(x: 64, y: 124)),
                       (CGPoint(x: 4, y: 64), CGPoint(x: 22, y: 64)), (CGPoint(x: 106, y: 64), CGPoint(x: 124, y: 64))] {
            g.move(to: a)
            g.addLine(to: b)
        }
        g.strokePath()
    }

    private static let raidDotMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: 0.82, green: 0.74, blue: 1, alpha: 1)
        m.writesToDepthBuffer = false
        m.readsFromDepthBuffer = false
        return m
    }()

    // MARK: The tutorial's pointer (Dec 2026)

    /// Where the tutorial match is sending you: an arrow bobbing over the spot
    /// and a ring breathing on the ground. Nil for none - see TutorialDirector.
    var guide: Vec2?
    private var guideNode: SCNNode?
    private var guideRing: SCNNode?
    private var guideArrow: SCNNode?

    private func syncGuide() {
        guard let at = guide else {
            guideNode?.removeFromParentNode()
            guideNode = nil
            return
        }
        if guideNode == nil {
            let holder = SCNNode()
            let ring = Stage3D.lightPool(Stage3D.guideRingMaterial, size: 1.8)
            holder.addChildNode(ring)
            let arrow = SCNNode()
            arrow.constraints = [SCNBillboardConstraint()]
            let model = ToonModels.pointer()
            model.scale = SCNVector3(0.45, 0.45, 0.45)
            arrow.addChildNode(model)
            arrow.castsShadow = false
            holder.addChildNode(arrow)
            content.addChildNode(holder)
            guideNode = holder
            guideRing = ring
            guideArrow = arrow
            appear(holder)
        }
        let p = Stage3D.spot(at)
        guideNode?.position = SCNVector3(p.x, 0.03, p.z)
        guideArrow?.position = SCNVector3(0, Float(1.9 + 0.15 * sin(time * 4)), 0)
        let k = Float(1 + 0.08 * sin(time * 3))
        guideRing?.scale = SCNVector3(k, 1, k)
    }

    private static let guideRingMaterial: SCNMaterial = wispMaterial("guide-ring") { g in
        g.setStrokeColor(UIColor(white: 1, alpha: 0.9).cgColor)
        g.setLineWidth(9)
        g.strokeEllipse(in: CGRect(x: 10, y: 10, width: 108, height: 108))
        g.setStrokeColor(UIColor(white: 1, alpha: 0.35).cgColor)
        g.setLineWidth(5)
        g.strokeEllipse(in: CGRect(x: 26, y: 26, width: 76, height: 76))
    }

    // MARK: Token kiosks (Dec 2026)
    //
    // The shop on the map: Heath, "use token kiosks as the shop, rather than a
    // shop button. You should tap a kiosk when near to purchase". The ticket
    // on top turns and bobs; the one in reach gets the chest's white rim and
    // a bobbing arrow, and swells a touch; buying something bounces it and
    // throws a few tickets.

    private struct KioskRig {
        let holder: SCNNode
        /// Where the rim goes: the "knock" node, so it bounces with a payout.
        let knock: SCNNode
        let ticket: SCNNode
        let centre: Vec2
        let phase: Double
    }

    private var kiosks: [KioskRig] = []
    private var kioskLit: Int?
    private var kioskRim: SCNNode?
    private var kioskPointer: SCNNode?
    private var kioskBounceAt: Double = -9

    private func addKiosk(_ holder: SCNNode, at centre: Vec2, id: ArcadeID) {
        let knock = holder.childNode(withName: "knock", recursively: false) ?? holder
        let ticket = SCNNode()
        let card = ToonModels.ticketNode()
        let k = 0.95 * ToonModels.kioskScale
        card.scale = SCNVector3(k, k, k)
        card.eulerAngles = SCNVector3(0, 0, -0.17)
        ticket.addChildNode(card)
        knock.addChildNode(ticket)
        kiosks.append(KioskRig(holder: holder, knock: knock, ticket: ticket, centre: centre,
                               phase: Double(id.raw) * 1.3))
    }

    private func syncKiosks(_ world: World) {
        guard !kiosks.isEmpty else { return }
        var lit: Int?
        if let me = world.localPlayer, me.isAlive, let near = world.reachableKiosk(for: me) {
            lit = kiosks.firstIndex { ($0.centre - near.centre).length < 0.01 }
        }
        if lit != kioskLit {
            if let old = kioskLit { kiosks[old].holder.scale = SCNVector3(1, 1, 1) }
            kioskRim?.removeFromParentNode()
            kioskPointer?.removeFromParentNode()
            kioskRim = nil
            kioskPointer = nil
            kioskLit = lit
            if let lit {
                let rig = kiosks[lit]
                let rim = Stage3D.whiteRim(around: ToonModels.kioskShape(), centreY: 1.0)
                rig.knock.addChildNode(rim)
                kioskRim = rim
                // No arrow over it any more: GameScene's token tag stands
                // there instead (Dec 2026) - see GameScene.updateShopTag.
            }
        }

        let pulse = 0.5 + 0.5 * sin(time * 5)
        for (index, rig) in kiosks.enumerated() {
            Stage3D.show(rig.holder, inView(rig.centre, pad: 3))
            guard !rig.holder.isHidden else { continue }
            let t = time + rig.phase
            let top = 2.62 * Double(ToonModels.kioskScale)
            rig.ticket.position = SCNVector3(0, Float(top + 0.06 * sin(t * 2.2)), 0)
            rig.ticket.eulerAngles = SCNVector3(0, Float(t * 1.1), 0)

            var k = 1.0
            if index == kioskLit { k = 1.04 + 0.02 * pulse }
            // A bounce when you buy something: down, up past and settle.
            let since = time - kioskBounceAt
            // Not before it happened: the bounce time outlives a match (the
            // clock starts again at nought), and a bounce "in the future" blew
            // the scale up to infinity - the kiosk vanished as you came into
            // reach (Dec 2026: "kiosks glitch out when getting too close").
            if index == kioskLit, since >= 0, since < 0.5 {
                k *= 1 + 0.09 * exp(-since * 7) * sin(since * 26)
            }
            if index == kioskLit { rig.holder.scale = SCNVector3(Float(k), Float(k), Float(k)) }
        }
        if let rim = kioskRim {
            let k = Float(1.035 + 0.015 * pulse)
            rim.scale = SCNVector3(k, k, k)
            rim.opacity = CGFloat(0.7 + 0.3 * pulse)
        }
        kioskPointer?.position = SCNVector3(0, Float(2.62 * Double(ToonModels.kioskScale) + 0.6 + 0.1 * sin(time * 4)), 0)
    }

    /// Something bought at the kiosk in reach: it bounces and pays out a few
    /// tickets' worth of cheer.
    func kioskSold() {
        guard let lit = kioskLit else { return }
        kioskBounceAt = time
        let p = kiosks[lit].holder.position
        tickets(from: F3(p.x, 1.3, p.z + 0.4), count: 3, wide: false)
    }

    // MARK: Turrets and spike traps

    private func syncTurrets(_ world: World) {
        for id in turrets.keys where world.turrets[id] == nil {
            if let rig = turrets[id] {
                // Gone while damaged: shot to bits, not packed up.
                if rig.lastShare < 1 {
                    let p = rig.holder.position
                    smash(Vec2(x: Double(p.x), y: Double(-p.z)), colours: [rig.colour, RaidArt.steel, RaidArt.dark],
                          height: 0.6, tickets: 0, gold: false)
                }
                vanish(rig.holder)
            }
            turrets[id] = nil
        }
        for (id, turret) in world.turrets {
            let rig: TurretRig
            if let held = turrets[id] {
                rig = held
                // Carried somewhere new: set down there with the same pop it
                // was first stood up with.
                let spot = Stage3D.spot(turret.centre)
                if rig.holder.position.x != spot.x || rig.holder.position.z != spot.z {
                    rig.holder.position = spot
                    appear(rig.holder)
                }
            } else {
                rig = TurretRig(turret.owner)
                rig.holder.position = Stage3D.spot(turret.centre)
                content.addChildNode(rig.holder)
                turrets[id] = rig
                appear(rig.holder)
            }
            rig.holder.isHidden = !inView(turret.centre, pad: 2)
                || (carrying == turret.origin && turret.owner == world.localPlayer?.team)
            rig.head.eulerAngles = SCNVector3(0, Float(turret.heading), 0)
            // A kick back along the barrel each time it fires.
            if turret.cooldown > rig.lastCooldown + 0.01 {
                let head = rig.head
                let heading = Float(turret.heading)
                animate(head, life: 0.18, owned: false) { node, t in
                    let back = Float(0.12 * (1 - Stage3D.cubicOut(t)))
                    node.position = SCNVector3(-cos(heading) * back, 0.82, sin(heading) * back)
                }
            }
            rig.lastCooldown = turret.cooldown
            rig.lastShare = Double(turret.health) / Double(max(1, turret.maxHealth))
        }
    }

    static func spikeCentre(_ tile: GridPoint) -> Vec2 {
        Vec2(x: Double(tile.col) + Double(SpikeTrap.size) / 2, y: Double(tile.row) + Double(SpikeTrap.size) / 2)
    }

    /// Yours always show; an enemy's only once it has given itself away. The
    /// spikes sit sunk in the plate, tips showing, and shoot up when they bite.
    private func syncSpikes(_ world: World) {
        // Gone ones are held a moment: a trap carried to a new tile takes its own
        // model with it rather than vanishing and growing a new one.
        var gone: [GridPoint: SpikeRig] = [:]
        for tile in spikes.keys where world.spikes[tile] == nil {
            gone[tile] = spikes[tile]
            spikes[tile] = nil
        }
        defer { for rig in gone.values { vanish(rig.holder) } }
        let myTeam = world.localPlayer?.team
        for (tile, trap) in world.spikes {
            let centre = Stage3D.spikeCentre(tile)
            let rig: SpikeRig
            if let held = spikes[tile] {
                rig = held
            } else if let from = carrying, trap.owner == myTeam, let moved = gone.removeValue(forKey: from) {
                rig = moved
                rig.holder.position = Stage3D.spot(centre)
                spikes[tile] = rig
                appear(rig.holder)
            } else {
                rig = SpikeRig(trap.owner, sticky: trap.sticky, variant: tile.col &* 7 &+ tile.row &* 13)
                rig.holder.position = Stage3D.spot(centre)
                content.addChildNode(rig.holder)
                spikes[tile] = rig
                appear(rig.holder)
            }
            let seen = trap.owner == myTeam || trap.revealed > 0
            rig.holder.isHidden = !seen || !inView(centre, pad: 2) || (carrying == tile && trap.owner == myTeam)
            let since = time - rig.biteAt
            let up: Double
            if since < 0.08 {
                up = since / 0.08
            } else if since < 0.6 {
                up = 1
            } else {
                up = max(0, 1 - (since - 0.6) / 0.3)
            }
            rig.teeth.position = SCNVector3(0, Float(-0.3 + 0.3 * up), 0)
        }
    }

    // MARK: Placing things

    /// The ghost of something being placed or carried (Dec 2026 look): a soft
    /// rounded pad - mint where it can go, coral and hatched where it can't -
    /// that breathes a little, and four arrows round it while carrying.
    /// Heath: "It should look interactive and easy to understand."
    /// A block being reinforced: a copy of it, armour on, slams down from a
    /// little bigger onto the wall and settles, with dust at its foot and a
    /// few glints of its colour.
    private func reinforcePop(_ tile: GridPoint, team: TeamID, delay: Double) {
        let x = Float(tile.col) + 0.5, z = -(Float(tile.row) + 0.5)
        let block = ToonModels.reinforcedBlock(team)
        block.position = SCNVector3(x, 0, z)
        block.castsShadow = false
        effects.addChildNode(block)
        animate(block, delay: delay, life: 0.34) { node, t in
            let e = Float(Stage3D.cubicIn(min(1, t / 0.55)))
            let k: Float = t < 0.55 ? 1.28 - 0.28 * e : 1 + 0.05 * Float(sin((t - 0.55) / 0.45 * .pi))
            node.scale = SCNVector3(k, k, k)
            node.opacity = t < 0.7 ? 1 : CGFloat(max(0, (1 - t) / 0.3))
        }
        let colour = ToonModels.reinforcedColour(team)
        for (dx, dz) in [(-0.55, -0.55), (0.55, -0.55), (-0.55, 0.55), (0.55, 0.55)] as [(Float, Float)] {
            let dust = ToonModels.puff(Col(0.9, 0.88, 0.84))
            dust.position = SCNVector3(x + dx, 0.08, z + dz)
            dust.isHidden = true
            effects.addChildNode(dust)
            animate(dust, delay: delay + 0.18, life: 0.5) { node, t in
                let e = Float(Stage3D.cubicOut(t))
                node.position = SCNVector3(x + dx * (1 + 0.6 * e), 0.08 + 0.12 * e, z + dz * (1 + 0.6 * e))
                let s = 0.5 + 0.9 * e
                node.scale = SCNVector3(s, s, s)
                node.opacity = CGFloat(0.55 * (1 - t))
            }
        }
        for i in 0..<4 {
            let glint = sparkle(colour, size: 0.12)
            let a = Float(i) / 4 * 2 * .pi + 0.4
            glint.position = SCNVector3(x, ToonModels.wallHeight, z)
            glint.isHidden = true
            effects.addChildNode(glint)
            animate(glint, delay: delay + 0.18, life: 0.55) { node, t in
                let e = Float(Stage3D.cubicOut(t))
                node.position = SCNVector3(x + cos(a) * 0.55 * e, ToonModels.wallHeight + 0.5 * e, z + sin(a) * 0.55 * e)
                node.opacity = CGFloat(1 - t * t)
            }
        }
    }

    /// The build assistant (Dec 2026): a green pad and a see-through block of
    /// your own on each gap a tap on Walls would fill, breathing slowly.
    private func syncBuildHints() {
        let wanted = Set(buildHints)
        for (tile, node) in buildHintNodes where !wanted.contains(tile) {
            node.removeFromParentNode()
            buildHintNodes[tile] = nil
        }
        guard !buildHints.isEmpty else { return }
        let breathe = 0.75 + 0.25 * sin(time * 3.2)
        let team = ItemArt.viewer ?? TeamID.all[0]
        for tile in buildHints {
            let node: SCNNode
            if let made = buildHintNodes[tile] {
                node = made
            } else {
                node = SCNNode()
                let plate = SCNNode(geometry: SCNPlane(width: 1, height: 1))
                plate.geometry?.materials = [Stage3D.padMaterial(valid: true)]
                plate.eulerAngles.x = -.pi / 2
                plate.position = SCNVector3(0, 0.014, 0)
                plate.scale = SCNVector3(1.1, 1.1, 1)
                plate.castsShadow = false
                plate.renderingOrder = 40
                node.addChildNode(plate)
                let ghost = ToonModels.wallBlock(team)
                ghost.opacity = 0.42
                ghost.castsShadow = false
                node.addChildNode(ghost)
                node.position = SCNVector3(Float(tile.col) + 0.5, 0, -(Float(tile.row) + 0.5))
                content.addChildNode(node)
                buildHintNodes[tile] = node
            }
            node.opacity = CGFloat(breathe)
        }
    }

    /// The reinforce assistant (Dec 2026): a green pad round the foot of each
    /// block a tap would reinforce and a green square on its top, breathing
    /// slowly. The same green as a placement ghost.
    private func syncReinforceHints() {
        let wanted = Set(reinforceHints)
        for (tile, node) in hintNodes where !wanted.contains(tile) {
            node.removeFromParentNode()
            hintNodes[tile] = nil
        }
        let breathe = 0.75 + 0.25 * sin(time * 3.2)
        for tile in reinforceHints {
            let node: SCNNode
            if let made = hintNodes[tile] {
                node = made
            } else {
                node = SCNNode()
                // The pad at the foot and a square on top - back to the first
                // version (Dec 2026: "hard to see the upgrade on the wall, what
                // we original had was better"); the green shell hid the wall.
                for (y, size) in [(Float(0.014), Float(1.25)), (ToonModels.wallHeight + 0.012, Float(0.62))] {
                    let plate = SCNNode(geometry: SCNPlane(width: 1, height: 1))
                    plate.geometry?.materials = [Stage3D.padMaterial(valid: true)]
                    plate.eulerAngles.x = -.pi / 2
                    plate.position = SCNVector3(0, y, 0)
                    plate.scale = SCNVector3(size, size, 1)
                    plate.castsShadow = false
                    plate.renderingOrder = 40
                    node.addChildNode(plate)
                }
                node.position = SCNVector3(Float(tile.col) + 0.5, 0, -(Float(tile.row) + 0.5))
                content.addChildNode(node)
                hintNodes[tile] = node
            }
            node.opacity = CGFloat(breathe)
        }
    }

    /// See-through green, unlit, drawn over the wall without hiding it.
    private static let hintShellMaterial: SCNMaterial = {
        let m = SCNMaterial()
        m.diffuse.contents = UIColor(red: 0.36, green: 0.92, blue: 0.56, alpha: 0.42)
        m.lightingModel = .constant
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = false
        return m
    }()

    private func syncGhost(_ wanted: (type: ItemType, origin: GridPoint, valid: Bool)?) {
        guard let wanted, let size = PlacementSystem.footprint(of: wanted.type) else {
            ghost?.removeFromParentNode()
            ghost = nil
            ghostKey = ""
            return
        }
        let carried = carrying != nil
        let w = Float(size.width), h = Float(size.height)
        let key = "\(wanted.type)-\(carried)"
        if key != ghostKey {
            ghost?.removeFromParentNode()
            let holder = SCNNode()
            let pad = SCNNode(geometry: SCNPlane(width: 1, height: 1))
            pad.eulerAngles.x = -.pi / 2
            pad.position = SCNVector3(0, 0.012, 0)
            pad.scale = SCNVector3(w + 0.16, h + 0.16, 1)
            pad.castsShadow = false
            pad.renderingOrder = 40
            holder.addChildNode(pad)
            var model: SCNNode?
            switch wanted.type {
            case .chest: model = held(ToonModels.chestNode())
            case .turret: model = ToonModels.turret(ItemArt.viewer ?? TeamID.all[0])
            case .sticky:
                model = ToonModels.stickyGoo()
            case .spikes:
                let trap = SCNNode()
                trap.addChildNode(ToonModels.spikePlate(ItemArt.viewer ?? TeamID.all[0]))
                trap.addChildNode(ToonModels.spikeTeeth())
                model = trap
            case .arcade(.mini) where Bodies.solid:
                model = held(ToonModels.kiosk())
            case .arcade(let kind):
                let s = Stage3D.arcadeScale(kind)
                model = held(ToonModels.arcadeNode(scale: s), scale: s)
            default: model = nil
            }
            let lifted = SCNNode()
            if let model {
                model.opacity = carried ? 0.85 : 0.55
                lifted.addChildNode(model)
            }
            holder.addChildNode(lifted)
            var arrows: [SCNNode] = []
            if carried {
                for side in 0..<4 {
                    let flat = SCNNode(geometry: SCNPlane(width: 0.62, height: 0.62))
                    flat.geometry?.materials = [Stage3D.arrowMaterial]
                    flat.castsShadow = false
                    flat.renderingOrder = 41
                    flat.eulerAngles.x = -.pi / 2
                    // Flat on the ground, pointing out: right, up, left, down.
                    let arrow = SCNNode()
                    arrow.eulerAngles.y = Float(side) * .pi / 2
                    arrow.addChildNode(flat)
                    holder.addChildNode(arrow)
                    arrows.append(arrow)
                }
            }
            content.addChildNode(holder)
            ghost = holder
            ghostPad = pad
            ghostModel = lifted
            ghostArrows = arrows
            ghostValid = nil
            ghostKey = key
        }
        if ghostValid != wanted.valid {
            ghostValid = wanted.valid
            ghostPad?.geometry?.materials = [Stage3D.padMaterial(valid: wanted.valid)]
            if !wanted.valid, let pad = ghostPad {
                // A small shake when it turns red, so the "no" is felt.
                animate(pad, life: 0.22, owned: false) { node, t in
                    node.position.x = Float(sin(t * 28) * 0.06 * (1 - t))
                }
            }
        }
        let beat = sin(time * 5)
        ghostPad?.opacity = CGFloat(0.85 + 0.15 * beat)
        ghostModel?.position.y = carried ? Float(0.32 + 0.06 * sin(time * 4)) : 0
        let reach = Float(0.5 + 0.08 * (1 + sin(time * 6)))
        for (side, arrow) in ghostArrows.enumerated() {
            let half = side % 2 == 0 ? w / 2 : h / 2
            let out = half + reach
            let dirs: [(Float, Float)] = [(1, 0), (0, -1), (-1, 0), (0, 1)]
            let dir = dirs[side]
            arrow.position = SCNVector3(dir.0 * out, 0.03, dir.1 * out)
            arrow.opacity = wanted.valid ? 1 : 0.55
        }
        ghost?.position = SCNVector3(Float(wanted.origin.col) + w / 2, 0,
                                     -(Float(wanted.origin.row) + h / 2))
    }

    /// The placing pad, drawn once each way.
    private static func padMaterial(valid: Bool) -> SCNMaterial {
        wispMaterial(valid ? "pad-yes" : "pad-no") { g in
            let fill = valid ? UIColor(red: 0.36, green: 0.92, blue: 0.56, alpha: 1)
                             : UIColor(red: 1, green: 0.38, blue: 0.42, alpha: 1)
            let box = CGRect(x: 6, y: 6, width: 116, height: 116)
            let shape = UIBezierPath(roundedRect: box, cornerRadius: 18)
            g.setFillColor(fill.withAlphaComponent(0.3).cgColor)
            g.addPath(shape.cgPath)
            g.fillPath()
            if !valid {
                // Hatched, so red reads as "no" even to anyone who can't tell the colours apart.
                g.saveGState()
                g.addPath(shape.cgPath)
                g.clip()
                g.setStrokeColor(fill.withAlphaComponent(0.35).cgColor)
                g.setLineWidth(7)
                var x: CGFloat = -128
                while x < 128 {
                    g.move(to: CGPoint(x: x, y: 128))
                    g.addLine(to: CGPoint(x: x + 128, y: 0))
                    x += 22
                }
                g.strokePath()
                g.restoreGState()
            }
            g.setStrokeColor(fill.withAlphaComponent(0.95).cgColor)
            g.setLineWidth(6)
            g.addPath(UIBezierPath(roundedRect: box.insetBy(dx: 3, dy: 3), cornerRadius: 15).cgPath)
            g.strokePath()
        }
    }

    /// A chunky arrow pointing right, white with a soft dark edge.
    private static let arrowMaterial: SCNMaterial = Stage3D.wispMaterial("carry-arrow") { g in
        let path = UIBezierPath()
        path.move(to: CGPoint(x: 112, y: 64))
        path.addLine(to: CGPoint(x: 66, y: 22))
        path.addLine(to: CGPoint(x: 66, y: 46))
        path.addLine(to: CGPoint(x: 20, y: 46))
        path.addLine(to: CGPoint(x: 20, y: 82))
        path.addLine(to: CGPoint(x: 66, y: 82))
        path.addLine(to: CGPoint(x: 66, y: 106))
        path.close()
        path.lineJoinStyle = .round
        g.setStrokeColor(UIColor(white: 0, alpha: 0.35).cgColor)
        g.setLineWidth(12)
        g.setLineJoin(.round)
        g.addPath(path.cgPath)
        g.strokePath()
        g.setFillColor(UIColor.white.cgColor)
        g.addPath(path.cgPath)
        g.fillPath()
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
        guard let parent = overlay.parent else { return }
        let full = GridGeometry.length(ofTiles: 1)
        let headY: Float = ToonModels.figureScale * (ToonModels.domeY + 1) + 0.2
        for (id, rig) in actors {
            guard let actor = world.actors[id], !rig.holder.isHidden else {
                rig.tag.isHidden = true
                continue
            }
            let mine = id == world.localPlayerID
            // Hiding in a tree hides your name and bar from the other side too.
            if !mine, actor.team != world.localPlayer?.team, world.isInTree(actor.position) {
                rig.tag.isHidden = true
                continue
            }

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
            let up = headY + rig.lift.position.y + rig.holder.position.y
            guard let head = project(F3(Float(feet.x), up, -Float(feet.y))),
                  let side = project(F3(Float(feet.x) + 1, up, -Float(feet.y))) else {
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
        syncPropBars(world, scene: sk, parent: parent)
    }

    // MARK: - Touch and HUD helpers

    /// Whether a tap that met the ground at `touched` landed on something
    /// standing on `box`, `height` tall, as it LOOKS on screen - its top and
    /// front included, with room for a thumb (Dec 2026: "cant even tap the
    /// chest over the player").
    func covers(_ box: Box, height: Double, touched: Vec2, slop: CGFloat = 26) -> Bool {
        guard isActive, let tap = viewPoint(of: touched) else { return false }
        let corners: [Vec2] = [box.lower, box.upper, Vec2(x: box.lower.x, y: box.upper.y), Vec2(x: box.upper.x, y: box.lower.y)]
        var minX = CGFloat.greatestFiniteMagnitude, minY = CGFloat.greatestFiniteMagnitude
        var maxX = -CGFloat.greatestFiniteMagnitude, maxY = -CGFloat.greatestFiniteMagnitude
        for corner in corners {
            for h in [0, height] {
                guard let p = viewPoint(of: corner, height: h) else { continue }
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
        }
        guard minX <= maxX, minY <= maxY else { return false }
        let area = CGRect(x: minX - slop, y: minY - slop, width: maxX - minX + 2 * slop, height: maxY - minY + 2 * slop)
        return area.contains(tap)
    }

    /// The chest you just opened gives a little hop.
    func nudgeChest(_ id: ChestID) {
        guard isActive, let holder = chests[id],
              let knock = holder.childNode(withName: "knock", recursively: false) else { return }
        animate(knock, life: 0.35, owned: false) { node, t in
            let s = t * 0.35
            let k = exp(-10 * s) * sin(28 * s)
            node.scale = SCNVector3(Float(1 + 0.08 * k), Float(1 - 0.1 * k), Float(1 + 0.08 * k))
            node.position = SCNVector3(0, Float(max(0, 0.06 * k)), 0)
            node.rotation = SCNVector4(0, 1, 0, 0)
        }
    }

    /// Where a point on the view meets the ground, in tiles.
    func groundPoint(viewPoint p: CGPoint) -> Vec2? {
        let (forward, up, t, aspect) = cameraBasis()
        let nx = Float(p.x / viewSize.width) * 2 - 1
        let ny = 1 - Float(p.y / viewSize.height) * 2
        let ray: F3 = forward + F3(1, 0, 0) * (nx * t * aspect) + up * (ny * t)
        guard ray.y < -1e-5 else { return nil }
        let s = -camPos.y / ray.y
        let hit: F3 = camPos + ray * s
        return Vec2(x: Double(hit.x), y: Double(-hit.z))
    }

    /// Where a spot on the map, raised by `height` tiles, is on the view.
    func viewPoint(of position: Vec2, height: Double = 0) -> CGPoint? {
        project(F3(Float(position.x), Float(height), -Float(position.y)))
    }

    /// The camera's forward and up, the lens's half-height and the view's shape.
    private func cameraBasis() -> (forward: F3, up: F3, t: Float, aspect: Float) {
        let p = Stage3D.pitch
        let forward = F3(0, -sin(p), -cos(p))
        let up = F3(0, cos(p), -sin(p))
        let t = tan(Float(Stage3D.lens) * .pi / 360)
        let aspect = Float(viewSize.width / max(1, viewSize.height))
        return (forward, up, t, aspect)
    }

    /// A point in the world on the view, worked out here rather than asked of
    /// SceneKit. Nil behind the camera.
    private func project(_ point: F3) -> CGPoint? {
        let (forward, up, t, aspect) = cameraBasis()
        let d: F3 = point - camPos
        let depth = simd_dot(d, forward)
        guard depth > 0.01 else { return nil }
        let nx = d.x / (depth * t * aspect)
        let ny = simd_dot(d, up) / (depth * t)
        return CGPoint(x: CGFloat((nx + 1) / 2) * viewSize.width,
                       y: CGFloat((1 - ny) / 2) * viewSize.height)
    }

    /// Whether a tap that met the ground at `point` was on this figure: the
    /// figure stands up towards the camera, so its head lands on the ground
    /// behind its feet.
    func isFigure(_ actor: Actor, at point: Vec2) -> Bool {
        let dx = point.x - actor.feet.x, dy = point.y - actor.feet.y
        return abs(dx) < 0.45 && dy > -0.3 && dy < 1.8
    }

    // MARK: - Bombs (Dec 2026: "more confetti like", "more like firework explosions")

    /// The bomb (Dec 2026: "more confetti / animation and feeling"): the
    /// camera jolts, a cartoon puff pops with rings of colour racing out along
    /// the ground and coloured puffs bursting out low, glints flying, then a
    /// big fountain of paper confetti and long curly streamers thrown up and
    /// out that tumble - flashing light and dark as they turn - and flutter
    /// down slowly, swaying, to settle on the ground and fade.
    private func confettiBomb(_ at: Vec2) {
        let centre = Stage3D.spot(at, 0.35)
        let ground = Stage3D.spot(at, 0.06)
        let radius = Float(GameConfig.Bomb.blastRadius)
        let colours = RenderPalette.confetti.map { Toon.col($0) }
        // A thump when it is close (Dec 2026: "more of a screen shake when
        // there is a nearby bomb explosion", then "too aggressive"): half as
        // hard again as the other blasts, falling off with distance.
        quake(at: at, strength: 0.24, life: 0.4, reach: 10)

        // The puff: in hard, a squash as it swells, gone quickly.
        let puff = ToonModels.puff(Toon.col(RenderPalette.blast))
        puff.position = centre
        effects.addChildNode(puff)
        animate(puff, life: 0.3) { node, t in
            let grow: Double = 0.3 + 1.1 * Stage3D.cubicOut(min(1, t / 0.55))
            let wobble = 1 + 0.12 * sin(t * 18) * (1 - t)
            let k = Float(Double(radius) * 8 * grow)
            node.scale = SCNVector3(k * Float(wobble), k * 0.8 / Float(wobble), k * Float(wobble))
            node.opacity = CGFloat(t < 0.3 ? 1 : 1 - (t - 0.3) / 0.7)
        }

        // Rings of colour racing out along the ground, one behind the other.
        for index in 0..<3 {
            let ring = ToonModels.flatRing(colours[(index * 2) % colours.count])
            ring.position = ground
            effects.addChildNode(ring)
            animate(ring, delay: Double(index) * 0.06, life: 0.42) { node, t in
                let k = radius * Float(0.25 + 1.15 * Stage3D.cubicOut(t))
                node.scale = SCNVector3(k, 1, k)
                node.opacity = CGFloat(0.95 * (1 - t))
            }
        }

        // Coloured puffs bursting out low.
        for index in 0..<10 {
            let blob = ToonModels.puff(colours[index % colours.count])
            blob.position = centre
            effects.addChildNode(blob)
            let angle = Double(index) / 10 * 2 * .pi + Double.random(in: -0.2...0.2)
            let out = Double(radius) * Double.random(in: 0.7...1.1)
            let lift = Double.random(in: 0.1...0.5)
            let big = Float.random(in: 1.6...2.4)
            animate(blob, life: Double.random(in: 0.38...0.5)) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(centre.x + Float(cos(angle) * out * e), centre.y + Float(lift * e),
                                           centre.z + Float(sin(angle) * out * e))
                let k = max(0.001, big * Float(t < 0.25 ? t / 0.25 : 1 - (t - 0.25) / 0.75))
                node.scale = SCNVector3(k, k, k)
            }
        }

        // Glints flying out.
        for index in 0..<12 {
            let glint = sparkle(colours[(index + 1) % colours.count], size: Float.random(in: 0.08...0.13))
            glint.position = centre
            effects.addChildNode(glint)
            let angle = Double(index) / 12 * 2 * .pi
            let out = Double(radius) * Double.random(in: 1.1...1.6)
            let up = Double.random(in: 0.3...1.4)
            animate(glint, life: 0.45) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(centre.x + Float(cos(angle) * out * e), centre.y + Float(up * e),
                                           centre.z + Float(sin(angle) * out * e))
                let k = Float(max(0.001, 1 - t))
                node.scale = SCNVector3(k, k, k)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(3 * t))
            }
        }

        // The confetti.
        for index in 0..<76 {
            let piece = ToonModels.paper(colours[index % colours.count])
            let size = Float.random(in: 0.09...0.16)
            piece.scale = SCNVector3(size, size, size)
            piece.position = centre
            effects.addChildNode(piece)

            let angle = Double.random(in: 0..<(2 * .pi))
            let out = Double(radius) * Double.random(in: 1.4...3.4)
            let up = Double.random(in: 3.5...6.0)
            let spin = SCNVector3(Float.random(in: -14...14), Float.random(in: -10...10), Float.random(in: -14...14))
            let sway = Double.random(in: 0.08...0.2), swayRate = Double.random(in: 4...7)
            let phase = Double.random(in: 0..<(2 * .pi))
            // Dec 2026: "confetti shouldnt last as long" - gone within two seconds.
            let life = Double.random(in: 1.3...1.8)
            let delay = index < 56 ? 0 : 0.08
            let start = centre
            animate(piece, delay: delay, life: life) { node, t in
                let s = t * life
                // Thrown out against air resistance, then falling no faster than
                // paper does, swaying as it goes.
                let drag = 3.2, gravity = 5.0
                let fade = 1 - exp(-drag * s)
                let along = out * fade
                let height = (up + gravity / drag) / drag * fade - gravity / drag * s
                let wobble = sway * sin(swayRate * s + phase) * min(1, s * 2)
                let x = Double(start.x) + cos(angle) * along + wobble * sin(angle)
                let z = Double(start.z) + sin(angle) * along - wobble * cos(angle)
                let y = max(0.02, Double(start.y) + height)
                node.position = SCNVector3(Float(x), Float(y), Float(z))
                let landed = y <= 0.021
                let turn = landed ? 0 : Float(s)
                node.eulerAngles = SCNVector3(spin.x * turn, spin.y * turn, spin.z * turn)
                node.opacity = CGFloat(t < 0.65 ? 1 : 1 - (t - 0.65) / 0.35)
            }
        }

        // Streamers: long thin ribbons thrown higher, twirling along their
        // length and drifting down slower than the confetti.
        for index in 0..<12 {
            let ribbon = ToonModels.paper(colours[(index * 3) % colours.count])
            let long = Float.random(in: 0.4...0.6)
            ribbon.scale = SCNVector3(long, 0.13, 0.12)
            ribbon.position = centre
            effects.addChildNode(ribbon)

            let angle = Double(index) / 12 * 2 * .pi + Double.random(in: -0.25...0.25)
            let out = Double(radius) * Double.random(in: 1.6...2.8)
            let up = Double.random(in: 5...6.5)
            let twirl = Float.random(in: 9...15) * (index % 2 == 0 ? 1 : -1)
            let yaw = Float.random(in: -2...2)
            let phase = Double.random(in: 0..<(2 * .pi))
            let life = Double.random(in: 1.6...2.0)
            let start = centre
            animate(ribbon, life: life) { node, t in
                let s = t * life
                let drag = 3.6, gravity = 3.6
                let fade = 1 - exp(-drag * s)
                let along = out * fade
                let height = (up + gravity / drag) / drag * fade - gravity / drag * s
                let wobble = 0.22 * sin(3 * s + phase) * min(1, s * 2)
                let x = Double(start.x) + cos(angle) * along + wobble * sin(angle)
                let z = Double(start.z) + sin(angle) * along - wobble * cos(angle)
                let y = max(0.02, Double(start.y) + height)
                node.position = SCNVector3(Float(x), Float(y), Float(z))
                let landed = y <= 0.021
                let turn = landed ? 0 : Float(s)
                node.eulerAngles = SCNVector3(landed ? 0 : twirl * turn, Float(angle) + yaw * turn, 0)
                node.opacity = CGFloat(t < 0.75 ? 1 : 1 - (t - 0.75) / 0.25)
            }
        }
    }

    /// The fireworks: a pop on the ground, three shells streaking up and
    /// bursting into spheres of coloured streaks that fly out, slow, droop and
    /// crackle as they burn out, a ring rolling out along the ground, and a
    /// little drifting smoke.
    private func fireworks(_ at: Vec2) {
        quake(at: at, strength: 0.2)
        let ground = Stage3D.spot(at, 0.05)
        let reach = Float(GameConfig.Fireworks.peopleRadius)
        blast(at: ground)
        let lilac = Col(0.78, 0.66, 1), pink = Col(1, 0.38, 0.56), indigo = Col(0.55, 0.6, 1)
        let yellow = Col(1, 0.88, 0.3), teal = Col(0.25, 0.9, 0.7), sky = Col(0.4, 0.75, 1)
        let orange = Col(1, 0.62, 0.25), green = Col(0.45, 0.95, 0.45), pale = Col(0.92, 0.9, 1)
        let shells: [(dx: Float, dz: Float, height: Float, delay: Double, colours: [Col])] = [
            (0, 0, 2.8, 0.0, [pink, lilac, pale]),
            (-0.8, 0.3, 2.3, 0.16, [teal, sky, yellow]),
            (0.8, -0.2, 3.2, 0.3, [orange, yellow, green, indigo])
        ]

        // The pop on the ground, and a ring rolling out from it.
        let disc = ToonModels.flatDisc(lilac)
        disc.position = ground
        effects.addChildNode(disc)
        animate(disc, life: 0.35) { node, t in
            let k = reach * Float(0.2 + 0.7 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, 1, k)
            node.opacity = CGFloat(0.7 * (1 - t))
        }
        for (index, colour) in [pale, lilac].enumerated() {
            let ring = ToonModels.flatRing(colour)
            ring.position = SCNVector3(ground.x, 0.08, ground.z)
            effects.addChildNode(ring)
            animate(ring, delay: Double(index) * 0.09, life: 0.45) { node, t in
                let k = reach * Float(0.3 + 1.0 * Stage3D.cubicOut(t))
                node.scale = SCNVector3(k, 1, k)
                node.opacity = CGFloat(0.95 * (1 - t))
            }
        }

        for shell in shells {
            let burstAt = SCNVector3(ground.x + shell.dx, shell.height, ground.z + shell.dz)
            let climb = 0.2

            // Streaking up from the ground.
            let rocket = ToonModels.spark(shell.colours[0])
            rocket.position = ground
            effects.addChildNode(rocket)
            animate(rocket, delay: shell.delay, life: climb) { node, t in
                let e = Float(Stage3D.cubicOut(t))
                node.position = SCNVector3(ground.x + shell.dx * e, ground.y + (burstAt.y - ground.y) * e,
                                           ground.z + shell.dz * e)
                node.scale = SCNVector3(1, Float(0.6 * (1 - t) + 0.1), 1)
            }

            // The burst: a sphere of streaks.
            let count = 30
            for index in 0..<count {
                let colour = shell.colours[index % shell.colours.count]
                let spark = ToonModels.spark(colour)
                spark.position = burstAt
                effects.addChildNode(spark)
                // Spread evenly over the sphere (golden spiral), a little jitter.
                let k = (Double(index) + 0.5) / Double(count)
                let polar = acos(1 - 2 * k)
                let around = Double(index) * 2.39996 + Double.random(in: -0.15...0.15)
                let dir = F3(Float(sin(polar) * cos(around)), Float(cos(polar)), Float(sin(polar) * sin(around)))
                let speed = Double.random(in: 4.2...5.6)
                let life = Double.random(in: 1.0...1.35)
                let flicker = Double.random(in: 0..<(2 * .pi))
                animate(spark, delay: shell.delay + climb, life: life) { node, t in
                    let s = t * life
                    let drag = 2.6, droop = 2.2
                    let fade = 1 - exp(-drag * s)
                    let out = speed / drag * fade
                    let p = F3(burstAt.x + dir.x * Float(out),
                               burstAt.y + dir.y * Float(out) - Float(0.5 * droop * s * s),
                               burstAt.z + dir.z * Float(out))
                    node.position = SCNVector3(p.x, p.y, p.z)
                    // Along its path, longer while it is fast.
                    let v = F3(dir.x * Float(speed * exp(-drag * s)),
                               dir.y * Float(speed * exp(-drag * s)) - Float(droop * s),
                               dir.z * Float(speed * exp(-drag * s)))
                    let length = simd_length(v)
                    if length > 0.001 {
                        node.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: v / length)
                    }
                    let stretch = Float(0.12 + 0.1 * Double(length))
                    let thin = Float(t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3 * 0.6)
                    node.scale = SCNVector3(thin, stretch, thin)
                    // Crackling as it burns out.
                    let crackle = t > 0.6 ? (sin(s * 38 + flicker) > 0 ? 1.0 : 0.25) : 1.0
                    node.opacity = CGFloat(crackle * (t < 0.75 ? 1 : 1 - (t - 0.75) / 0.25))
                }
            }

            // A puff of smoke left where it burst.
            for index in 0..<3 {
                let smoke = ToonModels.puff(Col(0.82, 0.8, 0.9))
                smoke.position = burstAt
                effects.addChildNode(smoke)
                let drift = F3(Float.random(in: -0.4...0.4), Float.random(in: 0.2...0.5), Float.random(in: -0.4...0.4))
                animate(smoke, delay: shell.delay + climb + 0.05 * Double(index), life: 1.1) { node, t in
                    let e = Float(Stage3D.cubicOut(t))
                    node.position = SCNVector3(burstAt.x + drift.x * e, burstAt.y + drift.y * e, burstAt.z + drift.z * e)
                    let k = Float(2 + 3 * Stage3D.cubicOut(t))
                    node.scale = SCNVector3(k, k, k)
                    node.opacity = CGFloat(0.5 * (1 - t))
                }
            }
        }
    }

    /// The bang on the ground under the show (Dec 2026: "feel more like
    /// explosions"): a hot flash, a fireball of warm puffs boiling up and out,
    /// a shockwave, embers skidding out low, chunks thrown, then smoke rising.
    /// Warm colours, never white.
    private func blast(at ground: SCNVector3) {
        let flash = ToonModels.puff(Toon.h("#FFE36B"))
        flash.position = SCNVector3(ground.x, 0.35, ground.z)
        effects.addChildNode(flash)
        animate(flash, life: 0.22) { node, t in
            let k = Float(1 + 9 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, k * 0.8, k)
            node.opacity = CGFloat(1 - t * t)
        }
        let fire = [Toon.h("#FFB23D"), Toon.h("#FF7A3D"), Toon.h("#FF5C8A"), Toon.h("#FFD24A")]
        for index in 0..<9 {
            let puff = ToonModels.puff(fire[index % fire.count])
            let angle = Double(index) / 9 * 2 * .pi + Double.random(in: -0.3...0.3)
            let out = Double.random(in: 0.5...1.0)
            let up = Double.random(in: 0.3...0.9)
            let from = SCNVector3(ground.x, 0.25, ground.z)
            puff.position = from
            effects.addChildNode(puff)
            let size = Double.random(in: 3.2...4.6)
            animate(puff, delay: 0.02 * Double(index % 3), life: 0.5) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(from.x + Float(cos(angle) * out * e), from.y + Float(up * e),
                                           from.z + Float(sin(angle) * out * e))
                let k = Float(size * (0.4 + 0.6 * e) * (1 - 0.5 * t * t))
                node.scale = SCNVector3(k, k, k)
                node.opacity = CGFloat(t < 0.5 ? 1 : 1 - (t - 0.5) / 0.5)
            }
        }
        // Smoke takes over from the fire, rising and spreading slowly.
        for index in 0..<6 {
            let smoke = ToonModels.puff(index % 2 == 0 ? Col(0.62, 0.6, 0.7) : Col(0.78, 0.76, 0.86))
            let angle = Double.random(in: 0..<(2 * .pi))
            let out = Double.random(in: 0.3...0.9)
            let from = SCNVector3(ground.x, 0.4, ground.z)
            smoke.position = from
            effects.addChildNode(smoke)
            animate(smoke, delay: 0.18 + 0.03 * Double(index), life: 1.2) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(from.x + Float(cos(angle) * out * e), from.y + Float(1.1 * e),
                                           from.z + Float(sin(angle) * out * e))
                let k = Float(3 + 3.5 * e)
                node.scale = SCNVector3(k, k, k)
                node.opacity = CGFloat(0.55 * (1 - t))
            }
        }
        // The shockwave.
        let wave = ToonModels.flatRing(Toon.h("#FFB23D"))
        wave.position = SCNVector3(ground.x, 0.07, ground.z)
        effects.addChildNode(wave)
        animate(wave, life: 0.4) { node, t in
            let k = Float(0.3 + 2.6 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, 1, k)
            node.opacity = CGFloat(1 - t)
        }
        // Embers skidding out low, streaking along their way.
        for _ in 0..<16 {
            let spark = ToonModels.spark(fire[Int.random(in: 0..<fire.count)])
            let from = SCNVector3(ground.x, 0.2, ground.z)
            spark.position = from
            effects.addChildNode(spark)
            let angle = Double.random(in: 0..<(2 * .pi))
            let speed = Double.random(in: 4...7)
            let lift = Double.random(in: 1.2...2.6)
            let life = Double.random(in: 0.45...0.65)
            animate(spark, life: life) { node, t in
                let s = t * life
                let drag = 3.0, gravity = 9.0
                let out = speed / drag * (1 - exp(-drag * s))
                let y = max(0.03, 0.2 + lift * s - 0.5 * gravity * s * s)
                node.position = SCNVector3(from.x + Float(cos(angle) * out), Float(y), from.z + Float(sin(angle) * out))
                let v = F3(Float(cos(angle) * speed * exp(-drag * s)), Float(lift - gravity * s),
                           Float(sin(angle) * speed * exp(-drag * s)))
                let length = simd_length(v)
                if length > 0.001 { node.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: v / length) }
                let stretch = Float(0.1 + 0.07 * Double(length))
                node.scale = SCNVector3(1, stretch, 1)
                node.opacity = CGFloat(t < 0.6 ? 1 : 1 - (t - 0.6) / 0.4)
            }
        }
        // Chunks thrown out.
        chips(from: F3(ground.x, 0.3, ground.z), around: nil, spread: .pi, count: 8,
              colours: [Col(0.45, 0.42, 0.5), Col(0.62, 0.58, 0.66), Toon.h("#FF7A3D")],
              speed: 2.0...3.6, size: 0.07...0.11)
    }

    /// A party popper going off (Dec 2026): fun, and plainly smaller than a
    /// bomb - a little camera nudge, a soft pop of colour, one ring, a spray
    /// of 28 confetti pieces and a few streamers that flutter down, and a
    /// handful of glints. No fire, no smoke, no chunks.
    private func popped(_ at: Vec2) {
        quake(at: at, strength: 0.05)
        let ground = Stage3D.spot(at, 0.3)
        let palette = RenderPalette.confetti.map { Toon.col($0) }
        let pop = ToonModels.puff(Toon.h("#FFD6EA"))
        pop.position = ground
        effects.addChildNode(pop)
        animate(pop, life: 0.2) { node, t in
            let k = Float(1 + 4.5 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, k, k)
            node.opacity = CGFloat(0.8 * (1 - t))
        }
        let ring = ToonModels.flatRing(Toon.h("#FF8AD0"))
        ring.position = SCNVector3(ground.x, 0.06, ground.z)
        effects.addChildNode(ring)
        // Out to the popper's real reach (Dec 2026), so you can see what it hit.
        let reach = Float(GameConfig.Popper.peopleRadius)
        animate(ring, life: 0.35) { node, t in
            let k = 0.25 + (reach - 0.25) * Float(Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, 1, k)
            node.opacity = CGFloat(0.9 * (1 - t))
        }
        for index in 0..<34 {
            let streamer = index >= 28
            let piece = ToonModels.paper(palette[index % palette.count])
            let size = Float.random(in: 0.07...0.1)
            piece.scale = streamer ? SCNVector3(size * 4.5, size * 0.7, size) : SCNVector3(size, size, size)
            piece.position = ground
            effects.addChildNode(piece)
            let angle = Double.random(in: 0..<(2 * .pi))
            let out = Double.random(in: 0.4...1.1) * (streamer ? 0.8 : 1)
            let up = Double.random(in: 2.2...3.6) * (streamer ? 1.1 : 1)
            let spin = SCNVector3(Float.random(in: -10...10), Float.random(in: -8...8), Float.random(in: -10...10))
            let life = Double.random(in: 1.0...1.3) * (streamer ? 1.25 : 1)
            let top = ground
            animate(piece, life: life) { node, t in
                let s = t * life
                let drag = 3.2, gravity = streamer ? 3.6 : 4.8
                let fade = 1 - exp(-drag * s)
                let height = (up + gravity / drag) / drag * fade - gravity / drag * s
                let y = max(0.02, Double(top.y) + height)
                node.position = SCNVector3(top.x + Float(cos(angle) * out * fade), Float(y),
                                           top.z + Float(sin(angle) * out * fade))
                let turn = y <= 0.021 ? Float(0) : Float(s)
                node.eulerAngles = SCNVector3(spin.x * turn, spin.y * turn, spin.z * turn)
                node.opacity = CGFloat(t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3)
            }
        }
        for _ in 0..<5 {
            let glint = sparkle(palette[Int.random(in: 0..<palette.count)], size: Float.random(in: 0.07...0.1))
            let from = ground
            glint.position = from
            effects.addChildNode(glint)
            let drift = F3(Float.random(in: -0.5...0.5), Float.random(in: 0.3...0.8), Float.random(in: -0.5...0.5))
            animate(glint, life: 0.45) { node, t in
                let e = Float(Stage3D.cubicOut(t))
                node.position = SCNVector3(from.x + drift.x * e, from.y + drift.y * e, from.z + drift.z * e)
                let k = Float(max(0.001, sin(t * .pi)))
                node.scale = SCNVector3(k, k, k)
            }
        }
    }

    // MARK: - Gear and power-ups (Dec 2026: "better animations, like the 2D")

    private func animate(_ node: SCNNode, delay: Double = 0, life: Double, owned: Bool = true,
                         _ step: @escaping (SCNNode, Double) -> Void) {
        if owned && delay > 0 { node.isHidden = true }
        if delay <= 0 { step(node, 0) }
        fx.append(FX(node: node, delay: delay, life: life, age: 0, owned: owned, step: step))
    }

    private static func cubicOut(_ t: Double) -> Double { 1 - (1 - t) * (1 - t) * (1 - t) }
    private static func cubicIn(_ t: Double) -> Double { t * t * t }

    /// A sparkle that always faces the camera; its child turns.
    private func sparkle(_ col: Col, size: Float) -> SCNNode {
        let holder = SCNNode()
        holder.constraints = [SCNBillboardConstraint()]
        let star = ToonModels.star(col)
        star.scale = SCNVector3(size, size, size)
        holder.addChildNode(star)
        holder.castsShadow = false
        return holder
    }

    /// New gear: the 2D game's, in 3D. A helmet drops on and the figure squashes
    /// under it; a blaster pumps. Glints of the gear's rarity colour rise past,
    /// and Legendary and up add a pool of light, a burst of sparkles at the new
    /// piece and - Mythical and up - a column of light. Never white.
    private func equipped(_ rig: ActorRig, item: ItemType) {
        guard time > 0.5, !rig.holder.isHidden else { return }
        let rarity = item.rarity
        let colour = Toon.col(RenderPalette.colour(of: rarity))
        let weight = Double(rarity.rawValue) / 4

        switch item {
        case .helmet:
            if let helmet = rig.helmet {
                animate(helmet, life: 0.22, owned: false) { node, t in
                    node.position = SCNVector3(0, Float(3.2 * (1 - t * t)), 0)
                }
            }
            animate(rig.react, delay: 0.22, life: 0.34, owned: false) { node, t in
                let k = Stage3D.backOut(t)
                let tall = 0.84 + 0.16 * k, wide = 1.12 - 0.12 * k
                node.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
            }
        default:
            let top = 1.25 + 0.1 * weight
            animate(rig.gunPivot, life: 0.36, owned: false) { node, t in
                let k = Float(top - (top - 1) * Stage3D.backOut(t))
                node.scale = SCNVector3(k, k, k)
            }
        }

        // Glints rising past the figure.
        let count = 4 + rarity.rawValue * 3
        let rise = 1 + 0.4 * weight
        for index in 0..<count {
            let star = sparkle(colour, size: Float(0.07 + 0.025 * Double(index % 3)))
            let angle = Float(index) * 2.39996
            let x = cos(angle) * 0.4, z = sin(angle) * 0.4
            star.position = SCNVector3(x, 0.1, z)
            rig.holder.addChildNode(star)
            animate(star, delay: 0.12 + Double(index) * 0.035, life: 0.55) { node, t in
                node.position = SCNVector3(x, Float(0.1 + rise * Stage3D.cubicOut(t)), z)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(1.2 * t))
                node.opacity = CGFloat(t < 0.55 ? 1 : 1 - (t - 0.55) / 0.45)
            }
        }

        // The glow of the new piece's rarity, the same pool, ring and column a
        // drop wears on the ground (Dec 2026: "a like full body glow when
        // getting a helmet upgrade, the blaster should glow as well ... The
        // glow should be indicative of the rarity and feel like the glow on
        // items on the ground"). Every rung, as faint or as strong as its glow
        // on the grass: a helmet wraps the whole figure in the column, rising
        // up round it, holding and fading; a blaster gets the same at the
        // feet, lower, and its own halo round the gun.
        let cosmic = rarity == .cosmic
        let helmetUp: Bool
        if case .helmet = item { helmetUp = true } else { helmetUp = false }
        let column = ToonModels.glow(rarity)
        rig.holder.addChildNode(column)
        let wide: Float = helmetUp ? 1.3 : 1.15
        let tall: Float = helmetUp ? (cosmic ? 1.9 : 1.65) : 1.0
        animate(column, delay: 0.05, life: 1.1) { node, t in
            let grow = Float(Stage3D.cubicOut(min(1, t / 0.3)))
            node.scale = SCNVector3(wide * (0.6 + 0.4 * grow), tall * grow + 0.001, wide * (0.6 + 0.4 * grow))
            let breathe = 0.85 + 0.15 * sin(t * 18)
            node.opacity = CGFloat((t < 0.55 ? 1 : 1 - (t - 0.55) / 0.45) * breathe)
        }
        if !helmetUp, let halo = column.childNodes.first?.clone() {
            // The pool's soft light, stood up and turned to face you, round
            // the gun.
            let holder = SCNNode()
            halo.eulerAngles = SCNVector3(0, 0, 0)
            halo.position = SCNVector3(0, 0, 0)
            holder.addChildNode(halo)
            holder.constraints = [SCNBillboardConstraint()]
            holder.position = SCNVector3(0.22, 0, 0)
            holder.castsShadow = false
            rig.gunPivot.addChildNode(holder)
            animate(holder, delay: 0.05, life: 0.9) { node, t in
                let k = Float(0.55 + 0.35 * Stage3D.backOut(min(1, t / 0.35)))
                node.scale = SCNVector3(k, k, k)
                node.opacity = CGFloat(t < 0.5 ? 1 : 1 - (t - 0.5) / 0.5)
            }
        }

        guard rarity >= .legendary else { return }

        // A burst of sparkles round the new piece: the head, or the hand.
        let parent: SCNNode
        let centre: SCNVector3
        if case .helmet = item {
            parent = rig.lift
            centre = SCNVector3(0, 1.45, 0)
        } else {
            parent = rig.gunPivot
            centre = SCNVector3(0.25, 0, 0)
        }
        let sparks = rarity == .legendary ? 10 : (cosmic ? 18 : 14)
        for index in 0..<sparks {
            let tint = cosmic && index % 2 == 1 ? Toon.col(RenderPalette.hue(at: index)) : colour
            let size = Float(0.08 + 0.035 * Double(index % 3))
            let star = sparkle(tint, size: size)
            star.position = centre
            parent.addChildNode(star)
            let angle = Double(index) / Double(sparks) * 2 * .pi
            let reach = 0.45 + 0.16 * Double(index % 3)
            animate(star, delay: 0.2 + Double(index % 3) * 0.03, life: 0.55) { node, t in
                let out = reach * Stage3D.cubicOut(t)
                node.position = SCNVector3(centre.x + Float(cos(angle) * out),
                                           centre.y + Float(sin(angle) * out * 0.8),
                                           centre.z + Float(sin(angle) * out * 0.3))
                let pop = Float(min(1, Stage3D.backOut(min(1, t / 0.45))))
                node.scale = SCNVector3(pop, pop, pop)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(1.4 * t))
                node.opacity = CGFloat(t < 0.55 ? 1 : 1 - (t - 0.55) / 0.45)
            }
        }
    }

    /// Hit: the 2D flinch - squashed and knocked back a little, snapping back
    /// in a fifth of a second - and darker for a moment. Never a white flash.
    private func hurt(_ rig: ActorRig) {
        rig.darkUntil = time + 0.16
        animate(rig.react, life: 0.21, owned: false) { node, t in
            // In fast (a quarter of the time), back out over the rest.
            let k = t < 0.24 ? t / 0.24 : 1 - Stage3D.cubicOut((t - 0.24) / 0.76)
            let wide = Float(1 + 0.12 * k), tall = Float(1 - 0.12 * k)
            node.scale = SCNVector3(wide, tall, wide)
            node.eulerAngles = SCNVector3(Float(-0.14 * k), 0, 0)
            node.position = SCNVector3(0, 0, Float(-0.05 * k))
        }
    }

    /// Swaps a figure's body and helmet to the hit (darker) or healed (green)
    /// materials, and back.
    private func shade(_ rig: ActorRig, look: Int) {
        guard look != rig.look else { return }
        for entry in rig.lit { entry.node.geometry = entry.geometry }
        rig.lit.removeAll()
        rig.look = look
        guard look != 0 else { return }
        for case let node? in [rig.body, rig.helmet] {
            guard let geometry = node.geometry, let copy = geometry.copy() as? SCNGeometry else { continue }
            copy.materials = geometry.materials.map {
                look == 1 ? ToonMaterials.darkened($0)
                    : (look == 3 ? ToonMaterials.sickened($0) : ToonMaterials.healed($0))
            }
            rig.lit.append((node: node, geometry: geometry))
            node.geometry = copy
        }
    }

    /// Healed (Dec 2026: "healing animations that feel like im healing"): a
    /// green wash, plus signs floating up round the figure, and - for a real
    /// heal, a bandage or medkit rather than the trickle you get at home - the
    /// figure drawing itself up tall, a ring of green light rising up it from a
    /// glow at the feet. Sized to how much came back.
    private func healed(_ rig: ActorRig, share: Double) {
        guard !rig.holder.isHidden else { return }
        let slight = share < 0.15
        rig.healUntil = time + (slight ? 0.3 : 0.5)
        let green = ToonModels.healGreen

        let count = slight ? 2 : 4 + Int(min(1, share) * 8)
        for index in 0..<count {
            let holder = SCNNode()
            holder.constraints = [SCNBillboardConstraint()]
            let plus = ToonModels.plus()
            let size = Float(slight ? 0.13 : 0.16 + 0.06 * Double(index % 3))
            plus.scale = SCNVector3(size, size, size)
            holder.addChildNode(plus)
            let angle = Double(index) * 2.39996
            let x = Float(cos(angle) * 0.45), z = Float(sin(angle) * 0.45)
            let base = Float(0.25 + 0.5 * (Double(index) * 0.618).truncatingRemainder(dividingBy: 1))
            let rise = 0.8 + 0.4 * Double(index % 2)
            let swayPhase = Double(index) * 1.7
            holder.position = SCNVector3(x, base, z)
            rig.holder.addChildNode(holder)
            animate(holder, delay: Double(index) * 0.06, life: 0.85) { node, t in
                let up = Float(rise * Stage3D.cubicOut(t))
                let sway = Float(0.06 * sin(t * 7 + swayPhase))
                node.position = SCNVector3(x + sway, base + up, z)
                let pop = Float(min(1, Stage3D.backOut(min(1, t / 0.3))))
                let fade = Float(t < 0.6 ? 1 : 1 - (t - 0.6) / 0.4)
                let k = max(0.001, pop * fade)
                node.scale = SCNVector3(k, k, k)
            }
        }
        guard !slight else { return }

        // Drawing itself up: a stretch, then settling back.
        animate(rig.react, life: 0.34, owned: false) { node, t in
            let k = t < 0.27 ? Stage3D.cubicOut(t / 0.27) : 1 - Stage3D.cubicOut((t - 0.27) / 0.73)
            let tall = Float(1 + 0.12 * k), wide = Float(1 - 0.08 * k)
            node.scale = SCNVector3(wide, tall, wide)
            node.position = SCNVector3(0, Float(0.05 * k), 0)
        }

        // A glow at the feet, and a ring of green rising up the body.
        let pool = ToonModels.flatDisc(green)
        rig.holder.addChildNode(pool)
        animate(pool, life: 0.7) { node, t in
            let k = Float(0.45 + 0.35 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, 1, k)
            node.opacity = CGFloat(0.5 * (t < 0.3 ? t / 0.3 : 1 - (t - 0.3) / 0.7))
        }
        for index in 0..<2 {
            let ring = ToonModels.flatRing(green)
            rig.holder.addChildNode(ring)
            animate(ring, delay: Double(index) * 0.14, life: 0.6) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(0, Float(0.05 + 1.5 * e), 0)
                let k = Float(0.6 - 0.25 * e)
                node.scale = SCNVector3(k, 1, k)
                node.opacity = CGFloat(t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8)
            }
        }
        let column = ToonModels.column(green)
        rig.holder.addChildNode(column)
        animate(column, life: 0.6) { node, t in
            let e = Stage3D.cubicOut(t)
            node.scale = SCNVector3(0.85, Float(max(0.001, 1.6 * e)), 0.85)
            node.opacity = CGFloat(0.6 * (t < 0.25 ? t / 0.25 : 1 - (t - 0.25) / 0.75))
        }
    }

    /// A power-up switched on: the figure gathers, springs up and lands; the
    /// power-up pops out over the head and is swallowed, a burst of its colours
    /// and a ring of its signs spring out round the figure and float up, and a
    /// column of its light goes up through them. Nothing on the floor.
    private func charge(_ rig: ActorRig, perk: Perk) {
        animate(rig.react, life: 0.6, owned: false) { node, t in
            let at = t * 0.6
            var wide = 1.0, tall = 1.0, up = 0.0
            if at < 0.11 {
                let e = Stage3D.smoothstep(0, 1, at / 0.11)
                wide = 1 + 0.16 * e
                tall = 1 - 0.2 * e
            } else if at < 0.24 {
                let e = Stage3D.cubicOut((at - 0.11) / 0.13)
                wide = 1.16 - 0.32 * e
                tall = 0.8 + 0.46 * e
                up = 0.36 * e
            } else if at < 0.38 {
                let e = Stage3D.cubicIn((at - 0.24) / 0.14)
                wide = 0.84 + 0.26 * e
                tall = 1.26 - 0.36 * e
                up = 0.36 * (1 - e)
            } else {
                let e = Stage3D.backOut((at - 0.38) / 0.22)
                wide = 1.1 - 0.1 * e
                tall = 0.9 + 0.1 * e
            }
            node.scale = SCNVector3(Float(wide), Float(tall), Float(wide))
            node.position = SCNVector3(0, Float(up), 0)
        }

        let first = RenderPalette.colours(for: perk, at: 0)
        let bright = Toon.col(first.bright), deep = Toon.col(first.deep)

        // The power-up itself pops out over the head, spins, and is swallowed.
        let model = ToonModels.pickup(.perk(perk))
        let pop = SCNNode()
        let k = model.scale * 0.75
        model.node.scale = SCNVector3(k, k, k)
        model.node.position = SCNVector3(0, -0.5 * k, 0)
        pop.addChildNode(model.node)
        pop.position = SCNVector3(0, 1.9, 0)
        rig.lift.addChildNode(pop)
        animate(pop, life: 0.6) { node, t in
            if t < 0.45 {
                let grow = Float(max(0.001, Stage3D.backOut(t / 0.45)))
                node.scale = SCNVector3(grow, grow, grow)
                node.position = SCNVector3(0, 1.9, 0)
            } else {
                let e = (t - 0.45) / 0.55
                let shrink = Float(max(0.001, 1 - Stage3D.cubicIn(e)))
                node.scale = SCNVector3(shrink, shrink, shrink)
                node.position = SCNVector3(0, Float(1.9 - 0.9 * Stage3D.cubicIn(e)), 0)
            }
            node.eulerAngles = SCNVector3(0, Float(t * 9), 0)
        }

        // As it goes in: a burst of its colours from the chest...
        for index in 0..<16 {
            let star = sparkle(index % 2 == 0 ? bright : deep, size: Float(0.08 + 0.03 * Double(index % 3)))
            star.position = SCNVector3(0, 0.9, 0)
            rig.lift.addChildNode(star)
            let angle = Double(index) / 16 * 2 * .pi
            let reach = 0.8 + 0.3 * Double(index % 3)
            animate(star, delay: 0.32, life: 0.5) { node, t in
                let out = reach * Stage3D.cubicOut(t)
                node.position = SCNVector3(Float(cos(angle) * out), Float(0.9 + sin(angle) * out * 0.8),
                                           Float(sin(angle) * out * 0.35))
                let s = Float(max(0.001, 1 - t))
                node.scale = SCNVector3(s, s, s)
                node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(2 * t))
            }
        }

        // ...a burst of smoky bubbles in its colours rolling out round you
        // and up (Dec 2026: "smokey bubbles in the colour themes")...
        for index in 0..<16 {
            let angle = Double(index) / 16 * 2 * .pi
            let at = SCNVector3(Float(cos(angle) * 0.3), Float(0.3 + 0.2 * Double(index % 4)), Float(sin(angle) * 0.3))
            powerMote(index % 2 == 0 ? bright : deep, at: at, in: rig.holder, size: 0.2,
                      drift: SCNVector3(Float(cos(angle) * 0.6), 1.0, Float(sin(angle) * 0.6)),
                      life: 0.9, delay: 0.3 + Double(index) * 0.015)
        }

        // ...and a column of its light going up.
        let column = ToonModels.column(bright)
        rig.holder.addChildNode(column)
        animate(column, delay: 0.32, life: 0.5) { node, t in
            let e = Stage3D.cubicOut(t)
            node.scale = SCNVector3(0.8, Float(max(0.001, 2.4 * e)), 0.8)
            node.opacity = CGFloat(t < 0.25 ? t / 0.25 * 0.8 : 0.8 * (1 - (t - 0.25) / 0.75))
        }
    }

    /// Small soft puffs behind a runner's feet, left where they were kicked up.
    private func kickDust(_ rig: ActorRig, at feet: Vec2) {
        guard time - rig.runTick >= 0.2, inView(feet, pad: 1) else { return }
        rig.runTick = time
        let puff = ToonModels.puff(Col(0.9, 0.88, 0.84))
        puff.position = SCNVector3(Float(feet.x) + Float.random(in: -0.1...0.1), 0.05 + Float(deck(at: feet)),
                                   -Float(feet.y) + Float.random(in: -0.08...0.08))
        effects.addChildNode(puff)
        animate(puff, life: 0.38) { node, t in
            let k = Float(0.3 + 0.55 * Stage3D.cubicOut(t))
            node.scale = SCNVector3(k, k * 0.6, k)
            node.opacity = CGFloat(0.32 * (1 - t))
        }
    }

    /// While a power-up runs: its little model on the figure, and glints of its
    /// colours appearing round the figure and twinkling out where they appeared,
    /// so a trail is left behind a runner - the 2D aura, in 3D.
    private func syncPerk(_ rig: ActorRig, actor: Actor, mine: Bool) {
        let perk = actor.isAlive ? actor.perk : nil
        speedTrail(rig, active: perk == .speed && !rig.holder.isHidden && (mine || !actor.isHidden))

        if rig.badgePerk != perk {
            if let old = rig.badge { vanish(old) }
            rig.badge = nil
            if let lights = rig.discoLights { vanish(lights.holder) }
            rig.discoLights = nil
            if let fx = rig.perkFX { vanish(fx) }
            rig.perkFX = nil
            rig.badgePerk = perk
            if perk == .resistance {
                rig.perkFX = shieldBubble(rig)
            }
            if let perk, perk == .overdrive || perk == .ultimate {
                let model = ToonModels.pickup(.perk(perk))
                let holder = SCNNode()
                let spin = SCNNode()
                let disco = perk == .overdrive || perk == .ultimate
                let k = model.scale * (disco ? 0.9 : 0.32)
                model.node.scale = SCNVector3(k, k, k)
                model.node.position = SCNVector3(0, -0.5 * k, 0)
                spin.addChildNode(model.node)
                holder.addChildNode(spin)
                rig.lift.addChildNode(holder)
                rig.badge = holder
                appear(holder)

            }
        }
        if let badge = rig.badge, let perk = rig.badgePerk {
            let t = time + rig.phase
            if perk == .overdrive || perk == .ultimate {
                // A big disco ball turning over the head, pumping to the beat,
                // its mirrors flashing, rings of colour pulsing out of it and
                // flecks of light thrown off it into the air round you.
                let beatNow = time * Stage3D.discoBeat
                let beat = beatNow.truncatingRemainder(dividingBy: 1)
                let kick = pow(1 - beat, 3)
                let ballY = 2.3 + 0.05 * sin(t * 2)
                badge.position = SCNVector3(0, Float(ballY), 0)
                let pump = Float(1 + 0.1 * kick)
                badge.scale = SCNVector3(pump, pump, pump)
                badge.childNodes.first?.eulerAngles = SCNVector3(0, Float(t * 2.6), 0)
                discoShow(rig, ball: badge, ballY: Float(ballY), beat: Int(beatNow), perk: perk)
            } else {
                // A candy circling at the waist.
                let a = t * 3
                badge.position = SCNVector3(Float(cos(a) * 0.55), Float(0.75 + 0.08 * sin(t * 5)), Float(sin(a) * 0.55))
                badge.childNodes.first?.eulerAngles = SCNVector3(0, Float(-a), 0)
            }
        }

        guard let perk, !rig.holder.isHidden, mine || !actor.isHidden else {
            rig.auraBeat = nil
            return
        }
        // The single power-ups each have their own look now (Dec 2026); the
        // rainbow trail is the disco ball's, and a faint shimmer invisibility's.
        if perk != .overdrive, perk != .ultimate, perk != .invisibility {
            perkLife(rig, perk: perk)
            return
        }
        let interval = 0.14
        let beat = Int(actor.perkRemaining / interval)
        guard rig.auraBeat != beat else { return }
        rig.auraBeat = beat

        let step = -beat
        let pair = RenderPalette.colours(for: perk, at: step)
        let colour = Toon.col(step % 2 == 0 ? pair.bright : pair.deep)
        let faint = perk == .invisibility
        let angle = Double(step) * 2.39996
        let height = 0.25 + 1.1 * (Double(step) * 0.618).truncatingRemainder(dividingBy: 1).magnitude
        let size = Float.random(in: 0.06...0.09) * (faint ? 0.65 : 1)
        let glint = sparkle(colour, size: size)
        let feet = rig.holder.position
        glint.position = SCNVector3(feet.x + Float(cos(angle) * 0.42), Float(height), feet.z + Float(sin(angle) * 0.42))
        content.addChildNode(glint)
        let peak: Float = faint ? 0.6 : 1
        animate(glint, life: 0.45) { node, t in
            let k = Float(sin(t * .pi)) * peak
            node.scale = SCNVector3(max(0.001, k), max(0.001, k), max(0.001, k))
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(1.5 * t))
        }
    }

    // MARK: Power-ups, each its own (Dec 2026: "doesnt need to look like the 2d game")

    private static var glassCache: [String: SCNMaterial] = [:]

    /// See-through, unlit, in one colour - bubbles and after-images.
    private static func glass(_ colour: UIColor) -> SCNMaterial {
        let key = "\(colour)"
        if let made = glassCache[key] { return made }
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = colour
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        glassCache[key] = m
        return m
    }

    /// Resistance: a bubble of orange round the figure.
    private func shieldBubble(_ rig: ActorRig) -> SCNNode {
        let sphere = SCNSphere(radius: 0.62)
        sphere.segmentCount = 32
        sphere.materials = [Stage3D.glass(RenderPalette.colours(for: .resistance, at: 0).bright)]
        let bubble = SCNNode(geometry: sphere)
        bubble.position = SCNVector3(0, 0.72, 0)
        bubble.opacity = 0.25
        bubble.castsShadow = false
        bubble.renderingOrder = 60
        rig.lift.addChildNode(bubble)
        appear(bubble)
        return bubble
    }

    /// Speed's streak (Dec 2026: "it needs more of a trail, but it just looks
    /// a bit jittery / wrong as it moves around the player model ... it
    /// should look really smooth and not jittery"). Not copies of the figure
    /// any more - those carried its bob and squash and were dropped at
    /// moments, so they stuttered - but one soft band at the waist, laid
    /// along exactly where you have been over the last third of a second and
    /// rebuilt every frame: full width and strongest at your back, narrowing
    /// and fading to nothing at its tail. It follows every curve you run and
    /// shrinks away when you stop or the power-up ends.
    private func speedTrail(_ rig: ActorRig, active: Bool) {
        let life = 0.34
        let here = rig.holder.position
        if active {
            if let last = rig.trailPoints.last {
                let dx = here.x - last.at.x, dz = here.z - last.at.z
                let step = dx * dx + dz * dz
                if step > 4 { rig.trailPoints.removeAll() }          // a jump, not a run
                if step > 0.0016 { rig.trailPoints.append((here, time)) }
            } else {
                rig.trailPoints.append((here, time))
            }
        }
        rig.trailPoints.removeAll { time - $0.time > life }
        guard rig.trailPoints.count >= 2 else {
            rig.trail?.removeFromParentNode()
            rig.trail = nil
            return
        }

        var points = rig.trailPoints
        // The head is always exactly at your back, this frame.
        if active { points[points.count - 1] = (here, time) }
        let colour = RenderPalette.colours(for: .speed, at: 0).bright
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        let tint = (Float(r + (1 - r) * 0.3), Float(g + (1 - g) * 0.3), Float(b + (1 - b) * 0.3))

        var vertices: [SCNVector3] = []
        var normals: [SCNVector3] = []
        var colours: [Float] = []
        var indices: [UInt32] = []
        for index in points.indices {
            let at = points[index].at
            let before = points[max(0, index - 1)].at, after = points[min(points.count - 1, index + 1)].at
            var tx = after.x - before.x, tz = after.z - before.z
            let length = (tx * tx + tz * tz).squareRoot()
            if length > 0.0001 { tx /= length; tz /= length } else { tx = 1; tz = 0 }
            // 0 at the tail, 1 at your back, eased so it swells smoothly.
            let fresh = Float(max(0, 1 - (time - points[index].time) / life))
            let ease = fresh * fresh * (3 - 2 * fresh)
            let half = 0.27 * ease.squareRoot()
            let alpha = 0.42 * ease
            for side: Float in [1, -1] {
                vertices.append(SCNVector3(at.x - tz * half * side, 0.55, at.z + tx * half * side))
                normals.append(SCNVector3(0, 1, 0))
                colours += [tint.0, tint.1, tint.2, alpha]
            }
            if index > 0 {
                let base = UInt32(index * 2)
                indices += [base - 2, base - 1, base, base - 1, base + 1, base]
            }
        }
        let colourData = colours.withUnsafeBufferPointer { Data(buffer: $0) }
        let colourSource = SCNGeometrySource(data: colourData, semantic: .color, vectorCount: colours.count / 4,
                                             usesFloatComponents: true, componentsPerVector: 4,
                                             bytesPerComponent: MemoryLayout<Float>.size, dataOffset: 0,
                                             dataStride: MemoryLayout<Float>.size * 4)
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: vertices),
                                             SCNGeometrySource(normals: normals), colourSource],
                                   elements: [SCNGeometryElement(indices: indices, primitiveType: .triangles)])
        geometry.materials = [Stage3D.trailMaterial]
        let node: SCNNode
        if let made = rig.trail {
            node = made
        } else {
            node = SCNNode()
            node.castsShadow = false
            node.renderingOrder = 55
            effects.addChildNode(node)
            rig.trail = node
        }
        node.geometry = geometry
    }

    /// Unlit and see-through, coloured by the band's own vertices.
    private static let trailMaterial: SCNMaterial = {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.diffuse.contents = UIColor.white
        material.blendMode = .alpha
        material.writesToDepthBuffer = false
        material.isDoubleSided = true
        return material
    }()

    /// A see-through copy of the figure where it is now, fading - speed's old trail.
    private func afterimage(_ rig: ActorRig, colour: UIColor) {
        let ghost = SCNNode()
        for case let part? in [rig.body, rig.helmet] {
            guard let geometry = part.geometry, let copy = geometry.copy() as? SCNGeometry else { continue }
            copy.materials = Array(repeating: Stage3D.glass(colour), count: max(1, geometry.elementCount))
            let piece = SCNNode(geometry: copy)
            piece.castsShadow = false
            ghost.addChildNode(piece)
        }
        ghost.simdTransform = rig.figure.simdWorldTransform
        ghost.renderingOrder = 55
        effects.addChildNode(ghost)
        // Faint and quick, settling a touch as it goes (Dec 2026: "a little
        // more smooth and not so intense").
        let start = ghost.scale
        animate(ghost, life: 0.24) { node, t in
            let e = Float(Stage3D.cubicOut(t))
            node.opacity = CGFloat(0.26 * (1 - e))
            let k = 1 - 0.08 * e
            node.scale = SCNVector3(start.x * k, start.y * k, start.z * k)
        }
    }

    /// What a single power-up does to the figure while it runs.
    private func perkLife(_ rig: ActorRig, perk: Perk) {
        let pair = RenderPalette.colours(for: perk, at: 0)
        let bright = Toon.col(pair.bright), deep = Toon.col(pair.deep)
        let feet = rig.holder.position
        let moving = rig.stillness < 0.6
        perkParticles(rig, perk: perk, bright: bright, deep: deep)

        switch perk {
        case .strength:
            // Its arrows rising round you (perkParticles), nothing on the floor.
            break

        case .speed:
            // The streak behind you is speedTrail's; here, puffs kicked up
            // at your heels.
            guard moving else { return }
            if time - rig.perkTick >= 0.16 {
                rig.perkTick = time
                let puff = ToonModels.puff(Col(0.88, 0.94, 1))
                puff.position = SCNVector3(feet.x + Float.random(in: -0.12...0.12), 0.06, feet.z + Float.random(in: -0.12...0.12))
                effects.addChildNode(puff)
                animate(puff, life: 0.4) { node, t in
                    let k = Float(0.45 + 0.8 * Stage3D.cubicOut(t))
                    node.scale = SCNVector3(k, k * 0.6, k)
                    node.opacity = CGFloat(0.4 * (1 - t))
                }
            }

        case .regeneration:
            // Its pluses rising round you (perkParticles), nothing on the floor.
            break

        case .resistance:
            // The bubble breathes, and flares when something hits it.
            guard let bubble = rig.perkFX else { return }
            let hit = time < rig.darkUntil + 0.1
            let breathe = 0.22 + 0.05 * sin(time * 3)
            bubble.opacity = CGFloat(hit ? 0.6 : breathe)
            let k = Float(hit ? 1.1 : 1 + 0.02 * sin(time * 3))
            bubble.scale = SCNVector3(k, k, k)
            if time - rig.perkTick >= 0.18 {
                rig.perkTick = time
                let a = Double.random(in: 0..<(2 * .pi)), up = Double.random(in: -0.6...0.9)
                let glint = sparkle(Bool.random() ? bright : deep, size: 0.06)
                glint.position = SCNVector3(Float(cos(a) * 0.62 * cos(up)), Float(0.72 + 0.62 * sin(up)), Float(sin(a) * 0.62 * cos(up)))
                rig.lift.addChildNode(glint)
                animate(glint, life: 0.4) { node, t in
                    let s = Float(max(0.001, sin(t * .pi)))
                    node.scale = SCNVector3(s, s, s)
                }
            }

        default:
            break
        }
    }

    // MARK: Raiding (Dec 2026: "validate the user that they are doing the right thing")

    private enum RaidArt {
        static let arcadeBlue = Toon.h("#6AB2FF")
        static let arcadePink = Toon.h("#FF517B")
        static let arcadeYellow = Toon.h("#FFC94D")
        static let chestBody = Toon.h("#A97962")
        static let chestLid = Toon.h("#B4836A")
        static let dark = Toon.h("#4A4F5C")
        static let steel = Toon.h("#9AA3B2")
        static let pow = Toon.h("#FFD34D")
        static let amber = Toon.h("#FF9F43")
        static let gold = Toon.h("#FFC463")
        static let smoke = Col(0.42, 0.43, 0.48)
    }

    private enum StruckKind {
        case arcade(top: Float)
        case chest
        case turret
    }

    /// Holder, then a "knock" node, then the model: a hit rocks the knock
    /// about the base while pops still scale the holder.
    private func knockable(_ model: SCNNode, scale: Float = 1) -> SCNNode {
        let holder = SCNNode()
        let knock = SCNNode()
        knock.name = "knock"
        model.scale = SCNVector3(scale, scale, scale)
        knock.addChildNode(model)
        holder.addChildNode(knock)
        return holder
    }

    private var arcadeTops: [ArcadeID: Float] = [:]
    private var ticketSpurt: [ArcadeID: Double] = [:]
    private var darkProps: [(node: SCNNode, original: SCNGeometry, until: Double)] = []
    private var darkCopies: [ObjectIdentifier: (original: SCNGeometry, dark: SCNGeometry)] = [:]

    /// A shot landing on a machine, chest or turret: it rocks away from the
    /// shot and squashes, goes dark for a blink (like a person hit - never
    /// white), a star pops where the shot struck, glints spray back and chips
    /// of it are knocked off. Every hit answers.
    private func struck(_ holder: SCNNode, kind: StruckKind, at: Vec2, colours: [Col]) {
        guard !holder.isHidden else { return }
        let centre = holder.position
        var dx = centre.x - Float(at.x), dz = centre.z + Float(at.y)
        let length = (dx * dx + dz * dz).squareRoot()
        if length < 0.001 {
            dx = 0
            dz = -1
        } else {
            dx /= length
            dz /= length
        }

        let tilt: Double, height: Float
        switch kind {
        case .arcade(let top):
            tilt = 0.07
            height = min(1.2, top * 0.4)
        case .chest:
            tilt = 0.16
            height = 0.35
        case .turret:
            tilt = 0.11
            height = 0.6
        }

        if let knock = holder.childNode(withName: "knock", recursively: false) {
            let ax = dz, az = -dx
            let pushX = dx, pushZ = dz
            animate(knock, life: 0.45, owned: false) { node, t in
                guard t < 1 else {
                    node.rotation = SCNVector4(0, 1, 0, 0)
                    node.scale = SCNVector3(1, 1, 1)
                    node.position = SCNVector3(0, 0, 0)
                    return
                }
                let s = t * 0.45
                let swing = exp(-9 * s) * cos(24 * s)
                node.rotation = SCNVector4(ax, 0, az, Float(tilt * swing))
                let squash = exp(-11 * s) * cos(30 * s)
                let tall = Float(1 - 0.09 * squash), wide = Float(1 + 0.05 * squash)
                node.scale = SCNVector3(wide, tall, wide)
                let push = Float(0.05 * exp(-10 * s))
                node.position = SCNVector3(pushX * push, 0, pushZ * push)
            }
            darken(knock)
        }

        let point = F3(Float(at.x), height, -Float(at.y))
        let back = atan2(Double(-dz), Double(-dx))
        impact(point, back: back, colours: colours)
        if case .chest = kind {
            // A glint of what is inside.
            glints(from: F3(centre.x, 0.5, centre.z), count: 2, colours: [Toon.col(RenderPalette.treasure), RaidArt.gold])
        }
    }

    /// The model under a knock node in darkened materials for a moment.
    private func darken(_ knock: SCNNode, for seconds: Double = 0.1) {
        let until = time + seconds
        knock.enumerateHierarchy { node, _ in
            guard node.name != "outline", let geometry = node.geometry else { return }
            if let index = self.darkProps.firstIndex(where: { $0.node === node }) {
                self.darkProps[index].until = until
                return
            }
            let key = ObjectIdentifier(geometry)
            let dark: SCNGeometry
            if let made = self.darkCopies[key] {
                dark = made.dark
            } else {
                guard let copy = geometry.copy() as? SCNGeometry else { return }
                copy.materials = geometry.materials.map { ToonMaterials.darkened($0) }
                self.darkCopies[key] = (original: geometry, dark: copy)
                dark = copy
            }
            self.darkProps.append((node: node, original: geometry, until: until))
            node.geometry = dark
        }
    }

    /// Where a shot struck: a star popping, glints sprayed back the way the
    /// shot came, and chips knocked off.
    private func impact(_ point: F3, back: Double, colours: [Col]) {
        let star = sparkle(RaidArt.pow, size: 0.32)
        star.position = SCNVector3(point.x, point.y, point.z)
        effects.addChildNode(star)
        let turn = Float.random(in: 0..<1.2)
        animate(star, life: 0.2) { node, t in
            let k = t < 0.3 ? Stage3D.backOut(t / 0.3) : 1 - Stage3D.cubicIn((t - 0.3) / 0.7)
            let size = Float(max(0.001, k))
            node.scale = SCNVector3(size, size, size)
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, turn + Float(t))
        }

        for index in 0..<5 {
            let glint = sparkle(index % 2 == 0 ? RaidArt.pow : RaidArt.amber, size: Float.random(in: 0.06...0.09))
            glint.position = SCNVector3(point.x, point.y, point.z)
            effects.addChildNode(glint)
            let angle = back + Double.random(in: -1.0...1.0)
            let out = Double.random(in: 0.45...0.85)
            let up = Double.random(in: 0.1...0.7)
            animate(glint, life: 0.3) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(point.x + Float(cos(angle) * out * e), point.y + Float(up * e),
                                           point.z + Float(sin(angle) * out * e))
                let k = Float(max(0.001, 1 - t))
                node.scale = SCNVector3(k, k, k)
            }
        }
        chips(from: point, around: back, spread: 1.1, count: 4, colours: colours, speed: 1.2...2.2, size: 0.06...0.09)
    }

    /// Little blocks of something thrown off it, tumbling down, settling and
    /// fading.
    private func chips(from point: F3, around: Double?, spread: Double, count: Int, colours: [Col],
                       speed: ClosedRange<Double>, size: ClosedRange<Float>) {
        guard !colours.isEmpty else { return }
        let gravity = 7.0
        for index in 0..<count {
            let chip = ToonModels.chip(colours[index % colours.count])
            let k = Float.random(in: size)
            chip.scale = SCNVector3(k, k, k)
            chip.position = SCNVector3(point.x, point.y, point.z)
            effects.addChildNode(chip)
            let angle = (around ?? Double.random(in: 0..<(2 * .pi))) + Double.random(in: -spread...spread)
            let fast = Double.random(in: speed)
            let vy = Double.random(in: 1.4...2.8)
            let rise = Double(point.y) - 0.03
            let lands = (vy + (vy * vy + 2 * gravity * rise).squareRoot()) / gravity
            let spin = SCNVector3(Float.random(in: -16...16), Float.random(in: -12...12), Float.random(in: -16...16))
            let life = 0.75
            animate(chip, life: life) { node, t in
                let s = t * life
                let y = max(0.03, Double(point.y) + vy * s - 0.5 * gravity * s * s)
                let travel = fast * (1 - exp(-2.5 * min(s, lands))) / 2.5
                node.position = SCNVector3(point.x + Float(cos(angle) * travel), Float(y),
                                           point.z + Float(sin(angle) * travel))
                let turn = Float(min(s, lands))
                node.eulerAngles = SCNVector3(spin.x * turn, spin.y * turn, spin.z * turn)
                let fade = Float(t < 0.7 ? 1 : 1 - (t - 0.7) / 0.3)
                let size = max(0.001, k * fade)
                node.scale = SCNVector3(size, size, size)
            }
        }
    }

    /// Sparkles rising out of something.
    private func glints(from point: F3, count: Int, colours: [Col]) {
        for index in 0..<count {
            let glint = sparkle(colours[index % colours.count], size: Float.random(in: 0.06...0.09))
            let x = point.x + Float.random(in: -0.25...0.25), z = point.z + Float.random(in: -0.15...0.15)
            glint.position = SCNVector3(x, point.y, z)
            effects.addChildNode(glint)
            let up = Float.random(in: 0.5...0.9)
            animate(glint, life: 0.55) { node, t in
                node.position = SCNVector3(x, point.y + up * Float(Stage3D.cubicOut(t)), z)
                let k = Float(max(0.001, sin(t * .pi)))
                node.scale = SCNVector3(k, k, k)
            }
        }
    }

    /// Tickets knocked out of a machine - the money that is in there, which is
    /// the reason to be shooting it. Just for show; they vanish as they land.
    private func tickets(from point: F3, count: Int, wide: Bool) {
        for _ in 0..<count {
            let holder = SCNNode()
            holder.castsShadow = false
            let ticket = ToonModels.ticketNode()
            ticket.scale = SCNVector3(0.34, 0.34, 0.34)
            holder.addChildNode(ticket)
            holder.position = SCNVector3(point.x, point.y, point.z)
            effects.addChildNode(holder)
            let angle = Double.random(in: 0..<(2 * .pi))
            let out = wide ? Double.random(in: 1.0...2.0) : Double.random(in: 0.5...1.0)
            let vy = wide ? Double.random(in: 3.5...5.0) : Double.random(in: 2.5...3.5)
            let gravity = 9.0
            let rise = Double(point.y) - 0.05
            let lands = (vy + (vy * vy + 2 * gravity * rise).squareRoot()) / gravity
            let life = lands + 0.25
            let flip = Float.random(in: 6...10), yaw = Float.random(in: -4...4)
            animate(holder, life: life) { node, t in
                let s = t * life
                let air = min(s, lands)
                let y = max(0.05, Double(point.y) + vy * air - 0.5 * gravity * air * air)
                let along = out * air / lands
                node.position = SCNVector3(point.x + Float(cos(angle) * along), Float(y),
                                           point.z + Float(sin(angle) * along))
                node.eulerAngles = SCNVector3(flip * Float(air), yaw * Float(air), 0)
                let grow = Float(min(1, Stage3D.backOut(min(1, s / 0.15))))
                let gone = s < lands ? Float(1) : Float(max(0, 1 - (s - lands) / 0.25))
                let k = max(0.001, grow * gone)
                node.scale = SCNVector3(k, k, k)
            }
        }
    }

    /// Something shot to bits: the camera jolts, a big star, smoke, chips
    /// everywhere - and the tickets from a machine or the glitter from a chest.
    private func smash(_ at: Vec2, colours: [Col], height: Float, tickets count: Int, gold: Bool) {
        guard inView(at, pad: 2) else { return }
        quake(at: at, strength: 0.09)
        let point = F3(Float(at.x), height, -Float(at.y))

        let star = sparkle(RaidArt.pow, size: 0.7)
        star.position = SCNVector3(point.x, point.y, point.z)
        effects.addChildNode(star)
        animate(star, life: 0.3) { node, t in
            let k = t < 0.3 ? Stage3D.backOut(t / 0.3) : 1 - Stage3D.cubicIn((t - 0.3) / 0.7)
            let size = Float(max(0.001, k))
            node.scale = SCNVector3(size, size, size)
            node.childNodes.first?.eulerAngles = SCNVector3(0, 0, Float(1.5 * t))
        }

        for index in 0..<6 {
            let puff = ToonModels.puff(RaidArt.smoke)
            let angle = Double(index) / 6 * 2 * .pi
            puff.position = SCNVector3(point.x, point.y * 0.6, point.z)
            effects.addChildNode(puff)
            let base = point
            animate(puff, delay: 0.04, life: 0.7) { node, t in
                let e = Stage3D.cubicOut(t)
                node.position = SCNVector3(base.x + Float(cos(angle) * 0.7 * e), base.y * 0.6 + Float(0.6 * e),
                                           base.z + Float(sin(angle) * 0.7 * e))
                let k = max(0.001, Float(1.5 + 1.5 * e) * Float(t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8))
                node.scale = SCNVector3(k, k, k)
            }
        }

        chips(from: point, around: nil, spread: 0, count: 16, colours: colours, speed: 1.6...3.4, size: 0.08...0.15)
        if count > 0 { tickets(from: point, count: count, wide: true) }
        if gold {
            glints(from: F3(point.x, 0.3, point.z), count: 10,
                   colours: [Toon.col(RenderPalette.treasure), RaidArt.gold, RaidArt.pow])
        }
    }

    /// Grey smoke curling off something nearly broken.
    private func smoke(_ centre: Vec2, height: Float) {
        let puff = ToonModels.puff(RaidArt.smoke)
        let x = Float(centre.x) + Float.random(in: -0.15...0.15), z = -Float(centre.y) + Float.random(in: -0.1...0.1)
        puff.position = SCNVector3(x, height, z)
        effects.addChildNode(puff)
        animate(puff, life: 0.9) { node, t in
            node.position = SCNVector3(x + Float(0.15 * t), height + Float(0.8 * Stage3D.cubicOut(t)), z)
            let k = max(0.001, Float(0.8 + 1.4 * t) * Float(t < 0.2 ? t / 0.2 : 1 - (t - 0.2) / 0.8))
            node.scale = SCNVector3(k, k, k)
        }
    }

    // MARK: Damage bars over furniture

    private enum PropKey: Hashable {
        case arcade(ArcadeID)
        case chest(ChestID)
        case turret(TurretID)
        case wall(GridPoint)
    }

    private final class PropBar {
        let node: SKNode
        let fill: SKShapeNode
        let full: CGFloat
        var share: Double = 2
        var bumpAt: Double = -9
        var smokeAt: Double = 0
        init(full: CGFloat, colour: SKColor) {
            let made = BarArt.make(full: full, colour: colour)
            node = made.node
            fill = made.fill
            self.full = full
        }
    }

    private struct BarWant {
        let key: PropKey
        let share: Double
        let centre: Vec2
        let top: Float
        let width: Double
        let colour: SKColor
        let holder: SCNNode
    }

    private var propBars: [PropKey: PropBar] = [:]

    /// The 2D game's bar over a machine, chest or turret somebody is
    /// shooting, in 3D: only once it is damaged, in the owner's colour. It
    /// jumps with every hit, and smoke curls off anything nearly broken -
    /// you can see it working.
    private func syncPropBars(_ world: World, scene sk: SKScene, parent: SKNode) {
        var wants: [BarWant] = []
        for (id, machine) in world.arcades {
            guard let owner = machine.owner, let node = arcades[id] else { continue }
            let share = Double(machine.health) / Double(max(1, machine.kind.health))
            guard share < 1 else { continue }
            wants.append(BarWant(key: .arcade(id), share: share, centre: machine.centre,
                                 top: (arcadeTops[id] ?? 2.4) + 0.3, width: 1.4,
                                 colour: RenderPalette.colour(for: owner), holder: node))
        }
        for (id, chest) in world.chests {
            guard let node = chests[id] else { continue }
            let share = Double(chest.health) / Double(max(1, GameConfig.Chest.health))
            guard share < 1 else { continue }
            wants.append(BarWant(key: .chest(id), share: share, centre: chest.position,
                                 top: rimmed == id ? 1.5 : 0.95, width: 0.8,
                                 colour: RenderPalette.colour(for: chest.owner), holder: node))
        }
        for (id, turret) in world.turrets {
            guard let rig = turrets[id] else { continue }
            let share = Double(turret.health) / Double(max(1, turret.maxHealth))
            guard share < 1 else { continue }
            wants.append(BarWant(key: .turret(id), share: share, centre: turret.centre,
                                 top: 1.45, width: 1.0,
                                 colour: RenderPalette.colour(for: turret.owner), holder: rig.holder))
        }
        // Walls a bomb or a popper has cracked without bringing down (Dec 2026:
        // "walls need health bars for when bombing") - shown while the crack
        // lasts, over the block, in its owner's colour.
        for (spot, crack) in world.wallCracks where crack.taken > 0 {
            guard let owner = world.map[spot].blockOwner, inView(spot.center, pad: 1) else { continue }
            let share = 1 - Double(crack.taken) / Double(max(1, world.wallHealth(at: spot, of: owner)))
            guard share < 1 else { continue }
            wants.append(BarWant(key: .wall(spot), share: max(0, share), centre: spot.center,
                                 top: ToonModels.wallHeight + 0.35, width: 0.85,
                                 colour: RenderPalette.colour(for: owner), holder: content))
        }

        let tile = GridGeometry.length(ofTiles: 1)
        var live = Set<PropKey>()
        for want in wants {
            live.insert(want.key)
            let bar: PropBar
            if let made = propBars[want.key] {
                bar = made
            } else {
                bar = PropBar(full: tile * CGFloat(want.width), colour: want.colour)
                overlay.addChild(bar.node)
                propBars[want.key] = bar
            }
            if abs(want.share - bar.share) > 0.0005 {
                if want.share < bar.share { bar.bumpAt = time }
                bar.share = want.share
                let filled = max(BarArt.height, bar.full * CGFloat(max(0, min(1, want.share))))
                bar.fill.path = BarArt.path(full: bar.full, filled: filled)
            }
            if want.share < 0.35, !want.holder.isHidden, time - bar.smokeAt > 0.3 {
                bar.smokeAt = time
                smoke(want.centre, height: max(0.4, want.top - 0.5))
            }

            let x = Float(want.centre.x), z = -Float(want.centre.y)
            guard !want.holder.isHidden,
                  let head = project(F3(x, want.top, z)),
                  let side = project(F3(x + 1, want.top, z)) else {
                bar.node.isHidden = true
                continue
            }
            bar.node.isHidden = false
            let perTile = CGFloat(hypot(side.x - head.x, side.y - head.y))
            let since = time - bar.bumpAt
            let bump = since < 0.2 ? 1 + 0.2 * (1 - since / 0.2) : 1
            bar.node.setScale(perTile / tile * CGFloat(bump))
            bar.node.position = parent.convert(sk.convertPoint(fromView: CGPoint(x: CGFloat(head.x), y: CGFloat(head.y))),
                                               from: sk)
        }
        for (key, bar) in propBars where !live.contains(key) {
            bar.node.removeFromParent()
            propBars[key] = nil
        }
    }

    /// Healing-style (Dec 2026: "more particles around the player, similar to
    /// the healing animation"): the power-up's sign - and now and then a glint
    /// of its colours - popping up round the figure, rising, swaying and
    /// fading, on and on while it runs. They ride along with the figure, the
    /// way the pluses of a heal do.
    private func perkParticles(_ rig: ActorRig, perk: Perk, bright: Col, deep: Col) {
        let step = Int(time / 0.09)
        guard step != rig.perkPulse else { return }
        rig.perkPulse = step

        // Smoky bubbles in its colours (Dec 2026: no arrows, chevrons or
        // signs any more), drifting up round the figure and popping into
        // little puffs, with a glint now and then.
        let angle = Double(step) * 2.39996
        let r = 0.38 + 0.08 * Double(step % 3)
        let at = SCNVector3(Float(cos(angle) * r), Float(0.15 + 0.5 * (Double(step) * 0.618).truncatingRemainder(dividingBy: 1)),
                            Float(sin(angle) * r))
        if step % 4 == 3 {
            let glint = sparkle(bright, size: 0.07)
            glint.position = at
            rig.holder.addChildNode(glint)
            animate(glint, life: 0.6) { node, t in
                node.position = SCNVector3(at.x, at.y + Float(0.7 * t), at.z)
                let k = Float(max(0.001, sin(t * .pi)))
                node.scale = SCNVector3(k, k, k)
            }
        } else {
            powerMote(step % 2 == 0 ? bright : deep, at: at, in: rig.holder,
                      size: Float(0.15 + 0.035 * Double(step % 3)),
                      drift: SCNVector3(0, 0.9, 0), life: 0.9)
        }
    }

    /// A power-up particle (Dec 2026: "small and subtle ... somewhat like
    /// minecraft"): a little square mote of its colour with a bright middle,
    /// spiralling up round the figure and fading - the size of a heal's plus.
    private func powerMote(_ colour: Col, at start: SCNVector3, in parent: SCNNode, size: Float,
                           drift: SCNVector3, life: Double, delay: Double = 0) {
        let key = "mote-\(colour.x)-\(colour.y)-\(colour.z)"
        let material: SCNMaterial
        if let made = Stage3D.bubbleMaterials[key] {
            material = made
        } else {
            let tint = UIColor(red: CGFloat(colour.x), green: CGFloat(colour.y), blue: CGFloat(colour.z), alpha: 1)
            material = Stage3D.wispMaterial(key) { _ in
                tint.setFill()
                UIBezierPath(roundedRect: CGRect(x: 30, y: 30, width: 68, height: 68), cornerRadius: 10).fill()
                UIColor(white: 1, alpha: 0.55).setFill()
                UIBezierPath(roundedRect: CGRect(x: 48, y: 48, width: 32, height: 32), cornerRadius: 6).fill()
            }
            Stage3D.bubbleMaterials[key] = material
        }
        let mote = Stage3D.sprite(material, size: size, name: "mote")
        mote.position = start
        parent.addChildNode(mote)
        let spin = Float.random(in: -1...1)
        let phase = Double.random(in: 0..<(2 * .pi))
        let tilt = mote.eulerAngles.x
        animate(mote, delay: delay, life: life) { node, t in
            let e = Float(Stage3D.cubicOut(t))
            // A small spiral as it climbs.
            let swirl = Float(0.08 * t)
            node.position = SCNVector3(start.x + drift.x * e + swirl * Float(cos(t * 9 + phase)),
                                       start.y + drift.y * e,
                                       start.z + drift.z * e + swirl * Float(sin(t * 9 + phase)))
            node.eulerAngles = SCNVector3(tilt, 0, spin * Float(t) * 3)
            let k = Float(t < 0.15 ? Stage3D.backOut(t / 0.15) : (t < 0.7 ? 1 : max(0.001, 1 - (t - 0.7) / 0.3)))
            node.scale = SCNVector3(k, k, k)
        }
    }

    private static var bubbleMaterials: [String: SCNMaterial] = [:]

    /// A smoky bubble (Dec 2026, after the gas): a soft puff of a colour that
    /// swells as it drifts, then pops into three little puffs that fade.
    private func smokeBubble(_ colour: Col, at start: SCNVector3, in parent: SCNNode, size: Float,
                             drift: SCNVector3, life: Double, delay: Double = 0) {
        let key = "\(colour.x)-\(colour.y)-\(colour.z)"
        let material: SCNMaterial
        if let made = Stage3D.bubbleMaterials[key] {
            material = made
        } else {
            let tint = UIColor(red: CGFloat(colour.x), green: CGFloat(colour.y), blue: CGFloat(colour.z), alpha: 1)
            material = Stage3D.wispMaterial("bubble-" + key) { _ in
                tint.withAlphaComponent(0.85).setFill()
                UIBezierPath(ovalIn: CGRect(x: 8, y: 8, width: 112, height: 112)).fill()
                UIColor(white: 1, alpha: 0.35).setFill()
                UIBezierPath(ovalIn: CGRect(x: 30, y: 22, width: 34, height: 24)).fill()
            }
            Stage3D.bubbleMaterials[key] = material
        }
        let holder = SCNNode()
        holder.position = start
        let body = Stage3D.sprite(material, size: size, name: "bubble")
        holder.addChildNode(body)
        var bits: [(node: SCNNode, angle: Float)] = []
        for index in 0..<3 {
            let bit = Stage3D.sprite(material, size: size * 0.38, name: "bit")
            bit.opacity = 0
            holder.addChildNode(bit)
            bits.append((node: bit, angle: Float(index) * 2.1 + 0.5))
        }
        parent.addChildNode(holder)
        let sway = Double.random(in: 0..<(2 * .pi))
        animate(holder, delay: delay, life: life) { node, t in
            let e = Float(Stage3D.cubicOut(t))
            node.position = SCNVector3(start.x + drift.x * e + Float(0.05 * sin(t * 8 + sway)),
                                       start.y + drift.y * e, start.z + drift.z * e)
            // Swells, then pops.
            let grow = Float(t < 0.25 ? Stage3D.backOut(t / 0.25) : 1 + 0.25 * (t - 0.25))
            body.scale = SCNVector3(grow, grow, grow)
            body.opacity = CGFloat(t < 0.7 ? 0.9 : max(0, 0.9 * (1 - (t - 0.7) / 0.08)))
            let apart = t > 0.7 ? (t - 0.7) / 0.3 : 0
            for bit in bits {
                let out = Float(Stage3D.cubicOut(apart)) * size * 0.8
                bit.node.position = SCNVector3(cos(bit.angle) * out, sin(bit.angle) * out * 0.7, 0)
                bit.node.opacity = CGFloat(apart > 0 ? 0.85 * (1 - apart) : 0)
            }
        }
    }

    /// The disco ball's show (Dec 2026: no floor lights - the ball is the star).
    private func discoShow(_ rig: ActorRig, ball: SCNNode, ballY: Float, beat: Int, perk: Perk) {
        // Mirrors catching the light all over the ball.
        if time - rig.perkTick >= 0.05 {
            rig.perkTick = time
            let a = Double.random(in: 0..<(2 * .pi)), up = Double.random(in: -1.2...1.2)
            let flash = sparkle(Bool.random() ? IC4.white : Toon.col(RenderPalette.hue(at: Int.random(in: 0..<12))),
                                size: Float.random(in: 0.06...0.1))
            let r = 0.27
            flash.position = SCNVector3(Float(cos(a) * cos(up) * r), Float(sin(up) * r), Float(sin(a) * cos(up) * r) + 0.05)
            ball.addChildNode(flash)
            animate(flash, life: 0.22) { node, t in
                let k = Float(max(0.001, sin(t * .pi)))
                node.scale = SCNVector3(k, k, k)
            }

            // And a fleck of coloured light thrown off it, drifting out round you.
            let fleck = sparkle(Toon.col(RenderPalette.hue(at: beat * 2 + Int.random(in: 0..<6))), size: 0.07)
            let throwAngle = Double.random(in: 0..<(2 * .pi))
            let from = F3(0, ballY + rig.lift.position.y, 0)
            fleck.position = SCNVector3(from.x, from.y, from.z)
            rig.holder.addChildNode(fleck)
            animate(fleck, life: 0.7) { node, t in
                let out = Float(1.7 * Stage3D.cubicOut(t))
                node.position = SCNVector3(Float(cos(throwAngle)) * out, from.y - Float(0.9 * t), Float(sin(throwAngle)) * out)
                let k = Float(max(0.001, 1 - t))
                node.scale = SCNVector3(k, k, k)
            }
        }

        // A ring of colour pulsing out of the ball on every beat.
        if beat != rig.perkPulse {
            rig.perkPulse = beat
            let halo = SCNNode()
            halo.constraints = [SCNBillboardConstraint()]
            halo.castsShadow = false
            let ring = ToonModels.flatRing(Toon.col(RenderPalette.hue(at: beat * 3)))
            ring.eulerAngles = SCNVector3(Float.pi / 2, 0, 0)
            halo.addChildNode(ring)
            halo.position = SCNVector3(0, ballY, 0)
            rig.lift.addChildNode(halo)
            let big: Float = perk == .ultimate ? 0.85 : 0.7
            animate(halo, life: 0.4) { node, t in
                let k = Float(0.3) + (big - 0.3) * Float(Stage3D.cubicOut(t))
                node.scale = SCNVector3(k, k, k)
                node.opacity = CGFloat(0.9 * (1 - t))
            }
        }
    }

    private enum IC4 {
        static let white = Col(1, 1, 1)
    }

    /// The disco's lights: turning round, wandering in and out, a beam from
    /// each up to the ball, and every colour moving on one on each beat.
    private func shine(_ lights: DiscoLights, ball height: Float) {
        let count = lights.spots.count
        let beatNow = Int(time * Stage3D.discoBeat)
        let recolour = beatNow != lights.lastBeat
        lights.lastBeat = beatNow
        let ball = F3(0, height, 0)
        for index in 0..<count {
            let a = time * 0.9 + Double(index) * 2 * .pi / Double(count)
            let r = 1.25 + 0.45 * sin(time * 1.3 + Double(index) * 1.7)
            let spotAt = F3(Float(cos(a) * r), 0.02, Float(sin(a) * r))
            let spot = lights.spots[index], beam = lights.beams[index]
            spot.position = SCNVector3(spotAt.x, spotAt.y, spotAt.z)

            if recolour {
                let colour = Toon.col(RenderPalette.hue(at: beatNow + index * 2))
                spot.childNodes.forEach { $0.removeFromParentNode() }
                let disc = ToonModels.flatDisc(colour)
                disc.scale = SCNVector3(0.42, 1, 0.42)
                disc.opacity = 0.6
                spot.addChildNode(disc)
                beam.childNodes.forEach { $0.removeFromParentNode() }
                let ray = ToonModels.column(colour)
                ray.opacity = 0.55
                beam.addChildNode(ray)
            }

            // The beam stands on the spot and leans up to the ball.
            let up: F3 = ball - spotAt
            let length = simd_length(up)
            if length > 0.01 {
                beam.position = SCNVector3(spotAt.x, spotAt.y, spotAt.z)
                beam.simdOrientation = simd_quatf(from: F3(0, 1, 0), to: up / length)
                beam.scale = SCNVector3(0.09, length / 1.2, 0.09)
            }
        }
    }

    // MARK: - Effects

    func play(_ events: [WorldEvent]) {
        guard isActive else { return }
        let warm = [Col(1, 0.91, 0.55), IC3.orange, IC3.pink, IC3.yellow]
        for event in events {
            switch event {
            case .blast(let at):
                confettiBomb(at)
                _ = warm
            case .fireworks(let at):
                fireworks(at)
            case .confetti(let at):
                popped(at)
            case .kill(_, _, let at, _, _):
                burst(at, [Col(0.92, 0.93, 0.96), Col(0.78, 0.8, 0.86)], count: 12, speed: 1.2, lift: 0.6, size: 1.3)
            case .supplyDropOpened(let at), .jackpot(let at):
                burst(at, [Toon.col(RenderPalette.treasure), IC3.yellow], count: 14, speed: 1.4, lift: 1, size: 0.9)
            case .wallHit(_, let at):
                burst(at, [Col(0.85, 0.85, 0.8)], count: 3, speed: 0.6, lift: 0.4, size: 0.6, life: 0.35)
            case .perkStarted(let perk, let user):
                if let rig = actors[user], !rig.holder.isHidden { charge(rig, perk: perk) }
            case .turretHit(let id, let at):
                if let rig = turrets[id] {
                    struck(rig.holder, kind: .turret, at: at, colours: [rig.colour, RaidArt.steel])
                }
            case .spiked(let at, _):
                let trap = spikes.first(where: { (Stage3D.spikeCentre($0.key) - at).length < 1.5 })?.value
                if trap?.sticky == true {
                    // A sticky trap catching somebody: a splat of goo.
                    burst(at, [Toon.h("#FF6FB8"), Toon.h("#FF9BD0")], count: 10, speed: 1.1, lift: 0.5, size: 1)
                } else {
                    trap?.biteAt = time
                    burst(at, [Toon.h("#BCC6D2"), Toon.h("#FF5B6E")], count: 8, speed: 1, lift: 0.6, size: 0.7)
                }
            case .machineHit(let id, let at):
                if let node = arcades[id] {
                    struck(node, kind: .arcade(top: arcadeTops[id] ?? 2.4), at: at,
                           colours: [RaidArt.arcadeBlue, RaidArt.arcadePink, RaidArt.arcadeYellow])
                    if time - (ticketSpurt[id] ?? -9) > 0.28 {
                        ticketSpurt[id] = time
                        let p = node.position
                        tickets(from: F3(p.x, (arcadeTops[id] ?? 2.4) * 0.45, p.z), count: 2, wide: false)
                    }
                }
            case .machineDestroyed(let id, let at):
                smash(at, colours: [RaidArt.arcadeBlue, RaidArt.arcadePink, RaidArt.arcadeYellow, RaidArt.dark],
                      height: (arcadeTops[id] ?? 2.4) * 0.5, tickets: 7, gold: false)
                arcadeTops[id] = nil
                ticketSpurt[id] = nil
            case .chestHit(let id, let at):
                if let node = chests[id] {
                    struck(node, kind: .chest, at: at, colours: [RaidArt.chestBody, RaidArt.chestLid, RaidArt.dark])
                }
            case .flagCaptured(let team, let taker):
                if let rig = flags[team] {
                    flags[team] = nil
                    stolen(rig, by: taker)
                }
            case .chestCracked(let at, _):
                // Opened, not broken (Dec 2026): a burst of gold out of the top
                // as the lid flies up - the chest itself stays.
                smash(at, colours: [Toon.col(RenderPalette.treasure), Toon.h("#FFC463")],
                      height: 0.5, tickets: 0, gold: true)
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

        if !darkProps.isEmpty {
            let now = time
            darkProps.removeAll { entry in
                guard now >= entry.until else { return false }
                entry.node.geometry = entry.original
                return true
            }
        }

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

        // Steps may start new effects (a trail left by a flying flag), so the
        // list is taken first and anything added meanwhile kept after it.
        var liveFX: [FX] = []
        let running = fx
        fx = []
        for var f in running {
            f.age += dt
            if f.age < f.delay {
                liveFX.append(f)
                continue
            }
            if f.owned { f.node.isHidden = false }
            let t = min(1, (f.age - f.delay) / f.life)
            f.step(f.node, t)
            if t < 1 {
                liveFX.append(f)
            } else if f.owned {
                f.node.removeFromParentNode()
            }
        }
        fx = liveFX + fx

        var livePops: [Pop] = []
        for var pop in pops {
            pop.age += dt
            switch pop.kind {
            case .grow:
                let t = min(1, pop.age / Stage3D.growTime)
                let k = Float(max(0.001, Stage3D.backOut(t)))
                pop.node.scale = SCNVector3(k, k, k)
                if t < 1 { livePops.append(pop) }
            case .rise:
                // Up out of the ground with a little overshoot and a squash.
                let t = min(1, pop.age / Stage3D.riseTime)
                let y = Float(max(0.001, Stage3D.backOut(t)))
                let side = Float(1 + 0.08 * sin(t * .pi) * (1 - t))
                pop.node.scale = SCNVector3(side, y, side)
                if t < 1 { livePops.append(pop) }
            case .vanish:
                let t = min(1, pop.age / Stage3D.vanishTime)
                let k = Float(max(0.001, 1 - t * t))
                pop.node.scale = SCNVector3(k, k, k)
                if t < 1 { livePops.append(pop) } else { pop.node.removeFromParentNode() }
            case .raise:
                let t = min(1, pop.age / Stage3D.raiseTime)
                let eased = 1 - (1 - t) * (1 - t) * (1 - t)
                pop.node.position.y = Float(0.15 + (1.02 - 0.15) * eased)
                if t < 1 { livePops.append(pop) }
            }
        }
        pops = livePops
    }

    /// Ease out with a small overshoot past 1 before settling.
    private static func backOut(_ t: Double) -> Double {
        let c1 = 1.70158, c3 = c1 + 1
        let u = t - 1
        return 1 + c3 * u * u * u + c1 * u * u
    }
}

