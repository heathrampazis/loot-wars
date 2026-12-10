//
//  ActorRenderer.swift
//  Loot Wars
//
//  Keeps one node per actor in step with the simulation.
//
//  Read the sync method carefully: it only ever READS from the world. A node is a
//  picture of an actor, never the actor itself. The moment health or ammo or a
//  timer lives on an SKNode, the simulation stops being the source of truth.
//
//  Each actor is a small tree: a root at its feet, the figure standing on it, and a
//  team-coloured bar above its head. The bar is what tells eight identical sprites
//  apart until there is per-team art, and it is already wired to health, so it will
//  start emptying the moment damage exists.
//

import SpriteKit
import UIKit

final class ActorRenderer {

    let node = SKNode()

    // Team rings live on the ground, separate from the figures, so walls and trees cover them.
    let groundNode = SKNode()

    /// What the bots wear this match (Dec 2026): every skin, dealt out in a
    /// fresh random order each time, so a lobby is a mix and two bots rarely
    /// match. Only a look - the team is the ring under the feet - so it is
    /// picked here rather than in the simulation, and a bot keeps its skin
    /// for the whole match. You wear yours - see Skin.equipped.
    private let botSkins: [Skin] = Skin.enabled ? Skin.allCases.shuffled() : [.classic]

    private func skin(for actor: Actor, in world: World) -> Skin {
        actor.id == world.localPlayerID
            ? Skin.equipped
            : botSkins[actor.id.raw % botSkins.count]
    }

    // Above the claim tint and wall plan, below grass tufts, trees, crates and walls.
    private static let ringZ: CGFloat = 1.5

    // Measured off the reference art: the overhead bar is exactly one tile wide.
    private static let barWidthInTiles: Double = 1.0
    private static let barHeightInTiles = BarArt.heightInTiles
    private static let barOutlineInTiles = BarArt.outlineInTiles
    private static let barGapInTiles: Double = 0.08

    /// How quickly somebody fades into or out of foam (Nov 2026): most of the
    /// way in about half a second.
    private static let foamFadeRate: Double = 5

    /// Where your own figure is lifted to while you stand in foam: above the
    /// cloud (GasRenderer.foamZ), so you can still see yourself.
    static let aboveFoamZ: CGFloat = 15

    // Seconds an enemy's bar stays up after they were last hit; yours never hides.
    private static let enemyBarLingers: Double = 3
    // Seconds an enemy's bar takes to fade out once it has lingered.
    private static let enemyBarFade: Double = 0.4

    // The name tag over the bar: white on a see-through black pill, the same
    // dark the hotbar slots use, so it reads on grass and sand alike without
    // an outline round the letters.
    private static let nameFontSize: CGFloat = 10
    private static let nameHeight: CGFloat = 16
    private static let namePadding: CGFloat = 6
    private static let nameDot: CGFloat = 7
    private static let nameGap: CGFloat = 3
    // How quickly a tag settles at its new height when a bar comes or goes.
    private static let nameSettleRate: Double = 14

    /// How far you walk per step, in tiles, and how high the figure rises on one.
    ///
    /// The stride is shared with EffectsRenderer, which puts a tuft of disturbed
    /// grass down on the same beat - the foot planting and the grass moving are
    /// the same event seen twice, and two stride constants would drift apart.
    static let walkStride: Double = 1.05

    /// How fast a shot works its way out of the weapon, and how far it moves it.
    ///
    /// Six per second means the kick is over in about 160 milliseconds, which at
    /// four and a half shots a second leaves the gun visibly settling between
    /// rounds rather than sitting permanently shoved back.
    private static let recoilDecay: Double = 6
    private static let recoilKick: Double = 0.10      // tiles, back along the barrel
    private static let recoilLift: Double = 0.17      // radians, muzzle rising

    /// Both dialled back by about a third from the first version. The timing was
    /// right and the amplitude was not: at 0.16 and 17 degrees a held trigger read
    /// as the figure struggling with the weapon rather than firing it, and on a
    /// blaster drawn about a tile long, a kick you can measure is a kick that is
    /// too big. What the eye needs is that SOMETHING moved on every shot, which
    /// three and a half points of travel and ten degrees of lift deliver without
    /// the gun appearing to fight back.
    private static let walkBob: Double = 0.075      // tiles
    private static let walkLean: Double = 0.045     // radians

    /// Standing still: a breath.
    ///
    /// The walk is driven by DISTANCE, which is what makes it honest - stop and it
    /// settles exactly where the foot landed. The cost of that honesty is that a
    /// figure standing still is a figure frozen solid, and eight of them dotted
    /// round a map read as a screenshot with one player in it.
    ///
    /// So the clock takes over when the ground stops: a slow rise and fall with the
    /// chest swelling as it goes up. Three seconds a cycle, which is twenty breaths
    /// a minute - a resting human, near enough - and the two amplitudes together
    /// move the top of the head about three points. That is the size this wants: on
    /// a figure drawn thirty-odd points tall it is unmistakable while you are
    /// looking at somebody and invisible while you are looking at the fight. Bigger
    /// was tried at every stage of this project's animation work and the answer
    /// comes back the same: an idle you can measure is an idle that distracts.
    private static let breathRate: Double = 3.0     // seconds per breath
    private static let breathLift: Double = 0.035   // tiles
    private static let breathSwell: Double = 0.028  // share of height

    /// How fast a figure changes its mind about standing still, per second.
    ///
    /// Blended rather than switched, or the breath would snap on the instant a
    /// thumb left the stick and off again the instant it came back - which is a
    /// twitch, and the one thing an idle must never be. A fifth of a second either
    /// way is quick enough to feel immediate and slow enough to be a settle.
    private static let stillnessRate: Double = 5

    private final class ActorNodes {
        let root = SKNode()

        /// The whole figure - body, helmet, head pieces, blaster - drawn as ONE
        /// picture while it is see-through (Dec 2026), so it fades as a single
        /// shape. Faded part by part, every layer showed through the one in
        /// front of it: the helmet's back through its front, the head piece
        /// through the head. Heath: "when using an invisbility item, the head
        /// piece, helmet etc look a bit funky when everthing goes see through".
        /// Only switched on while the figure is faded - see `ghosted` - since
        /// drawing off screen every frame costs something.
        let group = SKEffectNode()

        /// Carries the walk. Written every frame, which is exactly why it is its
        /// own node: the bob would otherwise have to share yScale and zRotation
        /// with the flinch and the heal, and a value rewritten sixty times a second
        /// cannot also be animated by an action - the action simply loses.
        let body = SKNode()

        /// The flinch and the heal act HERE, for the same reason: the sprite's own
        /// xScale is the mirror, rewritten every frame from which way the actor
        /// faces, so a scale action on the sprite is overwritten before it is seen.
        let figure = SKNode()

        let sprite: SKSpriteNode

        let healthFill: SKShapeNode
        let blaster: SKSpriteNode

        // The team ring under the feet; lives in groundNode and follows the root each frame.
        let ring = SKNode()
        let goalLabel: SKLabelNode?
        var lastHealthFraction: Double = -1
        var lastHealthBand = -1
        /// So the figure can be re-dressed the moment its helmet changes.
        var lastHelmet: HelmetTier?
        var lastBlaster: BlasterTier?
        /// Used to notice a change either way: down is a hit, up is a heal. The
        /// renderer works both out for itself rather than being told - see
        /// WorldEvent for where that line is drawn.
        var lastHealth: Int = Int.max

        /// Alive last frame, or nil before the first. A change either way is an
        /// elimination or a respawn, and each gets its own moment.
        var wasAlive: Bool?

        /// The drawn figure's moving parts, or nil when the PNGs are in use -
        /// see PlayerArt.enabled.
        var parts: PlayerFigure?

        /// Where the walk cycle has got to, advanced by DISTANCE rather than by
        /// time, so a figure that is being shoved along a wall does not moonwalk
        /// and a stationary one does not jog on the spot.
        var walkPhase: Double = 0
        var lastPosition: Vec2?

        /// Where the breathing has got to, and how much of it is showing.
        ///
        /// The phase runs on the CLOCK whether or not it is being used, so a figure
        /// that stops walking joins a breath already in progress rather than
        /// starting one from the bottom - which is the difference between somebody
        /// standing still and somebody being switched on.
        var breathPhase: Double = 0
        var stillness: Double = 0

