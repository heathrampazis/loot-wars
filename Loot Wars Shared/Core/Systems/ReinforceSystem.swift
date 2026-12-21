//
//  ReinforceSystem.swift
//  Loot Wars
//
//  Reinforced walls (Dec 2026): a blue item you bolt onto your own wall.
//  One use takes the nearest few blocks of yours in reach; each then takes
//  GameConfig.Reinforce.health bombing (two bombs) - see World.wallHealth(at:of:).
//  Comes off with the wall.
//

enum ReinforceSystem {

    static func update(_ world: World, commands: [ActorID: [Command]]) {
        for (id, list) in commands {
            for command in list {
                guard case .useItem(let slot) = command else { continue }
                use(slot: slot, by: id, in: world)
            }
        }
    }

    /// The blocks one use would reinforce for this actor. Empty when no wall
    /// of theirs without one is in reach.
    ///
    /// Smarter, and always the full three where it can (Dec 2026): it starts
    /// from the block in reach most worth doing - a cracked one before a sound
    /// one, then the nearest - and carries on along the wall from there, so
    /// one use is one solid stretch rather than three scattered blocks. If the
    /// stretch runs out (a corner already done), it takes the next nearest a
    /// little further on.
    static func targets(for actor: Actor, in world: World) -> [GridPoint] {
        let home = actor.ai != nil
            && world.claim(for: actor.team)?.contains(GridPoint(containing: actor.position)) == true
        let reach = home ? GameConfig.Reinforce.botReach : GameConfig.Reinforce.reach
        let further = reach + GameConfig.Reinforce.carryOn
        let centre = GridPoint(containing: actor.position)
        let span = Int(further.rounded(.up)) + 1

        var candidates: [(tile: GridPoint, distance: Double)] = []
        for dRow in -span...span {
            for dCol in -span...span {
                let tile = GridPoint(col: centre.col + dCol, row: centre.row + dRow)
                guard world.map.contains(tile),
                      world.map[tile].blockOwner == actor.team,
                      !world.reinforced.contains(tile) else { continue }
                let distance = (tile.center - actor.position).length
                guard distance <= further else { continue }
                candidates.append((tile, distance))
            }
        }
        // Holes in the wall too (Dec 2026: "if there is a hole in the base ...
        // it should also fill the hole for the 3rd wall rather than just
        // upgrading 2 blocks"): a gap on the outline goes up as a reinforced
        // block of its own - see use.
        let gaps = Set(BuildSystem.gaps(for: actor, in: world))
        for tile in gaps {
            let distance = (tile.center - actor.position).length
            guard distance <= further else { continue }
            candidates.append((tile, distance))
        }
        /// A gap with wall on two sides - a hole, the first thing worth doing.
        func hole(_ tile: GridPoint) -> Bool {
            guard gaps.contains(tile) else { return false }
            let sides = [GridPoint(col: tile.col + 1, row: tile.row), GridPoint(col: tile.col - 1, row: tile.row),
                         GridPoint(col: tile.col, row: tile.row + 1), GridPoint(col: tile.col, row: tile.row - 1)]
            return sides.filter { world.map[$0].blockOwner == actor.team }.count >= 2
        }
        func before(_ a: (tile: GridPoint, distance: Double), _ b: (tile: GridPoint, distance: Double),
                    _ score: (GridPoint, Double) -> Double) -> Bool {
            let sa = score(a.tile, a.distance), sb = score(b.tile, b.distance)
            return sa != sb ? sa < sb : (a.tile.row, a.tile.col) < (b.tile.row, b.tile.col)
        }

        // The first: in reach - a hole first, then a cracked block, then the
        // nearest.
        let first = candidates.filter { $0.distance <= reach }.min {
            before($0, $1) { tile, distance in
                distance - (hole(tile) ? 5 : 0) - (world.wallCracks[tile] != nil ? 3 : 0)
            }
        }
        guard let first else { return [] }
        var picked = [first.tile]
        var left = candidates.filter { $0.tile != first.tile }

        while picked.count < GameConfig.Reinforce.blocksPerUse, !left.isEmpty {
            // Along the wall: touching what is picked (a diagonal counts, for
            // corners), nearest to you; else the next nearest.
            func touching(_ tile: GridPoint) -> Bool {
                picked.contains { abs($0.col - tile.col) <= 1 && abs($0.row - tile.row) <= 1 }
            }
            // A gap right beside what is picked is filled before the next
            // block along is reinforced - the wall gets whole first.
            let next = left.min {
                before($0, $1) { tile, distance in
                    distance + (touching(tile) ? 0 : 100) - (touching(tile) && gaps.contains(tile) ? 2 : 0)
                }
            }
            guard let next else { break }
            picked.append(next.tile)
            left.removeAll { $0.tile == next.tile }
        }
        return picked
    }

    /// Whether this team has a built wall block still to reinforce - asked
    /// by the bots' supply (AISystem), now and then rather than every frame.
    static func hasWork(for team: TeamID, in world: World) -> Bool {
        workLeft(for: team, in: world, upTo: 1) > 0
    }

    /// How many of this team's built wall blocks are still plain, counting
    /// no further than upTo (Dec 2026 - crates ease off reinforcements once
    /// you carry enough for the rest).
    static func workLeft(for team: TeamID, in world: World, upTo limit: Int = .max) -> Int {
        guard let claim = world.claim(for: team) else { return 0 }
        var count = 0
        for row in (claim.origin.row - 1)...(claim.origin.row + claim.size) {
            for col in (claim.origin.col - 1)...(claim.origin.col + claim.size) {
                let tile = GridPoint(col: col, row: row)
                if world.map.contains(tile), world.map[tile].blockOwner == team,
                   !world.reinforced.contains(tile) {
                    count += 1
                    if count >= limit { return count }
                }
            }
        }
        return count
    }

    /// A bot's: the slot to spend when it is stood by its own wall.
    static func slotToUse(by actor: Actor, in world: World) -> Int? {
        guard actor.isAlive,
              let slot = actor.inventory.firstSlot(holding: .reinforce),
              !targets(for: actor, in: world).isEmpty else { return nil }
        return slot
    }

    private static func use(slot: Int, by id: ActorID, in world: World) {
        guard var actor = world.actors[id], actor.isAlive,
              actor.inventory.slots.indices.contains(slot),
              actor.inventory.slots[slot]?.type == .reinforce else { return }
        let tiles = targets(for: actor, in: world)
        guard !tiles.isEmpty, actor.inventory.consume(at: slot) != nil else { return }
        world.actors[id] = actor
        for tile in tiles {
            if world.map[tile].blockOwner == actor.team {
                world.reinforced.insert(tile)
            } else {
                // A hole: laid reinforced, if it can still take a block.
                BuildSystem.layReinforced(at: tile, by: world.actors[id] ?? actor, in: world)
            }
        }
    }
}
