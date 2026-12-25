//
//  EffectsRenderer.swift
//  Loot Wars
//
//  The things that happen ON the map and then stop existing.
//
//  Grass moving under somebody's feet, a wash of green when they patch up, the
//  mark left where somebody went down. None of it is in the world and none of it
//  should be: an effect that outlived the frame it was seen in would be state, and
//  state is Core's business.
//
//  Two sources, and the split is the same one WorldEvent describes. Most of this is
//  NOTICED - a figure that has moved is walking, a health bar that went up is a
//  heal - and works from nothing but two frames of the world side by side. Kills
//  are the exception: who killed whom, and what it paid, exist for one instant
//  inside CombatSystem, so those arrive as events the scene hands over.
//
//  Everything here is drawn in tile space and lives on the world layer, so it moves
//  with the map rather than sitting on the glass.
//

import SpriteKit
import UIKit

final class EffectsRenderer {

    let node = SKNode()

    /// In a 3D match the map layer is hidden, so nothing here is drawn (Dec
    /// 2026, performance): every footprint, spark and firework was still being
    /// made, run and thrown away for nobody. Stage3D has its own.
    var isOff = false

    // Which biome is underfoot, so footstep tufts match the ground; set when a match starts.
    var biomes: BiomeMap?

    /// Where each actor's feet were last frame, and how far they have walked since
    /// the last footfall. Kept here rather than read off the actor because it is a
    /// question about the PICTURE - how often to disturb the grass - and Core has
    /// no opinion about grass.
    private var lastFeet: [ActorID: Vec2] = [:]
    private var sinceStep: [ActorID: Double] = [:]
    private var leftFoot: [ActorID: Bool] = [:]
    private var lastHealth: [ActorID: Int] = [:]

    /// How much was left of somebody's power-up last frame.
    ///
    /// Kept so the aura can be emitted on a BEAT rather than every frame, without
    /// this renderer being handed a clock: the perk's own countdown is a clock, and
    /// crossing one of its fifths-of-a-second boundaries is one puff of colour.
    /// Sixty a second would be a solid smear with a person somewhere inside.
    ///
    /// The beat now doubles as the position on the colour ring, so the same
    /// countdown that decides WHEN a mote is thrown decides which hue it is.
    private var lastPerk: [ActorID: Double] = [:]

    /// Forgets where everybody was (Nov 2026), so a replay swapping the cast
    /// about leaves no footprints across the map - see GameScene.startReplay.
    func forgetHistory() {
        lastFeet.removeAll()
        lastHealth.removeAll()
        lastPerk.removeAll()
    }

    /// Seconds between glints coming off somebody running a perk.
    ///
    /// Was 0.17, throwing two each time, which is nearly twelve a second - and at
    /// three quarters of a second each that is about NINE of them alive at once,
    /// all rising. That is not somebody who is enchanted, it is somebody who is on
    /// fire. One every 0.4 seconds keeps about one and a half in the air, which is
    /// what an enchanted ITEM carries: EnchantArt gives a power-up four stars on a
    /// staggered two-second loop and one or two of them are showing at any moment.
    /// Same look, borrowed on purpose.
    /// Seconds between glints off somebody running a perk.
    ///
    /// 0.14, down from 0.40 - about seven a second rather than two and a half, and
    /// fifty over a perk rather than seventeen.
    ///
    /// The old number was a fix for a bug that a LATER fix had already solved, and
    /// it is worth writing down because it is an easy way to leave a thing weak by
    /// accident. The aura once read as a plume of smoke, and two things were done
    /// about it at once: the count came down, and the motes stopped all travelling
    /// upward. The second one was the fix - see aura below, which says so - because
    /// a dozen particles all going the same way is a jet however few you make it.
    /// The count staying down was the part that did nothing except make a power-up
    /// look like an occasional twinkle. Glints that arrive, flash and leave do not
    /// become a plume however many there are.
    private static let auraInterval: Double = 0.14

    // MARK: - Noticing

    func sync(with world: World) {
        guard !isOff else { return }
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let actor = world.actors[id] else { continue }

            defer {
                lastFeet[id] = actor.feet
                lastHealth[id] = actor.health
            }

            guard actor.isAlive else { continue }

            // Unseen (Nov 2026): no footprints and no aura to give them away,
            // just a slate glint now and then - see Perks.sparkleInterval.
            // In foam (Nov 2026): nothing at all - no steps, no glint.
            if actor.inFoam, id != world.localPlayerID {
                lastFeet[id] = actor.feet
                continue
            }

            if actor.isHidden, id != world.localPlayerID {
                let beat = Int(actor.perkRemaining / GameConfig.Perks.sparkleInterval)
                let previous = lastPerk[id] ?? actor.perkRemaining
                if Int(previous / GameConfig.Perks.sparkleInterval) != beat {
                    aura(at: actor.position, step: 0, perk: .invisibility)
                }
                lastPerk[id] = actor.perkRemaining
                continue
            }

            if let previous = lastFeet[id] {
                step(actor, travelling: actor.feet - previous)
            }

            // Running a power-up, which the world states plainly - so nothing has
            // to be announced. It also means a bot picking one up gets the same
            // violet trail the player does, without a line of code saying so.
            if let perk = actor.perk {
                let previous = lastPerk[id] ?? (actor.perkRemaining + EffectsRenderer.auraInterval)
                let beat = Int(actor.perkRemaining / EffectsRenderer.auraInterval)
                if Int(previous / EffectsRenderer.auraInterval) != beat {
                    // The beat number IS the hue. Counting down rather than up, so
                    // the rainbow runs one way for everybody on the map regardless
                    // of when they drank it, and two people running a perk side by
                    // side are never mirror images of each other.
                    aura(at: actor.position, step: -beat, perk: perk)
                }
                lastPerk[id] = actor.perkRemaining
            } else {
                lastPerk[id] = nil
            }

            if let previous = lastHealth[id], previous != Int.max {
                if actor.health > previous {
                    lift(at: actor.position,
                         share: Double(actor.health - previous)
                              / Double(max(1, actor.maxHealth)))
                }
                if actor.health < previous {
                    knock(at: actor.position, hurt: previous - actor.health)
                }
            }
        }

