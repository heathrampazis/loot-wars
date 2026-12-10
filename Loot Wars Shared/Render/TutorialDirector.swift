//
//  TutorialDirector.swift
//  Loot Wars
//
//  The tutorial match (Dec 2026, 3D only). Heath: "a tutorial match for the
//  first game upon loading. It should tell the player what to do and hold the
//  players hand, introducing them to key aspects of the game. The game should
//  be rigged and super easy, planting certain items etc to introduce the
//  player to certain mechanics. It should slow down, have text prompts appear
//  and guide the player. At the end of the game it should let the player be
//  free to play the ending phase of the game, where the bots are on super easy
//  difficulty." Not skippable.
//
//  Your first 3D match. The bots play on among themselves but leave you be
//  (World.sparesLocal), and the match clock is held while the lessons run.
//  One step at a time, each waiting until you have done it, with a prompt at
//  the top of the screen and an arrow on the map (Stage3D.guide):
//
//    move - build your base - open a crate and take its gear - heal - shoot
//    a target - a crate with bombs in it - blow a hole in an enemy base (ringed
//    in its colour) - take its flag - break its chest open - a few tickets from
//    a kiosk by your base - buy something there - meet your own chest
//
//  Nothing just appears: gear and the bombs come out of crates (their rolls
//  swapped for the lesson's), tickets out of the kiosk. Then it lets go at the
//  end of the match: the field thinned to three rivals on their last lives,
//  on Easy, the bots pushing to win. Heath on the first cut: "the order is
//  wrong ... there needs to be players ... the kiosk closer and not have items
//  just spawn"; on the second: "take you closer to the end of the game. it
//  shouldnt make you collect so many tokens ... the raiding needs to be more
//  obvious and opening chests should maybe come later".
//
//  Done from the app side through the World's own API; Core gained a plain
//  crate spawn, a bomb-grace waiver and sparesLocal.
//

import SpriteKit
import UIKit

final class TutorialDirector {

    /// The prompt, for GameScene to hang under the match panel.
    let prompt = TutorialPromptNode()
    /// A slow moment, for the big beats - GameScene's slow motion.
    var slow: ((TimeInterval) -> Void)?
    /// The lessons are over and the match is yours.
    private(set) var isFree = false

    private enum Step {
        case welcome, move, home, ownChest, crate, loot, heal, shoot
        case bombCrate, blast, flag, raidChest, tickets, shop, free
    }

    private var step: Step?
    private var stepAt: Double = 0
    private var clock: Double = 0
    private var started = false
    private var lastElapsed: Double?
    /// Bots stood still for a lesson - the target, the base being raided.
    private var parked: [ActorID: AIState] = [:]

    // What each step planted or is watching.
    private var target: Vec2?
    private var dummy: ActorID?
    private var crate: LootboxID?
    private var cratePlace: Vec2?
    /// What the planted crate gives, in place of its own roll.
    private var crateGift: [Pickup] = []
    private var myChest: ChestID?
    private var nearChestSince: Double?
    private var healthBefore = 0
    private var raidTeam: TeamID?
    private var raidWalls: [GridPoint] = []
    private var raidChest: ChestID?
    private var crackedAt: Double?
    private var kiosk: ArcadeID?
    private var payoutAt: Double = 0
    /// The tickets still to come out of the kiosk, a handful at a time.
    private var ticketsOwed: [Int] = []
    private var ticketTarget = 0
    /// Where you stood when the lessons began - for noticing you have already
    /// set off.
    private var startedAt: Vec2?

    /// Whether this match is the tutorial: your first in 3D.
    static var wanted: Bool { Stage3D.wanted && !Prefs.tutorialDone }

    // MARK: - Every frame