        /// The muzzle flash, hung at the end of the barrel.
        let muzzle = SKSpriteNode(texture: GlowArt.pool)

        /// How much of a shot is still working through the weapon, 1 down to 0.
        ///
        /// A NUMBER that decays rather than an SKAction, because the weapon's
        /// position and rotation are rewritten every frame by hold() - an action
        /// animating either would be overwritten before it drew once. This gets
        /// folded into hold's own arithmetic instead, which is the only way the two
        /// can both have an opinion about where the gun is.
        var recoil: Double = 0

        /// Used to notice a shot: the cooldown is set to its full value the moment
        /// one goes off, so a cooldown that has gone UP is a trigger that was just
        /// pulled. Nothing has to be announced.
        var lastShotCooldown: Double = 0

        // The whole overhead bar, track and fill, so it can be shown and hidden as one.
        let bar: SKNode

        /// The name over the bar, redrawn only when the name itself changes.
        let nameTag = SKNode()
        var lastName: String?
        /// Where the tag sits over a showing bar, and where it drops to without one.
        /// Fading into or out of foam - see sync.
        var foamFade = false
        var nameHighY: CGFloat = 0
        var nameLowY: CGFloat = 0

        init(sprite: SKSpriteNode,
             healthFill: SKShapeNode,
             bar: SKNode,
             blaster: SKSpriteNode,
             goalLabel: SKLabelNode?) {
            self.sprite = sprite
            self.healthFill = healthFill
            self.bar = bar
            self.blaster = blaster
            self.goalLabel = goalLabel
        }
    }

    private var nodesByActor: [ActorID: ActorNodes] = [:]
    private var textureCache: [HelmetTier: SKTexture] = [:]
    private var blasterCache: [BlasterTier: SKTexture] = [:]

    /// What the ground is under each foot, for the footsteps. Set by the match;
    /// left nil in the How to Play pictures, which walk in silence.
    var biomes: BiomeMap?

    /// One step, in the sound of whatever it landed on. Grass covers the plains
    /// and the forest; the desert borrows the snow, which is the nearest thing
    /// to sand.
    private func footfall(of actor: Actor, mine: Bool, heardFrom ears: Vec2) {
        guard let biomes else { return }
        let sound: Sound
        switch biomes.biome(at: actor.feet) {
        case .plains, .forest: sound = .stepGrass
        case .snow, .desert:   sound = .stepSnow
        }
        // Somebody else's steps louder than your own. Yours are there to make
        // the walk feel solid and can stay in the background; theirs are a
        // warning, and a warning you cannot hear is no use.
        SoundPlayer.shared.play(sound, at: actor.feet, heardFrom: ears,
                                loudness: mine ? 1 : ActorRenderer.otherStepsLoudness)
    }

    /// How much louder another player's footsteps are than your own.
    static let otherStepsLoudness: Float = 2.5

