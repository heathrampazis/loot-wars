//
//  AssistSystem.swift
//  Loot Wars
//
//  Help for the player, through the same commands a player sends - an open, a
//  use, a shot, a wall - so every rule about whether that is allowed is still
//  checked in the one place it lives.
//
//  For every player (Actor.autoChores):
//  - A crate opens the moment you are in reach of it.
//  - Your base goes up on the recommended square as you walk along it. It
//    sticks to that square; only if you build off it yourself does the outline
//    reshape round your walls, and walls left inside it come down as you pass.
//    (Following you round the claim is still here behind
//    GameConfig.Assist.followsYou, off since Oct 2026.)
//
//  For a player being helped (Actor.assisted), as much as the match's
//  difficulty gives - see Difficulty.assistAimCone and friends. Easy gets all
//  of it, Medium less, Hard only the last-ditch heal and the throws,
//  Hardcore none:
//  - A shot fired roughly at somebody is bent onto them (aim assist).
//  - A heal you are carrying is used when your health drops low. Never bought
//    for you: spending tokens is your call (Oct 2026).
//  - A power-up you are carrying switches on when it is needed in a fight -
//    see bestPerk for which, and when.
//  - A popper or stink bomb you are carrying is thrown at whoever you are
//    shooting at - see throwToUse. Never a bomb or fireworks.
//
//  Actor.assisted only says whether this actor is a player the help is for
//  (the How to Play puppets are not); how much help comes from the difficulty.
//

import Foundation

enum AssistSystem {