    /// - Parameter live: the match is under way - after GO, before the end.
    func update(world: World, events: [WorldEvent], dt: TimeInterval, live: Bool) {
        clock += dt
        guard live, let me = world.localPlayer else { return }

        if !started {
            started = true
            startedAt = me.position
            world.sparesLocal = true
            kiosk = placeKiosk(world: world, me: me)
        }
        if !isFree {
            // The clock is held: the match is made longer by whatever time
            // has passed.
            if let last = lastElapsed { world.duration += world.elapsed - last }
            lastElapsed = world.elapsed
        }

        guard let step else {
            enter(.welcome, world: world, me: me)
            return
        }
        let age = clock - stepAt
        let mine = world.localPlayerID

        switch step {
        // Each step also passes the moment you have already done what it asks,
        // so the prompts keep up with somebody running ahead of them.
        case .welcome:
            if age > 3.6 || moved(me) > 1.5 { enter(.move, world: world, me: me) }

        case .move:
            if let target, (me.position - target).length < 1.3 || moved(me) > 4 {
                done(.home, world: world, me: me)
            }

        case .home:
            // The arrow is on the nearest square of wall still to go up - the
            // same plan the markers on the ground show, which moves as you
            // build - and the step is done the moment the base is shut.
            let base = world.enclosure(of: me.team)
            if base.isSealed {
                done(.crate, world: world, me: me)
            } else {
                let gaps = world.recommendedWalls(for: me.team, walls: base.ownWalls,
                                                  towardsMiddle: me.autoChores,
                                                  following: me.autoChores ? me.assistFollowing : nil)
                let next = gaps.min { ($0.center - me.position).length < ($1.center - me.position).length }
                Stage3D.shared.guide = next?.center ?? world.claim(for: me.team)?.centreTile.center
            }
            if age > 60 { done(.crate, world: world, me: me) }

        case .ownChest:
            if let id = myChest, world.reachableChest(for: me)?.id == id {
                if nearChestSince == nil { nearChestSince = clock }
            }
            if let since = nearChestSince, clock - since > 2.5 { done(.free, world: world, me: me) }
            if age > 10 { done(.free, world: world, me: me) }

        case .crate:
            if opened(world) { done(.loot, world: world, me: me) }

        case .loot:
            let left = cratePlace.map { spot in
                world.groundItems.values.contains { ($0.position - spot).length < 2.2 }
            } ?? false
            if !left || age > 9 { done(.heal, world: world, me: me) }

        case .heal:
            if me.health > healthBefore { done(.shoot, world: world, me: me) }

        case .shoot:
            if let dummy, let foe = world.actors[dummy], foe.isAlive {
                Stage3D.shared.guide = foe.position
            } else {
                slow?(1.2)
                done(.bombCrate, world: world, me: me)
            }

        case .bombCrate:
            if opened(world) {
                Stage3D.shared.guide = cratePlace
                prompt.show("Pick up the bombs", detail: "Bombs blow holes in walls")
            }
            if me.inventory.count(of: .bomb) > 0 { done(.blast, world: world, me: me) }

        case .blast:
            let broken = raidWalls.contains { world.map[$0].blockOwner != raidTeam }
            if broken {
                slow?(1.0)
                done(.flag, world: world, me: me)
            } else if me.inventory.count(of: .bomb) == 0, crate == nil, world.bombs.isEmpty, age > 2 {
                // Missed, and out of bombs: another crate with one in it.
                plantCrate(near: me.position, toward: raidCentre(world) ?? me.position, giving: [.item(.bomb)],
                           world: world)
            } else if crate != nil, opened(world) {
                crate = nil
            }

        case .flag:
            for event in events {
                if case .flagCaptured(_, let taker) = event, taker == mine {
                    slow?(1.2)
                    done(.raidChest, world: world, me: me)
                    return
                }
            }
            if let team = raidTeam, !world.hasFlag(team) { done(.raidChest, world: world, me: me) }
            if age > 40 { done(.raidChest, world: world, me: me) }

        case .raidChest:
            for event in events {
                if case .chestCracked = event, crackedAt == nil {
                    crackedAt = clock
                    slow?(1.0)
                    Stage3D.shared.guide = nil
                    prompt.show("Grab the loot!", detail: "Everything in their chest is yours now")
                }
            }
            var gone = true
            if let id = raidChest, let chest = world.chests[id] {
                gone = chest.contents.slots.allSatisfy { stack in stack == nil }
            }
            if gone, crackedAt == nil { crackedAt = clock }
            if let at = crackedAt, clock - at > 4 { done(.tickets, world: world, me: me) }
            if age > 45 { done(.tickets, world: world, me: me) }

        case .tickets:
            // Three handfuls out of the kiosk, just enough for a bandage, rather
            // than standing about while it pays out one at a time.
            if !ticketsOwed.isEmpty, clock - payoutAt > 0.45, let id = kiosk,
               let machine = world.arcades[id], let spot = world.freeSpot(around: machine) {
                payoutAt = clock
                world.spawnGroundItem(.token(ticketsOwed.removeFirst()), at: spot, from: machine.centre)
            }
            if (ticketsOwed.isEmpty && me.tokens >= ticketTarget) || age > 25 {
                done(.shop, world: world, me: me)
            }

        case .shop:
            for event in events {
                if case .purchase(_, let buyer) = event, buyer == mine {
                    done(.ownChest, world: world, me: me)
                    return
                }
            }

        case .free:
            if age > 5 { prompt.dismiss() }
        }
    }