    func sync(with world: World, dt: TimeInterval, heardFrom ears: Vec2? = nil) {
        for (id, actor) in world.actors {
            let nodes = nodesByActor[id] ?? makeNodes(for: actor, skin: skin(for: actor, in: world))

            // Where it was drawn last frame, before this one moves it. An
            // eliminated actor is taken straight home by the world, so this is
            // the only record of where it actually went down.
            let wasAt = nodes.root.position

            // The art is a standing figure, so it stands ON the hitbox rather than
            // being centred in it: the sprite's feet sit at the bottom of the box.
            nodes.root.position = GridGeometry.point(for: actor.feet)

            // Mirror rather than swap art: one image serves both directions. Applied
            // to the sprite alone so the bar above never flips with it.
            nodes.sprite.xScale = actor.facesLeft ? -1 : 1

            // The eyes follow the aim, in the figure's own space: forward is +x
            // whichever way it faces, because the mirror flips the parts too.
            nodes.parts?.look(towards: CGVector(dx: actor.aim.x * (actor.facesLeft ? -1 : 1),
                                                dy: actor.aim.y),
                              dt: dt)

            // Actors lower down the screen draw in front of those behind them.
            nodes.root.zPosition = 10 + (Double(world.map.height) - actor.position.y) * 0.001

            // The dead are simply not drawn. Nothing is removed, because the actor
            // itself still exists and is counting down to respawn.
            nodes.root.isHidden = !actor.isAlive

            if let was = nodes.wasAlive, was != actor.isAlive {
                if actor.isAlive {
                    respawned(nodes, team: actor.team)
                    // Back at full health is not a heal; without this the heal
                    // animation would fire on the same frame and fight the drop.
                    nodes.lastHealth = actor.health
                } else {
                    eliminated(nodes, at: wasAt, team: actor.team)
                }
            }
            nodes.wasAlive = actor.isAlive

            // Spawn protection reads as a ghost, so it is obvious why shots are
            // passing straight through someone.
            // Invisibility (Nov 2026): an enemy running it is not drawn at all -
            // see EffectsRenderer for the glint it gives off - except for the
            // moment after a hit, when its outline shows faintly. Your own is
            // drawn as a ghost, so you know it is working.
            let yours = id == world.localPlayerID
            let wanted: CGFloat
            if actor.inFoam {
                // In foam (Nov 2026): an enemy sinks out of sight into it,
                // under the cloud, which is drawn over everybody (GasRenderer).
                // You are lifted above the cloud as a ghost, so you never lose
                // yourself in your own smoke.
                wanted = yours ? 0.55 : 0
                if yours { nodes.root.zPosition = ActorRenderer.aboveFoamZ }
            } else if actor.perk == .invisibility, !yours {
                wanted = actor.isHidden ? 0 : 0.45
            } else if actor.perk == .invisibility {
                wanted = 0.4
            } else {
                wanted = actor.invulnerability > 0 ? 0.55 : 1.0
            }

            // Into and out of foam is a fade, not a cut (Nov 2026): Heath, "the
            // enemies shouldnt instantly disappear... like disappear into it".
            // Everything else stays immediate, as it always was.
            let fading = actor.inFoam || nodes.foamFade
            nodes.foamFade = actor.inFoam || (fading && abs(nodes.root.alpha - wanted) > 0.02)
            if fading, !nodes.root.isHidden {
                let ease = CGFloat(1 - exp(-dt * ActorRenderer.foamFadeRate))
                nodes.root.alpha += (wanted - nodes.root.alpha) * ease
            } else {
                nodes.root.alpha = wanted
            }

            // Faded: flattened into one picture first, so it fades as a whole -
            // see ActorNodes.group.
            let ghosted = nodes.root.alpha < 0.995 && nodes.root.alpha > 0.005
            if nodes.group.shouldEnableEffects != ghosted {
                nodes.group.shouldEnableEffects = ghosted
            }

            nodes.ring.position = nodes.root.position
            nodes.ring.isHidden = nodes.root.isHidden
            nodes.ring.alpha = nodes.root.alpha

            // Enemy bars pop up when hit and fade once they have gone a while untouched.
            let showBar = id == world.localPlayerID
                || actor.secondsSinceHit < ActorRenderer.enemyBarLingers
            if showBar {
                nodes.bar.alpha = 1
            } else if nodes.bar.alpha > 0 {
                nodes.bar.alpha = max(0, nodes.bar.alpha - CGFloat(dt / ActorRenderer.enemyBarFade))
            }

            // Names always show, so you can tell who is who before anyone is hit.
            // Over the bar while it shows, then down into its place once it has
            // faded, so the name never floats over a gap.
            let nameY = nodes.nameLowY + (nodes.nameHighY - nodes.nameLowY) * nodes.bar.alpha
            let settle = CGFloat(1 - exp(-dt * ActorRenderer.nameSettleRate))
            nodes.nameTag.position.y += (nameY - nodes.nameTag.position.y) * settle

            if nodes.lastName != actor.name {
                nodes.lastName = actor.name
                ActorRenderer.dress(nodes.nameTag, with: actor.name, team: actor.team,
                                    mine: id == world.localPlayerID)
            }

            // The walk. Distance covered since the last frame turns the cycle, so
            // the bob is tied to the ground rather than to the clock: stop and it
            // settles, get pushed and it still reads as being moved rather than as
            // walking. Only the vertical half of the cycle is used - abs of the
            // sine - so the figure rises on every step instead of every other one.
            let moved = nodes.lastPosition.map { (actor.position - $0).length } ?? 0
            nodes.lastPosition = actor.position

            // A teleport is not a walk - see EffectsRenderer, which draws the same
            // conclusion for the grass. At full speed a frame covers about six
            // hundredths of a tile, so anything past a stride is a respawn.
            if moved < ActorRenderer.walkStride {
                let before = nodes.walkPhase
                nodes.walkPhase += moved * .pi / ActorRenderer.walkStride

                // A foot lands each time the hop touches the ground, which is
                // every half turn of the cycle. The sound goes on that beat, so
                // what you hear and what you see are the same step.
                if (nodes.walkPhase / .pi).rounded(.down) > (before / .pi).rounded(.down),
                   let ears {
                    footfall(of: actor, mine: id == world.localPlayerID, heardFrom: ears)
                }
            }

            let hop = abs(sin(nodes.walkPhase))

            // Walking, or standing still? Not a question with two answers: the two
            // are CROSS-FADED, so somebody stopping settles out of the walk and
            // into the breath over about a fifth of a second rather than switching
            // between them on the frame their thumb lifts.
            //
            // "Moving" is measured the way the walk is - ground actually covered -
            // so somebody held against a wall by a stick pushed into it counts as
            // standing still, which is what it looks like.
            let target: Double = moved > 0.0004 ? 0 : 1
            nodes.stillness += (target - nodes.stillness)
                * min(1, dt * ActorRenderer.stillnessRate)

            // Always turning, used or not - see ActorNodes.breathPhase.
            nodes.breathPhase += dt * 2 * .pi / ActorRenderer.breathRate

            let breath = sin(nodes.breathPhase)
            let still = nodes.stillness

            nodes.body.position.y = GridGeometry.length(
                ofTiles: hop * ActorRenderer.walkBob * (1 - still)
                    + (breath + 1) / 2 * ActorRenderer.breathLift * still)


            // And a lean, which is what stops the hop reading as a hiccup. It
            // leans INTO the direction of travel, so it flips with the figure. It
            // fades out with the walk: a figure standing still has nothing to lean
            // into.
            nodes.body.zRotation = sin(nodes.walkPhase * 0.5)
                * ActorRenderer.walkLean
                * (actor.facesLeft ? 1 : -1)
                * (1 - still)

            // The chest. On the BODY rather than the figure, which is the same rule
            // the bob follows: the figure's scale belongs to the flinch and the
            // heal, and a value rewritten every frame cannot also be animated by an
            // action - the action simply loses. Taller and slightly narrower
            // together, so it reads as a breath rather than as growth.
            let swell = breath * ActorRenderer.breathSwell * still
            nodes.body.yScale = 1 + swell
            nodes.body.xScale = 1 - swell * 0.6

            // A drop in health is the hit, a rise is a heal. No event system needed
            // for something the renderer can simply notice.
            if actor.isAlive, nodes.lastHealth != Int.max {
                if actor.health < nodes.lastHealth { hurt(nodes) }
                if actor.health > nodes.lastHealth {
                    healed(nodes, share: Double(actor.health - nodes.lastHealth)
                                       / Double(max(1, actor.maxHealth)))
                }
            }
            nodes.lastHealth = actor.health

            nodes.goalLabel?.text = actor.ai?.goal.debugName

            // Re-dress when the helmet changes. Picking one up has to be visible
            // instantly - it is the main way anybody can tell how dangerous the
            // actor coming at them is.
            var upgraded: ItemType?
            if nodes.lastHelmet != actor.helmet {
                // A better one going on, mid-life: worth a moment (Nov 2026).
                if let old = nodes.lastHelmet, actor.helmet > old, actor.isAlive, nodes.wasAlive == true {
                    upgraded = .helmet(actor.helmet)
                }
                nodes.lastHelmet = actor.helmet
                if let parts = nodes.parts {
                    parts.setHelmet(actor.helmet)
                } else {
                    nodes.sprite.texture = texture(for: actor.helmet)
                }
            }

            if nodes.lastBlaster != actor.blaster {
                if let old = nodes.lastBlaster, actor.blaster > old, actor.isAlive, nodes.wasAlive == true {
                    upgraded = .blaster(actor.blaster)
                }
                nodes.lastBlaster = actor.blaster
                nodes.blaster.texture = blasterTexture(for: actor.blaster)
            }

            // After the re-dress, so the moment animates the NEW piece.
            if let upgraded { geared(nodes, item: upgraded) }

            // A cooldown that jumped up is a shot just fired.
            // The sound goes with it, off the trigger rather than the bullet: a
            // point-blank shot never shows up as a bullet at all.
            if actor.shootCooldown > nodes.lastShotCooldown {
                nodes.recoil = 1
                if let ears {
                    SoundPlayer.shared.play(.pop, at: actor.position, heardFrom: ears)
                }
            }
            nodes.lastShotCooldown = actor.shootCooldown

            // Decays towards nothing at a fixed rate per second rather than per
            // frame, so the kick is the same length on any device.
            nodes.recoil = max(0, nodes.recoil - dt * ActorRenderer.recoilDecay)

            hold(nodes.blaster,
                 muzzle: nodes.muzzle,
                 aiming: actor.aim,
                 facingLeft: actor.facesLeft,
                 recoil: nodes.recoil)

            // The weapon goes where the figure goes (Nov 2026). The figure is
            // moved and squashed by actions - the victory dance above all, but
            // the respawn drop, the charge and the flinch too - and the blaster,
            // a sibling of it on the body, used to stay behind in mid-air.
            // Heath: "the blaster shouldnt be stationary, it should move around
            // with the player".
            let figure = nodes.figure
            if figure.position != .zero || figure.xScale != 1 || figure.yScale != 1 {
                for part in [nodes.blaster, nodes.muzzle] as [SKNode] {
                    part.position = CGPoint(x: part.position.x * figure.xScale + figure.position.x,
                                            y: part.position.y * figure.yScale + figure.position.y)
                }
            }

            setHealth(Double(actor.health) / Double(actor.maxHealth), on: nodes)
        }

        for (id, nodes) in Array(nodesByActor) where world.actors[id] == nil {
            nodes.root.removeFromParent()
            nodes.ring.removeFromParent()
            nodesByActor[id] = nil
        }
    }

    // MARK: - Name tags

    /// The tag's typeface, kept as a UIFont too so the words can be centred on
    /// their capitals rather than on the font's whole box - which leaves room
    /// for descenders under every name and makes it sit high in its pill.
    private static let nameFont = GameFont.rounded
        ? GameFont.of(size: nameFontSize, weight: .heavy)
        : UIFont(name: "AvenirNext-Bold", size: nameFontSize)
            ?? UIFont.boldSystemFont(ofSize: nameFontSize)

    /// Fills a name tag: a team-coloured dot and the name in white, on a dark
    /// pill sized to fit. The dot is the same one the leaderboard uses, so a
    /// name over a head and a row on the board read as the same person.
    static func dress(_ tag: SKNode, with name: String, team: TeamID, mine: Bool) {
        tag.removeAllChildren()
        guard !name.isEmpty else { return }

        let label = GameLabel(fontNamed: "AvenirNext-Bold")
        label.fontSize = nameFontSize
        label.fontColor = SKColor(white: 1, alpha: mine ? 1 : 0.92)
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .baseline
        label.text = name
        label.zPosition = 1

        let dot = nameDot
        let gap: CGFloat = 4
        let textWidth = ceil(label.frame.width)
        let width = (namePadding + dot + gap + textWidth + namePadding + 0.5).rounded()
        let left = -width / 2

        let pill = SKShapeNode(rect: CGRect(x: left, y: -nameHeight / 2,
                                            width: width, height: nameHeight),
                               cornerRadius: nameHeight / 2)
        pill.fillColor = SKColor(white: 0, alpha: mine ? 0.6 : 0.5)
        pill.strokeColor = .clear
        tag.addChild(pill)

        let swatch = SKShapeNode(circleOfRadius: dot / 2)
        swatch.fillColor = RenderPalette.vibrantColour(for: team)
        swatch.strokeColor = .black
        swatch.lineWidth = 1
        swatch.position = CGPoint(x: left + namePadding + dot / 2, y: 0)
        swatch.zPosition = 1
        tag.addChild(swatch)

        // Baseline half a cap height below the middle, so the capitals sit dead
        // centre whatever the name is.
        label.position = CGPoint(x: left + namePadding + dot + gap,
                                 y: -(nameFont.capHeight / 2).rounded())
        tag.addChild(label)
    }

