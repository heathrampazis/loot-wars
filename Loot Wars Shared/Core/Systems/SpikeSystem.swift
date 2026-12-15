//
//  SpikeSystem.swift
//  Loot Wars
//
//  Spike traps (Nov 2026): set into your own base's floor, invisible to
//  enemies until somebody steps on one, and then a big bite and a few seconds
//  where everybody can see it. See SpikeTrap and GameConfig.Spikes.
//

enum SpikeSystem {

    static func update(_ world: World, commands: [ActorID: [Command]], dt: Double) {
        place(world, commands: commands)
        // Working loose of a sticky trap.
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var actor = world.actors[id], actor.stuck > 0 else { continue }
            actor.stuck = max(0, actor.stuck - dt)
            world.actors[id] = actor
        }
        guard !world.spikes.isEmpty else { return }

        // Tile order, so a seed replays the same.
        for tile in world.spikes.keys.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            guard var trap = world.spikes[tile] else { continue }

            // Built over, or the base is gone: the trap goes with it.
            guard trap.tiles.allSatisfy({ world.map[$0] == .floor }),
                  world.claim(for: trap.owner) != nil else {
                world.spikes[tile] = nil
                continue
            }

            trap.revealed = max(0, trap.revealed - dt)
            trap.rearm = max(0, trap.rearm - dt)

            if trap.rearm <= 0, let victim = victim(on: tile, of: trap, in: world) {
                if trap.sticky {
                    // Caught fast, and the trap is spent.
                    if var caught = world.actors[victim] {
                        caught.stuck = SpikeTrap.stickTime
                        world.actors[victim] = caught
                    }
                    world.record(.spiked(at: trap.centre, by: trap.owner))
                    world.spikes[tile] = nil
                    continue
                }
                bite(victim, with: &trap, in: world)
            }

            world.spikes[tile] = trap
        }
    }

    // MARK: - Biting

    /// The first enemy standing on it, by their feet. Actors in id order.
    private static func victim(on tile: GridPoint, of trap: SpikeTrap, in world: World) -> ActorID? {
        world.actors.keys.sorted(by: { $0.raw < $1.raw }).first { id in
            guard let actor = world.actors[id], actor.isAlive,
                  actor.team != trap.owner,
                  actor.invulnerability <= 0 else { return false }
            return trap.covers(GridPoint(containing: actor.feet))
        }
    }

    private static func bite(_ id: ActorID, with trap: inout SpikeTrap, in world: World) {
        guard let actor = world.actors[id] else { return }
        let full = max(Double(GameConfig.Spikes.damage),
                       Double(actor.maxHealth) * GameConfig.Spikes.damageShare)
        // Credited to whoever owns the base, so a kill on your spikes is yours.
        CombatSystem.damage(id, amount: Int(full.rounded()),
                            from: world.actorID(of: trap.owner), in: world)
        trap.revealed = GameConfig.Spikes.revealTime
        trap.rearm = GameConfig.Spikes.rearmTime
        world.record(.spiked(at: trap.centre, by: trap.owner))
    }

    // MARK: - Setting them

    /// - Parameter tile: the bottom-left of the two by two.
    static func canPlace(at tile: GridPoint, by actor: Actor, in world: World, item: ItemType = .spikes) -> Bool {
        guard actor.inventory.firstSlot(holding: item) != nil,
              world.spikeCount(ownedBy: actor.team) < GameConfig.Spikes.maxPerBase,
              // Not until the base has been built (Nov 2026) - see
              // ChestSystem.canPlace.
              world.baseBuilt(actor.team),
              let claim = world.claim(for: actor.team),
              claim.contains(GridPoint(containing: actor.feet)) else { return false }

        // Inside the base, like every other piece of furniture (Nov 2026):
        // the ground a turret or machine may use, not anywhere on the claim -
        // so a trap is never set in the wall's line, where the wall would go
        // back over it. Heath: "Spikes should be treated like every other
        // placeable item in a base."
        let ground = world.baseGround(of: actor.team)
        let footprint = SpikeTrap(tile: tile, owner: actor.team)
        for spot in footprint.tiles {
            guard ground.contains(spot),
                  spot != claim.centreTile,
                  // Never on the wall's own line (Dec 2026), where it would
                  // stand in the way of the wall going back up.
                  world.baseLayouts[actor.team]?.tiles.contains(spot) != true,
                  world.map[spot] == .floor,
                  !world.structureOccupies(spot),
                  !world.treeTiles.contains(spot),
                  !world.spikes.values.contains(where: { $0.covers(spot) }) else { return false }
        }
        return true
    }

    @discardableResult
    static func place(at tile: GridPoint, by actor: Actor, in world: World, item: ItemType = .spikes) -> Bool {
        guard canPlace(at: tile, by: actor, in: world, item: item) else { return false }
        var owner = actor
        guard let slot = owner.inventory.firstSlot(holding: item),
              owner.inventory.consume(at: slot) != nil else { return false }
        world.actors[actor.id] = owner
        world.spikes[tile] = SpikeTrap(tile: tile, owner: actor.team, sticky: item == .sticky)
        return true
    }

    // MARK: - Carrying (3D only, Dec 2026) - see TurretSystem.canMove.

    static func canMove(from: GridPoint, to tile: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard Bodies.solid,
              from != tile,
              let trap = world.spikes[from],
              trap.owner == actor.team,
              world.baseBuilt(actor.team),
              let claim = world.claim(for: actor.team),
              claim.contains(GridPoint(containing: actor.feet)) else { return false }

        let ground = world.baseGround(of: actor.team)
        var moved = trap
        moved.tile = tile
        for spot in moved.tiles {
            guard ground.contains(spot),
                  spot != claim.centreTile,
                  // Never on the wall's own line (Dec 2026), where it would
                  // stand in the way of the wall going back up.
                  world.baseLayouts[actor.team]?.tiles.contains(spot) != true,
                  world.map[spot] == .floor,
                  !world.structureOccupies(spot),
                  !world.treeTiles.contains(spot),
                  !world.spikes.values.contains(where: { $0.tile != from && $0.covers(spot) }) else { return false }
        }
        return true
    }

    @discardableResult
    static func move(from: GridPoint, to tile: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canMove(from: from, to: tile, by: actor, in: world), var trap = world.spikes[from] else { return false }
        trap.tile = tile
        world.spikes[from] = nil
        world.spikes[tile] = trap
        return true
    }

    private static func place(_ world: World, commands: [ActorID: [Command]]) {
        for id in commands.keys.sorted(by: { $0.raw < $1.raw }) {
            for command in commands[id] ?? [] {
                let tile: GridPoint, item: ItemType
                switch command {
                case .placeSpikes(let spot): tile = spot; item = .spikes
                case .placeSticky(let spot): tile = spot; item = .sticky
                case .moveDefense(let from, let to):
                    guard world.spikes[from] != nil,
                          let actor = world.actors[id], actor.isAlive else { continue }
                    move(from: from, to: to, by: actor, in: world)
                    continue
                default: continue
                }
                guard let actor = world.actors[id], actor.isAlive else { break }
                place(at: tile, by: actor, in: world, item: item)
            }
        }
    }

    /// Blasts clear traps (Nov 2026): a bomb or popper going off takes out any
    /// trap within `radius` of it - so a careful raider can throw one ahead.
    static func clear(around centre: Vec2, radius: Double, in world: World) {
        for tile in world.spikes.keys.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            guard let trap = world.spikes[tile],
                  trap.tiles.contains(where: { ($0.center - centre).length <= radius }) else { continue }
            world.spikes[tile] = nil
        }
    }
}