    // MARK: - Steps

    private func done(_ next: Step, world: World, me: Actor) {
        prompt.tick()
        SoundPlayer.shared.play(.collect)
        enter(next, world: world, me: me)
    }

    private func enter(_ next: Step, world: World, me: Actor) {
        step = next
        stepAt = clock
        Stage3D.shared.guide = nil
        if ![Step.bombCrate, .blast, .flag, .raidChest].contains(next) { Stage3D.shared.guideArea = nil }
        let centre = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
        let home = world.claim(for: me.team)?.centreTile.center ?? me.position

        switch next {
        case .welcome:
            prompt.show("Welcome to Loot Wars!", detail: "Let's learn how to play")

        case .move:
            let spot = clearSpot(near: toward(me.position, centre, 4), in: world)
            target = spot
            Stage3D.shared.guide = spot
            prompt.show("Walk to the arrow", detail: "Use the left stick to move")

        case .home:
            prompt.show("Build your base", detail: "Walk along the outline - your walls go up as you go")

        case .ownChest:
            // A chest of your own, in your base.
            if let id = placeChest(for: me.team, in: world, avoiding: home) {
                myChest = id
                if var chest = world.chests[id] {
                    _ = chest.contents.add(.bandage)
                    world.chests[id] = chest
                }
                Stage3D.shared.guide = world.chests[id]?.position
            }
            prompt.show("This is your chest", detail: "Keep spare gear in it - raiders will come for it")

        case .crate:
            let helmet = HelmetTier(rawValue: max(me.helmet.rawValue + 1, HelmetTier.epic.rawValue)) ?? .epic
            let blaster = BlasterTier(rawValue: min(me.blaster.rawValue + 1, 4)) ?? .two
            plantCrate(near: me.position, toward: centre,
                       giving: [.item(.helmet(helmet)), .item(.blaster(blaster)), .item(.bandage)], world: world)
            Stage3D.shared.guide = cratePlace
            prompt.show("Open the crate", detail: "Walk up to it - it opens by itself")

        case .loot:
            Stage3D.shared.guide = cratePlace
            prompt.show("Grab your loot", detail: "Walk over it - better gear goes straight on")

        case .heal:
            var player = me
            player.health = max(1, player.maxHealth / 2)
            world.actors[me.id] = player
            healthBefore = player.health
            slow?(0.8)
            prompt.show("Ouch - you're hurt!", detail: "Tap the bandage on your bar to heal")

        case .shoot:
            // A bot from another base, stood in front of you at a third of
            // its health and held still.
            let bots = world.actors.values.filter { $0.id != world.localPlayerID && $0.isAlive && $0.ai != nil }
            if let foe = bots.min(by: { ($0.position - me.position).length < ($1.position - me.position).length }) {
                park(foe.id, world: world)
                var placed = world.actors[foe.id] ?? foe
                placed.position = clearSpot(near: toward(me.position, centre, 4.5), in: world)
                placed.health = max(1, placed.maxHealth / 3)
                world.actors[foe.id] = placed
                dummy = foe.id
                Stage3D.shared.guide = placed.position
            }
            prompt.show("Shoot the enemy!", detail: "Use the right stick to aim and fire")

        case .bombCrate:
            world.bombGraceWaived = true
            pickRaidTarget(world: world, me: me)
            markRaidBase(world)
            plantCrate(near: me.position, toward: raidCentre(world) ?? centre,
                       giving: [.item(.bomb), .item(.bomb)], world: world)
            Stage3D.shared.guide = cratePlace
            prompt.show("Time to raid!", detail: "Open the crate - inside is how you get into the \(raidName) base")

        case .blast:
            crate = nil
            buildRaidTarget(world: world, me: me)
            let nearest = raidWalls.min { ($0.center - me.position).length < ($1.center - me.position).length }
            Stage3D.shared.guide = nearest?.center
            markRaidBase(world)
            slow?(0.8)
            prompt.show("Raid the \(raidName) base!", detail: "Aim at the arrow on their wall, then tap the bomb button")

        case .flag:
            Stage3D.shared.guide = raidTeam.flatMap { world.flagPosition(of: $0) }
            prompt.show("Take the \(raidName) flag", detail: "Stand by it until it's yours")

        case .raidChest:
            crackedAt = nil
            Stage3D.shared.guide = raidChest.flatMap { world.chests[$0]?.position }
            prompt.show("Now raid their chest", detail: "Shoot it open and grab what falls out")

        case .tickets:
            // Enough for a bandage, and never fewer than three - in three handfuls.
            let need = max(3, (ShopSystem.price(of: .bandage) ?? 9) - me.tokens)
            ticketsOwed = [need / 3, need / 3, need - 2 * (need / 3)].filter { $0 > 0 }
            ticketTarget = me.tokens + need
            payoutAt = clock
            Stage3D.shared.guide = kiosk.flatMap { world.arcades[$0]?.centre }
            prompt.show("Collect tickets", detail: "Kiosks pay out tickets - grab them")

        case .shop:
            Stage3D.shared.guide = kiosk.flatMap { world.arcades[$0]?.centre }
            prompt.show("Buy something", detail: "Tap the kiosk to open the shop")

        case .free:
            isFree = true
            Prefs.tutorialDone = true
            world.sparesLocal = false
            unparkAll(world)
            world.difficulty = .easy
            // The end of the match from here: the pacing clock nearly run, and
            // the field thinned to the last few, who push to win.
            world.duration = max(1, world.elapsed / 0.92)
            let left = thinField(world: world, me: me)
            slow?(1.0)
            prompt.show("Final battle!", detail: "\(left) left - be the last one standing")
        }
    }