    // MARK: - Building

    private func makeNodes(for actor: Actor, skin: Skin = .classic) -> ActorNodes {
        // The sprite is drawn at exactly the hitbox's dimensions, so "the hitbox
        // covers the sprite" is true by construction rather than by two numbers
        // happening to agree.
        let size = CGSize(width: GridGeometry.length(ofTiles: GameConfig.Player.halfWidth * 2),
                          height: GridGeometry.length(ofTiles: GameConfig.Player.halfDepth * 2))

        let sprite = SKSpriteNode(texture: texture(for: actor.helmet), size: size)
        sprite.anchorPoint = CGPoint(x: 0.5, y: 0)   // stands on its root

        let track = SKShapeNode(path: ActorRenderer.barPath(
            outerWidth: GridGeometry.length(ofTiles: ActorRenderer.barWidthInTiles)))
        track.fillColor = RenderPalette.hudTrack
        track.strokeColor = .black
        track.lineWidth = GridGeometry.length(ofTiles: ActorRenderer.barOutlineInTiles)

        let fill = SKShapeNode()
        fill.fillColor = RenderPalette.healthColour(at: 1)
        fill.strokeColor = .black
        fill.lineWidth = track.lineWidth
        fill.zPosition = 1

        let bar = SKNode()
        bar.position = CGPoint(x: 0, y: GridGeometry.length(ofTiles:
            GameConfig.Player.halfDepth * 2
                + ActorRenderer.barGapInTiles
                + ActorRenderer.barHeightInTiles / 2))
        bar.addChild(track)
        bar.addChild(fill)

        // A bot's current goal, drawn above its head. Eight actors all doing
        // something is genuinely hard to read otherwise.
        var goalLabel: SKLabelNode?
        if GameConfig.AI.showDebugLabels, actor.ai != nil {
            let label = GameLabel(fontNamed: "AvenirNext-Bold")
            label.fontSize = 10
            label.fontColor = .white
            label.alpha = 0.8
            label.verticalAlignmentMode = .bottom
            label.position = CGPoint(x: 0, y: bar.position.y
                                     + GridGeometry.length(ofTiles: ActorRenderer.barHeightInTiles)
                                     + ActorRenderer.nameGap + ActorRenderer.nameHeight)
            goalLabel = label
        }

        // Still a sibling of the figure rather than a child: both mirror the same
        // way, but the weapon sits at its own offset from the body and would be
        // dragged around by the figure's own anchor if it were parented to it.
        let side = GridGeometry.length(ofTiles: GameConfig.Blaster.spriteSize)
        let blaster = SKSpriteNode(texture: blasterTexture(for: actor.blaster),
                                   size: CGSize(width: side, height: side))
        // Anchored on the grip, so rotating swings the barrel round the hand.
        blaster.anchorPoint = CGPoint(x: 0.30, y: 0.32)
        blaster.zPosition = 1

        let nodes = ActorNodes(sprite: sprite,
                               healthFill: fill,
                               bar: bar,
                               blaster: blaster,
                               goalLabel: goalLabel)

        if PlayerArt.enabled {
            nodes.parts = PlayerFigure(on: sprite, skin: skin)
        }

        // root -> body -> figure -> sprite, and each layer owns exactly one kind
        // of movement: the root is where the actor IS, the body is the walk, the
        // figure is whatever just happened to it, and the sprite is which way it is
        // facing. Collapsing any two of those means one overwriting the other.
        // Warm rather than white: a white flash on a pale green map is the same
        // mistake the hit blink made, and read as a highlight rather than as fire.
        nodes.muzzle.size = CGSize(
            width: GridGeometry.length(ofTiles: 0.55),
            height: GridGeometry.length(ofTiles: 0.55)
        )
        nodes.muzzle.color = SKColor(red: 1, green: 0.82, blue: 0.32, alpha: 1)
        nodes.muzzle.colorBlendFactor = 1
        nodes.muzzle.alpha = 0
        nodes.muzzle.zPosition = 2

        nodes.ring.addChild(TeamRing.make(
            team: actor.team, width: GridGeometry.length(ofTiles: TeamRing.widthInTiles)))
        nodes.ring.zPosition = ActorRenderer.ringZ
        groundNode.addChild(nodes.ring)

        nodes.figure.addChild(sprite)
        nodes.body.addChild(nodes.figure)
        nodes.body.addChild(blaster)
        nodes.body.addChild(nodes.muzzle)
        nodes.group.shouldEnableEffects = false
        nodes.group.shouldRasterize = false
        nodes.group.addChild(nodes.body)
        nodes.root.addChild(nodes.group)
        nodes.root.addChild(bar)
        if let goalLabel { nodes.root.addChild(goalLabel) }

        let barHalf = GridGeometry.length(ofTiles: ActorRenderer.barHeightInTiles / 2)
        nodes.nameHighY = bar.position.y + barHalf + ActorRenderer.nameGap + ActorRenderer.nameHeight / 2
        nodes.nameLowY = bar.position.y - barHalf + ActorRenderer.nameHeight / 2
        // Starts over the bar, which starts showing; it follows the bar down from there.
        nodes.nameTag.position = CGPoint(x: 0, y: nodes.nameHighY)
        nodes.nameTag.zPosition = 2
        nodes.root.addChild(nodes.nameTag)

        // Everybody breathes at the same rate and nobody breathes together. Eight
        // figures rising and falling in step is a chorus line, and it is the single
        // most obvious way an idle animation gives itself away - so each one starts
        // somewhere else in the cycle, picked off its own id rather than at random
        // so a replay of the same match looks the same both times.
        nodes.breathPhase = Double(actor.id.raw % 11) * 0.57

        node.addChild(nodes.root)
        nodesByActor[actor.id] = nodes
        return nodes
    }

    /// Puts the weapon in the actor's hand, tilted towards where it is aiming.
    ///
    /// The tilt is measured from whichever horizontal the figure is facing and
    /// clamped, rather than following the aim all the way round. That clamp is the
    /// whole trick. A weapon free to swing the full circle has to mirror itself as
    /// it passes vertical, and that flip fires independently of the figure - one
    /// frame the character faces right holding a gun that points up-left. Held
    /// inside 45° of horizontal it never gets near vertical, so the only flip left
    /// is the character turning round, and the weapon turns with it.
    ///
    /// Which way the figure faces comes from Actor.facesLeft, which already
    /// resolves it: walking sets it, aiming overrides it. So the weapon follows
    /// your feet until you pull the trigger and then follows your aim.
    private func hold(_ blaster: SKSpriteNode,
                      muzzle: SKSpriteNode,
                      aiming direction: Vec2,
                      facingLeft: Bool,
                      recoil: Double) {
        // Shoved back along its own barrel, not down the screen: a weapon pointed
        // up and to the left should kick down and to the right, and the only line
        // that is true on is the one it is aiming along.
        let kicked = GameConfig.Blaster.holdDistance
            - recoil * ActorRenderer.recoilKick

        let reach = GridGeometry.length(ofTiles: kicked)

        // The grip stays put on the body; the weapon pivots around it, the way a
        // hand does.
        blaster.position = CGPoint(
            x: facingLeft ? -reach : reach,
            y: GridGeometry.length(ofTiles: GameConfig.Blaster.holdHeight)
        )

        // Mirroring makes the art point left, and a mirrored node's rotation reads
        // backwards - so measuring the tilt from the facing horizontal happens to
        // give the right value for both.
        let facing: CGFloat = facingLeft ? .pi : 0
        var tilt = CGFloat(direction.angle) - facing
        while tilt > .pi { tilt -= 2 * .pi }
        while tilt < -.pi { tilt += 2 * .pi }

        let limit = CGFloat(GameConfig.Blaster.maxTilt)

        // And flicked up, which is the half of a recoil the eye actually reads -
        // a barrel that rises and settles says "fired" from across the map, where
        // a couple of points of travel says nothing at that size.
        let flick = CGFloat(recoil * ActorRenderer.recoilLift)
        blaster.zRotation = max(-limit, min(limit, tilt)) + flick
        blaster.xScale = facingLeft ? -1 : 1

        // The flash rides at the end of the barrel, worked out from the angle the
        // weapon is actually DRAWN at - the clamped tilt - rather than from the
        // node's own rotation. A mirrored node's rotation reads backwards, and
        // undoing that here would be the second place in this file that has to
        // know the trick. Facing simply negates both components, because pointing
        // left is the same angle plus pi.
        let drawn = Double(max(-limit, min(limit, tilt)))
        let sign: Double = facingLeft ? -1 : 1
        let barrel = GameConfig.Blaster.holdDistance + 0.45

        muzzle.position = CGPoint(
            x: GridGeometry.length(ofTiles: sign * cos(drawn) * barrel),
            y: GridGeometry.length(
                ofTiles: GameConfig.Blaster.holdHeight + sign * sin(drawn) * barrel
            )
        )

        // Driven by the same number as the kick, so the flash cannot outlive the
        // shot that made it.
        muzzle.alpha = CGFloat(recoil * 0.75)
        muzzle.setScale(CGFloat(0.62 + recoil * 0.38))
    }

