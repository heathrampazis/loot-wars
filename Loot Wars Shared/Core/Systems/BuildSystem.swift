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
                case .move, .shoot, .openLootbox, .useItem, .throwToward,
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

    static func canPlace(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        // Not for a few seconds after being bombed - see World.canBuild. The one
        // rule in this file that is about somebody ELSE: a raider needs the hole to
        // still be there on the way out.
        guard world.canBuild(actor.team) else { return false }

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
    static func place(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canPlace(at: point, by: actor, in: world) else { return false }
        // A trap in the way comes up, and is left at the builder's feet to
        // be picked up and set again somewhere else.
        for trap in world.spikes.values.sorted(by: { ($0.tile.col, $0.tile.row) < ($1.tile.col, $1.tile.row) })
        where trap.covers(point) {
            world.spikes[trap.tile] = nil
            world.spawnGroundItem(.item(trap.sticky ? .sticky : .spikes), at: actor.position, from: trap.centre)
        }
        world.setTile(.block(owner: actor.team), at: point)
        world.award(GameConfig.Score.wallPlaced, to: actor.team)

        // That may have been the tile that closed it - see World.recordSealIfNeeded.
        world.recordSealIfNeeded(for: actor.team)
        return true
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

        // No refund, because blocks are not yet a resource - there is nothing to
        // give back. The day they cost something, this is where that goes.
        world.setTile(.floor, at: point)
        return true
    }
}