    /// How many rivals are left for the final battle.
    private static let finalRivals = 3

    /// Takes everybody out but the few nearest you - quietly, off screen - and
    /// leaves those on their last life. Returns how many are left.
    private func thinField(world: World, me: Actor) -> Int {
        let rivals = world.actors.values
            .filter { $0.id != world.localPlayerID && !$0.isOut }
            .sorted { ($0.position - me.position).length < ($1.position - me.position).length }
        for (index, rival) in rivals.enumerated() {
            if index >= TutorialDirector.finalRivals {
                world.retire(rival.id)
            } else if var actor = world.actors[rival.id], let lives = actor.livesLeft, lives > 1 {
                actor.livesLeft = 1
                world.actors[rival.id] = actor
            }
        }
        return min(rivals.count, TutorialDirector.finalRivals)
    }

    // MARK: - Rigging

    private func park(_ id: ActorID, world: World) {
        guard var actor = world.actors[id], let brain = actor.ai else { return }
        parked[id] = brain
        actor.ai = nil
        world.actors[id] = actor
    }

    private func unparkAll(_ world: World) {
        for (id, brain) in parked {
            guard var actor = world.actors[id] else { continue }
            actor.ai = brain
            world.actors[id] = actor
        }
        parked.removeAll()
    }

    /// How far you have walked from where the lessons began.
    private func moved(_ me: Actor) -> Double {
        startedAt.map { (me.position - $0).length } ?? 0
    }

    /// A crate on clear ground a few steps from `from`, toward `to` - never in
    /// anybody's base - which gives `gift` in place of its own roll when it
    /// opens.
    private func plantCrate(near from: Vec2, toward to: Vec2, giving gift: [Pickup], world: World) {
        let spot = clearSpot(near: toward(from, to, 3), in: world, outsideBases: true)
        let tile = GridPoint(containing: spot)
        crate = world.spawnCrate(at: tile)
        cratePlace = tile.center
        crateGift = gift
    }

    /// Whether the planted crate has just opened - and if so, its roll is
    /// swapped for the lesson's gift, coming out of it where it stood.
    private func opened(_ world: World) -> Bool {
        guard let id = crate, world.lootboxes[id] == nil, let spot = cratePlace else { return false }
        crate = nil
        for item in world.groundItems.values where (item.position - spot).length < 1.6 {
            world.removeGroundItem(item.id)
        }
        for gift in crateGift {
            world.spawnGroundItem(gift, at: world.scatteredSpot(near: spot), from: spot)
        }
        crateGift = []
        return true
    }

