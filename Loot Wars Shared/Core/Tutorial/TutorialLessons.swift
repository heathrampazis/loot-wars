//
//  TutorialLessons.swift
//  Loot Wars
//
//  What the tutorial match teaches, start to finish (Dec 2026, rebuilt). Heath:
//  "the tutorial sucks still ... its easy to miss steps, building bases needs
//  to find walls first. if you accidentally miss a step like shooting a bomb
//  or finding a player they need to respawn them etc. It just needs to be
//  really simple".
//
//  Five things, in the order a real match asks for them:
//
//    1. open a crate - walls and a blaster in it
//    2. build your base with the walls
//    3. shoot an enemy
//    4. blow a hole in a base with a bomb
//    5. take the flag inside
//
//  and then the last enemy, for the win.
//
//  TWO RULES, and everything below is one or the other.
//
//  A lesson ends when you have DONE it, and never for any other reason. The one
//  this replaces ran every lesson against a clock and moved on when it ran out,
//  so standing still taught you nothing and skipped you to the end. There is no
//  clock here at all: the match waits.
//
//  And a lesson keeps what it needs in front of you. Each of them looks, every
//  frame, at what is actually true - have you a bomb, is somebody there to
//  shoot - and puts right whatever is not. A missed bomb is replaced, an enemy
//  you walked away from turns up again, a crate you cannot reach moves. So
//  there is no order of events that leaves you stuck, because nothing here
//  remembers an order of events.
//
//  In Core, with no idea there is a screen, so it can be played through
//  thousands of times without one. TutorialDirector shows what this says.
//

import Foundation

final class TutorialLessons {

    enum Step: Int, CaseIterable {
        case crate, build, shoot, bomb, flag
        /// The lessons are over: the last enemy.
        case last
    }

    /// The control the words are about.
    enum Focus { case moveStick, aimStick }

    // MARK: - What to show

    private(set) var step: Step = .crate
    private(set) var title = ""
    private(set) var detail = ""
    /// Where to go, or nil when you are there.
    private(set) var guide: Vec2?
    private(set) var focus: Focus?

    var isFree: Bool { step == .last }
    /// "2 of 5" - nil once they are over.
    var number: Int? { isFree ? nil : step.rawValue + 1 }
    static let count = Step.allCases.count - 1

    // MARK: - What it is keeping track of

    private var clock = 0.0
    private var stepAt = 0.0
    private var started = false
    private var lastElapsed: Double?

    // The crate a lesson has put down.
    private var crate: LootboxID?
    private var crateSpot: Vec2?
    private var crateAt = 0.0
    private var gift: [Pickup] = []
    /// When it was opened: what was in it has a moment to be picked up.
    private var openedAt: Double?
    private var openedSpot: Vec2?

    // Building.
    private var gapsLeft = Int.max
    private var builtAt = 0.0
    private var planAt = -1.0
    private var nextGap: Vec2?

    // The enemy to shoot.
    private var target: ActorID?
    private var targetLostAt: Double?

    // The base to raid.
    private var raidTeam: TeamID?
    private var threwAt = -9.0
    private var refillAt: Double?
    private var missed = false

    /// The most health the last enemy can have.
    private var lastHealth = 1

    /// Bots stood still for a lesson, and what they were thinking.
    private var parked: [ActorID: AIState] = [:]

    /// A team's colour, as the rest of the game says it.
    private let teamName: (TeamID) -> String

    init(teamName: @escaping (TeamID) -> String) {
        self.teamName = teamName
    }

    // MARK: - Every frame

    /// - Parameter raidReady: the RAID tag is up, over a wall in throwing range.
    func update(world: World, events: [WorldEvent], dt: Double, raidReady: Bool) {
        clock += dt
        guard let me = world.localPlayer else { return }
        if !started {
            started = true
            // Nobody hurts anybody but you, and nobody hurts you.
            world.sparesLocal = true
            world.bombGraceWaived = true
            begin(.crate)
        }
        guard !isFree else {
            hunt(world: world, me: me)
            return
        }

        // The match clock is held for as long as you take.
        if let last = lastElapsed { world.duration += world.elapsed - last }
        lastElapsed = world.elapsed

        guard me.isAlive else { return }
        if step.rawValue < Step.bomb.rawValue { letOut(world: world, me: me) }
        switch step {
        case .crate: findWalls(world: world, me: me)
        case .build: build(world: world, me: me)
        case .shoot: shoot(world: world, me: me, events: events)
        case .bomb: bomb(world: world, me: me, raidReady: raidReady)
        case .flag: takeFlag(world: world, me: me, events: events)
        case .last: break
        }
    }