    // MARK: - Going down and coming back

    /// Knocked out. A copy of the figure where it stood flashes white, stretches
    /// up and pops away, in a puff of smoke and a burst of its team's colour.
    /// The real figure is already hidden; this is drawn over the spot instead.
    private func eliminated(_ nodes: ActorNodes, at point: CGPoint, team: TeamID) {
        let z = nodes.root.zPosition + 0.0005
        let colour = RenderPalette.vibrantColour(for: team)
        let tile = GridGeometry.length(ofTiles: 1)
        let chest = CGPoint(x: point.x, y: point.y + tile * 0.8)

        // The figure itself.
        // A copy of the whole figure, helmet and eyes and all.
        let ghost = (nodes.sprite.copy() as? SKSpriteNode)
            ?? SKSpriteNode(texture: nodes.sprite.texture, size: nodes.sprite.size)
        ghost.removeAllActions()
        ghost.enumerateChildNodes(withName: ".//*") { child, _ in child.removeAllActions() }
        ghost.anchorPoint = nodes.sprite.anchorPoint
        ghost.xScale = nodes.sprite.xScale
        ghost.position = point
        ghost.zPosition = z
        ghost.color = .white
        ghost.colorBlendFactor = 0
        node.addChild(ghost)

        let lean: CGFloat = nodes.sprite.xScale < 0 ? 0.5 : -0.5
        let flip = nodes.sprite.xScale
        ghost.run(.sequence([
            .group([.colorize(withColorBlendFactor: 0.85, duration: 0.05),
                    .scaleX(to: 1.18 * flip, y: 0.84, duration: 0.06)]),
            .group([.scaleX(to: 0.7 * flip, y: 1.25, duration: 0.08),
                    .moveBy(x: 0, y: tile * 0.15, duration: 0.08)]),
            .group([.scale(to: 0, duration: 0.16),
                    .rotate(byAngle: lean, duration: 0.16),
                    .fadeOut(withDuration: 0.16)]),
            .removeFromParent()
        ]))

        // A puff of smoke where it stood.
        for index in 0..<6 {
            let angle = CGFloat(index) / 6 * .pi * 2 + CGFloat.random(in: -0.3...0.3)
            let reach = tile * CGFloat.random(in: 0.45...0.75)
            let puff = SKSpriteNode(texture: GlowArt.pool)
            puff.size = CGSize(width: tile * 0.7, height: tile * 0.7)
            puff.color = SKColor(white: 0.92, alpha: 1)
            puff.colorBlendFactor = 1
            puff.position = chest
            puff.zPosition = z + 0.0001
            puff.alpha = 0.9
            puff.setScale(0.35)
            node.addChild(puff)

            let out = SKAction.moveBy(x: cos(angle) * reach, y: sin(angle) * reach * 0.8,
                                      duration: 0.42)
            out.timingMode = .easeOut
            puff.run(.sequence([
                .wait(forDuration: 0.1),
                .group([out, .scale(to: 1, duration: 0.42),
                        .sequence([.wait(forDuration: 0.12), .fadeOut(withDuration: 0.3)])]),
                .removeFromParent()
            ]))
        }

        // And bits of team colour thrown out and falling.
        for _ in 0..<10 {
            let angle = CGFloat.random(in: 0.15...(.pi - 0.15))
            let speed = tile * CGFloat.random(in: 0.9...1.6)
            let bit = SKSpriteNode(color: colour,
                                   size: CGSize(width: tile * 0.14, height: tile * 0.14))
            bit.position = chest
            bit.zPosition = z + 0.0002
            bit.zRotation = CGFloat.random(in: 0...(.pi))
            node.addChild(bit)

            let rise = SKAction.moveBy(x: cos(angle) * speed * 0.5, y: sin(angle) * speed * 0.5,
                                       duration: 0.22)
            rise.timingMode = .easeOut
            let fall = SKAction.moveBy(x: cos(angle) * speed * 0.3, y: -tile * 0.9, duration: 0.4)
            fall.timingMode = .easeIn
            bit.run(.sequence([
                .wait(forDuration: 0.1),
                .group([.sequence([rise, fall]),
                        .rotate(byAngle: CGFloat.random(in: -6...6), duration: 0.62),
                        .sequence([.wait(forDuration: 0.35), .fadeOut(withDuration: 0.27)])]),
                .removeFromParent()
            ]))
        }

        groundRing(at: point, colour: colour, z: nodes.ring.zPosition, grow: 2.0)
    }

    /// Back in. The figure drops in from just above and lands with a squash,
    /// on a ring of its team's colour spreading across the ground.
    private func respawned(_ nodes: ActorNodes, team: TeamID) {
        let tile = GridGeometry.length(ofTiles: 1)

        nodes.figure.removeAllActions()
        nodes.figure.position = CGPoint(x: 0, y: tile * 0.9)
        nodes.figure.setScale(0.55)

        let drop = SKAction.group([.moveTo(y: 0, duration: 0.16),
                                   .scale(to: 1, duration: 0.16)])
        drop.timingMode = .easeIn
        nodes.figure.run(.sequence([
            drop,
            .scaleX(to: 1.2, y: 0.8, duration: 0.06),
            .scaleX(to: 0.95, y: 1.06, duration: 0.08),
            .scale(to: 1, duration: 0.08)
        ]))

        let colour = RenderPalette.vibrantColour(for: team)
        let feet = nodes.root.position
        groundRing(at: feet, colour: colour, z: nodes.ring.zPosition, grow: 2.4, after: 0.16)

        // A soft glow of the same colour where it landed.
        let glow = SKSpriteNode(texture: GlowArt.pool)
        glow.size = CGSize(width: tile * 2.2, height: tile * 1.1)
        glow.color = colour
        glow.colorBlendFactor = 1
        glow.position = feet
        glow.zPosition = nodes.ring.zPosition - 0.0001
        glow.alpha = 0
        groundNode.addChild(glow)
        glow.run(.sequence([
            .wait(forDuration: 0.14),
            .fadeAlpha(to: 0.8, duration: 0.05),
            .fadeOut(withDuration: 0.45),
            .removeFromParent()
        ]))
    }

    /// A ring spreading out across the ground and fading.
    private func groundRing(at point: CGPoint, colour: SKColor, z: CGFloat,
                            grow: CGFloat, after delay: TimeInterval = 0) {
        let tile = GridGeometry.length(ofTiles: 1)
        let ring = SKShapeNode(ellipseOf: CGSize(width: tile * 0.9, height: tile * 0.45))
        ring.strokeColor = colour
        ring.fillColor = .clear
        ring.lineWidth = 3
        ring.position = point
        ring.zPosition = z + 0.0001
        ring.setScale(0.3)
        ring.alpha = 0
        groundNode.addChild(ring)

        let spread = SKAction.scale(to: grow, duration: 0.35)
        spread.timingMode = .easeOut
        ring.run(.sequence([
            .wait(forDuration: delay),
            .fadeIn(withDuration: 0.01),
            .group([spread, .sequence([.wait(forDuration: 0.1), .fadeOut(withDuration: 0.25)])]),
            .removeFromParent()
        ]))
    }