    /// A kiosk of its own a short walk out of your base, toward the middle,
    /// for the ticket and shop lessons.
    private func placeKiosk(world: World, me: Actor) -> ArcadeID? {
        guard let claim = world.claim(for: me.team) else { return nil }
        let centre = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
        let home = claim.centreTile.center
        let kind = ArcadeKind.mini
        for reach in stride(from: Double(claim.size) / 2 + 3, through: Double(claim.size) / 2 + 9, by: 1) {
            let spot = toward(home, centre, reach)
            let origin = GridPoint(col: Int(spot.x) - kind.width / 2, row: Int(spot.y) - kind.height / 2)
            var clear = true
            for col in (origin.col - 1)...(origin.col + kind.width) {
                for row in (origin.row - 1)...(origin.row + kind.height) {
                    let tile = GridPoint(col: col, row: row)
                    let inClaim = world.claims.values.contains {
                        tile.col >= $0.origin.col && tile.col < $0.origin.col + $0.size
                            && tile.row >= $0.origin.row && tile.row < $0.origin.row + $0.size
                    }
                    if !world.map.contains(tile) || inClaim || !world.isClearForDrop(tile.center) {
                        clear = false
                    }
                }
            }
            if clear { return world.spawnArcade(at: origin, kind: kind, owner: nil) }
        }
        // Nowhere clear: the nearest of the map's own.
        return world.arcades.values.filter { $0.owner == nil }
            .min { ($0.centre - home).length < ($1.centre - home).length }?.id
    }

    /// A chest for a team on its own ground, a step off the middle, clear of
    /// anybody standing there.
    private func placeChest(for team: TeamID, in world: World, avoiding middle: Vec2) -> ChestID? {
        guard let layout = world.baseLayouts[team], let claim = world.claim(for: team) else { return nil }
        let spots = layout.region.sorted { ($0.center - middle).length < ($1.center - middle).length }
        guard let tile = spots.first(where: { tile in
            tile != claim.centreTile && world.map[tile].blockOwner == nil
                && !world.actors.values.contains(where: { $0.overlaps(tile) })
                && !world.chests.values.contains(where: { $0.tile == tile })
        }) else { return nil }
        return world.spawnChest(at: tile, owner: team)
    }

    /// The nearest enemy base: its owner held still well away from it, so
    /// there is nobody home while you learn to raid it.
    private func pickRaidTarget(world: World, me: Actor) {
        let enemies = world.claims.values.filter { $0.team != me.team }
        guard let claim = enemies.min(by: {
            ($0.centreTile.center - me.position).length < ($1.centreTile.center - me.position).length
        }) else { return }
        raidTeam = claim.team
        let out = claim.centreTile.center + (claim.centreTile.center - me.position).normalized() * 8
        let away = Vec2(x: min(max(out.x, 3), Double(world.map.width) - 3),
                        y: min(max(out.y, 3), Double(world.map.height) - 3))
        for (id, actor) in world.actors where actor.team == claim.team && id != world.localPlayerID {
            park(id, world: world)
            guard var moved = world.actors[id] else { continue }
            moved.position = clearSpot(near: away, in: world)
            world.actors[id] = moved
        }
    }

    /// The raid target's colour, as the alerts say it - "RED".
    private var raidName: String {
        raidTeam.map { RenderPalette.colourName(for: $0) } ?? "enemy"
    }

    /// A ring in its colour round the whole of the base being raided.
    private func markRaidBase(_ world: World) {
        guard let team = raidTeam, let claim = world.claim(for: team) else { return }
        Stage3D.shared.guideArea = (centre: claim.centreTile.center,
                                    radius: Double(claim.size) * 0.72 + 1,
                                    colour: RenderPalette.vibrantColour(for: team))
    }

    private func raidCentre(_ world: World) -> Vec2? {
        raidTeam.flatMap { world.claim(for: $0)?.centreTile.center }
    }

    /// The target base's wall finished, and a chest inside worth breaking.
    private func buildRaidTarget(world: World, me: Actor) {
        guard let team = raidTeam, let layout = world.baseLayouts[team],
              let claim = world.claim(for: team) else { return }
        raidWalls = layout.tiles
        for tile in layout.tiles where world.map[tile].blockOwner == nil {
            guard !world.actors.values.contains(where: { $0.overlaps(tile) }) else { continue }
            world.setTile(.block(owner: team), at: tile)
        }
        world.recordSealIfNeeded(for: team)
        if let id = placeChest(for: team, in: world, avoiding: claim.centreTile.center) {
            if var chest = world.chests[id] {
                _ = chest.contents.add(.medkit)
                _ = chest.contents.add(.bandage)
                world.chests[id] = chest
            }
            raidChest = id
        }
    }