    private func begin(_ next: Step) {
        step = next
        stepAt = clock
        guide = nil
        focus = nil
        openedAt = nil
    }

    private func say(_ words: String, _ how: String) {
        title = words
        detail = how
    }

    // MARK: - 1. Walls and a blaster

    private func findWalls(world: World, me: Actor) {
        let need: [Pickup] = [.item(.wall), .item(.blaster(.two))]
        if wallsHeld(me) > 0, world.isArmed(me) {
            clearCrate(world)
            topUpWalls(world: world)
            begin(.build)
            return
        }
        focus = (me.position - (world.claim(for: me.team)?.centreTile.center ?? me.position)).length < 2 ? .moveStick : nil
        if supply(need, world: world, me: me) {
            say("Open the crate", "Walk into it - it has walls and a blaster")
        } else {
            say("Grab your loot", "Walk over it to pick it up")
        }
    }

    // MARK: - 2. The base

    private func build(world: World, me: Actor) {
        if world.baseBuilt(me.team), !world.baseIsBreached(me.team) {
            clearCrate(world)
            begin(.shoot)
            return
        }
        // A few times a second is plenty: the plan is a search of the claim.
        if clock - planAt > 0.25 {
            planAt = clock
            let gaps = gaps(world: world, me: me)
            if gaps.count < gapsLeft { builtAt = clock }
            gapsLeft = gaps.count
            nextGap = gaps.min { ($0.center - me.position).length < ($1.center - me.position).length }?.center
        }

        // Out of walls with some still to go: thrown away, most likely. More.
        if wallsHeld(me) == 0, gapsLeft > 0 {
            _ = supply([.item(.wall)], world: world, me: me)
            say("Find more walls", "They come out of crates")
            if wallsHeld(world.localPlayer ?? me) > 0 { topUpWalls(world: world) }
            return
        }
        clearCrate(world)
        openedAt = nil
        focus = clock - stepAt < 4 ? .moveStick : nil
        guide = nextGap ?? world.claim(for: me.team)?.centreTile.center
        say("Build your base", "Walk along the glowing tiles")

        // On your own ground, with walls, and nothing has gone up for a while:
        // the next piece goes up by itself, and the one after a moment later.
        // Something is in the way that you should not have to work out.
        let here = GridPoint(containing: me.position)
        if clock - builtAt > 12, clock - stepAt > 12, world.claim(for: me.team)?.contains(here) == true {
            builtAt = clock - 11.2
            for tile in gaps(world: world, me: me)
            where !world.actors.values.contains(where: { $0.overlaps(tile) }) {
                world.setTile(.block(owner: me.team), at: tile)
                world.recordSealIfNeeded(for: me.team)
                break
            }
        }
    }

    /// The tiles of the wall still to go up.
    private func gaps(world: World, me: Actor) -> [GridPoint] {
        let standing = world.enclosure(of: me.team).ownWalls
        return world.recommendedWalls(for: me.team, walls: standing, towardsMiddle: true)
    }

    private func wallsHeld(_ me: Actor) -> Int { me.inventory.count(of: .wall) * 3 + me.wallCredit }

    /// Enough in the bag for the whole base, whatever the crate gave: one trip
    /// for walls is the lesson, and five would be a chore.
    private func topUpWalls(world: World) {
        guard var me = world.localPlayer else { return }
        let need = max(gaps(world: world, me: me).count, 6) + GameConfig.Build.blocksPerItem
        while wallsHeld(me) < need, me.inventory.add(.wall) {}
        world.actors[me.id] = me
    }

    // MARK: - 3. Somebody to shoot

