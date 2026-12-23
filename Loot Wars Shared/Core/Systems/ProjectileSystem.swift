//
//  ProjectileSystem.swift
//  Loot Wars
//
//  Moves shots, works out what they hit, and retires them when they run out of range.
//
//  A shot travels well under one tile per tick at the current speed, so a simple
//  point check is enough - nothing can tunnel through a wall. If projectile speed
//  ever climbs far higher, this is the function that needs sweeping collision.
//

enum ProjectileSystem {

    static func update(_ world: World, dt: Double) {
        guard !world.projectiles.isEmpty else { return }

        // Actors are checked in a fixed order. Dictionary order is not stable, and
        // with two actors overlapping, "whoever comes first" would decide who takes
        // the hit - which would make the same seed play out differently each run.
        let targets = world.actors.keys.sorted { $0.raw < $1.raw }

        var survivors: [Projectile] = []
        survivors.reserveCapacity(world.projectiles.count)

        for var projectile in world.projectiles {
            let step = projectile.velocity * dt
            projectile.position = projectile.position + step
            projectile.distanceRemaining -= step.length

            if projectile.distanceRemaining <= 0 { continue }

            // The player's shots - their blaster's and their turrets' - end at
            // the edge of their screen (Oct 2026). Nothing can be hit that they
            // cannot see, the same courtesy the bots extend: they may not shoot
            // the player from off screen either. Above and below is where this
            // bites; a landscape screen shows about five tiles each way.
            if world.isPerson(projectile.owner),
               offScreen(projectile.position, of: projectile.owner, in: world) { continue }

            // Walls stop bullets - including your own. You can walk through your
            // base, but you cannot shoot through it.
            let tile = GridPoint(containing: projectile.position)
            if world.map.stopsShots(tile) {
                // Stopped, as before - and a player's own wall takes the hit.
                WallSystem.shot(tile, by: projectile, in: world)
                continue
            }

            if world.isInTree(projectile.position) { continue }

            // Somebody's machine takes the hit rather than merely absorbing it.
            //
            // Checked before the general solid test below, which would otherwise
            // eat the shot first and leave the machine untouched - the order here
            // IS the feature.
            if hitArcade(by: projectile, in: world) { continue }
            if hitChest(by: projectile, in: world) { continue }
            if hitTurret(by: projectile, in: world) { continue }

            // Crates and machines are solid, so they stop a shot too - otherwise
            // bullets sail through something you demonstrably cannot walk through.
            if world.structureBlocks(projectile.position) { continue }

            if let hit = actorHit(by: projectile, in: world, order: targets) {
                if !projectile.fromTurret {
                    world.tally(projectile.owner) { $0.shotsHit += 1 }
                }
                CombatSystem.damage(hit, amount: projectile.damage,
                                    from: projectile.owner, pvp: !projectile.fromTurret, in: world)
                continue
            }

            survivors.append(projectile)
        }

        world.projectiles = survivors
    }

    /// Whether a point is outside a player's own screen. The camera follows
    /// the player, so the screen is the visible half extent either side of them.
    /// Headless (tests, the How to Play stage) the extent is huge and this never
    /// fires.
    static func offScreen(_ point: Vec2, of id: ActorID, in world: World) -> Bool {
        guard let me = world.actors[id] else { return false }
        let away = point - me.position
        let half = world.screen(of: id)
        return abs(away.x) > half.x || abs(away.y) > half.y
    }

    /// Damages an owned machine the shot landed on. Returns whether the shot was
    /// spent, which it is either way - an unowned machine still stops the bullet,
    /// it just does not care.
    ///
    /// Sorted, because this hands out damage and damage decides who dies.
    private static func hitArcade(by projectile: Projectile, in world: World) -> Bool {
        for id in world.arcades.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var machine = world.arcades[id],
                  machine.hitbox.expanded(by: Bodies.shotReach).contains(projectile.position) else { continue }

            // Not the map's. Your own comes loose rather than breaking, to be
            // stood up somewhere else (Dec 2026) - see packUp.
            guard let owner = machine.owner else { return true }
            if owner == projectile.team {
                if let total = packUp(&machine.packUp, at: &machine.packUpAt,
                                      by: projectile, in: world) {
                    if total >= GameConfig.Build.packUpHealth {
                        world.removeArcade(id)
                        world.spawnGroundItem(.item(.arcade(machine.kind)), at: machine.centre,
                                              from: machine.centre)
                        world.record(.packedUp(at: machine.centre))
                    } else {
                        world.arcades[id] = machine
                        world.record(.machineHit(id, at: machine.centre))
                    }
                }
                return true
            }

            machine.health -= projectile.damage

            // Starts the mending clock over. Plink at a machine and wander off and
            // you have achieved nothing; the only way to take one down is to stay
            // and finish it - see ArcadeSystem.mend.
            machine.secondsSinceHit = 0
            machine.mendTimer = GameConfig.Arcade.mendTick

            guard machine.health <= 0 else {
                world.arcades[id] = machine
                world.record(.machineHit(id, at: machine.centre))
                return true
            }

            ArcadeSystem.destroy(id, by: projectile.team, in: world)
            world.record(.blast(at: machine.centre))
            return true
        }

