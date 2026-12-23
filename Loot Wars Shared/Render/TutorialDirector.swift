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
//    build your base - open a crate and take its gear - heal - shoot a
//    target - a crate with bombs in it - blow a hole in an enemy base (its
//    owners kept well away) - take its flag - open its chest - a few
//    tickets from a kiosk that pops up by your base - buy something there -
//    meet your own chest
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

    /// How fast the match runs while the lessons do, nought to one. GameScene
    /// runs the clock at the slower of this and its own slow motion. Heath:
    /// "utilise slowing down the game, make sure it plays seamlessly for an
    /// actual beginner". So the game eases right down for a moment as each new
    /// prompt comes up, to be read; runs calmer while you aim at somebody or
    /// are hurt and looking for the heal; and drops to bullet time while the
    /// bomb button is lit and again while your bomb is in the air.
    private(set) var pace: Double = 1

    /// The control on screen a lesson is about - GameScene rings it with
    /// focusRing.
    enum Focus { case moveStick, aimStick, heal, bomb }
    private(set) var focus: Focus?
    let focusRing = TutorialFocusNode()

    private enum Step {
        case welcome, home, ownChest, crate, loot, heal, shoot
        case bombCrate, blast, flag, raidChest, tickets, shop, free
    }

    /// The lessons in order, for the "3/13" on the prompt.
    // No chest lessons (Dec 2026: "Remove opening chests as a step from the
    // tutorial game") - neither raiding theirs nor meeting your own.
    private static let lessons: [Step] = [.home, .crate, .loot, .heal, .shoot, .bombCrate,
                                          .blast, .flag, .tickets, .shop]

    /// Prompts that change partway through a lesson, said once each.
    private var bombLit = false
    private var atKiosk = false
    private var needsBandage = false
    private var dummyWeakened = false
    /// A step's planted crate has been moved up to you once already.
    private var nudged = false
    /// When the build lesson's arrow was last moved.
    private var guideAt: Double = -1
    /// When the bomb lesson's crate let its bombs out.
    private var bombsOutAt: Double?

    private var step: Step?
    private var stepAt: Double = 0
    private var clock: Double = 0
    private var started = false
    private var lastElapsed: Double?
    /// Bots stood still for a lesson - the target, the base being raided.
    private var parked: [ActorID: AIState] = [:]

    // What each step planted or is watching.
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

    /// - Parameters:
    ///   - live: the match is under way - after GO, before the end.
    ///   - bombReady: the bomb button is up - you are aiming a bomb at a wall.
    func update(world: World, events: [WorldEvent], dt: TimeInterval, live: Bool, bombReady: Bool) {
        clock += dt
        guard live, let me = world.localPlayer else {
            pace = 1
            focus = nil
            return
        }

        if !started {
            started = true
            startedAt = me.position
            world.sparesLocal = true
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
        steerPace(step: step, age: age, world: world, bombReady: bombReady, dt: dt)

        switch step {
        // Each step also passes the moment you have already done what it asks,
        // so the prompts keep up with somebody running ahead of them.
        case .welcome:
            if age > 2.5 || moved(me) > 1.5 { enter(.home, world: world, me: me) }

        case .home:
            // The arrow is on the nearest square of wall still to go up - the
            // same plan the markers on the ground show, which moves as you
            // build - and the step is done the moment the base is shut.
            let base = world.enclosure(of: me.team)
            // The ring on the left stick until you've got walking.
            if focus == .moveStick, moved(me) > 3 { focus = nil }
            if base.isSealed {
                done(.crate, world: world, me: me)
            } else if clock - guideAt > 0.25 {
                // A few times a second is plenty for the arrow (Dec 2026,
                // tutorial lag) - working out the wall plan every frame was not.
                guideAt = clock
                let gaps = world.recommendedWalls(for: me.team, walls: base.ownWalls,
                                                  towardsMiddle: me.autoChores,
                                                  following: me.autoChores ? me.assistFollowing : nil)
                let next = gaps.min { ($0.center - me.position).length < ($1.center - me.position).length }
                Stage3D.shared.guide = next?.center ?? world.claim(for: me.team)?.centreTile.center
            }
            // Taking too long: the rest of the wall goes up by itself, so the
            // lessons after it (which need a base) still work.
            if age > 40 {
                finishBase(me.team, world: world)
                done(.crate, world: world, me: me)
            }

        case .ownChest:
            if let id = myChest, world.reachableChest(for: me)?.id == id {
                if nearChestSince == nil { nearChestSince = clock }
            }
            if let since = nearChestSince, clock - since > 2.5 { done(.free, world: world, me: me) }
            if age > 10 { done(.free, world: world, me: me) }

        case .crate:
            if opened(world) {
                done(.loot, world: world, me: me)
            } else if age > 30 {
                // Never reached it: its gear comes to you instead.
                handOver(world: world, me: me)
                done(.loot, world: world, me: me)
            } else if age > 15, !nudged {
                // Not found yet: a fresh one right in front of you.
                nudged = true
                replant(world: world, me: me)
            }

        case .loot:
            let left = cratePlace.map { spot in
                world.groundItems.values.contains { ($0.position - spot).length < 2.2 }
            } ?? false
            if !left || age > 9 { done(.heal, world: world, me: me) }

        case .heal:
            // No bandage on you (dropped, or never picked up): the crate
            // planted for one, and once it's in your bag, back to the heal.
            if needsBandage {
                if opened(world) { Stage3D.shared.guide = cratePlace }
                if ConsumableSystem.bestHeal(for: me) != nil {
                    needsBandage = false
                    Stage3D.shared.guide = nil
                    focus = .heal
                    prompt.show("Now heal up", detail: "Tap the glowing heal button")
                }
            }
            if me.health > healthBefore { done(.shoot, world: world, me: me) }
            if age > 25 {
                // Patched up for you, and on to the next thing.
                var player = me
                player.health = max(player.health, player.maxHealth)
                world.actors[me.id] = player
                done(.shoot, world: world, me: me)
            }

        case .shoot:
            if let dummy, var foe = world.actors[dummy], foe.isAlive {
                Stage3D.shared.guide = foe.position
                // Still missing after a while: one more hit will do it.
                if age > 12, !dummyWeakened {
                    dummyWeakened = true
                    foe.health = 1
                    world.actors[dummy] = foe
                }
                // Still not: on without it, rather than stuck here.
                if age > 30 { done(.bombCrate, world: world, me: me) }
            } else {
                slow?(0.8)
                done(.bombCrate, world: world, me: me)
            }

        case .bombCrate:
            // Nothing to raid on this map: straight on to the kiosk.
            guard raidTeam != nil else {
                done(.tickets, world: world, me: me)
                return
            }
            if opened(world) {
                bombsOutAt = clock
                Stage3D.shared.guide = cratePlace
                prompt.show("Pick up the bombs", detail: "Walk over them")
            }
            if me.inventory.count(of: .bomb) > 0 {
                done(.blast, world: world, me: me)
            } else if let out = bombsOutAt, clock - out > 8 {
                // Out but not picked up (a full bag, or walked past): put in
                // your bag for you.
                giveBombs(world: world, me: me)
            } else if crate != nil, age > 30 {
                handOver(world: world, me: me)
                bombsOutAt = clock
            } else if crate != nil, age > 15, !nudged {
                nudged = true
                replant(world: world, me: me)
            }

        case .blast:
            keepOwnersAway(world)
            let broken = raidWalls.contains { world.map[$0].blockOwner != raidTeam }
            if bombReady, !bombLit, !broken {
                // Aimed at the wall: the bomb button has come up, and the game
                // all but stops while you find it.
                bombLit = true
                prompt.show("Tap the bomb button!", detail: "It's glowing - tap it now")
            }
            if raidWalls.isEmpty {
                done(.tickets, world: world, me: me)
            } else if broken {
                slow?(0.8)
                done(.flag, world: world, me: me)
            } else if age > 60, world.bombs.isEmpty {
                // A long while and still standing: the nearest piece of their
                // wall comes down for you.
                if let wall = raidWalls.min(by: { ($0.center - me.position).length < ($1.center - me.position).length }) {
                    world.setTile(.floor, at: wall)
                    world.record(.blast(at: wall.center))
                }
            } else if me.inventory.count(of: .bomb) == 0, crate == nil, world.bombs.isEmpty, age > 2 {
                // Missed, and out of bombs: another crate with one in it.
                plantCrate(near: me.position, toward: raidCentre(world) ?? me.position, giving: [.item(.bomb)],
                           world: world)
            } else if crate != nil, opened(world) {
                crate = nil
            }

        case .flag:
            keepOwnersAway(world)
            for event in events {
                if case .flagCaptured(_, let taker) = event, taker == mine {
                    slow?(1.2)
                    done(.tickets, world: world, me: me)
                    return
                }
            }
            if let team = raidTeam {
                if !world.hasFlag(team) { done(.tickets, world: world, me: me) }
                Stage3D.shared.guide = world.flagPosition(of: team)
            }
            if age > 30 { done(.tickets, world: world, me: me) }

        case .raidChest:
            keepOwnersAway(world)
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
                gone = chest.looted || chest.contents.slots.allSatisfy { stack in stack == nil }
            }
            if gone, crackedAt == nil { crackedAt = clock }
            if raidChest == nil { done(.tickets, world: world, me: me) }
            if let at = crackedAt, clock - at > 3 { done(.tickets, world: world, me: me) }
            if age > 30 { done(.tickets, world: world, me: me) }

        case .tickets:
            // Three handfuls out of the kiosk, just enough for a bandage, rather
            // than standing about while it pays out one at a time.
            if !ticketsOwed.isEmpty, clock - payoutAt > 0.45, let id = kiosk,
               let machine = world.arcades[id], let spot = world.freeSpot(around: machine) {
                payoutAt = clock
                world.spawnGroundItem(.token(ticketsOwed.removeFirst()), at: spot, from: machine.centre)
            }
            if kiosk == nil {
                // No kiosk to be had: past the shop lessons.
                done(.free, world: world, me: me)
            } else if (ticketsOwed.isEmpty && me.tokens >= ticketTarget) || age > 20 {
                // Enough to buy with, collected or not.
                if me.tokens < ticketTarget {
                    var player = me
                    player.tokens = ticketTarget
                    world.actors[me.id] = player
                }
                done(.shop, world: world, me: me)
            }

        case .shop:
            for event in events {
                if case .purchase(_, let buyer) = event, buyer == mine {
                    done(.free, world: world, me: me)
                    return
                }
            }
            if !atKiosk, let id = kiosk, world.reachableKiosk(for: me)?.id == id {
                atKiosk = true
                prompt.show("Tap the kiosk", detail: "Pick something you can afford")
            }
            if kiosk == nil || age > 35 { done(.free, world: world, me: me) }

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
        nudged = false
        bombsOutAt = nil
        focus = nil
        Stage3D.shared.guide = nil
        if let number = TutorialDirector.lessons.firstIndex(of: next) {
            prompt.setProgress(number + 1, of: TutorialDirector.lessons.count)
        } else {
            prompt.setProgress(nil, of: 0)
        }
        let centre = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
        let home = world.claim(for: me.team)?.centreTile.center ?? me.position

        switch next {
        case .welcome:
            prompt.show("Welcome to Skirmish!", detail: "Let's learn how to play")

        case .home:
            focus = .moveStick
            prompt.show("Build your base", detail: "Walk along the glowing tiles - walls pop up as you go")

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
            prompt.show("Open the crate", detail: "Follow the arrow and walk into it")

        case .loot:
            Stage3D.shared.guide = cratePlace
            prompt.show("Grab your loot", detail: "Walk over it to pick it up")

        case .heal:
            var player = me
            player.health = max(1, player.maxHealth * 2 / 5)
            world.actors[me.id] = player
            healthBefore = player.health
            if ConsumableSystem.bestHeal(for: me) == nil {
                needsBandage = true
                plantCrate(near: me.position, toward: centre, giving: [.item(.bandage)], world: world)
                Stage3D.shared.guide = cratePlace
                prompt.show("You're hurt!", detail: "Walk into the crate for a bandage")
            } else {
                focus = .heal
                prompt.show("You're hurt!", detail: "Tap the glowing heal button")
            }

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
            focus = .aimStick
            prompt.show("Shoot the enemy!", detail: "Push the right stick toward them")

        case .bombCrate:
            world.bombGraceWaived = true
            pickRaidTarget(world: world, me: me)
            plantCrate(near: me.position, toward: raidCentre(world) ?? centre,
                       giving: [.item(.bomb), .item(.bomb)], world: world)
            Stage3D.shared.guide = cratePlace
            prompt.show("Get some bombs", detail: "Walk into the crate")

        case .blast:
            crate = nil
            buildRaidTarget(world: world, me: me)
            let nearest = raidWalls.min { ($0.center - me.position).length < ($1.center - me.position).length }
            Stage3D.shared.guide = nearest?.center
            bombLit = false
            focus = .bomb
            prompt.show("Blow up the \(raidName) wall", detail: "Push the right stick at the arrow")

        case .flag:
            Stage3D.shared.guide = raidTeam.flatMap { world.flagPosition(of: $0) }
            prompt.show("Steal their flag", detail: "Stand next to it")

        case .raidChest:
            crackedAt = nil
            Stage3D.shared.guide = raidChest.flatMap { world.chests[$0]?.position }
            // Opened, not shot (Dec 2026: "enemy chests shouldnt be shot, they
            // should be opened and looted like regular items").
            prompt.show("Loot their chest", detail: "Walk up to it")

        case .tickets:
            // The kiosk pops up now, by your base where you can see it, with
            // the arrow on it and a moment's slow to look.
            kiosk = placeKiosk(world: world, me: me)
            // Enough for a bandage, and never fewer than three - in three handfuls.
            let need = max(3, (ShopSystem.price(of: .bandage) ?? 9) - me.tokens)
            ticketsOwed = [need / 3, need / 3, need - 2 * (need / 3)].filter { $0 > 0 }
            ticketTarget = me.tokens + need
            payoutAt = clock + 0.4    // once it has popped up
            Stage3D.shared.guide = kiosk.flatMap { world.arcades[$0]?.centre }
            prompt.show("Grab the tickets", detail: "Walk over them")

        case .shop:
            Stage3D.shared.guide = kiosk.flatMap { world.arcades[$0]?.centre }
            atKiosk = false
            prompt.show("Buy something", detail: "Walk to the kiosk and tap it")

        case .free:
            isFree = true
            Prefs.tutorialDone = true
            world.sparesLocal = false
            unparkAll(world)
            world.difficulty = .easy
            // The end of the match from here: the pacing clock nearly run, and
            // the field down to one easy rival, who comes for you.
            world.duration = max(1, world.elapsed / 0.92)
            thinField(world: world, me: me)
            prompt.show("Final battle!", detail: "One rival left - take them down to win")
        }
    }

    // MARK: - Pace

    private func steerPace(step: Step, age: Double, world: World, bombReady: Bool, dt: TimeInterval) {
        // Light now (Dec 2026: "sometimes its slowing down for way too
        // long"): only the bomb is slowed for, and only while it matters.
        var want = 1.0
        switch step {
        case .blast:
            if world.bombs.contains(where: { $0.owner == world.localPlayerID }) {
                want = 0.55
            } else if bombReady {
                want = 0.7
            }
        default: break
        }
        // A beat to see each new prompt.
        if step != .free, age < 0.5 { want = min(want, 0.8) }
        pace += (want - pace) * min(1, dt * 5)
    }

    /// Everybody out but one rival - the nearest one up and about - quietly,
    /// off screen, for a 1v1 with no raiding left to do. Heath: "it should be
    /// a 1v1 and not even need to raid, just a final battle. it should be
    /// really easy too". So the one left is on its last life, at half health,
    /// bare-headed with the starting blaster and nothing in its bag, and
    /// brought within a short walk of you if it was further off.
    private func thinField(world: World, me: Actor) {
        let rivals = world.actors.values
            .filter { $0.id != world.localPlayerID && !$0.isOut }
            .sorted {
                if $0.isAlive != $1.isAlive { return $0.isAlive }
                return ($0.position - me.position).length < ($1.position - me.position).length
            }
        for rival in rivals.dropFirst() { world.retire(rival.id) }
        guard let last = rivals.first, var foe = world.actors[last.id] else { return }
        foe.livesLeft = 1
        foe.helmet = .none
        foe.blaster = .starting
        foe.inventory = Inventory()
        if foe.isAlive { foe.health = max(1, min(foe.health, foe.maxHealth / 2)) }
        if (foe.position - me.position).length > 12 {
            let centre = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
            foe.position = clearSpot(near: toward(me.position, centre, 9), in: world, outsideBases: true)
        }
        world.actors[last.id] = foe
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

    /// A kiosk of its own for the ticket and shop lessons, put down where
    /// you'll see it: just outside your base on your side of it, or a few
    /// steps from you if you're well away from home. Heath: "the kiosk is off
    /// the screen, it should conveniently spawn in near the base".
    private func placeKiosk(world: World, me: Actor) -> ArcadeID? {
        let centre = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
        let kind = ArcadeKind.mini
        var want = toward(me.position, centre, 3)
        if let claim = world.claim(for: me.team) {
            let home = claim.centreTile.center
            let edge = Double(claim.size) / 2 + 2
            if (me.position - home).length < edge + 7 {
                var side = me.position - home
                if side.length < 1.5 { side = centre - home }
                want = home + side.normalized() * edge
            } else {
                want = toward(me.position, home, 3)
            }
        }
        func fits(_ origin: GridPoint) -> Bool {
            for col in (origin.col - 1)...(origin.col + kind.width) {
                for row in (origin.row - 1)...(origin.row + kind.height) {
                    let tile = GridPoint(col: col, row: row)
                    guard world.map.contains(tile), world.isClearForDrop(tile.center),
                          !world.claims.values.contains(where: { $0.contains(tile) }),
                          !world.actors.values.contains(where: { $0.overlaps(tile) }) else { return false }
                }
            }
            return true
        }
        let base = GridPoint(col: Int(want.x) - kind.width / 2, row: Int(want.y) - kind.height / 2)
        for ring in 0...8 {
            var best: GridPoint?
            for dc in -ring...ring {
                for dr in -ring...ring where abs(dc) == ring || abs(dr) == ring {
                    let origin = GridPoint(col: base.col + dc, row: base.row + dr)
                    guard fits(origin) else { continue }
                    let gap = { (o: GridPoint) in (o.center - want).length }
                    if best.map({ gap(origin) < gap($0) }) ?? true { best = origin }
                }
            }
            if let best { return world.spawnArcade(at: best, kind: kind, owner: nil) }
        }
        // Nowhere clear: the nearest of the map's own.
        return world.arcades.values.filter { $0.owner == nil }
            .min { ($0.centre - me.position).length < ($1.centre - me.position).length }?.id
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
        // Not the base of the bot you just shot: it would come back to life
        // there, on top of its flag.
        let shotTeam = dummy.flatMap { world.actors[$0]?.team }
        let enemies = world.claims.values.filter { $0.team != me.team }
        let choices = enemies.filter { $0.team != shotTeam }.isEmpty ? Array(enemies)
            : enemies.filter { $0.team != shotTeam }
        guard let claim = choices.min(by: {
            ($0.centreTile.center - me.position).length < ($1.centreTile.center - me.position).length
        }) else { return }
        raidTeam = claim.team
        let out = claim.centreTile.center + (claim.centreTile.center - me.position).normalized() * 9
        raidAway = world.map.keptInside(Vec2(x: min(max(out.x, 3), Double(world.map.width) - 3),
                                             y: min(max(out.y, 3), Double(world.map.height) - 3)), by: 2)
        keepOwnersAway(world)
    }

    /// Where the raided base's owners are kept while you raid it.
    private var raidAway: Vec2?

    /// The raided base's owners held still, well out of it - and put back out
    /// if one comes back to life at home, so nobody is ever stood on the flag
    /// you're there to take. Heath: "the enemy is on top of their flag so u
    /// cant steal it".
    private func keepOwnersAway(_ world: World) {
        guard let team = raidTeam, let away = raidAway, let claim = world.claim(for: team) else { return }
        let flag = world.flagPosition(of: team)
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard id != world.localPlayerID, let actor = world.actors[id], actor.team == team else { continue }
            if actor.ai != nil { park(id, world: world) }
            guard var held = world.actors[id], held.isAlive else { continue }
            let home = claim.contains(GridPoint(containing: held.position))
            let onFlag = flag.map { (held.position - $0).length < 4 } ?? false
            guard home || onFlag else { continue }
            held.position = clearSpot(near: away, in: world)
            world.actors[id] = held
        }
    }

    /// The raid target's colour, as the alerts say it - "RED".
    private var raidName: String {
        raidTeam.map { RenderPalette.colourName(for: $0) } ?? "enemy"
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
        // No chest in it: the chest lesson is gone (Dec 2026).
        _ = claim
    }

    // MARK: - Making sure every step can finish (Dec 2026)
    //
    // Heath: "sometimes steps just dont work. it needs to feel seamless and
    // super super easy to follow". Every step now has a way through that does
    // not depend on the player finding the exact thing: a crate not found is
    // moved up in front of you, then its gear handed over; bombs not picked
    // up are put in your bag; a wall still standing comes down; a base not
    // finished is finished; a heal not taken is given; a kiosk that could not
    // be put down skips its lessons; and no lesson waits more than half a
    // minute or so.

    /// The planted crate moved up to just in front of you, same gift.
    private func replant(world: World, me: Actor) {
        if let id = crate { world.removeLootbox(id) }
        let gift = crateGift
        let ahead = me.position + Vec2.fromAngle(me.aim.angle) * 2
        plantCrate(near: me.position, toward: ahead, giving: gift, world: world)
        Stage3D.shared.guide = cratePlace
    }

    /// The planted crate's gift put down at your feet instead, and the crate
    /// gone.
    private func handOver(world: World, me: Actor) {
        if let id = crate { world.removeLootbox(id) }
        crate = nil
        for gift in crateGift {
            world.spawnGroundItem(gift, at: world.scatteredSpot(near: me.position), from: me.position)
        }
        crateGift = []
        cratePlace = me.position
        Stage3D.shared.guide = nil
    }

    /// Two bombs in your bag, making room if it is full.
    private func giveBombs(world: World, me: Actor) {
        var player = me
        for _ in 0..<2 {
            if !player.inventory.add(.bomb), let last = player.inventory.slots.indices.last {
                // Full: the last slot's stack goes on the ground beside you.
                while let type = player.inventory.consume(at: last) {
                    world.spawnGroundItem(.item(type), at: world.scatteredSpot(near: me.position),
                                          from: me.position)
                }
                _ = player.inventory.add(.bomb)
            }
        }
        world.actors[me.id] = player
        bombsOutAt = nil
    }

    /// The rest of a team's planned wall put up, so its base is shut.
    private func finishBase(_ team: TeamID, world: World) {
        guard let layout = world.baseLayouts[team] else { return }
        for tile in layout.tiles where world.map[tile].blockOwner == nil {
            guard !world.actors.values.contains(where: { $0.overlaps(tile) }) else { continue }
            world.setTile(.block(owner: team), at: tile)
        }
        world.recordSealIfNeeded(for: team)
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

    /// "TUTORIAL  3/13" on the card's top edge - or just "TUTORIAL".
    func setProgress(_ number: Int?, of total: Int) {
        let words = number.map { "TUTORIAL  \($0)/\(total)" } ?? "TUTORIAL"
        tag.attributedText = MenuButtonNode.text(words, size: 9, weight: .heavy,
                                                 colour: RenderPalette.menuPlay.face)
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

/// A ring round the control on screen the tutorial is asking for (Dec 2026):
/// one breathing on it in the tutorial green, and a fainter one spreading out
/// from it every second or so, so a beginner's eye finds the stick or button
/// the prompt means.
final class TutorialFocusNode: SKNode {

    private let ring = SKShapeNode()
    private let ripple = SKShapeNode()
    private var radius: CGFloat = 0

    override init() {
        super.init()
        zPosition = 1055
        isHidden = true
        let colour = RenderPalette.menuPlay.face
        for shape in [ring, ripple] {
            shape.fillColor = .clear
            shape.strokeColor = colour
            addChild(shape)
        }
        ring.lineWidth = 4
        ripple.lineWidth = 2.5
        ring.run(.repeatForever(.sequence([
            Motion.eased(.scale(to: 1.07, duration: 0.5), Motion.inOut),
            Motion.eased(.scale(to: 1, duration: 0.5), Motion.inOut)
        ])))
        ripple.run(.repeatForever(.sequence([
            .group([.scale(to: 1, duration: 0), .fadeAlpha(to: 0.55, duration: 0)]),
            .group([Motion.eased(.scale(to: 1.4, duration: 0.9), Motion.cubicOut), .fadeOut(withDuration: 0.9)]),
            .wait(forDuration: 0.3)
        ])))
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Rings something this big, in points.
    func fit(_ size: CGFloat) {
        guard abs(size - radius) > 0.5 else { return }
        radius = size
        let path = CGPath(ellipseIn: CGRect(x: -size, y: -size, width: size * 2, height: size * 2),
                          transform: nil)
        ring.path = path
        ripple.path = path
    }
}