    private func shoot(world: World, me: Actor, events: [WorldEvent]) {
        for event in events {
            if case .kill(_, let by, _, _, _) = event, by == me.id {
                unpark(world)
                target = nil
                begin(.bomb)
                return
            }
        }
        // The blaster went in the bag, or on the ground: here it is again.
        if !world.isArmed(me) { world.actors[me.id]?.blaster = .two }

        let foe = target.flatMap { world.actors[$0] }.flatMap { $0.isAlive ? $0 : nil }
        let inBase = world.claim(for: me.team)?.contains(GridPoint(containing: me.position)) == true

        // Nobody there, too far off to see, or something in the way for a few
        // seconds: one in front of you, now.
        var lost = foe == nil
        if let foe {
            let gap = (foe.position - me.position).length
            if gap > 9 { lost = true }
            // On top of them counts too: a shot starts past where they stand.
            if gap < 1 || (!inBase && !AIBrain.hasLineOfSight(from: me.position, to: foe.position, in: world)) {
                if targetLostAt == nil { targetLostAt = clock }
                if clock - (targetLostAt ?? clock) > 4 { lost = true }
            } else {
                targetLostAt = nil
            }
        }
        if lost {
            targetLostAt = nil
            standTarget(world: world, me: me, inBase: inBase)
        }

        let at = target.flatMap { world.actors[$0]?.position }
        guide = at
        if inBase, let at, !AIBrain.hasLineOfSight(from: me.position, to: at, in: world) {
            focus = nil
            say("Go get them!", "You can walk out through your own walls")
        } else {
            focus = .aimStick
            say("Shoot the enemy", "Drag the right stick toward them")
        }
    }

    /// A bot stood still on open ground a few steps from you, one or two shots
    /// from done.
    private func standTarget(world: World, me: Actor, inBase: Bool) {
        let bots = world.actors.values
            .filter { $0.id != me.id && $0.team != me.team && $0.isAlive && ($0.ai != nil || $0.id == target) }
            .sorted { $0.id.raw < $1.id.raw }
        guard let bot = bots.first(where: { $0.id == target })
            ?? bots.min(by: { ($0.position - me.position).length < ($1.position - me.position).length }) else { return }
        guard let spot = openGround(near: me.position, from: inBase ? 0 : 3.5, to: 12, clearShot: !inBase,
                                    wanting: inBase ? 0 : 4.5, world: world) else { return }
        park(bot.id, world: world)
        guard var foe = world.actors[bot.id] else { return }
        foe.position = spot
        foe.health = max(1, foe.maxHealth / 3)
        foe.invulnerability = 0
        foe.perk = nil
        foe.moveInput = .zero
        world.actors[bot.id] = foe
        target = bot.id
    }

    /// Wandered into somebody's base and had it shut behind you, before you
    /// have a bomb to get out with: a way out opens beside you.
    private func letOut(world: World, me: Actor) {
        let here = GridPoint(containing: me.position)
        guard let claim = world.claims.values.first(where: { $0.team != me.team && $0.contains(here) }),
              world.enclosure(of: claim.team).room.contains(here) else { return }
        openUp(claim.team, nearest: me.position, world: world)
    }

    /// A gap in a shut base, on the side nearest this.
    private func openUp(_ team: TeamID, nearest at: Vec2, world: World) {
        guard !world.baseIsBreached(team), let wall = nearestWall(of: team, to: at, world: world) else { return }
        world.setTile(.floor, at: wall)
    }

    private func nearestWall(of team: TeamID, to at: Vec2, world: World) -> GridPoint? {
        world.enclosure(of: team).ownWalls.min {
            let a = ($0.center - at).length, b = ($1.center - at).length
            return a != b ? a < b : ($0.col, $0.row) < ($1.col, $1.row)
        }
    }

    // MARK: - 4. A hole in their wall

    private func bomb(world: World, me: Actor, raidReady: Bool) {
        if raidTeam == nil || raidTeam.map({ world.isKnockedOut($0) }) == true { pickRaid(world: world, me: me) }
        guard let team = raidTeam else {
            // No base on the map to raid. Not something a map can do.
            finish(world: world, me: me)
            return
        }

        let inAir = world.bombs.contains { $0.owner == me.id }
        if inAir { threwAt = clock }

        // Open, and it was you: that base, or whichever one you went for.
        if clock - threwAt < 1 {
            let open = world.claims.keys.sorted { $0.raw < $1.raw }.filter {
                $0 != me.team && world.baseBuilt($0) && world.hasFlag($0) && world.baseIsBreached($0)
            }
            let near = open.min { distance(to: $0, from: me, in: world) < distance(to: $1, from: me, in: world) }
            if let hit = open.contains(team) ? team : near, distance(to: hit, from: me, in: world) < 14 {
                raidTeam = hit
                clearCrate(world)
                begin(.flag)
                return
            }
            clearOut(team, world: world, me: me)
        } else {
            // Kept shut until it is you that opens it, with nobody at home.
            clearOut(team, world: world, me: me)
            shut(team, world: world)
        }

        // The first bombs come out of a crate, as they will from now on. After
        // that a miss is simply another bomb, as many times as it takes.
        if me.inventory.count(of: .bomb) == 0, !inAir {
            if threwAt > stepAt {
                missed = true
                if refillAt == nil { refillAt = clock + 0.7 }
                if let at = refillAt, clock >= at {
                    refillAt = nil
                    give(.bomb, world: world)
                }
            } else {
                if supply([.item(.bomb), .item(.bomb)], world: world, me: me) {
                    say("Get some bombs", "Walk into the crate")
                } else {
                    say("Grab the bombs", "Walk over them")
                }
                return
            }
        }
        clearCrate(world)
        openedAt = nil
        // On its way: nothing to say until it has landed.
        if clock - threwAt < 1.2 {
            guide = nil
            return
        }
        // The nearest bit of wall that is standing.
        let wall = nearestWall(of: team, to: me.position, world: world)
        if raidReady {
            guide = nil
            focus = nil
            say("Tap RAID!", "It throws a bomb at their wall")
        } else {
            guide = wall?.center ?? world.flagPosition(of: team)
            focus = nil
            say("Raid the \(teamName(team)) base", missed ? "Here's another bomb - get close to their wall"
                                                           : "Follow the arrow to their wall")
        }
    }

