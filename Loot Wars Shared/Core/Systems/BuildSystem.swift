//
//  BuildSystem.swift
//  Loot Wars
//
//  Placing blocks. Every rule about whether a block may go somewhere lives here and
//  nowhere else - the renderer draws whatever the map says, and input only ever asks.
//

enum BuildSystem {

    static func update(_ world: World, commands: [ActorID: [Command]]) {
        for (id, list) in commands {
            guard let actor = world.actors[id], actor.isAlive else { continue }
            for command in list {
                switch command {
                case .placeBlock(let point):
                    place(at: point, by: actor, in: world)
                case .removeBlock(let point):
                    remove(at: point, by: actor, in: world)
                // Listed rather than defaulted: a new Command should fail to
                // compile here until somebody has decided whether building cares
                // about it.
                case .useItem(let slot):
                    // Walls items, tapped (Dec 2026); anything else is not ours.
                    if let held = world.actors[id]?.inventory, held.slots.indices.contains(slot),
                       held.slots[slot]?.type == .wall {
                        useWalls(slot: slot, by: id, in: world)
                    }
                case .move, .shoot, .openLootbox, .throwToward,
                     .placeChest, .placeArcade, .placeTurret, .storeItem, .takeItem,
                     .dropItem, .buyItem, .sellItem, .upgradeBase, .placeSpikes, .placeSticky, .moveDefense:
                    break
                }
            }
        }
    }

    /// Whether the ground itself is free to build on, ignoring who is asking.
    ///
    /// Split out from canPlace so a bot can plan a route to its next wall from the
    /// other side of the map, where the standing-inside rule below could not
    /// possibly be satisfied yet.
    static func isBuildableTile(_ point: GridPoint, for team: TeamID, in world: World) -> Bool {
        guard world.claim(for: team)?.contains(point) == true else { return false }
        guard !world.map.isOccupied(point) else { return false }
        guard !world.treeTiles.contains(point) else { return false }

        // The tile-sized lookups rather than a walk over every clump and every
        // crate on the map. This is asked per tile of the blueprint's outline every
        // frame, and by every bot that wants somewhere to put a wall.
        // A spike trap does not stop a wall (Dec 2026: "walls dont seem to
        // place near spikes as well, they should always be able to be
        // placed") - the wall goes down and the trap comes back up; see place.
        return !world.structureOccupies(point)
    }

    /// Whether a wall here keeps this team's walls one tile thick.
    ///
    /// A base is a RING, and a ring is one block thick: a wall may run in a line,
    /// turn a corner and meet itself, but never fill in a two-by-two square. That
    /// one rule is all it takes - any wall two thick anywhere contains such a
    /// square, and no single-thickness ring, corners included, ever does. So
    /// doubling a wall up to make it bomb-proof is off the table: one bomb opens
    /// any base, and building is about shape rather than stacking.
    static func keepsWallThin(_ point: GridPoint, for team: TeamID, in world: World) -> Bool {
        func ownWall(_ col: Int, _ row: Int) -> Bool {
            world.map[GridPoint(col: col, row: row)].blockOwner == team
        }

        // The four two-by-two squares this tile is a corner of. If the other
        // three tiles of any of them are already this team's wall, this one would
        // fill it in.
        for dCol in [-1, 1] {
            for dRow in [-1, 1] {
                if ownWall(point.col + dCol, point.row)
                    && ownWall(point.col, point.row + dRow)
                    && ownWall(point.col + dCol, point.row + dRow) {
                    return false
                }
            }
        }
        return true
    }