        // An actor that has stopped existing takes its bookkeeping with it.
        for id in Array(lastFeet.keys) where world.actors[id] == nil {
            lastFeet[id] = nil
            sinceStep[id] = nil
            leftFoot[id] = nil
            lastHealth[id] = nil
            lastPerk[id] = nil
        }
    }

    // MARK: - Power-ups

    /// The instant a power-up is switched on, and it is meant to be a MOMENT.
    ///
    /// Four things at once, each doing a job the others cannot. A disc thrown flat
    /// across the ground says where it happened - flattened, because everything
    /// else in this game is drawn standing up and a flat ellipse is the only shape
    /// that reads as lying on the grass. Rings closing inward say the power is
    /// gathering rather than exploding, which is the opposite of every other ring
    /// here and the whole difference between being buffed and being blown up. A
    /// column of light going up says it is going INTO somebody. And a burst of
    /// motes hands over to the steady aura, so the effect does not stop and start
    /// again a fifth of a second later.
    ///
    /// Every one of them in a different hue, which is the only reason this reads as
    /// bigger than it used to while lasting exactly as long. The old version said
    /// one thing loudly in violet; this says the same thing in four colours, and
    /// four colours is the whole claim the item is making.
    ///
    /// Grand on purpose. This is a thing you find perhaps twice in a match and
    /// choose the moment for, and the first version - one thin ring - spent that
    /// moment as quietly as a bandage.
    func charge(at position: Vec2, perk: Perk) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)
        let tile = GridGeometry.length(ofTiles: 1)

        // On the ground, under the figure's feet, walking the ring as it spreads.
        let disc = SKShapeNode(ellipseOf: CGSize(width: tile * 1.7, height: tile * 0.8))
        disc.position = CGPoint(x: origin.x, y: origin.y - tile * 0.42)
        // In the power-up's own colours now (Nov 2026 polish): the same
        // rainbow for every one of them said "a power-up" but never which.
        // The Disco Ball's own colours are still the rainbow.
        disc.fillColor = RenderPalette.colours(for: perk, at: 0).bright
        disc.strokeColor = RenderPalette.perkSpark
        disc.lineWidth = 2
        disc.alpha = 0.55
        disc.zPosition = 3
        disc.setScale(0.2)
        node.addChild(disc)

        disc.run(.sequence([
            .group([Motion.eased(.scale(to: 1.5, duration: 0.45), Motion.cubicOut),
                    .sequence([.fadeAlpha(to: 0.55, duration: 0.1),
                               Motion.eased(.fadeOut(withDuration: 0.35), Motion.cubicIn)])]),
            .removeFromParent()
        ]))

        // Closing in, one behind the other, each a different hue.
        //
        // Four rather than two, and this is where the rainbow does its work: two
        // rings of one colour said "something is happening", four rings of four
        // said "and it is all of them". They arrive close enough together to read
        // as one gesture, so the extra pair costs the moment nothing in length -
        // which matters more than it did, because a perk that runs for seven seconds
        // cannot afford a second and a half of ceremony in front of it.
        for index in 0..<4 {
            let ring = SKShapeNode(circleOfRadius: tile * (1.15 + CGFloat(index) * 0.14))

            ring.position = origin
            ring.fillColor = .clear
            let pair = RenderPalette.colours(for: perk, at: index * 2)
            ring.strokeColor = index % 2 == 0 ? pair.bright : pair.deep
            ring.lineWidth = 4
            ring.alpha = 0
            ring.zPosition = 11
            node.addChild(ring)

            ring.run(.sequence([
                .wait(forDuration: Double(index) * 0.075),
                .group([
                    .sequence([.fadeAlpha(to: 0.95, duration: 0.1),
                               Motion.eased(.fadeOut(withDuration: 0.3), Motion.cubicIn)]),
                    // Gathering in: slow, then snapping shut.
                    Motion.eased(.scale(to: 0.12, duration: 0.4), Motion.cubicIn)
                ]),
                .removeFromParent()
            ]))
        }

        // And a column of it going up through them, changing colour on the way.
        let column = SKSpriteNode(texture: GlowArt.pool)
        column.size = CGSize(width: tile * 0.9, height: tile * 1.2)
        column.color = RenderPalette.colours(for: perk, at: 0).bright
        column.colorBlendFactor = 1
        column.anchorPoint = CGPoint(x: 0.5, y: 0.1)
        column.position = CGPoint(x: origin.x, y: origin.y - tile * 0.45)
        column.alpha = 0
        column.zPosition = 10
        node.addChild(column)

        column.run(.sequence([
            .group([
                Motion.eased(.scaleX(to: 0.75, y: 2.4, duration: 0.4), Motion.cubicOut),
                .sequence([.fadeAlpha(to: 0.75, duration: 0.12),
                           .fadeOut(withDuration: 0.34)]),
                .sequence((0..<5).map { index -> SKAction in
                    let pair = RenderPalette.colours(for: perk, at: index * 2)
                    return .colorize(with: index % 2 == 0 ? pair.bright : pair.deep,
                                     colorBlendFactor: 1, duration: 0.1)
                })
            ]),
            .removeFromParent()
        ]))

        // Handing over to the aura, which takes it from here - already partway
        // round the ring, so the first steady glints carry on from the column
        // rather than snapping back to where it started.
        //
        // Paced to the aura it is handing to, which is the only number that makes
        // sense here: fewer and the effect visibly thins between the column and the
        // trail, more and the front of a perk is denser than the rest of it. Five
        // at 0.07 is a shade ahead of the steady seven a second, so it arrives as a
        // spray that settles into a shimmer.
        for index in 0..<5 {
            node.run(.sequence([
                .wait(forDuration: Double(index) * 0.07),
                .run { [weak self] in self?.aura(at: position, step: index, perk: perk) }
            ]))
        }

        // The Disco Ball gets a party of its own (Nov 2026): Heath wanted
        // "slight more animation when using the disco ball".
        if perk == .overdrive { discoBurst(at: origin, tile: tile) }
        // The Mythical Disco Ball's is bigger (Dec 2026): more beams, further,
        // and more glints - see Perk.ultimate.
        if perk == .ultimate { discoBurst(at: origin, tile: tile, grand: true) }

        // And WHICH one, over their head (Nov 2026 polish): the power-up's own
        // picture pops up as the column goes through it, holds a moment and
        // floats off - so you can tell what somebody across the map just
        // drank, and so can they.
        let texture = ItemArt.texture(for: .perk(perk))
        let icon = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: tile * 0.75))
        icon.position = CGPoint(x: origin.x, y: origin.y + tile * 1.25)
        icon.zPosition = 30
        icon.alpha = 0
        icon.setScale(0.3)
        node.addChild(icon)

        let halo = SKSpriteNode(texture: GlowArt.pool)
        halo.size = CGSize(width: tile * 1.3, height: tile * 1.3)
        halo.color = RenderPalette.colours(for: perk, at: 0).bright
        halo.colorBlendFactor = 1
        halo.alpha = 0
        halo.zPosition = -0.1
        icon.addChild(halo)
        halo.run(.sequence([.wait(forDuration: 0.12), .fadeAlpha(to: 0.7, duration: 0.08),
                            Motion.eased(.fadeOut(withDuration: 0.5), Motion.cubicIn)]))

        icon.run(.sequence([
            .wait(forDuration: 0.12),
            .group([.fadeIn(withDuration: 0.08), Motion.pop(to: 1, duration: 0.34, overshoot: 2.4)]),
            .wait(forDuration: 0.4),
            .group([Motion.eased(.moveBy(x: 0, y: tile * 0.5, duration: 0.26), Motion.cubicIn),
                    Motion.eased(.scale(to: 0.7, duration: 0.26), Motion.cubicIn),
                    Motion.eased(.fadeOut(withDuration: 0.26), Motion.cubicIn)]),
            .removeFromParent()
        ]))
    }

    /// The Disco Ball going on: beams of coloured light swing round from over
    /// the head like a mirror ball's, and a ring of rainbow glints bursts out.
    private func discoBurst(at origin: CGPoint, tile: CGFloat, grand: Bool = false) {
        let ball = CGPoint(x: origin.x, y: origin.y + tile * 1.25)

        let beams = SKNode()
        beams.position = ball
        beams.zPosition = 9
        beams.alpha = 0
        node.addChild(beams)
        let beamCount = grand ? 12 : 8
        for index in 0..<beamCount {
            let beam = SKSpriteNode(texture: GlowArt.pool)
            beam.size = CGSize(width: tile * (grand ? 3.4 : 2.6), height: tile * 0.28)
            beam.anchorPoint = CGPoint(x: 0, y: 0.5)
            beam.zRotation = CGFloat(index) / CGFloat(beamCount) * 2 * .pi
            beam.color = RenderPalette.hue(at: index)
            beam.colorBlendFactor = 1
            beam.blendMode = .add
            beam.alpha = 0.55
            beams.addChild(beam)
        }
        beams.setScale(0.3)
        beams.run(.sequence([
            .wait(forDuration: 0.1),
            .group([.fadeIn(withDuration: 0.1),
                    Motion.eased(.scale(to: 1, duration: 0.3), Motion.cubicOut),
                    Motion.eased(.rotate(byAngle: .pi * 0.9, duration: 1.0), Motion.inOut),
                    .sequence([.wait(forDuration: 0.6), Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicIn)])]),
            .removeFromParent()
        ]))

        for index in 0..<(grand ? 24 : 16) {
            let glint = SKSpriteNode(texture: ImpactArt.star)
            let side = tile * (0.18 + 0.06 * CGFloat(index % 3))
            glint.size = CGSize(width: side, height: side)
            glint.color = RenderPalette.hue(at: index)
            glint.colorBlendFactor = 0.7
            glint.position = ball
            glint.zPosition = 12
            glint.alpha = 0
            glint.setScale(0.3)
            node.addChild(glint)
            let angle = CGFloat(index) / 16 * 2 * .pi
            let reach = tile * (1.3 + 0.3 * CGFloat(index % 2))
            glint.run(.sequence([
                .wait(forDuration: 0.12 + Double(index % 4) * 0.03),
                .group([.fadeIn(withDuration: 0.05),
                        Motion.pop(to: 1, duration: 0.25, overshoot: 2),
                        Motion.eased(.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: 0.5),
                                     Motion.cubicOut),
                        .rotate(byAngle: 1.5, duration: 0.6),
                        .sequence([.wait(forDuration: 0.35), Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }
    }

    /// Sparkles coming off somebody who has a perk running.
    ///
    /// The same four-pointed spark an enchanted ITEM wears - EnchantArt.spark, the
    /// one texture - and that is the change. This used to be soft round motes, on
    /// the argument that the sparkles said "this object is enchanted" while a haze
    /// said "this person is powered up", and that the two should not be confused.
    /// It was a tidy distinction and it cost more than it bought: a player who has
    /// learned that sparkles mean a power-up has learned the one thing this effect
    /// needs to say, and teaching them a second vocabulary for the same fact only
    /// gave them something else to learn. The bottle sparkles, and so does the
    /// person who drank it.
    ///
    /// White in front, colour behind. The spark itself is always the same near-white
    /// - it is a glint, and a glint is light rather than a hue - and the rainbow
    /// lives entirely in the soft glow underneath it, which is what lets the ring
    /// be as saturated as it now is without any single particle stopping reading as
    /// a sparkle. The glow is drawn as pigment rather than added: this map is pale
    /// green, and adding violet light to pale green gives white, which would take
    /// the colour out of the very thing carrying it.
    ///
    /// Drawn on the map rather than parented to the figure, which is what makes a
    /// moving player leave a trail and a standing one wear a cloud - one behaviour
    /// out of one emitter, and the reason this is not an SKEmitterNode bolted to
    /// the sprite.
    private func aura(at position: Vec2, step: Int, perk: Perk) {
        let origin = GridGeometry.point(for: position)

        // One step round the ring per puff, so the trail somebody leaves behind
        // them is itself a rainbow laid out in the order they ran it.
        //
        // The step comes from the perk's own countdown rather than from a counter
        // in here, which is what keeps the colour on the ground true when frames
        // are dropped: a stutter loses a puff, it does not shift the whole trail
        // out of phase with everybody else's.
        // The disco ball walks the ring; a single holds its own colour. One call,
        // so the trail says which power-up somebody is running from across the map
        // - see RenderPalette.colours(for:at:).
        let colours = RenderPalette.colours(for: perk, at: step)

        // ONE, somewhere on a ring around the figure.
        //
        // It used to be two a beat thrown up from around the feet, and the thing
        // that made it read as a plume of smoke was not the count on its own - it
        // was that every one of them went UP, twenty to forty points of it. A dozen
        // particles all travelling the same way is a jet however few you make it.
        //
        // So they barely travel at all now. Each one appears somewhere on the
        // outline of the person, twinkles where it is, and goes. That is how an
        // enchanted item reads - the stars do not stream off a bottle, they arrive
        // at a place, flash and leave - and it is the same drawing, so the two are
        // recognisably one idea.
        //
        // Stepped round by the golden angle rather than at random or in even
        // fractions. Random clusters; even fractions make a visible rhythm you
        // start counting; this never repeats and never bunches.
        let angle = Double(step) * 2.39996
        // Invisibility's glint is smaller and fainter than any other perk's
        // (Nov 2026): Heath, "there needs to be less sparkle".
        let faint = perk == .invisibility
        let size = CGFloat.random(in: 11...16) * (faint ? 0.65 : 1)

        // Split into named steps rather than written as one expression, and not for
        // readability: Swift infers CGFloat, Double and the literals separately at
        // every operator, and a single line mixing a cast, a multiply, a random
        // range and an add is the shape that makes the type checker give up.
        let outward = CGFloat(cos(angle))
        let upward = CGFloat(sin(angle))

        // An ellipse rather than a circle, because a person is not one: the figure
        // is nine tenths of a tile across and one and three quarters deep, so a
        // circle would put half the glints inside the silhouette and half a long
        // way off the sides of it.
        let acrossBy: CGFloat = CGFloat.random(in: 18...27)
        let upBy: CGFloat = CGFloat.random(in: 22...32)
        let ring = CGPoint(x: origin.x + outward * acrossBy,
                           y: origin.y + upward * upBy)

        let sparkle = SKNode()

        // The colour, and only the colour. Wider than the spark and softer, so what
        // reads at a distance is a coloured light with something bright in it.
        let glow = SKSpriteNode(texture: GlowArt.pool)
        glow.size = CGSize(width: size * 2.1, height: size * 2.1)
        let tone: SKColor = step % 2 == 0 ? colours.bright : colours.deep
        glow.color = tone
        glow.colorBlendFactor = 1
        glow.alpha = faint ? 0.4 : 0.9

        // And the glint, which never takes a colour from anybody.
        let spark = SKSpriteNode(texture: EnchantArt.spark)
        spark.size = CGSize(width: size, height: size)
        spark.color = RenderPalette.perkSpark
        spark.colorBlendFactor = 1
        spark.zPosition = 1
        spark.zRotation = CGFloat.random(in: 0..<(.pi / 2))
        spark.run(.rotate(byAngle: CGFloat.random(in: -0.7...0.7), duration: 0.62))

        sparkle.addChild(glow)
        sparkle.addChild(spark)

        sparkle.zPosition = 11
        sparkle.position = ring
        sparkle.setScale(0.3)

        node.addChild(sparkle)

        // A drift of a few points outward, which is enough to stop them looking
        // pinned and not enough to become a direction. The twinkle is the whole
        // animation: snap up, ease down, and out.
        let driftX: CGFloat = outward * 5
        let driftY: CGFloat = upward * 5 + 4

        sparkle.run(.sequence([
            .group([
                .moveBy(x: driftX, y: driftY, duration: 0.62),
                .sequence([.scale(to: 1.15, duration: 0.14),
                           .scale(to: 0.45, duration: 0.48)]),
                .sequence([.wait(forDuration: 0.22),
                           .fadeOut(withDuration: 0.40)])
            ]),
            .removeFromParent()
        ]))
    }

    /// A bullet off the casing of a machine.
    ///
    /// Deliberately not the knock a PERSON gets, and deliberately not the bomb's
    /// flash it used to borrow. The flash was a blast: it said the cabinet had just
    /// been destroyed, every single time, and then the cabinet was still standing
    /// there. The knock is the other mistake in the other direction - a shower of
    /// yellow stars off a machine reads as somebody inside it taking a hit.
    ///
    /// So: fewer, smaller, whiter, and thrown back the way the shot came rather
    /// than fanned round the whole circle. Sparks off metal, which is a thing
    /// everybody has seen and nobody has to be taught.
    func machineStruck(at position: Vec2) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)

        for _ in 0..<3 {
            let spark = SKSpriteNode(texture: ImpactArt.star)
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.16...0.24))

            spark.size = CGSize(width: side, height: side)
            spark.color = .white
            spark.colorBlendFactor = 0.75
            spark.zPosition = 12
            spark.position = CGPoint(x: origin.x + CGFloat.random(in: -6...6),
                                     y: origin.y + CGFloat.random(in: -4...8))
            spark.zRotation = CGFloat.random(in: 0...(.pi / 2))
            spark.setScale(0.5)

            node.addChild(spark)

            // Up and out, and dropping - a spark has weight, unlike the stars a
            // person throws off, which is most of what makes this read as metal.
            let angle = Double.random(in: 0.5...2.6)
            let reach = CGFloat.random(in: 9...18)

            spark.run(.sequence([
                .group([
                    .sequence([
                        .moveBy(x: cos(angle) * Double(reach),
                                y: sin(angle) * Double(reach), duration: 0.12),
                        .moveBy(x: cos(angle) * Double(reach) * 0.4,
                                y: -6, duration: 0.14)
                    ]),
                    .rotate(byAngle: CGFloat.random(in: -1.6...1.6), duration: 0.26),
                    .sequence([.scale(to: 1, duration: 0.07),
                               .scale(to: 0.3, duration: 0.19)]),
                    .sequence([.wait(forDuration: 0.1),
                               .fadeOut(withDuration: 0.16)])
                ]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - A base closing

    /// The moment a wall goes all the way round, run once round the wall.
    ///
    /// Building is the slowest, least dramatic thing this game asks of anybody:
    /// twenty-odd taps spread over minutes, each one indistinguishable from the
    /// last, and at the end of it the only thing that happened was that a gap
    /// stopped being there. Somebody who has just finished should be in no doubt
    /// that they finished.
    ///
    /// So the light travels the plan IN BUILD ORDER, which is the order the tiles
    /// were laid, so the flourish traces the same path round the base the player
    /// walked to make it - and it arrives back where it started, which is the one
    /// thing a wall does that a row of bricks does not.
    ///
    /// Then a chest lands, and this fires just before the chests appear, so the
    /// sweep is what hands over to them: the wall closes, the light goes round, the
    /// loot is there. That is the payoff for the whole errand, and until now the
    /// payoff was a number changing in the corner of the screen.
    func seal(_ tiles: [GridPoint], chests: Int) {
        guard !isOff else { return }
        guard !tiles.isEmpty else { return }

        // A fixed budget rather than a fixed delay per tile: the plan is between
        // 24 and 32 tiles depending on the size of the base, and a per-tile stagger
        // would make the big base's celebration a third longer than the small one's
        // for no reason anybody would enjoy.
        let lap = 0.85
        let step = lap / Double(tiles.count)
        let side = GridGeometry.tileSize

        for (index, tile) in tiles.enumerated() {
            let spark = SKSpriteNode(texture: GlowArt.pool)
            spark.size = CGSize(width: side * 1.7, height: side * 1.7)
            spark.color = RenderPalette.sealLight
            spark.colorBlendFactor = 1
            spark.position = GridGeometry.pointAtCentre(of: tile)
            spark.alpha = 0
            spark.zPosition = 9
            node.addChild(spark)

            spark.run(.sequence([
                .wait(forDuration: Double(index) * step),
                .group([
                    .sequence([.fadeAlpha(to: 0.9, duration: 0.09),
                               .fadeOut(withDuration: 0.42)]),
                    .sequence([.scale(to: 1.25, duration: 0.12),
                               .scale(to: 0.7, duration: 0.39)])
                ]),
                .removeFromParent()
            ]))
        }

        // And a ring off the middle once the lap is done, sized to the haul. One
        // chest gets a ring, three get a ring you cannot miss - so the reward for
        // having walled in a big awkward yard is legible in the moment it pays out
        // rather than only when you next open the thing.
        let centre = tiles.reduce(CGPoint.zero) { running, tile in
            let point = GridGeometry.pointAtCentre(of: tile)
            return CGPoint(x: running.x + point.x / CGFloat(tiles.count),
                           y: running.y + point.y / CGFloat(tiles.count))
        }

        for index in 0..<max(1, chests) {
            let ring = SKShapeNode(circleOfRadius: side * 0.9)
            ring.position = centre
            ring.fillColor = .clear
            ring.strokeColor = RenderPalette.sealLight
            ring.lineWidth = 3
            ring.alpha = 0
            ring.zPosition = 9
            node.addChild(ring)

            ring.run(.sequence([
                .wait(forDuration: lap + Double(index) * 0.11),
                .group([
                    .sequence([.fadeAlpha(to: 0.85, duration: 0.1),
                               .fadeOut(withDuration: 0.44)]),
                    .scale(to: 3.4, duration: 0.54)
                ]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - Footfalls

    /// A tuft of grass, put down on the same beat the figure lands on.
    ///
    /// The stride is ActorRenderer's, deliberately: the figure rising and the grass
    /// moving are one event drawn twice, and two constants would drift apart within
    /// a week of tuning either.
    ///
    /// Measured by DISTANCE, not by time. A figure held against a wall by a stick
    /// pushed into it is not walking, whatever its input says, and grass appearing
    /// under somebody who is not going anywhere is the exact tell this is meant to
    /// remove.
    private func step(_ actor: Actor, travelling delta: Vec2) {
        let distance = delta.length
        guard distance > 0.0005 else { return }

        // A respawn is not a walk. At full speed a frame covers about six
        // hundredths of a tile, so anything on this scale is somebody being MOVED -
        // and without this the accumulator swallows the whole trip home and then
        // pays it out one tuft per frame, laying a trail of footprints across a map
        // nobody walked over.
        guard distance < ActorRenderer.walkStride * 2 else {
            sinceStep[actor.id] = 0
            return
        }

        var walked = (sinceStep[actor.id] ?? 0) + distance
        guard walked >= ActorRenderer.walkStride else {
            sinceStep[actor.id] = walked
            return
        }

        walked -= ActorRenderer.walkStride
        sinceStep[actor.id] = walked

        let left = !(leftFoot[actor.id] ?? false)
        leftFoot[actor.id] = left

        // Beside the foot rather than under the middle of the figure, and swapping
        // sides each step - a single line of tufts down the centre reads as a
        // dragged sack rather than as somebody walking.
        // Perpendicular to where they are actually GOING, not to where the gun is
        // pointing: on a twin-stick game those are different most of the time, and
        // footprints belong to the feet.
        let heading = delta.normalized()
        let across = Vec2(x: -heading.y, y: heading.x) * (left ? 0.16 : -0.16)

        plant(at: actor.feet + across)
    }

    private func plant(at position: Vec2) {
        let tuft = SKSpriteNode(texture: GrassArt.tuft(for: biomes?.biome(at: position) ?? .plains))
        tuft.size = CGSize(width: GridGeometry.length(ofTiles: 0.42),
                           height: GridGeometry.length(ofTiles: 0.30))
        tuft.position = GridGeometry.point(for: position)
        tuft.anchorPoint = CGPoint(x: 0.5, y: 0.35)

        // Under everything that stands on the ground, over the ground itself.
        tuft.zPosition = 2
        tuft.alpha = 0.85
        tuft.setScale(0.55)
        tuft.zRotation = CGFloat.random(in: -0.3...0.3)

        node.addChild(tuft)

        // Springs up, sways back, settles away. Quick: this is the ghost of a
        // footstep, and grass that hangs about turns a walk into a scar.
        tuft.run(.sequence([
            .group([.scale(to: 1.0, duration: 0.09),
                    .rotate(byAngle: CGFloat.random(in: -0.22...0.22), duration: 0.09)]),
            .wait(forDuration: 0.06),
            .group([.fadeOut(withDuration: 0.34),
                    .scale(to: 0.7, duration: 0.34)]),
            .removeFromParent()
        ]))
    }

    // MARK: - Patching up

    /// Motes rising off somebody who has just healed, as many as the heal was big.
    ///
    /// Two for a portion of health handed back for standing at home, six for a
    /// medkit. Before this the two looked identical, so a quiet minute in your own
    /// base threw up the same fountain as being pulled back from the brink - twelve
    /// times over.
    private func lift(at position: Vec2, share: Double) {
        let origin = GridGeometry.point(for: position)
        let count = max(2, min(6, Int((share * 12).rounded())))

        for index in 0..<count {
            let mote = SKShapeNode(circleOfRadius: CGFloat.random(in: 1.6...3.2))
            mote.fillColor = RenderPalette.placementValid
            mote.strokeColor = .clear
            mote.zPosition = 12
            mote.position = CGPoint(x: origin.x + CGFloat.random(in: -12...12),
                                    y: origin.y + CGFloat.random(in: -8...8))
            node.addChild(mote)

            let rise = CGFloat.random(in: 26...44)
            mote.run(.sequence([
                .wait(forDuration: Double(index) * 0.035),
                .group([.moveBy(x: CGFloat.random(in: -6...6), y: rise, duration: 0.55),
                        .sequence([.wait(forDuration: 0.2),
                                   .fadeOut(withDuration: 0.35)])]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - Being hit

    /// Stars knocked off somebody who has just been shot.
    ///
    /// This is the third thing tried here and the first that is about the HIT
    /// rather than about the person. Tinting the figure white read as a highlight;
    /// tinting it red read as a claim about the character - poisoned, burning, on
    /// the other team - and a spray of red bits, while perfectly clear, is blood in
    /// a game about children raiding each other's forts. A knock throwing off
    /// sparks is the cartoon convention every player already knows, says impact
    /// without saying injury, and is bright yellow on a green map rather than
    /// competing with the health bars for the colour red.
    ///
    /// Sized by the damage - two stars up to seven, which is about the range
    /// between a spent shot at the rim of a blast and a Blaster 6 at arm's length -
    /// so a graze and a hammering do not look alike.
    private func knock(at position: Vec2, hurt: Int) {
        let origin = GridGeometry.point(for: position)
        let count = min(7, 2 + hurt / 9)

        for index in 0..<count {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.28...0.44))
            star.size = CGSize(width: side, height: side)
            star.zPosition = 12
            star.position = CGPoint(x: origin.x + CGFloat.random(in: -5...5),
                                    y: origin.y + CGFloat.random(in: -4...10))

            // Fanned round the whole circle rather than thrown at random, so a
            // burst reads as a single impact rather than as several small ones.
            let angle = (Double(index) / Double(count)) * 2 * .pi
                + Double.random(in: -0.4...0.4)
            let reach = CGFloat.random(in: 14...30)

            node.addChild(star)

            star.setScale(0.4)
            star.zRotation = CGFloat.random(in: 0...(.pi / 2))

            // Out fast and gone: a spark that lingers stops being a spark. The
            // stars grow as they leave and then shrink out, which is what sells
            // them as a flash rather than as objects flying away.
            star.run(.sequence([
                .group([
                    .moveBy(x: cos(angle) * Double(reach),
                            y: sin(angle) * Double(reach), duration: 0.26),
                    .rotate(byAngle: CGFloat.random(in: -1.2...1.2), duration: 0.26),
                    .sequence([.scale(to: 1.15, duration: 0.09),
                               .scale(to: 0.5, duration: 0.17)]),
                    .sequence([.wait(forDuration: 0.12),
                               .fadeOut(withDuration: 0.14)])
                ]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - Jackpots

    /// A burst of gold rising off a machine that has just started paying out.
    ///
    /// Loud on purpose, and the only thing in this game that is. Everything else
    /// that flashes is telling you about something already happening to you - a
    /// hit, a heal, a sale - where this is an INVITATION, thrown up over a machine
    /// that might be forty tiles away, and it has to survive being seen at the edge
    /// of vision by somebody busy doing something else.
    ///
    /// It rises rather than scattering. Sparks fly out and settle; a fountain goes
    /// up and keeps going, which is the shape of a thing that is still happening
    /// rather than a thing that happened.
    /// A confetti popper going off (Nov 2026): a burst of little coloured
    /// papers flung out, tumbling and falling as they fade.
    func confetti(at position: Vec2) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)
        let reach = GridGeometry.length(ofTiles: GameConfig.Popper.peopleRadius)

        for _ in 0..<26 {
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.12...0.2))
            let bit = SKSpriteNode(color: RenderPalette.confetti.randomElement() ?? .white,
                                   size: CGSize(width: side, height: side * 0.55))
            bit.zPosition = 14
            bit.position = origin
            bit.zRotation = CGFloat.random(in: 0...(2 * .pi))
            node.addChild(bit)

            let angle = CGFloat.random(in: 0...(2 * .pi))
            let out = reach * CGFloat.random(in: 0.5...1.1)
            let burst = SKAction.moveBy(x: cos(angle) * out, y: sin(angle) * out + reach * 0.35,
                                        duration: 0.22)
            burst.timingMode = .easeOut
            let fall = SKAction.moveBy(x: CGFloat.random(in: -8...8), y: -reach * 0.6, duration: 0.6)
            fall.timingMode = .easeIn

            bit.run(.sequence([
                .group([
                    .sequence([burst, fall]),
                    .rotate(byAngle: CGFloat.random(in: -8...8), duration: 0.82),
                    .sequence([.wait(forDuration: 0.45), .fadeOut(withDuration: 0.37)])
                ]),
                .removeFromParent()
            ]))
        }
    }

    /// The win (Nov 2026): two confetti pops at the winner and a shower of
    /// confetti raining down over the whole screen around them, for the couple
    /// of seconds before the results card comes up. See GameScene.beginVictory.
    func victory(at position: Vec2) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)
        let tile = GridGeometry.length(ofTiles: 1)

        confetti(at: position)
        node.run(.sequence([.wait(forDuration: 0.3),
                            .run { [weak self] in self?.confetti(at: position) }]))

        for index in 0..<110 {
            let side = tile * CGFloat.random(in: 0.14...0.24)
            let bit = SKSpriteNode(color: RenderPalette.confetti.randomElement() ?? .white,
                                   size: CGSize(width: side, height: side * 0.55))
            bit.zPosition = 30
            bit.alpha = 0
            bit.position = CGPoint(x: origin.x + tile * CGFloat.random(in: -9...9),
                                   y: origin.y + tile * CGFloat.random(in: 6...8))
            bit.zRotation = CGFloat.random(in: 0...(2 * .pi))
            node.addChild(bit)

            let drop = tile * CGFloat.random(in: 12...15)
            let time = Double.random(in: 2.2...3.2)
            let sway = tile * CGFloat.random(in: 0.4...0.9)
            let swing = SKAction.sequence([
                Motion.eased(.moveBy(x: sway, y: 0, duration: 0.45), Motion.inOut),
                Motion.eased(.moveBy(x: -sway, y: 0, duration: 0.45), Motion.inOut)
            ])
            bit.run(.sequence([
                .wait(forDuration: Double(index) * 0.016),
                .group([
                    .fadeIn(withDuration: 0.1),
                    .moveBy(x: 0, y: -drop, duration: time),
                    .repeat(swing, count: Int(time / 0.9) + 1),
                    .rotate(byAngle: CGFloat.random(in: -9...9), duration: time),
                    .sequence([.wait(forDuration: time - 0.4), .fadeOut(withDuration: 0.4)])
                ]),
                .removeFromParent()
            ]))
        }
    }

    /// Fireworks going off (Nov 2026). An explosion first and a firework
    /// show on top of it: a huge flat-art blast where it hit (the bomb's look,
    /// bigger, in the rocket's lilac), two shockwave rings racing out, hot
    /// streaks flung across the ground, smoke rolling up - then four bursts of
    /// glowing streaks going off one after another all over the blast, shedding
    /// glitter, and a long crackle of glints. GameScene shakes the screen.
    /// Heath: "the firework should feel more spectacular and like an
    /// explosion". Then (Nov 2026) "more colourful and playful": the bursts are two colours each and there are five, the
    /// smoke is candy coloured, coloured stars tumble out and the crackle
    /// twinkles in every colour.
    func fireworks(at position: Vec2) {
        guard !isOff else { return }
        let ground = GridGeometry.point(for: position)
        let tile = GridGeometry.length(ofTiles: 1)
        let reach = GridGeometry.length(ofTiles: GameConfig.Fireworks.peopleRadius)
        let lilac = SKColor(red: 0.78, green: 0.66, blue: 1, alpha: 1)
        let pink = SKColor(red: 1, green: 0.38, blue: 0.56, alpha: 1)
        let pale = SKColor(red: 0.92, green: 0.9, blue: 1, alpha: 1)
        let indigo = SKColor(red: 0.55, green: 0.6, blue: 1, alpha: 1)
        let yellow = SKColor(red: 1, green: 0.88, blue: 0.3, alpha: 1)
        let teal = SKColor(red: 0.25, green: 0.9, blue: 0.7, alpha: 1)
        let sky = SKColor(red: 0.4, green: 0.75, blue: 1, alpha: 1)
        let orange = SKColor(red: 1, green: 0.62, blue: 0.25, alpha: 1)
        let green = SKColor(red: 0.45, green: 0.95, blue: 0.45, alpha: 1)
        let rainbow = RenderPalette.confetti

        // 1. The light: a huge additive flash.
        let flash = glow(at: ground, size: reach * 3.2, colour: pale)
        flash.run(.sequence([.group([.scale(to: 1.2, duration: 0.25), .fadeOut(withDuration: 0.35)]),
                             .removeFromParent()]))

        // 2. The blast itself, in the house style: a fat outlined ball of
        // light that punches out and is gone. (A spiky starburst was tried
        // and dropped, Nov 2026: Heath, "go back to what was had before".)
        let core = SKShapeNode(circleOfRadius: reach * 0.8)
        core.position = ground
        core.fillColor = lilac
        core.strokeColor = .black
        core.lineWidth = GridGeometry.length(ofTiles: 0.16)
        core.zPosition = 20
        core.setScale(0.25)
        let middle = SKShapeNode(circleOfRadius: reach * 0.55)
        middle.fillColor = pink
        middle.strokeColor = .clear
        core.addChild(middle)
        let hot = SKShapeNode(circleOfRadius: reach * 0.3)
        hot.fillColor = .white
        hot.strokeColor = .clear
        core.addChild(hot)
        node.addChild(core)
        let punch = SKAction.scale(to: 1.3, duration: 0.2)
        punch.timingMode = .easeOut
        core.run(.sequence([.group([punch, .sequence([.wait(forDuration: 0.1), .fadeOut(withDuration: 0.22)])]),
                            .removeFromParent()]))

        // 3. Two shockwave rings racing out.
        for (index, colour) in [SKColor.white, lilac].enumerated() {
            let ring = SKShapeNode(circleOfRadius: reach * 0.5)
            ring.position = ground
            ring.fillColor = .clear
            ring.strokeColor = colour
            ring.lineWidth = tile * 0.28
            ring.zPosition = 19
            ring.setScale(0.3)
            ring.alpha = 0
            node.addChild(ring)
            let grow = SKAction.scale(to: 2.6, duration: 0.42)
            grow.timingMode = .easeOut
            ring.run(.sequence([.wait(forDuration: Double(index) * 0.09),
                                .fadeAlpha(to: 0.95, duration: 0.02),
                                .group([grow, .fadeOut(withDuration: 0.42)]),
                                .removeFromParent()]))
        }

        // 4. Hot streaks flung across the ground.
        for index in 0..<30 {
            let angle = CGFloat(index) / 30 * 2 * .pi + CGFloat.random(in: -0.1...0.1)
            let colour = index % 4 == 0 ? pale : rainbow[index % rainbow.count]
            let streak = streakNode(at: ground, angle: angle, length: tile * 1.4, colour: colour)
            let out = reach * CGFloat.random(in: 1.1...1.6)
            let fly = SKAction.moveBy(x: cos(angle) * out, y: sin(angle) * out, duration: 0.32)
            fly.timingMode = .easeOut
            streak.run(.sequence([.group([fly, .scaleX(to: 0.2, duration: 0.4),
                                          .sequence([.wait(forDuration: 0.15), .fadeOut(withDuration: 0.25)])]),
                                  .removeFromParent()]))
        }

        // 5. Smoke rolling up and away.
        let candy = [SKColor(red: 0.62, green: 0.48, blue: 0.85, alpha: 1),
                     SKColor(red: 0.85, green: 0.5, blue: 0.72, alpha: 1),
                     SKColor(red: 0.45, green: 0.7, blue: 0.8, alpha: 1)]
        for index in 0..<9 {
            let puff = SKSpriteNode(texture: GlowArt.pool)
            let side = reach * CGFloat.random(in: 0.7...1.1)
            puff.size = CGSize(width: side, height: side)
            puff.position = CGPoint(x: ground.x + CGFloat.random(in: -reach * 0.5...reach * 0.5),
                                    y: ground.y + CGFloat.random(in: -reach * 0.3...reach * 0.3))
            puff.color = candy[index % candy.count]
            puff.colorBlendFactor = 1
            puff.alpha = 0
            puff.zPosition = 13
            puff.setScale(0.5)
            node.addChild(puff)
            puff.run(.sequence([.wait(forDuration: 0.12),
                                .fadeAlpha(to: 0.55, duration: 0.1),
                                .group([.scale(to: 1.5, duration: 1.1),
                                        .moveBy(x: CGFloat.random(in: -tile...tile), y: tile * 1.2, duration: 1.1),
                                        .fadeOut(withDuration: 1.1)]),
                                .removeFromParent()]))
        }

        // 6. The show: five bursts going off across the blast, one after
        // another, each two colours.
        let bursts: [(dx: CGFloat, dy: CGFloat, colour: SKColor, second: SKColor, delay: Double, size: CGFloat)] = [
            (0, tile * 0.6, lilac, yellow, 0.12, 1.25),
            (-reach * 0.65, tile * 1.2, pink, sky, 0.24, 0.85),
            (reach * 0.65, tile * 1.0, teal, orange, 0.34, 0.85),
            (0, tile * 2.4, indigo, pink, 0.46, 1.0),
            (reach * 0.3, tile * 1.8, green, lilac, 0.6, 0.7)
        ]
        for burst in bursts {
            let centre = CGPoint(x: ground.x + burst.dx, y: ground.y + burst.dy)
            let size = reach * burst.size

            let pop = glow(at: centre, size: tile * 2.6, colour: .white)
            pop.alpha = 0
            pop.run(.sequence([.wait(forDuration: burst.delay), .fadeAlpha(to: 1, duration: 0.03),
                               .group([.scale(to: 1.4, duration: 0.2), .fadeOut(withDuration: 0.25)]),
                               .removeFromParent()]))

            let count = 36
            for index in 0..<count {
                let angle = CGFloat(index) / CGFloat(count) * 2 * .pi + CGFloat.random(in: -0.06...0.06)
                let out = size * CGFloat.random(in: 0.85...1.05)
                let colour = index % 2 == 0 ? burst.colour : burst.second
                let streak = streakNode(at: centre, angle: angle, length: tile * 1.0, colour: colour)
                streak.alpha = 0
                let fling = SKAction.moveBy(x: cos(angle) * out, y: sin(angle) * out, duration: 0.5)
                fling.timingMode = .easeOut
                let fall = SKAction.moveBy(x: 0, y: -tile * 0.9, duration: 0.7)
                fall.timingMode = .easeIn
                streak.run(.sequence([
                    .wait(forDuration: burst.delay),
                    .fadeIn(withDuration: 0.03),
                    .group([.sequence([fling, fall]),
                            .sequence([.wait(forDuration: 0.35), .scaleX(to: 0.25, duration: 0.5)]),
                            .sequence([.wait(forDuration: 0.6), .fadeOut(withDuration: 0.6)])]),
                    .removeFromParent()
                ]))

                guard index % 3 == 0 else { continue }
                for drop in 0..<4 {
                    let along = CGFloat(drop + 1) / 5
                    let at = CGPoint(x: centre.x + cos(angle) * out * along,
                                     y: centre.y + sin(angle) * out * along)
                    let bit = glow(at: at, size: tile * 0.15, colour: rainbow.randomElement() ?? colour)
                    bit.alpha = 0
                    bit.run(.sequence([
                        .wait(forDuration: burst.delay + 0.5 * Double(along) + 0.1),
                        .fadeAlpha(to: 1, duration: 0.02),
                        .group([.moveBy(x: 0, y: -tile * 0.5, duration: 0.6),
                                .sequence([.fadeAlpha(to: 0.3, duration: 0.1), .fadeAlpha(to: 0.9, duration: 0.1),
                                           .fadeOut(withDuration: 0.4)])]),
                        .removeFromParent()
                    ]))
                }
            }
        }

        // 7. The fun bit: fat coloured stars tumbling out of the blast,
        // bouncing up and dropping away, spinning as they go.
        for index in 0..<12 {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side = tile * CGFloat.random(in: 0.38...0.55)
            star.size = CGSize(width: side, height: side)
            star.color = rainbow[(index * 3) % rainbow.count]
            star.colorBlendFactor = 0.85
            star.position = ground
            star.zPosition = 21
            star.setScale(0.2)
            star.alpha = 0
            node.addChild(star)
            let angle = CGFloat(index) / 12 * 2 * .pi + CGFloat.random(in: -0.2...0.2)
            let out = reach * CGFloat.random(in: 0.9...1.5)
            let rise = SKAction.moveBy(x: cos(angle) * out * 0.6, y: sin(angle) * out * 0.6 + tile * 1.1, duration: 0.3)
            rise.timingMode = .easeOut
            let drop = SKAction.moveBy(x: cos(angle) * out * 0.4, y: -tile * 1.4, duration: 0.45)
            drop.timingMode = .easeIn
            let pop = SKAction.scale(to: 1.2, duration: 0.12)
            pop.timingMode = .easeOut
            star.run(.sequence([
                .wait(forDuration: 0.06),
                .fadeIn(withDuration: 0.02),
                .group([.sequence([rise, drop]),
                        .sequence([pop, .scale(to: 0.9, duration: 0.08), .wait(forDuration: 0.4),
                                   .scale(to: 0.3, duration: 0.25)]),
                        .rotate(byAngle: CGFloat(index % 2 == 0 ? 1 : -1) * .pi * 2.5, duration: 0.75),
                        .sequence([.wait(forDuration: 0.5), .fadeOut(withDuration: 0.25)])]),
                .removeFromParent()
            ]))
        }

        // 8. The crackle: glints in every colour popping all over as it dies away.
        for index in 0..<28 {
            let angle = CGFloat.random(in: 0...(2 * .pi))
            let away = reach * CGFloat.random(in: 0.3...1.3)
            let glint = SKSpriteNode(texture: ImpactArt.star)
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.18...0.3))
            glint.size = CGSize(width: side, height: side)
            glint.position = CGPoint(x: ground.x + cos(angle) * away, y: ground.y + sin(angle) * away + tile * 0.6)
            if index % 3 != 0 {
                glint.color = rainbow[index % rainbow.count]
                glint.colorBlendFactor = 0.7
            }
            glint.zPosition = 16
            glint.alpha = 0
            glint.setScale(0.3)
            node.addChild(glint)
            glint.run(.sequence([
                .wait(forDuration: Double.random(in: 0.7...1.3)),
                .group([.fadeIn(withDuration: 0.04), .scale(to: 1.15, duration: 0.07)]),
                .group([.fadeOut(withDuration: 0.16), .scale(to: 0.4, duration: 0.16)]),
                .removeFromParent()
            ]))
        }
    }

    /// A glowing streak pointing along `angle`, for the firework.
    private func streakNode(at point: CGPoint, angle: CGFloat, length: CGFloat,
                            colour: SKColor) -> SKSpriteNode {
        let streak = SKSpriteNode(texture: GlowArt.pool)
        streak.size = CGSize(width: length, height: length * 0.18)
        streak.zRotation = angle
        streak.color = colour
        streak.colorBlendFactor = 1
        streak.blendMode = .add
        streak.position = point
        streak.zPosition = 15
        node.addChild(streak)
        return streak
    }

    /// A soft additive glow, for the firework.
    private func glow(at point: CGPoint, size: CGFloat, colour: SKColor) -> SKSpriteNode {
        let sprite = SKSpriteNode(texture: GlowArt.pool)
        sprite.size = CGSize(width: size, height: size)
        sprite.position = point
        sprite.color = colour
        sprite.colorBlendFactor = 1
        sprite.blendMode = .add
        sprite.zPosition = 15
        node.addChild(sprite)
        return sprite
    }

    func jackpot(at position: Vec2) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)

        for index in 0..<14 {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.3...0.5))

            star.size = CGSize(width: side, height: side)
            star.color = RenderPalette.treasure
            star.colorBlendFactor = 0.55
            star.zPosition = 14
            star.position = CGPoint(x: origin.x + CGFloat.random(in: -26...26),
                                    y: origin.y + CGFloat.random(in: -10...10))

            node.addChild(star)

            star.setScale(0.4)
            star.run(.sequence([
                .wait(forDuration: Double(index) * 0.035),
                .group([
                    .moveBy(x: CGFloat.random(in: -18...18),
                            y: CGFloat.random(in: 60...110),
                            duration: 0.75),
                    .rotate(byAngle: CGFloat.random(in: -2...2), duration: 0.75),
                    .sequence([
                        .scale(to: 1.1, duration: 0.2),
                        .wait(forDuration: 0.2),
                        .scale(to: 0.5, duration: 0.35)
                    ]),
                    .sequence([
                        .wait(forDuration: 0.35),
                        .fadeOut(withDuration: 0.4)
                    ])
                ]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - Gas arriving

    /// The puff a stink bomb makes on landing.
    ///
    /// The cloud that follows is state and is drawn from the world; this is the
    /// instant, which state cannot show. A cloud that simply faded up would read as
    /// fog rolling in, where a burst reads as something having been thrown - and
    /// the difference matters because one of those is a thing you should be
    /// backing away from.
    func burst(at position: Vec2) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)

        for index in 0..<10 {
            let puff = SKSpriteNode(texture: GlowArt.pool)
            let side = GridGeometry.length(ofTiles: Double.random(in: 0.5...0.9))

            puff.size = CGSize(width: side, height: side)
            puff.color = RenderPalette.gas
            puff.colorBlendFactor = 1
            puff.alpha = 0.8
            puff.position = origin
            puff.zPosition = 11
            node.addChild(puff)

            // Thrown outwards and slowing, which is what a gas does and a spark
            // does not - so this and the impact stars cannot be confused for one
            // another even though both are a handful of things leaving a point.
            let angle = (Double(index) / 10) * 2 * .pi + Double.random(in: -0.3...0.3)
            let reach = CGFloat.random(in: 16...30)

            puff.run(.sequence([
                .group([
                    .move(by: CGVector(dx: cos(angle) * Double(reach),
                                       dy: sin(angle) * Double(reach)),
                          duration: 0.5),
                    .scale(to: 1.6, duration: 0.5),
                    .fadeOut(withDuration: 0.5)
                ]),
                .removeFromParent()
            ]))
        }
    }

    // MARK: - Kills

    /// The ring left where somebody went down.
    ///
    /// Everyone gets it, because a kill anywhere on screen is worth knowing
    /// about. It used to carry the points the kill paid too; those went in Oct
    /// 2026 - floating score numbers were noise.
    func mark(killAt position: Vec2, mine: Bool) {
        guard !isOff else { return }
        let origin = GridGeometry.point(for: position)

        let ring = SKShapeNode(circleOfRadius: GridGeometry.length(ofTiles: 0.5))
        ring.strokeColor = mine ? RenderPalette.countBadge : SKColor(white: 1, alpha: 0.7)
        ring.lineWidth = 3
        ring.fillColor = .clear
        ring.position = origin
        ring.zPosition = 13
        node.addChild(ring)

        ring.run(.sequence([
            .group([.scale(to: 2.6, duration: 0.34), .fadeOut(withDuration: 0.34)]),
            .removeFromParent()
        ]))
    }

    /// A damage number popping off somebody you hit.
    ///
    /// In the title screen's lettering - white, black outline, held still -
    /// so it belongs to the same game as the logo rather than looking like a debug
    /// readout. Each one is drawn once and kept; a match only ever needs a few
    /// dozen different numbers.
    ///
    /// Bigger hits come up a little bigger. Numbers step sideways in turn so a
    /// burst of shots fans out rather than stacking into one unreadable blob.
    func damage(at position: Vec2, amount: Int) {
        guard !isOff else { return }
        guard amount > 0 else { return }

        let art: (texture: SKTexture, size: CGSize)
        if let cached = damageArt[amount] {
            art = cached
        } else {
            art = LogoArt.make("\(amount)", size: 19, bounce: false)
            damageArt[amount] = art
        }

        let origin = GridGeometry.point(for: position)
        let sideways = EffectsRenderer.damageFan[damageStep % EffectsRenderer.damageFan.count]
        damageStep += 1

        let label = SKSpriteNode(texture: art.texture, size: art.size)
        label.position = CGPoint(x: origin.x + sideways,
                                 y: origin.y + GridGeometry.length(ofTiles: 0.7))
        label.zPosition = 15
        node.addChild(label)

        let peak = 1.1 + min(0.4, CGFloat(amount) / 100)
        label.setScale(0.4)
        label.run(.sequence([
            .scale(to: peak, duration: 0.08),
            .scale(to: 1.0, duration: 0.08),
            .group([.moveBy(x: sideways * 0.4, y: 22, duration: 0.55),
                    .sequence([.wait(forDuration: 0.25), .fadeOut(withDuration: 0.3)])]),
            .removeFromParent()
        ]))
    }

    /// Each damage number's sideways step, in turn.
    private static let damageFan: [CGFloat] = [-8, 7, -3, 10, -11, 4]
    private var damageStep = 0
    private var damageArt: [Int: (texture: SKTexture, size: CGSize)] = [:]
}