    // MARK: - Helpers

    private func toward(_ from: Vec2, _ to: Vec2, _ distance: Double) -> Vec2 {
        let d = to - from
        let length = d.length
        guard length > 0.01 else { return from }
        return from + d * (min(distance, length) / length)
    }

    /// The clear ground nearest a point - somewhere a thing can stand, and
    /// if asked, outside every base.
    private func clearSpot(near point: Vec2, in world: World, outsideBases: Bool = false) -> Vec2 {
        func fits(_ tile: GridPoint) -> Bool {
            guard world.map.contains(tile), world.isClearForDrop(tile.center) else { return false }
            return !outsideBases || !world.claims.values.contains { $0.contains(tile) }
        }
        let centre = GridPoint(containing: point)
        if fits(centre) { return outsideBases ? centre.center : point }
        for ring in 1...9 {
            for dc in -ring...ring {
                for dr in -ring...ring where abs(dc) == ring || abs(dr) == ring {
                    let tile = GridPoint(col: centre.col + dc, row: centre.row + dr)
                    if fits(tile) { return tile.center }
                }
            }
        }
        return point
    }
}

/// The tutorial's prompt: a dark rounded card under the match panel with what
/// to do now in large type and how underneath. Pops in with each new step, and
/// a green tick flashes when one is done.
final class TutorialPromptNode: SKNode {

    private let plate = SKShapeNode()
    private let title = SKLabelNode()
    private let detail = SKLabelNode()
    private let tag = SKLabelNode()
    private static let size = CGSize(width: 380, height: 70)

    override init() {
        super.init()
        zPosition = 1060
        isHidden = true
        let size = TutorialPromptNode.size
        plate.path = CGPath(roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                                width: size.width, height: size.height),
                            cornerWidth: 18, cornerHeight: 18, transform: nil)
        plate.fillColor = SKColor(red: 0.05, green: 0.04, blue: 0.1, alpha: 0.78)
        plate.strokeColor = SKColor(white: 1, alpha: 0.14)
        plate.lineWidth = 1.5
        addChild(plate)
        for label in [title, detail, tag] {
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
            label.zPosition = 1
            addChild(label)
        }
        tag.attributedText = MenuButtonNode.text("TUTORIAL", size: 9, weight: .heavy,
                                                 colour: RenderPalette.menuPlay.face)
        tag.position = CGPoint(x: 0, y: size.height / 2 - 11)
        title.position = CGPoint(x: 0, y: 3)
        detail.position = CGPoint(x: 0, y: -20)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show(_ text: String, detail words: String) {
        isHidden = false
        title.attributedText = MenuButtonNode.text(text, size: 19, weight: .heavy, colour: .white)
        detail.attributedText = MenuButtonNode.text(words, size: 12.5, weight: .semibold,
                                                    colour: SKColor(white: 1, alpha: 0.82))
        let fit = min(1, (TutorialPromptNode.size.width - 24) / max(1, detail.frame.width))
        detail.setScale(fit)
        removeAction(forKey: "show")
        alpha = 0
        setScale(0.85)
        run(.group([.fadeIn(withDuration: 0.15), Motion.pop(to: 1, duration: 0.34, overshoot: 2.2)]),
            withKey: "show")
    }

    /// A step done: a green tick pops over the card.
    func tick() {
        let mark = SKLabelNode()
        mark.attributedText = MenuButtonNode.text("\u{2713}", size: 30, weight: .heavy,
                                                  colour: RenderPalette.menuPlay.face)
        mark.verticalAlignmentMode = .center
        mark.position = CGPoint(x: TutorialPromptNode.size.width / 2 - 26, y: 0)
        mark.zPosition = 3
        mark.setScale(0)
        addChild(mark)
        mark.run(.sequence([Motion.pop(to: 1, duration: 0.25, overshoot: 2.4),
                            .wait(forDuration: 0.4), .fadeOut(withDuration: 0.25), .removeFromParent()]))
    }

    func dismiss() {
        guard !isHidden, action(forKey: "dismiss") == nil else { return }
        run(.sequence([.fadeOut(withDuration: 0.3), .hide()]), withKey: "dismiss")
    }
}