    static func canPlace(at point: GridPoint, by actor: Actor, in world: World, needsBlock: Bool = true) -> Bool {
        // Not for a few seconds after being bombed - see World.canBuild. The one
        // rule in this file that is about somebody ELSE: a raider needs the hole to
        // still be there on the way out.
        guard world.canBuild(actor.team) else { return false }

        // A block to lay (Dec 2026: "in order to build bases, it requires
        // finding actual blocks").
        if needsBlock, world.wallsCostItems, !hasBlock(actor) { return false }

        guard isBuildableTile(point, for: actor.team, in: world) else { return false }

        // One wall thick - see keepsWallThin.
        guard keepsWallThin(point, for: actor.team, in: world) else { return false }

        // You build your base from inside it - or from a step outside it (Nov
        // 2026). Strictly inside, a corner on the edge of the claim with a
        // turret or chest in the tile diagonally inside it could not be reached
        // from anywhere, and stayed a hole for good. Heath: "sometimes the
        // corner pieces get missed once a base is built and cant be fixed".
        // Measured from the feet. The tile itself must still be in the claim
        // (isBuildableTile).
        guard let claim = world.claim(for: actor.team) else { return false }
        let feet = GridPoint(containing: actor.feet)
        guard feet.col >= claim.origin.col - 1, feet.col <= claim.origin.col + claim.size,
              feet.row >= claim.origin.row - 1, feet.row <= claim.origin.row + claim.size else {
            return false
        }

        // You may block yourself in - you can walk back out through your own wall.
        // Sealing an enemy inside one is not allowed.
        let wouldTrapAnEnemy = world.actors.values.contains {
            $0.team != actor.team && $0.overlaps(point)
        }
        return !wouldTrapAnEnemy
    }

    @discardableResult
    static func place(at point: GridPoint, by asked: Actor, in world: World) -> Bool {
        // As they are now: a run of walls in one tick spends one block each.
        let actor = world.actors[asked.id] ?? asked
        guard canPlace(at: point, by: actor, in: world) else { return false }
        guard world.wallsCostItems, var builder = world.actors[actor.id] else {
            lay(point, reinforced: false, by: actor, in: world)
            return true
        }

        // A block left from an item already opened goes on its own.
        if builder.wallCredit > 0 || builder.reinforcedCredit > 0 {
            let reinforced = builder.wallCredit == 0
            if reinforced { builder.reinforcedCredit -= 1 } else { builder.wallCredit -= 1 }
            world.actors[actor.id] = builder
            lay(point, reinforced: reinforced, by: actor, in: world)
            return true
        }

        // A new item lays three at once (Dec 2026: "walls should place 3 walls
        // at a time similar to reenforced walls"): this one and the next two
        // gaps along the wall from it.
        guard let reinforced = openItem(&builder) else { return false }
        world.actors[actor.id] = builder
        lay(point, reinforced: reinforced, by: actor, in: world)
        layRest(from: [point], reinforced: reinforced, by: actor, in: world)
        return true
    }

    /// Lays a wall block, no questions asked - the caller has checked and paid.
    private static func lay(_ point: GridPoint, reinforced: Bool, by actor: Actor, in world: World) {
        // A trap in the way comes up, and is left at the builder's feet to
        // be picked up and set again somewhere else.
        for trap in world.spikes.values.sorted(by: { ($0.tile.col, $0.tile.row) < ($1.tile.col, $1.tile.row) })
        where trap.covers(point) {
            world.spikes[trap.tile] = nil
            world.spawnGroundItem(.item(trap.sticky ? .sticky : .spikes), at: actor.position, from: trap.centre)
        }
        world.setTile(.block(owner: actor.team), at: point)
        // A walk while building, so nobody outruns their own wall.
        world.actors[actor.id]?.holdSprint(GameConfig.Player.sprintAfterWall)
        // Laid from a reinforcement: it goes up reinforced (Dec 2026).
        if reinforced { world.reinforced.insert(point) }
        world.award(GameConfig.Score.wallPlaced, to: actor.team)

        // That may have been the tile that closed it - see World.recordSealIfNeeded.
        world.recordSealIfNeeded(for: actor.team)
    }

    /// A reinforced block laid by a reinforcement into a hole (Dec 2026) -
    /// see ReinforceSystem.use. Paid for by the caller.
    @discardableResult
    static func layReinforced(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canPlace(at: point, by: actor, in: world, needsBlock: false) else { return false }
        lay(point, reinforced: true, by: actor, in: world)
        return true
    }

