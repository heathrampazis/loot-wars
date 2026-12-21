//
//  MenuShowcase.swift
//  Loot Wars
//
//  The header shot (Dec 2026, TEMPORARY - remove before release with the
//  HEADER button in MenuScene). Heath wanted an App Store header "like a
//  battle scene with the background and characters throwing bombs and
//  shooting and items on the floor". So the menu's map gets a small staged
//  fight: the six people in three duels round the middle of the screen,
//  shooting at each other and lobbing bombs and poppers now and then, with
//  loot lying about. Nothing is simulated - the shots and bombs are moved
//  here and go off where they land - so nobody is hurt and it runs forever.
//

import Foundation

final class MenuShowcase {

    /// The middle of the shot, in tiles - the camera holds on it.
    let focus: Vec2

    private struct Fighter {
        let id: ActorID
        let target: ActorID
        let spot: Vec2
        var nextShot: Double
        let phase: Double
    }
    private var fighters: [Fighter] = []
    private var nextBomb = 1.0
    private var clock = 0.0

    /// Where the three pairs stand, from the middle: one duel on the left, one
    /// on the right, one across the top and bottom. The title sits in the
    /// middle, so nobody stands right behind it.
    private static let spots: [(Vec2, Vec2)] = [
        (Vec2(x: -11, y: 1.8), Vec2(x: -5.5, y: -3.2)),
        (Vec2(x: 10.5, y: -1.6), Vec2(x: 5, y: 3.4)),
        (Vec2(x: -2.4, y: 4.6), Vec2(x: 2.6, y: -4.4))
    ]

    init(world: World) {
        focus = MenuShowcase.pickFocus(in: world)

        let ids = world.actors.keys.sorted { $0.raw < $1.raw }
        let helmets: [HelmetTier] = [.cosmic, .epic, .mythical, .legendary, .common, .legendary]
        let blasters: [BlasterTier] = [.six, .three, .five, .four, .two, .five]
        var placed: [ActorID] = []
        for (pair, spot) in MenuShowcase.spots.enumerated() {
            let a = pair * 2, b = pair * 2 + 1
            guard b < ids.count else { break }
            for (index, offset) in [(a, spot.0), (b, spot.1)] {
                guard var actor = world.actors[ids[index]] else { continue }
                actor.position = MenuShowcase.free(near: focus + offset, in: world)
                actor.helmet = helmets[index % helmets.count]
                actor.blaster = blasters[index % blasters.count]
                actor.health = actor.maxHealth
                actor.moveInput = .zero
                world.actors[ids[index]] = actor
                placed.append(ids[index])
            }
            for (me, them) in [(ids[a], ids[b]), (ids[b], ids[a])] {
                guard let actor = world.actors[me] else { continue }
                fighters.append(Fighter(id: me, target: them, spot: actor.position,
                                        nextShot: Double.random(in: 0.1...0.8),
                                        phase: Double.random(in: 0...6)))
            }
        }
        // Anybody left over steps out of the picture.
        for id in ids where !placed.contains(id) {
            world.actors[id]?.position = focus + Vec2(x: 40, y: 40)
        }
        world.projectiles = []
        world.bombs = []

        // Loot lying about, off the title.
        let loot: [Pickup] = [.item(.helmet(.legendary)), .item(.blaster(.four)), .item(.medkit),
                              .item(.bandage), .item(.bomb), .item(.perk(.speed)),
                              .item(.perk(.overdrive)), .token(5)]
        for pickup in loot {
            for _ in 0..<30 {
                let offset = Vec2(x: Double.random(in: -12...12), y: Double.random(in: -5...5))
                guard abs(offset.x) > 5 || abs(offset.y) > 2.2 else { continue }
                let at = focus + offset
                guard MenuShowcase.isOpen(GridPoint(containing: at), in: world),
                      !fighters.contains(where: { ($0.spot - at).length < 1.2 }) else { continue }
                world.spawnGroundItem(pickup, at: at)
                break
            }
        }
    }