        return false
    }

    /// Damages somebody else's chest the shot landed on. Returns whether the shot
    /// was spent, which it is either way - your own chest still stops the bullet,
    /// it just does not care.
    ///
    /// This is how a chest is opened now: there is no crack command and no timer.
    /// See GameConfig.Chest.health for what that replaced and why.
    ///
    /// Sorted, because this hands out damage and damage decides who scores.
    private static func hitChest(by projectile: Projectile, in world: World) -> Bool {
        for id in world.chests.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let chest = world.chests[id],
                  chest.hitbox.expanded(by: Bodies.shotReach).contains(projectile.position) else { continue }

            ChestSystem.hit(id, for: projectile.damage,
                            by: projectile.owner, of: projectile.team, in: world)
            return true
        }

        return false
    }

    /// Damages somebody else's turret the shot landed on. Your own still stops the
    /// bullet - which is also what its OWN shots rely on not happening, and why a
    /// turret fires from a muzzle outside its body. See Turret.muzzle.
    ///
    /// Sorted, because this hands out damage and damage decides who scores.
    private static func hitTurret(by projectile: Projectile, in world: World) -> Bool {
        for id in world.turrets.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var turret = world.turrets[id],
                  turret.hitbox.expanded(by: Bodies.shotReach).contains(projectile.position) else { continue }

            // Your own comes loose rather than breaking (Dec 2026) - see packUp.
            if turret.owner == projectile.team {
                if let total = packUp(&turret.packUp, at: &turret.packUpAt,
                                      by: projectile, in: world) {
                    if total >= GameConfig.Build.packUpHealth {
                        world.removeTurret(id)
                        world.spawnGroundItem(.item(.turret), at: turret.centre, from: turret.centre)
                        world.record(.packedUp(at: turret.centre))
                    } else {
                        world.turrets[id] = turret
                        world.record(.turretHit(id, at: turret.centre))
                    }
                }
                return true
            }

            TurretSystem.hit(id, for: projectile.damage,
                             by: projectile.owner, of: projectile.team, in: world)
            return true
        }

        return false
    }

    /// A player's shot on their own arcade or turret (Dec 2026): counts towards
    /// picking it up - Build.packUpHealth of damage, each shot within
    /// Build.packUpWindow of the last. Returns the running total, or nil when
    /// the shot does not count: a turret's own shot, a bot's (bots never move
    /// their furniture), or an enemy close enough that this is a fight and the
    /// shot a stray (Build.packUpSafeRange). Chests are never picked up this
    /// way - a chest holds things.
    private static func packUp(_ total: inout Int, at last: inout Double,
                               by projectile: Projectile, in world: World) -> Int? {
        guard !projectile.fromTurret,
              let shooter = world.actors[projectile.owner], shooter.ai == nil,
              !world.enemyNear(shooter, within: GameConfig.Build.packUpSafeRange) else { return nil }
        if world.elapsed - last > GameConfig.Build.packUpWindow { total = 0 }
        total += projectile.damage
        last = world.elapsed
        return total
    }

    private static func actorHit(by projectile: Projectile,
                                 in world: World,
                                 order: [ActorID]) -> ActorID? {
        for id in order {
            guard let actor = world.actors[id] else { continue }

            // Not yourself, not your own team.
            guard actor.team != projectile.team else { continue }

            // The dead and the newly spawned are passed straight through rather
            // than absorbing the shot, so neither can be used as cover.
            guard actor.isAlive, actor.invulnerability <= 0 else { continue }

            guard actor.hitbox.expanded(by: Bodies.shotReach).contains(projectile.position) else { continue }
            return id
        }

        return nil
    }
}