    /// After the first of an item's three: the rest along the wall from what
    /// was laid, and whatever does not fit kept as credit for the next tile.
    private static func layRest(from laid: [GridPoint], reinforced: Bool, by actor: Actor, in world: World) {
        var done = laid
        let per = reinforced ? GameConfig.Reinforce.blocksPerUse : GameConfig.Build.blocksPerItem
        while done.count < per {
            let fresh = world.actors[actor.id] ?? actor
            guard let next = gaps(for: fresh, in: world, near: done).first else { break }
            lay(next, reinforced: reinforced, by: fresh, in: world)
            done.append(next)
        }
        let left = per - done.count
        guard left > 0, var builder = world.actors[actor.id] else { return }
        if reinforced { builder.reinforcedCredit += left } else { builder.wallCredit += left }
        world.actors[actor.id] = builder
    }

    // MARK: - The trickle (Dec 2026)

    /// One free Walls item every Build.wallEvery while a bot's base still has
    /// gaps and it holds fewer than Build.wallCap. Bots only (Dec 2026:
    /// "walls shouldnt spawn in the inventory periodically") - you start with
    /// more instead and find the rest; theirs is slower than it was so they
    /// do not race ahead.
    static func supply(_ world: World, dt: Double) {
        guard world.wallsCostItems else { return }
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var actor = world.actors[id], actor.isAlive, actor.ai != nil else { continue }
            actor.wallSupplyTimer -= dt
            guard actor.wallSupplyTimer <= 0 else {
                world.actors[id] = actor
                continue
            }
            actor.wallSupplyTimer = GameConfig.Build.wallEvery
            if actor.inventory.count(of: .wall) < GameConfig.Build.wallCap,
               !world.baseBuilt(actor.team) || world.nextBuildTile(for: actor.team) != nil {
                _ = actor.inventory.add(.wall)
            }
            world.actors[id] = actor
        }
    }

    // MARK: - Blocks to lay (Dec 2026)

    /// Whether this actor has a block to lay: one left from an item already
    /// opened, a Walls item, or a reinforcement - which lays reinforced blocks
    /// ("reenforced upgrades should also count as regular blocks to place").
    static func hasBlock(_ actor: Actor) -> Bool {
        actor.wallCredit > 0 || actor.reinforcedCredit > 0
            || actor.inventory.firstSlot(holding: .wall) != nil
            || actor.inventory.firstSlot(holding: .reinforce) != nil
    }

    /// Opens a new item to build with: true if it was a reinforcement, nil if
    /// there was none. Plain Walls first.
    private static func openItem(_ actor: inout Actor) -> Bool? {
        if let slot = actor.inventory.firstSlot(holding: .wall), actor.inventory.consume(at: slot) != nil {
            return false
        }
        if let slot = actor.inventory.firstSlot(holding: .reinforce), actor.inventory.consume(at: slot) != nil {
            return true
        }
        return nil
    }

    /// Gaps in this team's planned wall that this actor could lay a block in
    /// now, best first, within reach of the actor (Reinforce.reach + carryOn).
    ///
    /// Smarter about holes (Dec 2026: "its easy to leave holes when
    /// building"). The plan is a ring, and the order follows it: with `near`,
    /// a gap right next along the ring from what was just laid comes first, so
    /// three go up as one unbroken run; then a one-tile hole with wall on both
    /// sides; then a gap that carries an existing run on; then anything else.
    /// Nearest to you breaks a tie.
    static func gaps(for actor: Actor, in world: World, near: [GridPoint] = []) -> [GridPoint] {
        // Yours follow the plan the build assistant shows you (it can move
        // with you); the bots' the generated layout.
        let plan: [GridPoint]
        let ring: Set<GridPoint>
        if actor.ai == nil {
            let walls = world.enclosure(of: actor.team).ownWalls
            guard let shown = world.basePlan(for: actor.team, walls: walls, towardsMiddle: true) else { return [] }
            plan = shown.gaps
            ring = Set(shown.gaps).union(walls)
        } else {
            guard let layout = world.baseLayouts[actor.team]?.tiles else { return [] }
            plan = layout
            ring = Set(layout)
        }
        let reach = GameConfig.Reinforce.reach + GameConfig.Reinforce.carryOn
        let just = Set(near)
        func along(_ tile: GridPoint) -> [GridPoint] {
            [GridPoint(col: tile.col + 1, row: tile.row), GridPoint(col: tile.col - 1, row: tile.row),
             GridPoint(col: tile.col, row: tile.row + 1), GridPoint(col: tile.col, row: tile.row - 1)]
                .filter { ring.contains($0) }
        }
        var found: [(tile: GridPoint, score: Double)] = []
        for tile in plan where world.map[tile].blockOwner == nil && !just.contains(tile) {
            let distance = (tile.center - actor.position).length
            guard distance <= reach, canPlace(at: tile, by: actor, in: world, needsBlock: false) else { continue }
            let sides = along(tile)
            let walled = sides.filter { world.map[$0].blockOwner == actor.team || just.contains($0) }.count
            let rank: Double
            if sides.contains(where: { just.contains($0) }) {
                rank = 0
            } else if walled >= 2 {
                rank = 1
            } else if walled == 1 {
                rank = 2
            } else {
                rank = 3
            }
            found.append((tile, rank * 100 + distance))
        }
        found.sort { $0.score != $1.score ? $0.score < $1.score : ($0.tile.row, $0.tile.col) < ($1.tile.row, $1.tile.col) }
        return found.map(\.tile)
    }

    /// The three a tap on a Walls item would lay - see the build assistant.
    /// The first within Reinforce.reach, the rest along the wall from it.
    static func targets(for actor: Actor, in world: World) -> [GridPoint] {
        guard let first = gaps(for: actor, in: world).first(where: {
            ($0.center - actor.position).length <= GameConfig.Reinforce.reach
        }) else { return [] }
        var picked = [first]
        while picked.count < GameConfig.Build.blocksPerItem,
              let next = gaps(for: actor, in: world, near: picked).first(where: { !picked.contains($0) }) {
            picked.append(next)
        }
        return picked
    }

    /// A tap on a Walls item: three blocks at once on the gaps the assistant
    /// showed (Dec 2026).
    static func useWalls(slot: Int, by id: ActorID, in world: World) {
        guard world.wallsCostItems, var actor = world.actors[id], actor.isAlive,
              actor.inventory.slots.indices.contains(slot),
              actor.inventory.slots[slot]?.type == .wall else { return }
        guard let first = targets(for: actor, in: world).first,
              canPlace(at: first, by: actor, in: world, needsBlock: false),
              actor.inventory.consume(at: slot) != nil else { return }
        world.actors[id] = actor
        lay(first, reinforced: false, by: actor, in: world)
        layRest(from: [first], reinforced: false, by: actor, in: world)
    }

    // MARK: - Taking one back down

    /// Your own wall, and only from inside your own base.
    ///
    /// Deliberately the mirror of canPlace rather than a looser rule of its own. If
    /// you had to be standing in your claim to put a wall up, the same should be
    /// true of pulling it down - otherwise a base could be dismantled from outside
    /// it, which is what raiding is for.
    static func canRemove(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard world.map[point].blockOwner == actor.team else { return false }
        return world.claim(for: actor.team)?.contains(GridPoint(containing: actor.feet)) == true
    }

    @discardableResult
    static func remove(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canRemove(at: point, by: actor, in: world) else { return false }

        // The block back (Dec 2026): a third of an item, made whole into
        // one when three are back - at your feet if the bag is full.
        let wasReinforced = world.reinforced.contains(point)
        world.setTile(.floor, at: point)
        if world.wallsCostItems, var builder = world.actors[actor.id] {
            if wasReinforced {
                builder.reinforcedCredit += 1
                if builder.reinforcedCredit >= GameConfig.Reinforce.blocksPerUse {
                    builder.reinforcedCredit -= GameConfig.Reinforce.blocksPerUse
                    if !builder.inventory.add(.reinforce) {
                        world.spawnGroundItem(.item(.reinforce), at: builder.position)
                    }
                }
            } else {
                builder.wallCredit += 1
                if builder.wallCredit >= GameConfig.Build.blocksPerItem {
                    builder.wallCredit -= GameConfig.Build.blocksPerItem
                    if !builder.inventory.add(.wall) {
                        world.spawnGroundItem(.item(.wall), at: builder.position)
                    }
                }
            }
            world.actors[actor.id] = builder
        }
        return true
    }
}