    /// The nearest base that still has its flag to take - one that can be shut,
    /// if there is one: a base with a gap in it already teaches nothing.
    private func pickRaid(world: World, me: Actor) {
        let flagged = world.claims.keys.sorted { $0.raw < $1.raw }.filter {
            $0 != me.team && !world.isKnockedOut($0) && !world.flagLost($0)
        }
        let nearest = flagged.sorted { distance(to: $0, from: me, in: world) < distance(to: $1, from: me, in: world) }
        for team in nearest {
            clearOut(team, world: world, me: me)
            shut(team, world: world)
            if world.baseBuilt(team), !world.baseIsBreached(team) {
                raidTeam = team
                return
            }
        }
        raidTeam = nearest.first
    }

    private func distance(to team: TeamID, from me: Actor, in world: World) -> Double {
        world.flagPosition(of: team).map { ($0 - me.position).length } ?? .greatestFiniteMagnitude
    }

    /// The whole of a base's wall up, and so its flag.
    private func shut(_ team: TeamID, world: World) {
        guard !world.baseBuilt(team) || world.baseIsBreached(team), let plan = world.baseLayouts[team] else { return }
        for tile in plan.tiles where world.map[tile].blockOwner == nil && !world.map.isOccupied(tile) {
            // A crate or a bot stood where the wall goes: out of the way.
            for box in world.lootboxes.values where box.tile == tile { world.removeLootbox(box.id) }
            for bot in world.actors.values where bot.overlaps(tile) && (bot.ai != nil || parked[bot.id] != nil) {
                if let spot = openGround(near: bot.position, from: 1, to: 12, clearShot: false, wanting: 1, world: world) {
                    world.actors[bot.id]?.position = spot
                }
            }
            guard !world.actors.values.contains(where: { $0.overlaps(tile) }) else { continue }
            world.setTile(.block(owner: team), at: tile)
        }
        world.recordSealIfNeeded(for: team)
        world.placeFlag(for: team)
    }