    static func contribute(to commands: inout [ActorID: [Command]], in world: World, dt: Double) {
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var actor = world.actors[id], actor.ai == nil,
                  actor.assisted || actor.autoChores else { continue }

            actor.assistHealWait = max(0, actor.assistHealWait - dt)
            actor.assistBuildWait = max(0, actor.assistBuildWait - dt)
            actor.assistThrowWait = max(0, actor.assistThrowWait - dt)
            actor.assistThrowAim = nil
            defer { world.actors[id] = actor }
            guard actor.isAlive else { continue }

            var added: [Command] = []

            // Aim help: each shot this tick is turned onto the best target near
            // where it was pointed. Noted, so a power-up can tell a fight has
            // started from the player's side too, not only from being hit.
            var lockedOn = false
            let level = world.difficulty
            if actor.assisted, let cone = level.assistAimCone, let list = commands[id] {
                commands[id] = list.map { command in
                    guard case .shoot(let direction) = command,
                          let aimed = assistedAim(direction, cone: cone, for: actor, in: world) else {
                        return command
                    }
                    lockedOn = true
                    return .shoot(aimed)
                }
            }

            // Crates: in reach is enough. LootSystem picks the box and opens one
            // per tick, exactly as if the button had been pressed.
            // Somebody else's chest, too (Dec 2026): opened like a crate.
            if actor.autoChores,
               world.reachableLootbox(for: actor) != nil || world.reachableRaidChest(for: actor) != nil {
                added.append(.openLootbox)
            }

            // Heals: below the line, the best one in the bag - the smallest that
            // fills you up, or the biggest if none does. A short wait after each,
            // so two can not go in the same instant and the heal reads as a beat.
            //
            // Only what you are carrying. It used to buy one when the bag was
            // empty, which made an assisted player nearly impossible to kill:
            // every token was a heal waiting to happen.
            let healthLeft = Double(actor.health) / Double(max(1, actor.maxHealth))
            if actor.assisted, let healBelow = level.assistHealBelow,
               actor.assistHealWait <= 0, healthLeft < healBelow {
                if let slot = ConsumableSystem.bestHeal(for: actor) {
                    added.append(.useItem(slot: slot))
                    actor.assistHealWait = GameConfig.Assist.healGap
                }
            }

            // Walls: the next piece of your base where you are walking, or an old
            // wall the base has moved out past. The plan is worked out every tick
            // so the time spent outside it is counted even between walls.
            let plan = actor.autoChores ? basePlan(for: &actor, in: world, dt: dt) : nil
            if actor.assistBuildWait <= 0, let plan,
               let change = nextWallChange(for: actor, plan: plan, in: world) {
                added.append(change)
                // Quicker while you are walking the route, so the wall keeps up.
                let walkingRoute = actor.moveInput.length > 0.2
                    && plan.isAlongOutline(GridPoint(containing: actor.feet))
                actor.assistBuildWait = walkingRoute ? GameConfig.Assist.buildGapAlongPath
                                                     : GameConfig.Assist.buildGap
            }

            // Power-ups: only when one is actually called for, and only when
            // none is running - see bestPerk. A fight means a fight with a
            // PERSON: you were shot or bombed by one, or you are shooting at
            // one. A trap or a cloud of gas is not a fight (Dec 2026).
            let inFight = lockedOn || actor.secondsSincePvP < GameConfig.Assist.perkFightWithin
            if actor.assisted, level.assistPerks, actor.perk == nil,
               let slot = bestPerk(for: actor, inFight: inFight,
                                   healBelow: level.assistHealBelow ?? 0, in: world) {
                added.append(.useItem(slot: slot))
            }

            // Throws: a popper or stink bomb at the person you are shooting at,
            // in a fight - see throwToUse. Only when nothing else is being used
            // this tick: the simulation throws one thing a tick, and a bomb you
            // pressed yourself must go where you pointed it, not where this
            // would have sent a popper.
            if actor.assisted, level.assistThrows, actor.assistThrowWait <= 0,
               !((commands[id] ?? []) + added).contains(where: isItemUse),
               let pick = throwToUse(for: actor, shooting: shotDirection(in: commands[id] ?? []),
                                     inFight: inFight, in: world) {
                added.append(.useItem(slot: pick.slot))
                actor.assistThrowAim = pick.aim
                actor.assistThrowWait = GameConfig.Assist.throwGap
            }

            if !added.isEmpty {
                commands[id, default: []].append(contentsOf: added)
            }
        }
    }

    // MARK: - Aim help

    /// The shot turned onto the enemy nearest to where it was aimed, if one is
    /// inside the aim help's cone, in range and in plain sight - or nil to leave
    /// the shot alone. Aimed where they will be, the way the bots aim.
    private static func assistedAim(_ direction: Vec2, cone: Double,
                                    for actor: Actor, in world: World) -> Vec2? {
        guard direction.length > 0.01 else { return nil }
        let aim = direction.normalized()

        var best: (point: Vec2, score: Double)?

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let enemy = world.actors[id], enemy.team != actor.team,
                  enemy.isAlive, enemy.invulnerability <= 0, !enemy.isHidden else { continue }

            let towards = enemy.position - actor.position
            let distance = towards.length
            guard distance > 0.01, distance <= GameConfig.Blaster.range else { continue }

            let dot = max(-1, min(1, (aim.x * towards.x + aim.y * towards.y) / distance))
            let angle = acos(dot)
            guard angle <= cone else { continue }
            guard AIBrain.hasLineOfSight(from: actor.position, to: enemy.position, in: world) else {
                continue
            }

            // Mostly the angle, a little the distance: the one you are pointing
            // at, and of two in line, the nearer.
            let score = angle / cone + distance / GameConfig.Blaster.range * 0.35
            guard score < (best?.score ?? .greatestFiniteMagnitude) else { continue }

            let flightTime = distance / GameConfig.Blaster.projectileSpeed
            let drift = enemy.moveInput.clampedToUnit()
                * (GameConfig.Player.moveSpeed * enemy.speedMultiplier * flightTime)
            best = (enemy.position + drift, score)
        }

        guard let target = best?.point else { return nil }
        let turned = target - actor.position
        return turned.length > 0.01 ? turned.normalized() : nil
    }

    // MARK: - Throws

    /// The popper or stink bomb to throw for you, and where, or nil (Dec 2026).
    /// Heath: "automatically throw a popper in battle or stink bomb, to make
    /// these items more usable... dont do it for regular bombs or fireworks. it
    /// should make sense." Bombs are for walls and fireworks are a moment you
    /// pick, so those stay yours to throw. These two are fight items, and so:
    ///
    /// - At someone you are shooting at: your shot within throwCone of them,
    ///   within throwReach, in plain sight, not hidden. Or, mid-fight and not
    ///   shooting - running, say - at the nearest enemy that fits.
    /// - Further than a throw by hand (Dec 2026): throwReach is about the
    ///   blaster's, where a hand throw stops at Bomb.throwRange. Heath: "i
    ///   feel like they arent really being assisted with enough" - most fights
    ///   happen past six tiles, so most never got a throw at all.
    /// - Aimed where they will be when it gets there, the way aim help leads a
    ///   shot - the throw goes there, not along the walking stick, and lands
    ///   right there rather than sailing on past (see Actor.assistThrowAim).
    /// - Stink first when it fits: they are far enough off that the cloud
    ///   lands on them and not you, they are not already in gas, and you are
    ///   not charging at them - a cloud you are about to run into is a cloud
    ///   for you. Holding your ground or backing off, it is the wall of gas
    ///   between you and them.
    /// - Otherwise a popper, which goes off on them.
    /// - One every throwGap seconds, so a bag of them lasts a fight.
    private static func throwToUse(for actor: Actor, shooting shot: Vec2?, inFight: Bool,
                                   in world: World) -> (slot: Int, aim: Vec2)? {
        func ready(_ type: ItemType) -> Int? {
            guard let slot = actor.inventory.firstSlot(holding: type),
                  BombSystem.canThrow(actor, from: slot) else { return nil }
            return slot
        }
        // Not stink bombs any more (Dec 2026): "add assistance for foam and
        // stink bombs, similar to raids ... This would be better than
        // automatically throwing them for the player" - GameScene suggests
        // where one is worth throwing instead (updateThrowMark).
        let stink: Int? = nil
        let popper = ready(.popper)
        guard stink != nil || popper != nil else { return nil }
        // Who you are shooting at; or mid-fight, whoever is nearest.
        let aimed = shot.flatMap { throwTarget(for: actor, along: $0, in: world) }
        guard let enemy = aimed ?? (inFight ? throwTarget(for: actor, along: nil, in: world) : nil) else {
            return nil
        }
        let reach = GameConfig.Assist.throwReach

        let towards = enemy.position - actor.position
        let distance = towards.length

        // Where they will be when it arrives - worked out twice, since where
        // they will be changes how long it takes to get there. The throw
        // lands right there (see BombSystem.throwBomb), so even a popper that
        // does not touch them goes off on top of them.
        let pace = enemy.moveInput.clampedToUnit() * (GameConfig.Player.moveSpeed * enemy.speedMultiplier)
        var lead = towards
        for _ in 0..<2 {
            let flightTime = max(0, lead.length - GameConfig.Bomb.launchOffset) / GameConfig.Bomb.speed
            lead = towards + pace * flightTime
        }
        // Running out of reach: as far as it goes, along the same line - the
        // burst still catches somebody a step short of it.
        if lead.length > reach { lead = lead.normalized() * reach }
        guard lead.length > 0.01,
              AIBrain.hasLineOfSight(from: actor.position, to: actor.position + lead, in: world) else {
            return nil
        }
        let aim = lead

        if let slot = stink, min(distance, lead.length) >= GameConfig.Assist.stinkFrom,
           !world.gasAt(enemy.feet), !world.gasAt(actor.feet),
           !closingIn(actor, along: towards) {
            return (slot, aim)
        }
        if let slot = popper, min(distance, lead.length) >= GameConfig.Assist.popperFrom {
            return (slot, aim)
        }
        return nil
    }

    /// The enemy your shot is pointed at, within throwReach and in plain
    /// sight: the one nearest the line of the shot, and of two in line, the
    /// nearer. With no shot, simply the nearest. Nil if nobody is.
    private static func throwTarget(for actor: Actor, along shot: Vec2?,
                                    in world: World) -> Actor? {
        let aim = shot?.normalized() ?? Vec2(x: 1, y: 0)
        guard aim.length > 0 else { return nil }
        let cone = shot == nil ? Double.pi : GameConfig.Assist.throwCone
        let range = GameConfig.Assist.throwReach

        var best: (enemy: Actor, score: Double)?
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let enemy = world.actors[id], enemy.team != actor.team,
                  enemy.isAlive, enemy.invulnerability <= 0, !enemy.isHidden else { continue }
            let towards = enemy.position - actor.position
            let distance = towards.length
            guard distance > 0.01, distance <= range else { continue }
            let dot = max(-1, min(1, (aim.x * towards.x + aim.y * towards.y) / distance))
            let angle = acos(dot)
            guard angle <= cone else { continue }
            let score = angle / cone + distance / range * 0.35
            guard score < (best?.score ?? .greatestFiniteMagnitude),
                  AIBrain.hasLineOfSight(from: actor.position, to: enemy.position, in: world) else {
                continue
            }
            best = (enemy, score)
        }
        return best?.enemy
    }

    /// The direction of the last shot in this tick's commands - after aim
    /// help has turned it - or nil if you are not shooting.
    private static func shotDirection(in commands: [Command]) -> Vec2? {
        for command in commands.reversed() {
            if case .shoot(let direction) = command, direction.length > 0.01 { return direction }
        }
        return nil
    }

    private static func isItemUse(_ command: Command) -> Bool {
        if case .useItem = command { return true }
        if case .throwToward = command { return true }
        return false
    }

    /// Walking towards them, near enough head on.
    private static func closingIn(_ actor: Actor, along towards: Vec2) -> Bool {
        let input = actor.moveInput
        guard input.length > 0.3, towards.length > 0.01 else { return false }
        let heading = input.normalized()
        let at = towards.normalized()
        return heading.x * at.x + heading.y * at.y > 0.3
    }

    // MARK: - Power-ups

    /// The power-up worth switching on for you, or nil (Dec 2026). Heath:
    /// "power ups are automatically being used when they don't need to... Otherwise
    /// power ups just get wasted." So each has its own moment, and outside it
    /// nothing goes on by itself:
    ///
    /// - Invisibility: never. Hiding is a choice you make.
    /// - Strength and resistance: in a fight.
    /// - Regeneration and the disco ball: low on health in a fight - or low
    ///   with no heal in the bag, the one time a slow top-up is the best there
    ///   is. Hurt by a trap or gas with heals on hand, the heals do the job.
    /// - Speed: getting away - low on health, just out of a fight, and moving
    ///   away from whoever it was with.
    ///
    /// Low on health, what keeps you alive comes first; otherwise what wins
    /// the fight.
    private static func bestPerk(for actor: Actor, inFight: Bool,
                                 healBelow: Double, in world: World) -> Int? {
        let healthLeft = Double(actor.health) / Double(max(1, actor.maxHealth))
        let low = healthLeft < GameConfig.Assist.regenBelow
        let noHeals = actor.inventory.totalHealing(of: actor.maxHealth) <= 0
        let stranded = healthLeft < max(healBelow, GameConfig.Assist.strandedBelow) && noHeals
        let fleeing = healthLeft < GameConfig.Assist.speedBelow
            && actor.secondsSincePvP < GameConfig.Assist.fleeWithin
            && runningAway(actor, in: world)

        var wanted: [Perk]
        if inFight {
            // The Mythical Disco Ball first in any fight (Dec 2026): it is the
            // best thing there is for one, so a fight is the moment.
            wanted = low ? [.ultimate, .overdrive, .regeneration, .resistance, .strength]
                         : [.ultimate, .strength, .resistance]
        } else if stranded {
            wanted = [.regeneration, .overdrive]
        } else {
            wanted = []
        }
        // Getting away, the legs come first.
        if fleeing { wanted.insert(.speed, at: 0) }

        for perk in wanted {
            for (index, slot) in actor.inventory.slots.enumerated() {
                guard slot?.type.perk == perk,
                      ConsumableSystem.canUse(slot: index, actor: actor) else { continue }
                return index
            }
        }
        return nil
    }

    /// Moving away from the nearest enemy in blaster range - the input, not
    /// the facing, since you can run one way and shoot the other.
    private static func runningAway(_ actor: Actor, in world: World) -> Bool {
        let input = actor.moveInput
        guard input.length > 0.3 else { return false }
        var nearest: (offset: Vec2, distance: Double)?
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let enemy = world.actors[id], enemy.isAlive, enemy.team != actor.team else { continue }
            let offset = actor.position - enemy.position
            let distance = offset.length
            guard distance <= GameConfig.Blaster.range * GameConfig.Assist.fleeRangeShare,
                  distance < (nearest?.distance ?? .greatestFiniteMagnitude) else { continue }
            nearest = (offset, distance)
        }
        guard let away = nearest, away.distance > 0.01 else { return false }
        let heading = input.normalized()
        let fromThem = away.offset.normalized()
        return heading.x * fromThem.x + heading.y * fromThem.y > 0.3
    }

    // MARK: - Building

    /// Your base as auto building sees it, or nil when there is nothing to build:
    /// out of your claim, just bombed, or already closed.
    ///
    /// Before your first wall the square sits round wherever you are. After that
    /// it stays put until you have stood just over its outline for followDelay
    /// seconds, and only then moves out to meet you - so walking past it, or out
    /// of your base, leaves it alone. Noted on the actor so the markers draw the
    /// same plan.
    private static func basePlan(for actor: inout Actor, in world: World,
                                 dt: Double) -> World.BasePlan? {
        let feet = GridPoint(containing: actor.feet)
        let base = world.enclosure(of: actor.team)

        guard world.canBuild(actor.team),
              world.claim(for: actor.team)?.contains(feet) == true else {
            actor.assistOutsideTime = 0
            actor.assistFollowing = nil
            return nil
        }

        // Sealed, but not always whole (Nov 2026). A missing corner, or a hole
        // with a turret or chest just inside it, leaves no way IN - so the base
        // counts as closed, and auto building, which stopped the moment it did,
        // never went back for it. Heath: corners "get missed once a base is
        // built and cant be fixed... the same for when a turret is in the way".
        // So a sealed base still gets its holes filled: gaps on the outline
        // walled or plugged on two sides. Only filling - nothing is taken down
        // (hasBox false keeps nextWallChange's removals out of it).
        if base.isSealed {
            actor.assistOutsideTime = 0
            actor.assistFollowing = nil
            guard let plan = world.basePlan(for: actor.team, walls: base.ownWalls,
                                            towardsMiddle: true) else { return nil }
            let holes = plan.gaps.filter { holeSides(of: $0, walls: base.ownWalls, in: world) >= 2 }
            guard !holes.isEmpty else { return nil }
            return World.BasePlan(lowCol: 0, highCol: 0, lowRow: 0, highRow: 0,
                                  gaps: holes, hasBox: false)
        }

        // Sticking to the recommended square: nothing to follow.
        guard GameConfig.Assist.followsYou else {
            actor.assistOutsideTime = 0
            actor.assistFollowing = nil
            return world.basePlan(for: actor.team, walls: base.ownWalls, towardsMiddle: true)
        }

        if base.ownWalls.isEmpty {
            actor.assistOutsideTime = 0
            actor.assistFollowing = feet
        } else {
            let still = world.basePlan(for: actor.team, walls: base.ownWalls, towardsMiddle: true)
            if still?.isJustOutside(feet) == true {
                actor.assistOutsideTime += dt
            } else {
                actor.assistOutsideTime = 0
            }
            actor.assistFollowing = actor.assistOutsideTime >= GameConfig.Assist.followDelay
                ? feet : nil
        }

        return world.basePlan(for: actor.team, walls: base.ownWalls,
                              towardsMiddle: true, following: actor.assistFollowing)
    }

    /// The next wall to put up or take down near your feet, or nil.
    ///
    /// Up first: the nearest gap in the plan's outline within a step or so,
    /// including the tile you are standing on, then a corner or last gap from a
    /// little further. Failing that, down: an old wall stopping a corner going
    /// in, then any wall the plan has moved out past, so the base reshapes round
    /// you rather than leaving its old outline standing inside the new one.
    private static func nextWallChange(for actor: Actor, plan: World.BasePlan,
                                       in world: World) -> Command? {
        let base = world.enclosure(of: actor.team)
        let reach = GameConfig.Assist.buildReach

        // The tile you are standing on counts. You walk through your own walls,
        // so a wall going up under you traps nobody - and ruling it out was why
        // corners got missed: you are ON the corner as you turn it, and by the
        // time you have stepped off it is behind you and out of reach.
        if let tile = nearest(plan.gaps, to: actor, within: reach, where: {
            BuildSystem.canPlace(at: $0, by: actor, in: world)
        }) {
            return .placeBlock(tile)
        }

        // A gap your walls already reach on two sides - a corner, or one tile
        // left in a run - is filled from further away, so a corner cut short
        // still gets closed.
        if let tile = nearest(plan.gaps, to: actor, within: GameConfig.Assist.closeReach, where: {
            ownNeighbours(of: $0, in: base.ownWalls) >= 2
                && BuildSystem.canPlace(at: $0, by: actor, in: world)
        }) {
            return .placeBlock(tile)
        }

        // A corner that cannot take a wall because an old one stands diagonally
        // inside it: that old wall comes down first, so the corner can go in.
        let unblocking = Set(plan.blocked.flatMap { tile in
            [(-1, -1), (-1, 1), (1, -1), (1, 1)].map {
                GridPoint(col: tile.col + $0.0, row: tile.row + $0.1)
            }
        })
        if let tile = nearest(Array(base.ownWalls), to: actor, within: GameConfig.Assist.closeReach, where: {
            unblocking.contains($0) && plan.isInterior($0)
                && BuildSystem.canRemove(at: $0, by: actor, in: world)
        }) {
            return .removeBlock(tile)
        }

        if let tile = nearest(Array(base.ownWalls), to: actor, within: reach, where: {
            plan.isInterior($0) && BuildSystem.canRemove(at: $0, by: actor, in: world)
        }) {
            return .removeBlock(tile)
        }
        return nil
    }

    /// How many of a tile's four sides are your wall or a structure - a hole
    /// in a sealed base, rather than open ground beside it, has at least two.
    /// Structures count because a turret or chest just inside a hole is what
    /// so often leaves the hole behind (Nov 2026).
    private static func holeSides(of tile: GridPoint, walls: Set<GridPoint>, in world: World) -> Int {
        [(0, 1), (0, -1), (1, 0), (-1, 0)].filter {
            let side = GridPoint(col: tile.col + $0.0, row: tile.row + $0.1)
            return walls.contains(side) || world.structureOccupies(side)
        }.count
    }

    /// How many of a tile's four sides touch one of these walls.
    private static func ownNeighbours(of tile: GridPoint, in walls: Set<GridPoint>) -> Int {
        [(0, 1), (0, -1), (1, 0), (-1, 0)].filter {
            walls.contains(GridPoint(col: tile.col + $0.0, row: tile.row + $0.1))
        }.count
    }

    /// The tile within build reach nearest your feet that passes the test, or nil.
    /// A tie goes to the lower tile so the same spot always gives the same answer.
    private static func nearest(_ tiles: [GridPoint], to actor: Actor, within reach: Double,
                                where allowed: (GridPoint) -> Bool) -> GridPoint? {
        var best: (tile: GridPoint, away: Double)?
        for tile in tiles {
            let centre = Vec2(x: Double(tile.col) + 0.5, y: Double(tile.row) + 0.5)
            let away = (centre - actor.feet).length
            guard away <= reach else { continue }
            if let current = best {
                if away > current.away { continue }
                if away == current.away,
                   (tile.row, tile.col) > (current.tile.row, current.tile.col) { continue }
            }
            guard allowed(tile) else { continue }
            best = (tile, away)
        }
        return best?.tile
    }
}