    /// Took a hit: a flinch, and a moment of shadow.
    ///
    /// Two colours have been tried on the figure itself and both were wrong for the
    /// same reason. White read as a highlight - it is the brightest thing on a pale
    /// green map, so it looked like light catching a helmet. Red read as a claim
    /// about the character rather than about the moment: recolouring somebody says
    /// poisoned, or burning, or on the other team, where a hit happens at a point
    /// on them and is over.
    ///
    /// So the figure only DARKENS, briefly and not much, which is what being
    /// knocked back out of the light would actually look like - and the red is
    /// thrown off them instead, as bits, by EffectsRenderer.
    ///
    /// The flinch is what carries it: the figure recoils, squashes and comes back,
    /// which is movement rather than colour and survives being seen out of the
    /// corner of an eye while you are aiming at something else.
    ///
    /// Keyed, so a burst of hits restarts them rather than stacking up into a
    /// permanently dark actor standing permanently sideways.
    private func hurt(_ nodes: ActorNodes) {
        nodes.parts?.flinch()

        nodes.sprite.removeAction(forKey: "hit")
        nodes.sprite.run(.sequence([
            .colorize(with: .black, colorBlendFactor: 0.35, duration: 0.04),
            .colorize(withColorBlendFactor: 0, duration: 0.16)
        ]), withKey: "hit")
        // A skin's ears and antennae darken with the body they are part of.
        for layer in nodes.parts?.headLayers ?? [] {
            layer.removeAction(forKey: "hit")
            layer.run(.sequence([
                .colorize(with: .black, colorBlendFactor: 0.35, duration: 0.04),
                .colorize(withColorBlendFactor: 0, duration: 0.16)
            ]), withKey: "hit")
        }

        // The y is in here because the charge lifts the figure off its feet and
        // shares this key: being shot halfway through one would otherwise cut the
        // landing off and leave somebody hovering for the rest of the match. Every
        // reaction on this node puts it back on the ground.
        nodes.figure.removeAction(forKey: "react")
        nodes.figure.run(.sequence([
            .group([.scaleX(to: 1.12, y: 0.88, duration: 0.05),
                    .rotate(toAngle: 0.10, duration: 0.05),
                    .moveTo(y: 0, duration: 0.05)]),
            .group([.scaleX(to: 1, y: 1, duration: 0.16),
                    .rotate(toAngle: 0, duration: 0.16)])
        ]), withKey: "react")
    }