    /// Its owners out of it and stood still, so there is never anybody on the
    /// flag you are there to take, or mending the hole you are about to use.
    private func clearOut(_ team: TeamID, world: World, me: Actor) {
        guard let claim = world.claim(for: team) else { return }
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard id != me.id, let bot = world.actors[id], bot.team == team else { continue }
            if bot.ai != nil { park(id, world: world) }
            guard bot.isAlive, (bot.position - claim.centreTile.center).length < Double(claim.size) / 2 + 3 else { continue }
            let away = claim.centreTile.center + (claim.centreTile.center - me.position).normalized() * (Double(claim.size) / 2 + 7)
            let hub = claim.centreTile.center, clear = Double(claim.size) / 2 + 3
            // The far side of it from you - or, with that all water or trees,
            // anywhere that is not in it.
            if let spot = openGround(near: away, from: 0, to: 14, clearShot: false, wanting: 0, world: world,
                                     clearOf: hub, by: clear)
                ?? openGround(near: me.position, from: 0, to: 40, clearShot: false, wanting: 20, world: world,
                              clearOf: hub, by: clear) {
                world.actors[id]?.position = spot
            }
        }
    }

    // MARK: - 5. Their flag

    private func takeFlag(world: World, me: Actor, events: [WorldEvent]) {
        for event in events {
            if case .flagCaptured(_, let by) = event, by == me.id {
                finish(world: world, me: me)
                return
            }
        }
        // Gone some other way, or shut again: back to the wall.
        guard let team = raidTeam, world.hasFlag(team), world.baseIsBreached(team) else {
            raidTeam = nil
            begin(.bomb)
            return
        }
        clearOut(team, world: world, me: me)
        guide = world.flagPosition(of: team)
        focus = nil
        say("Steal their flag", "Go through the hole and stand by it")
        // Still outside after a good while: a bomb for a better hole.
        if clock - stepAt > 20, me.inventory.count(of: .bomb) == 0, world.bombs.isEmpty {
            stepAt = clock
            give(.bomb, world: world)
        }
    }

    // MARK: - The last enemy

    /// The lessons are over, and the match is down to one easy rival. Heath:
    /// "it should be a 1v1 and not even need to raid, just a final battle. it
    /// should be really easy too".
    private func finish(world: World, me: Actor) {
        begin(.last)
        clearCrate(world)
        unpark(world)
        world.sparesLocal = false
        world.difficulty = .easy
        world.duration = max(1, world.elapsed / 0.92)
        world.actors[me.id]?.health = me.maxHealth
        for _ in 0..<2 { _ = world.actors[me.id]?.inventory.add(.bandage) }

        let rivals = world.actors.values
            .filter { $0.id != me.id && !$0.isOut }
            .sorted {
                if $0.isAlive != $1.isAlive { return $0.isAlive }
                let a = ($0.position - me.position).length, b = ($1.position - me.position).length
                return a != b ? a < b : $0.id.raw < $1.id.raw
            }
        for rival in rivals.dropFirst() { world.retire(rival.id) }
        guard let last = rivals.first, var foe = world.actors[last.id] else { return }
        foe.livesLeft = 1
        foe.helmet = .none
        foe.blaster = world.emptyHanded ? .two : .starting
        foe.inventory = Inventory()
        lastHealth = max(1, foe.maxHealth / 2)
        if foe.isAlive { foe.health = max(1, min(foe.health, lastHealth)) }
        if (foe.position - me.position).length > 12,
           let spot = openGround(near: me.position, from: 7, to: 14, clearShot: false, wanting: 9, world: world) {
            foe.position = spot
        }
        world.actors[last.id] = foe
        say("Final battle!", "Beat the last enemy to win")
    }

    /// The arrow stays on them until you are close enough to see for yourself.
    private func hunt(world: World, me: Actor) {
        let foe = world.actors.values.first { $0.id != me.id && $0.isAlive && !$0.isOut }
        guide = foe.flatMap { ($0.position - me.position).length > 6 ? $0.position : nil }
        if me.isAlive, !world.isArmed(me) { world.actors[me.id]?.blaster = .two }
        // One life, whatever its base does, and never back to full health
        // however much it finds: this is the easy one.
        if let foe {
            if foe.livesLeft != 1 { world.actors[foe.id]?.livesLeft = 1 }
            if foe.health > lastHealth { world.actors[foe.id]?.health = lastHealth }
        }
        // Not behind a wall: this fight is not a raid.
        if let foe, world.claim(for: foe.team)?.contains(GridPoint(containing: foe.position)) == true {
            openUp(foe.team, nearest: me.position, world: world)
        }
    }

    // MARK: - Crates

    /// Sees that these things reach your bag by way of a crate, whatever you
    /// do: one is put down if there is none, moved if you have not got to it,
    /// and what was in it is handed to you if you leave it lying.
    /// - Returns: whether the crate is still there to be opened.
    private func supply(_ need: [Pickup], world: World, me: Actor) -> Bool {
        if let at = openedAt {
            guide = openedSpot
            let loose = openedSpot.map { spot in
                world.groundItems.values.contains { need.contains($0.pickup) && ($0.position - spot).length < 2.2 }
            } ?? false
            if clock - at > (loose ? 3.5 : 0.8) {
                openedAt = nil
                for pickup in need { hand(pickup, world: world) }
            }
            return false
        }

        if let id = crate, world.lootboxes[id] == nil, let spot = crateSpot {
            // Just opened: what is in it is the lesson's, not a roll.
            crate = nil
            openedAt = clock
            openedSpot = spot
            for item in world.groundItems.values where (item.position - spot).length < 1.6 {
                world.removeGroundItem(item.id)
            }
            for pickup in gift {
                world.spawnGroundItem(pickup, at: world.scatteredSpot(near: spot), from: spot)
            }
            return false
        }

        if crate != nil, let spot = crateSpot,
           (spot - me.position).length > 14 || clock - crateAt > 15 { clearCrate(world) }
        if crate == nil {
            // Closer each time it has had to move.
            let again = crateSpot != nil
            guard let spot = openGround(near: me.position, from: 2, to: 12, clearShot: again,
                                        wanting: again ? 2.5 : 4, world: world) else {
                for pickup in need { hand(pickup, world: world) }
                return false
            }
            let tile = GridPoint(containing: spot)
            crate = world.spawnCrate(at: tile)
            crateSpot = tile.center
            crateAt = clock
            gift = need
        }
        guide = crateSpot
        return true
    }

    private func clearCrate(_ world: World) {
        if let id = crate { world.removeLootbox(id) }
        crate = nil
    }

    /// Straight to you: worn, if it is something you wear, or into the bag.
    private func hand(_ pickup: Pickup, world: World) {
        guard case .item(let type) = pickup, let me = world.localPlayer else { return }
        if case .blaster(let tier) = type {
            if me.blaster < tier { world.actors[me.id]?.blaster = tier }
        } else if me.inventory.count(of: type) == 0 {
            give(type, world: world)
        }
    }

    /// One in the bag, whatever has to come out of it.
    private func give(_ type: ItemType, world: World) {
        guard var me = world.localPlayer else { return }
        if !me.inventory.add(type), let last = me.inventory.slots.indices.last {
            while let out = me.inventory.consume(at: last) {
                world.spawnGroundItem(.item(out), at: world.scatteredSpot(near: me.position), from: me.position)
            }
            _ = me.inventory.add(type)
        }
        world.actors[me.id] = me
    }

    // MARK: - Standing bots still

    private func park(_ id: ActorID, world: World) {
        guard let brain = world.actors[id]?.ai else { return }
        parked[id] = brain
        world.actors[id]?.ai = nil
        world.actors[id]?.moveInput = .zero
    }

    private func unpark(_ world: World) {
        for (id, brain) in parked where world.actors[id] != nil { world.actors[id]?.ai = brain }
        parked.removeAll()
    }

    // MARK: - Room for things

    /// Open ground you can WALK to from where you are, outside everybody's
    /// base: a flood out from your feet, so never the far bank of a river or
    /// the back of a wood. Of what it finds, the spot nearest the distance
    /// asked for, on the side of the middle of the map.
    private func openGround(near from: Vec2, from least: Double, to most: Double, clearShot: Bool,
                            wanting: Double, world: World, clearOf hub: Vec2? = nil, by gap: Double = 0) -> Vec2? {
        let start = GridPoint(containing: from)
        let mine = world.localPlayer?.team
        let middle = Vec2(x: Double(world.map.width) / 2, y: Double(world.map.height) / 2)
        let inward = (middle - from).normalized()

        func open(_ tile: GridPoint) -> Bool {
            // Your own walls are no obstacle to you.
            guard world.map.contains(tile) else { return false }
            if let owner = world.map[tile].blockOwner { return owner == mine }
            return world.isClearForDrop(tile.center)
        }

        var seen: Set<GridPoint> = [start]
        var queue = [start]
        var head = 0
        var best: (spot: Vec2, score: Double)?
        while head < queue.count {
            let tile = queue[head]
            head += 1
            let away = tile.center - from
            if away.length >= least, tile != start, world.map[tile].blockOwner == nil,
               world.isClearForDrop(tile.center),
               !world.claims.values.contains(where: { $0.contains(tile) }),
               !world.actors.values.contains(where: { $0.overlaps(tile) }),
               hub.map({ (tile.center - $0).length >= gap }) ?? true,
               !clearShot || AIBrain.hasLineOfSight(from: from, to: tile.center, in: world) {
                let facing = away.normalized()
                let score = abs(away.length - wanting) - (facing.x * inward.x + facing.y * inward.y) * 0.8
                if score < (best?.score ?? .greatestFiniteMagnitude) { best = (tile.center, score) }
            }
            for (dc, dr) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = GridPoint(col: tile.col + dc, row: tile.row + dr)
                guard !seen.contains(next), (next.center - from).length <= most, open(next) else { continue }
                seen.insert(next)
                queue.append(next)
            }
        }
        if best == nil, clearShot {
            return openGround(near: from, from: 0, to: most, clearShot: false, wanting: wanting, world: world,
                              clearOf: hub, by: gap)
        }
        return best?.spot
    }
}