    /// One frame of the fight: everybody sways on their feet, aims at their
    /// opponent and fires every half second or so; now and then somebody
    /// throws a bomb or a popper. Returns the bangs, for Stage3D to show.
    func update(world: World, dt: Double) -> [WorldEvent] {
        clock += dt
        var bangs: [WorldEvent] = []

        for index in fighters.indices {
            var fighter = fighters[index]
            guard var actor = world.actors[fighter.id],
                  let target = world.actors[fighter.target] else { continue }
            let towards = target.position - actor.position
            let dir = towards.length > 0.01 ? towards.normalized() : Vec2(x: 1, y: 0)
            let side = Vec2(x: -dir.y, y: dir.x)
            // A slow shuffle, always squared up to the opponent: the figure
            // faces its aim only while its blaster is "cooling", so that is
            // held on (Dec 2026: "the players arent looking in the correct
            // directions").
            let wave = clock * 0.8 + fighter.phase
            actor.position = fighter.spot + side * (0.22 * sin(wave))
            actor.moveInput = .zero
            actor.aim = dir
            actor.shootCooldown = max(actor.shootCooldown, 0.3)
            if abs(dir.x) > 0.01 { actor.facesLeft = dir.x < 0 }
            world.actors[fighter.id] = actor

            fighter.nextShot -= dt
            if fighter.nextShot <= 0 {
                fighter.nextShot = Double.random(in: 0.9...1.8)   // calmer (Dec 2026: "a little too chaotic")
                world.spawnProjectile(owner: actor.id, team: actor.team,
                                      position: actor.position + dir * 0.5,
                                      velocity: dir * GameConfig.Blaster.projectileSpeed, damage: 0)
                if let last = world.projectiles.indices.last {
                    world.projectiles[last].distanceRemaining = min(GameConfig.Blaster.range,
                                                                    max(1, towards.length - 0.6))
                }
            }
            fighters[index] = fighter
        }

        nextBomb -= dt
        if nextBomb <= 0, let thrower = fighters.randomElement(),
           let actor = world.actors[thrower.id], let target = world.actors[thrower.target] {
            nextBomb = Double.random(in: 3.0...5.0)
            let towards = target.position - actor.position
            let dir = towards.length > 0.01 ? towards.normalized() : Vec2(x: 1, y: 0)
            let landing = towards.length - Double.random(in: 0.5...1.5)
            world.spawnBomb(Bool.random() ? .blast : .popper, owner: actor.id, team: actor.team,
                            position: actor.position + dir * 0.5,
                            velocity: dir * GameConfig.Bomb.speed,
                            range: max(1.5, landing))
        }

        // The shots fly and are gone at the end of their run.
        for index in world.projectiles.indices.reversed() {
            var shot = world.projectiles[index]
            shot.position = shot.position + shot.velocity * dt
            shot.distanceRemaining -= shot.velocity.length * dt
            if shot.distanceRemaining <= 0 {
                world.projectiles.remove(at: index)
            } else {
                world.projectiles[index] = shot
            }
        }
        // The bombs land and go off.
        for index in world.bombs.indices.reversed() {
            var bomb = world.bombs[index]
            bomb.position = bomb.position + bomb.velocity * dt
            bomb.distanceRemaining -= bomb.velocity.length * dt
            if bomb.distanceRemaining <= 0 {
                world.bombs.remove(at: index)
                bangs.append(bomb.kind == .popper ? .confetti(at: bomb.position) : .blast(at: bomb.position))
            } else {
                world.bombs[index] = bomb
            }
        }
        return bangs
    }

    // MARK: - Staging

    /// The spot with the clearest ground round it and some base walls
    /// towards the edges - like the old header, a corner of a base each side.
    private static func pickFocus(in world: World) -> Vec2 {
        let map = world.map
        var best: (score: Double, at: Vec2) = (.infinity, Vec2(x: Double(map.width) / 2, y: Double(map.height) / 2))
        for row in stride(from: 9, to: map.height - 9, by: 2) {
            for col in stride(from: 15, to: map.width - 15, by: 2) {
                var clutter = 0.0, walls = 0.0
                for dy in -7...7 {
                    for dx in -15...15 {
                        let tile = GridPoint(col: col + dx, row: row + dy)
                        guard map.contains(tile) else { continue }
                        let inner = abs(dx) <= 12 && abs(dy) <= 5
                        if map[tile].blockOwner != nil {
                            if abs(dx) <= 8 && abs(dy) <= 4 { clutter += 2 } else { walls += 1 }
                        } else if inner, !isOpen(tile, in: world) {
                            clutter += 1
                        }
                    }
                }
                let score = clutter - min(walls, 24) * 0.5
                if score < best.score { best = (score, Vec2(x: Double(col) + 0.5, y: Double(row) + 0.5)) }
            }
        }
        return best.at
    }

    private static func isOpen(_ tile: GridPoint, in world: World) -> Bool {
        world.map.contains(tile) && world.map[tile] == .floor
            && !world.structureOccupies(tile) && !world.isInTree(tile.center)
    }

    /// The nearest open tile to a spot, so nobody stands in a tree or a wall.
    private static func free(near spot: Vec2, in world: World) -> Vec2 {
        let centre = GridPoint(containing: spot)
        if isOpen(centre, in: world) { return spot }
        for radius in 1...3 {
            for dy in -radius...radius {
                for dx in -radius...radius where max(abs(dx), abs(dy)) == radius {
                    let tile = GridPoint(col: centre.col + dx, row: centre.row + dy)
                    if isOpen(tile, in: world) { return tile.center }
                }
            }
        }
        return spot
    }
}