    /// Patched up: a green wash and a lift, SIZED to what was actually healed.
    ///
    /// Deliberately the opposite shape to the flinch. A hit squashes down and
    /// snaps back; a heal stretches up and settles - so the two are told apart by
    /// the movement, before anybody has read the colour or the health bar.
    ///
    /// The proportion matters because there are two kinds of heal now. A bandage is
    /// half a bar and deserves the whole performance; a portion handed back for
    /// standing at home is a twelfth of one, and given the same treatment it turned
    /// a quiet minute in your own base into a strobe. Small heals get the wash and
    /// nothing else.
    /// A better helmet or blaster going on (Nov 2026). Heath: "i wouldnt mind
    /// some animation significance of upgrading the helmet and blasters" -
    /// after an icon rising over the head was too much. So it happens ON the
    /// figure: the helmet drops on or the blaster pumps, and glints in the
    /// gear's rarity colour rise past - solid colour, never white. Everyone's,
    /// so you can see an enemy gear up.
    private func geared(_ nodes: ActorNodes, item: ItemType) {
        // Minimal for Common and Epic (Nov 2026): the helmet dropping on or
        // the blaster pumping, and glints of the gear's rarity colour rising
        // past. Legendary and up add glam around the figure - see glam. The
        // gear is never tinted or flashed white: both were tried and disliked.
        let tile = GridGeometry.length(ofTiles: 1)
        let rarity = item.rarity
        let colour = RenderPalette.colour(of: rarity)
        // 0 for Common up to 1 for Cosmic.
        let weight = CGFloat(rarity.rawValue) / 4

        switch item {
        case .helmet:
            nodes.parts?.equipHelmet(weight: weight)
        default:
            // A pump of its height only - the renderer owns its width, which
            // is the facing mirror.
            let gun = nodes.blaster
            // Smaller than it was (Nov 2026): at 1.5x and up it read as the
            // gun ballooning - Heath, "the blaster is toooo big".
            gun.yScale = 1.18 + 0.1 * weight
            gun.run(Motion.eased(.scaleY(to: 1, duration: 0.36)) { Motion.backOut($0, overshoot: 3) },
                    withKey: "pump")
        }

        // The good stuff gets some glam (Nov 2026): Heath, "if its blue purple
        // or cosmic to have a bit of glam and colouring to it to feel like you
        // are getting a nice upgrade". Light added AROUND the figure - the gear
        // itself is never tinted, which read darker.
        if rarity >= .legendary { glam(nodes, rarity: rarity, colour: colour, tile: tile, item: item) }

        let count = 4 + rarity.rawValue * 3
        for index in 0..<count {
            let glint = SKSpriteNode(texture: ImpactArt.star)
            let side = tile * (0.15 + 0.05 * CGFloat(index % 3))
            glint.size = CGSize(width: side, height: side)
            // Fully the rarity's colour (Nov 2026): at 0.6 the white star
            // showed through and every upgrade glittered white. Heath: "i dont
            // like the white glow when getting an upgrade it should reflect the
            // rarity of the item".
            glint.color = colour
            glint.colorBlendFactor = 1
            glint.alpha = 0
            glint.zPosition = 7
            let across = CGFloat((index * 37) % 100) / 100 - 0.5
            glint.position = CGPoint(x: tile * across * 0.9, y: -tile * 0.25)
            nodes.root.addChild(glint)
            glint.run(.sequence([
                .wait(forDuration: 0.12 + Double(index) * 0.035),
                .group([.fadeIn(withDuration: 0.06),
                        Motion.eased(.moveBy(x: 0, y: tile * (1 + 0.4 * weight), duration: 0.55), Motion.cubicOut),
                        .rotate(byAngle: 1.2, duration: 0.55),
                        .sequence([.wait(forDuration: 0.3),
                                   Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }
    }

    /// Legendary, Mythical and Cosmic: a glow of the gear's colour blooms under
    /// the feet and a burst of sparkles pops round the new piece. Mythical and
    /// up add a column of light; Cosmic's sparkles are gold mixed with every
    /// colour.
    private func glam(_ nodes: ActorNodes, rarity: Rarity, colour: SKColor, tile: CGFloat, item: ItemType) {
        let feet = CGPoint(x: 0, y: -tile * 0.4)
        let cosmic = rarity == .cosmic

        // A pool of its light under the feet.
        let pool = SKSpriteNode(texture: GlowArt.pool)
        pool.size = CGSize(width: tile * 2.2, height: tile * 1.0)
        pool.color = colour
        pool.colorBlendFactor = 1
        // Painted on, not added (Nov 2026): additive light burns to white on
        // bright grass and sand, so a blue pool read as a white glow. Alpha
        // blending keeps it the rarity's own colour on every biome.
        pool.blendMode = .alpha
        pool.alpha = 0
        pool.position = feet
        pool.zPosition = -0.6
        nodes.root.addChild(pool)
        pool.run(.sequence([
            .wait(forDuration: 0.12),
            .fadeAlpha(to: 0.6, duration: 0.08),
            .group([Motion.eased(.scale(to: 1.25, duration: 0.7), Motion.cubicOut),
                    .sequence([.wait(forDuration: 0.3), Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicIn)])]),
            .removeFromParent()
        ]))

        // (A ring rising up the figure was here, and went: Heath, "remove the
        // ring when getting that upgrades, i like the sparkles though".)

        // A column of light for Mythical and Cosmic.
        if rarity >= .mythical {
            let column = SKSpriteNode(texture: GlowArt.pool)
            column.size = CGSize(width: tile * 0.9, height: tile * 1.2)
            column.color = colour
            column.colorBlendFactor = 1
            column.blendMode = .alpha   // its own colour, not white - see the pool
            column.anchorPoint = CGPoint(x: 0.5, y: 0.1)
            column.position = feet
            column.alpha = 0
            column.zPosition = 6
            nodes.root.addChild(column)
            column.run(.sequence([
                .wait(forDuration: 0.1),
                .group([Motion.eased(.scaleX(to: 0.7, y: cosmic ? 3.2 : 2.6, duration: 0.5), Motion.cubicOut),
                        .sequence([.fadeAlpha(to: cosmic ? 0.6 : 0.5, duration: 0.1),
                                   Motion.eased(.fadeOut(withDuration: 0.45), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }

        // A burst of sparkles round the new piece: the head for a helmet, the
        // hand for a blaster.
        let centre: CGPoint
        if case .helmet = item {
            centre = CGPoint(x: 0, y: tile * 0.45)
        } else {
            centre = nodes.root.convert(.zero, from: nodes.blaster)
        }
        let sparks = rarity == .legendary ? 10 : (cosmic ? 18 : 14)
        for index in 0..<sparks {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side = tile * (0.16 + 0.07 * CGFloat(index % 3))
            star.size = CGSize(width: side, height: side)
            star.color = cosmic && index % 2 == 1 ? RenderPalette.hue(at: index) : colour
            // Solid colour, no near-white quarter and no additive bloom - both
            // are what made the burst read white (Nov 2026).
            star.colorBlendFactor = 1
            star.blendMode = .alpha
            star.alpha = 0
            star.position = centre
            star.zPosition = 9
            star.setScale(0.3)
            nodes.root.addChild(star)
            let angle = CGFloat(index) / CGFloat(sparks) * 2 * .pi
            let reach = tile * (0.7 + 0.25 * CGFloat(index % 3))
            star.run(.sequence([
                .wait(forDuration: 0.2 + Double(index % 3) * 0.03),
                .group([.fadeIn(withDuration: 0.05),
                        Motion.pop(to: 1, duration: 0.24, overshoot: 2),
                        Motion.eased(.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: 0.45),
                                     Motion.cubicOut),
                        .rotate(byAngle: 1.4, duration: 0.55),
                        .sequence([.wait(forDuration: 0.3), Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }
    }

    /// The winner's victory dance (Nov 2026). Heath: "I want to have the
    /// player emote when they win and then commence to the victory screen
    /// more seamlessly." A crouch, a leap and a burst of gold and
    /// pink stars at the top of it, a squashy landing, then a happy side-to-
    /// side bounce that keeps going behind the results card. No spin. Happy eyes the
    /// whole time. On the figure, like the charge, so nothing per-frame fights
    /// it - and the match is frozen by then, so no hit can interrupt it.
    /// - Parameter leap: false goes straight into the happy bounce - for
    ///   picking the dance back up after the win replay (Nov 2026).
    func celebrate(_ id: ActorID, leap: Bool = true) {
        guard let nodes = nodesByActor[id] else { return }
        let tile = GridGeometry.length(ofTiles: 1)
        nodes.parts?.beam()

        let figure = nodes.figure
        figure.removeAllActions()
        figure.position = .zero
        figure.setScale(1)
        figure.zRotation = 0

        let crouch = Motion.eased(.scaleX(to: 1.18, y: 0.8, duration: 0.14), Motion.cubicOut)
        // Straight up, stretched tall. (A spin through the width was here and
        // went: Heath, "i didnt like the flip".)
        let leapUp = SKAction.group([
            Motion.eased(.moveTo(y: tile * 1.1, duration: 0.3), Motion.cubicOut),
            .sequence([.scaleX(to: 0.86, y: 1.18, duration: 0.14),
                       Motion.eased(.scaleX(to: 1, y: 1.04, duration: 0.18), Motion.cubicOut)])
        ])
        let fall = Motion.eased(.moveTo(y: 0, duration: 0.24), Motion.cubicIn)
        let land = Motion.eased(.scaleX(to: 1.22, y: 0.78, duration: 0.07), Motion.cubicOut)
        let settle = Motion.eased(.scaleX(to: 1, y: 1, duration: 0.3)) { Motion.backOut($0, overshoot: 3) }

        // The happy bounce: a little hop to each side. Upright the whole time -
        // no lean, no turn (Nov 2026): Heath, "the player still seems to spin",
        // and a figure rocking 9 degrees each way while it squashed read as a
        // turn. It moves sideways instead.
        let step = tile * 0.22
        func hop(_ side: CGFloat) -> SKAction {
            .group([
                .sequence([
                    .group([Motion.eased(.moveTo(y: tile * 0.32, duration: 0.17), Motion.cubicOut),
                            .scaleX(to: 0.94, y: 1.08, duration: 0.17)]),
                    .group([Motion.eased(.moveTo(y: 0, duration: 0.15), Motion.cubicIn),
                            .scaleX(to: 1.08, y: 0.93, duration: 0.15)]),
                    .scaleX(to: 1, y: 1, duration: 0.06)
                ]),
                Motion.eased(.moveTo(x: step * side, duration: 0.32), Motion.inOut)
            ])
        }

        let bounce = SKAction.repeatForever(.sequence([hop(1), hop(-1)]))
        guard leap else {
            figure.run(bounce, withKey: "react")
            return
        }
        figure.run(.sequence([
            crouch,
            .group([leapUp, .sequence([.wait(forDuration: 0.26),
                                       .run { [weak self] in self?.starBurst(nodes, tile: tile) }])]),
            fall, land, settle,
            .wait(forDuration: 0.08),
            bounce
        ]), withKey: "react")
    }

    /// Stops the dance and stands the figure back up as it was, eyes open -
    /// for the win replay (Nov 2026).
    func stopCelebrating(_ id: ActorID) {
        guard let nodes = nodesByActor[id] else { return }
        nodes.figure.removeAllActions()
        nodes.figure.position = .zero
        nodes.figure.setScale(1)
        nodes.figure.zRotation = 0
        nodes.parts?.unbeam()
    }

    /// A jump for joy (Nov 2026): a quick crouch, a hop with a burst of stars
    /// at the top, a squashy landing, happy eyes - the victory dance's leap,
    /// small and once. For taking somebody's flag.
    func hooray(_ id: ActorID) {
        guard let nodes = nodesByActor[id] else { return }
        let tile = GridGeometry.length(ofTiles: 1)
        nodes.parts?.cheer()

        let figure = nodes.figure
        figure.removeAction(forKey: "react")
        figure.position = .zero
        figure.setScale(1)
        figure.zRotation = 0
        figure.run(.sequence([
            Motion.eased(.scaleX(to: 1.15, y: 0.84, duration: 0.1), Motion.cubicOut),
            .group([
                Motion.eased(.moveTo(y: tile * 0.7, duration: 0.24), Motion.cubicOut),
                .sequence([.scaleX(to: 0.88, y: 1.14, duration: 0.12),
                           Motion.eased(.scaleX(to: 1, y: 1.02, duration: 0.12), Motion.cubicOut)]),
                .sequence([.wait(forDuration: 0.2),
                           .run { [weak self] in self?.starBurst(nodes, tile: tile) }])
            ]),
            Motion.eased(.moveTo(y: 0, duration: 0.2), Motion.cubicIn),
            Motion.eased(.scaleX(to: 1.18, y: 0.82, duration: 0.06), Motion.cubicOut),
            Motion.eased(.scaleX(to: 1, y: 1, duration: 0.26)) { Motion.backOut($0, overshoot: 3) }
        ]), withKey: "react")
    }

    /// Gold, pink and white stars flung out from over the head at the top of
    /// the victory leap.
    private func starBurst(_ nodes: ActorNodes, tile: CGFloat) {
        let centre = CGPoint(x: 0, y: tile * 1.5)
        let colours: [SKColor] = [RenderPalette.colour(of: .cosmic),
                                  SKColor(red: 1, green: 0.48, blue: 0.85, alpha: 1),
                                  .white,
                                  RenderPalette.colour(of: .mythical)]
        let count = 14
        for index in 0..<count {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side = tile * (0.22 + 0.08 * CGFloat(index % 3))
            star.size = CGSize(width: side, height: side)
            star.color = colours[index % colours.count]
            star.colorBlendFactor = 1
            star.alpha = 0
            star.position = centre
            star.zPosition = 9
            star.setScale(0.3)
            nodes.root.addChild(star)
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            let reach = tile * (1.0 + 0.3 * CGFloat(index % 3))
            star.run(.sequence([
                .group([.fadeIn(withDuration: 0.05),
                        Motion.pop(to: 1, duration: 0.26, overshoot: 2),
                        Motion.eased(.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: 0.6),
                                     Motion.cubicOut),
                        .rotate(byAngle: 1.6, duration: 0.7),
                        .sequence([.wait(forDuration: 0.45), Motion.eased(.fadeOut(withDuration: 0.3), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }
    }

    private func healed(_ nodes: ActorNodes, share: Double) {
        let slight = share < 0.15

        nodes.sprite.removeAction(forKey: "hit")
        nodes.sprite.run(.sequence([
            .colorize(with: RenderPalette.placementValid,
                      colorBlendFactor: slight ? 0.4 : 0.7,
                      duration: slight ? 0.14 : 0.08),
            .colorize(withColorBlendFactor: 0, duration: slight ? 0.4 : 0.32)
        ]), withKey: "hit")

        guard !slight else { return }

        nodes.figure.removeAction(forKey: "react")
        nodes.figure.run(.sequence([
            .group([.scaleX(to: 0.92, y: 1.12, duration: 0.09),
                    .moveTo(y: 0, duration: 0.09)]),
            .scaleX(to: 1, y: 1, duration: 0.22)
        ]), withKey: "react")
    }

    /// Switching a power-up on, performed by the FIGURE.
    ///
    /// The third shape in the same vocabulary, and it has to be told apart from the
    /// other two at a glance: a hit squashes down and snaps back, a heal stretches
    /// up and settles. This crouches first and THEN throws itself up - a gather and
    /// a release, which is the one movement neither of the others makes, and the
    /// only one that reads as a decision rather than as something that happened to
    /// you.
    ///
    /// It also rises off its own feet for a moment, which nothing else here does.
    /// The lift is on the figure rather than the body, so the walk cycle underneath
    /// keeps running - somebody who switches this on mid-sprint does not stop dead
    /// to do it.
    ///
    /// The wash is deliberately the strongest colour ever put on this sprite -
    /// stronger than a heal's green, twice the flinch's black. It is on screen for
    /// half a second and it is the one moment the game says something about you
    /// rather than about what just hit you.
    ///
    /// And it is not one colour. The figure is run through four hues of the ring on
    /// the way up, which is the only place in this game a SPRITE ever changes
    /// colour more than once - the item twinkles and the trail cycles, but the
    /// person themselves going through a rainbow is reserved for this single
    /// instant, and that is what makes the instant read as the big one.
    func charge(_ id: ActorID) {
        guard let nodes = nodesByActor[id] else { return }

        nodes.sprite.removeAction(forKey: "hit")
        nodes.sprite.run(.sequence([
            .sequence((0..<4).map { index -> SKAction in
                .colorize(with: RenderPalette.hue(at: index * 2),
                          colorBlendFactor: 0.9, duration: 0.08)
            }),
            .colorize(withColorBlendFactor: 0, duration: 0.4)
        ]), withKey: "hit")

        nodes.figure.removeAction(forKey: "react")
        // Eased (Nov 2026 polish): a slow gather, a fast spring up, a falling
        // landing and a springy settle, rather than four straight lines.
        nodes.figure.run(.sequence([
            // Gather.
            .group([Motion.eased(.scaleX(to: 1.16, y: 0.8, duration: 0.11), Motion.inOut),
                    Motion.eased(.moveTo(y: -3, duration: 0.11), Motion.inOut)]),
            // Release.
            .group([Motion.eased(.scaleX(to: 0.84, y: 1.26, duration: 0.13), Motion.cubicOut),
                    Motion.eased(.moveTo(y: 13, duration: 0.13), Motion.cubicOut)]),
            // And down, landing with a squash.
            .group([Motion.eased(.scaleX(to: 1.1, y: 0.9, duration: 0.14), Motion.cubicIn),
                    Motion.eased(.moveTo(y: 0, duration: 0.14), Motion.cubicIn)]),
            Motion.eased(.scaleX(to: 1, y: 1, duration: 0.22)) { Motion.backOut($0, overshoot: 2.4) }
        ]), withKey: "react")
    }

    /// Happy eyes and one small bob. Played for anybody's elimination, so you
    /// can watch an enemy gloat, and when you tap your own figure.
    ///
    /// Kept small on purpose: a big double hop read as the figure being
    /// knocked about rather than pleased. The eyes carry it; the bob only
    /// lifts it. On the figure, like the charge, so the walk underneath keeps
    /// going.
    /// Forgets what every figure looked like last frame (Nov 2026), so the
    /// next frame is drawn as a first look rather than as a change - no
    /// respawn drop, death puff, flinch, heal or shot for the jump. For the
    /// win replay, which swaps the whole cast to two seconds ago and back
    /// again - see GameScene.startReplay.
    func forgetHistory() {
        for nodes in nodesByActor.values {
            nodes.wasAlive = nil
            nodes.lastHealth = Int.max
            nodes.lastPosition = nil
            nodes.lastShotCooldown = .greatestFiniteMagnitude
        }
    }

    /// Happy eyes only, leaving the figure's own movement alone - for when
    /// something else is already moving it, like the power-up charge (Nov 2026).
    func smile(_ id: ActorID) {
        guard let nodes = nodesByActor[id], !nodes.root.isHidden else { return }
        nodes.parts?.cheer()
    }

    func cheer(_ id: ActorID) {
        guard let nodes = nodesByActor[id], !nodes.root.isHidden else { return }
        nodes.parts?.cheer()

        let up = SKAction.group([.scaleX(to: 0.97, y: 1.04, duration: 0.1),
                                 .moveTo(y: 3, duration: 0.1)])
        up.timingMode = .easeOut
        let down = SKAction.group([.scaleX(to: 1, y: 1, duration: 0.12),
                                   .moveTo(y: 0, duration: 0.12)])
        down.timingMode = .easeIn
        nodes.figure.removeAction(forKey: "react")
        nodes.figure.run(.sequence([up, down]), withKey: "react")
    }

    /// Whether a point is on this actor's figure, for a tap. Measured off what
    /// is drawn - body, helmet, blaster and bar - with a little extra round it,
    /// because a figure is small under a thumb.
    func isFigure(of id: ActorID, at point: CGPoint, in space: SKNode) -> Bool {
        guard let nodes = nodesByActor[id], !nodes.root.isHidden,
              let parent = nodes.root.parent else { return false }
        let local = parent.convert(point, from: space)
        return nodes.root.calculateAccumulatedFrame().insetBy(dx: -6, dy: -6).contains(local)
    }

    private func setHealth(_ fraction: Double, on nodes: ActorNodes) {
        let clamped = min(max(fraction, 0), 1)
        guard abs(clamped - nodes.lastHealthFraction) > 0.002 else { return }
        nodes.lastHealthFraction = clamped

        nodes.healthFill.isHidden = clamped <= 0.001
        guard !nodes.healthFill.isHidden else { return }

        let band = RenderPalette.healthBand(at: clamped)
        if band != nodes.lastHealthBand {
            nodes.lastHealthBand = band
            nodes.healthFill.fillColor = RenderPalette.healthColour(at: clamped)
        }

        let full = GridGeometry.length(ofTiles: ActorRenderer.barWidthInTiles)
        let height = GridGeometry.length(ofTiles: ActorRenderer.barHeightInTiles)
        nodes.healthFill.path = ActorRenderer.barPath(
            outerWidth: max(height, full * CGFloat(clamped)))
    }

    /// The one drawing, shared with the bar over a machine - see BarArt.
    private static func barPath(outerWidth: CGFloat) -> CGPath {
        BarArt.path(full: GridGeometry.length(ofTiles: barWidthInTiles),
                    filled: outerWidth)
    }

    // MARK: - Textures

    private func blasterTexture(for tier: BlasterTier) -> SKTexture {
        if let cached = blasterCache[tier] { return cached }

        let texture = SKTexture(imageNamed: tier.assetName)
        texture.usesMipmaps = true
        blasterCache[tier] = texture
        return texture
    }

    private func texture(for helmet: HelmetTier) -> SKTexture {
        if let cached = textureCache[helmet] { return cached }

        let texture = SKTexture(imageNamed: ActorRenderer.assetName(for: helmet))
        texture.usesMipmaps = true
        textureCache[helmet] = texture
        return texture
    }

    /// The figure wearing a given helmet.
    ///
    /// Falls back to the bare-headed sprite when a tier's artwork is not in the
    /// catalogue yet - a missing asset otherwise renders as a blank rectangle, and
    /// an invisible player is a far worse bug than an under-dressed one.
    private static func assetName(for helmet: HelmetTier) -> String {
        guard helmet != .none else { return "Player" }

        let name = "Player\(helmet.name)"
        return UIImage(named: name) != nil ? name : "Player"
    }
}
