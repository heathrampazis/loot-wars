//
//  ArcadeSystem.swift
//  Loot Wars
//
//  Machines paying out tokens.
//
//  Two rules stop this from becoming a reason to stand still, which is the exact
//  opposite of what the game wants:
//
//  1. A machine will not let more than a few of its tokens pile up uncollected.
//     Camping one therefore caps out, and a circuit between machines beats it.
//  2. It needs a free tile around it to put a token on. Wall one in and it stops.
//

enum ArcadeSystem {

    static func update(_ world: World, commands: [ActorID: [Command]], dt: Double) {
        place(world, commands: commands)
        mend(world, dt: dt)
        emit(world, dt: dt)
    }

    // MARK: - Mending

    /// Health coming back into a machine nobody is shooting.
    ///
    /// Deliberately the same shape as a person recovering at home - a delay, then
    /// whole portions on a tick rather than a smooth trickle - because it is the
    /// same idea and should read the same way. See CombatSystem.recover.
    ///
    /// It exists to make a machine's health mean "can you commit to this" rather
    /// than "how many times have you walked past it". Without it, damage is
    /// permanent, so the correct way to break a machine is to put two shots into
    /// every one you pass and come back in three minutes; a raid becomes an errand
    /// you run in instalments and nobody ever has to stand and fight for one. With
    /// it, a machine you started on and abandoned is a machine you have not dented,
    /// and the health bar over it is a question about right now.
    ///
    /// It is also why the machines could afford to be so much easier to break. The
    /// two changes are one change: less health so a raider can realistically take
    /// one down inside a raid, and mending so that being easy to break does not
    /// mean being impossible to keep.
    ///
    /// Owned machines only. The map's four cannot be damaged at all.
    private static func mend(_ world: World, dt: Double) {
        for id in world.arcades.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var machine = world.arcades[id], machine.owner != nil else { continue }

            machine.secondsSinceHit += dt
            defer { world.arcades[id] = machine }

            guard machine.health < machine.kind.health,
                  machine.secondsSinceHit >= GameConfig.Arcade.mendDelay else {
                machine.mendTimer = GameConfig.Arcade.mendTick
                continue
            }

            machine.mendTimer -= dt
            guard machine.mendTimer <= 0 else { continue }
            machine.mendTimer = GameConfig.Arcade.mendTick

            let portion = max(1, Int((Double(machine.kind.health)
                                      * GameConfig.Arcade.mendPortion).rounded()))
            machine.health = min(machine.kind.health, machine.health + portion)
        }
    }

    // MARK: - Standing one up

    /// Where a machine may go: entirely inside your own walls, clear of everything.
    ///
    /// Two wide and either two or three high, so unlike a chest this needs four or
    /// six tiles rather than one - checked as a block, because a footprint half
    /// inside a wall is not a placement. Measured across 200,000 random layouts,
    /// 98.8% of bases have room for a cabinet and 97.8% still do with a chest
    /// already down; the rest are the tight ones where the spawn tile sits in the
    /// only gap. A mini needs a third less and fits in most of those too, which is
    /// half of why it exists.
    static func canPlace(at origin: GridPoint,
                         kind: ArcadeKind,
                         by actor: Actor,
                         in world: World) -> Bool {

        // No requirement that the wall be shut, and that is a deliberate reversal.
        //
        // It was a hard rule here for one commit, to stop anybody strolling into a
        // half-built base and helping themselves. But the thing that actually stops
        // that is the BOTS not putting furniture out early - which is where the rule
        // now lives, in AIBrain, as a preference rather than a law. Down here it was
        // also telling the player what to do with their own base, and refusing to
        // let somebody set a chest down in a base they have chosen not to finish is
        // a rule protecting them from a decision that is theirs to make. Leave it
        // out in the open and somebody will take it; that is the deal, and it is a
        // legible one.
        guard actor.inventory.firstSlot(holding: .arcade(kind)) != nil else { return false }

        // Not until the base has been built (Nov 2026) - see ChestSystem.canPlace.
        guard world.baseBuilt(actor.team) else { return false }

        // Two to a base, minis included - see GameConfig.Base.maxArcades. Crowding
        // still slows the two that are there.
        // One kiosk to a base in 3D (Dec 2026: "Just make it 1 kiosk").
        let most = Bodies.solid ? 1 : GameConfig.Base.maxArcades
        guard world.arcadeCount(ownedBy: actor.team) < most else { return false }

        // NO CAP. There used to be one machine to a base, and that single line was
        // holding up the whole economy on its own - which is exactly why it had to
        // be replaced rather than simply deleted. Uncapped and undamped, a room you
        // can fit six machines into pays about 860 tokens a match, against a full
        // gear ladder at 150 and a raiding player's entire income at around 136.
        // That is not a strong base, it is the end of the shop.
        //
        // So the limit is a cost instead of a wall: machines crowd, and each one in
        // a base slows the others - see GameConfig.Arcade.crowding. Six machines
        // earn about twice what one does rather than nine times, the floor space
        // they eat is real, and every one of them is another thing a raider is
        // coming for. Nothing here has to say no.

        // The room you actually walled in, not the rectangle the generator drew for
        // this claim. See World.baseGround: asking the plan here let the game
        // suggest a spot inside your own base and then refuse to let you use it.
        let ground = world.baseGround(of: actor.team)

        // Placed from inside, like everything else you build.
        guard world.claim(for: actor.team)?.contains(GridPoint(containing: actor.feet)) == true else {
            return false
        }

        let machine = Arcade(id: ArcadeID(-1), kind: kind, origin: origin,
                             owner: actor.team, emitTimer: 0)

        for tile in machine.tiles {
            guard ground.contains(tile) else { return false }
            guard tile != world.claim(for: actor.team)?.centreTile else { return false }
            guard world.map[tile] == .floor else { return false }
            // Spike traps count as taken ground (Nov 2026).
            guard !world.furnitureOccupies(tile) else { return false }
            guard !world.treeTiles.contains(tile) else { return false }
        }

        // Never where it would box anybody in - see World.keepsBaseOpen.
        guard world.keepsBaseOpen(placing: machine.tiles, for: actor.team) else { return false }

        // Nothing standing where it would appear - it is solid, and four or six
        // tiles of it.
        return !world.actors.values.contains {
            $0.isAlive && $0.hitbox.intersects(machine.hitbox)
        }
    }

    @discardableResult
    static func place(at origin: GridPoint,
                      kind: ArcadeKind,
                      by actor: Actor,
                      in world: World) -> Bool {
        guard canPlace(at: origin, kind: kind, by: actor, in: world) else { return false }

        var owner = actor
        guard let slot = owner.inventory.firstSlot(holding: .arcade(kind)),
              owner.inventory.consume(at: slot) != nil else { return false }

        world.actors[actor.id] = owner
        world.spawnArcade(at: origin, kind: kind, owner: actor.team)
        return true
    }

    // MARK: - Breaking

    /// Takes a machine off the map and spills its reward on the ground.
    ///
    /// The points go to the team that broke it, straight away, because points are
    /// the score. The TOKENS do not: they burst out of the cabinet and land round
    /// the wreck, and somebody has to walk over them. That makes breaking a machine
    /// the start of a scramble rather than a transaction, and a raider who breaks
    /// one and is shot before collecting has paid for it and been paid nothing.
    ///
    /// The one place a machine is broken, so a bullet and a bomb cannot pay out
    /// differently.
    static func destroy(_ id: ArcadeID, by team: TeamID, in world: World) {
        guard let machine = world.arcades[id] else { return }

        world.removeArcade(id)
        world.award(machine.kind.destroyedScore, to: team)

        let value = GameConfig.Arcade.tokenValue
        let count = max(1, machine.kind.destroyedReward / max(1, value))

        // Spread evenly round the wreck with a little wobble, so the coins fan out
        // rather than clumping on one side. Drawn from the world's generator, so a
        // replay spills them in the same places.
        let turn = 2 * Double.pi / Double(count)
        let start = Double.random(in: 0..<turn, using: &world.rng)
        let nearest = GameConfig.Arcade.spillNearest
        let furthest = GameConfig.Arcade.spillFurthest

        for index in 0..<count {
            var spot = machine.centre

            for _ in 0..<GameConfig.Drops.scatterAttempts {
                let angle = start + Double(index) * turn
                    + Double.random(in: -0.35...0.35, using: &world.rng)
                let distance = Double.random(in: nearest...furthest, using: &world.rng)
                let candidate = machine.centre + Vec2.fromAngle(angle) * distance
                if world.isClearForDrop(candidate) {
                    spot = candidate
                    break
                }
            }

            world.spawnGroundItem(.token(value), at: spot, from: machine.centre)
        }

        world.record(.machineDestroyed(id, at: machine.centre))
    }

    // MARK: - Moving your own (Dec 2026)

    /// Your own machine at this origin, if any - the kiosk you can carry to a
    /// new spot in your base like a turret (Dec 2026: "Base kiosks should be
    /// moveable"). See PlacementSystem.defence.
    static func arcadeID(at origin: GridPoint, of team: TeamID, in world: World) -> ArcadeID? {
        world.arcades.values.first { $0.owner == team && $0.origin == origin }?.id
    }

    /// Whether your machine could stand at `origin` instead - the same rules
    /// as putting one down, asked with it lifted out of the way.
    static func canMove(_ id: ArcadeID, to origin: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard Bodies.solid,
              let machine = world.arcades[id],
              machine.owner == actor.team,
              machine.origin != origin,
              world.baseBuilt(actor.team),
              let claim = world.claim(for: actor.team),
              claim.contains(GridPoint(containing: actor.feet)) else { return false }

        world.arcades[id] = nil
        world.furnitureMoved()
        defer {
            world.arcades[id] = machine
            world.furnitureMoved()
        }

        let moved = Arcade(id: id, kind: machine.kind, origin: origin, owner: actor.team, emitTimer: 0)
        let ground = world.baseGround(of: actor.team)
        for tile in moved.tiles {
            guard ground.contains(tile),
                  tile != claim.centreTile,
                  world.map[tile] == .floor,
                  !world.furnitureOccupies(tile),
                  !world.treeTiles.contains(tile) else { return false }
        }
        guard world.keepsBaseOpen(placing: moved.tiles, for: actor.team) else { return false }
        return !world.actors.values.contains { $0.isAlive && $0.hitbox.intersects(moved.hitbox) }
    }

    /// Stands your machine somewhere else: taken up and put down again - a
    /// fresh one of the same kind, so its pay clock starts over.
    @discardableResult
    static func move(_ id: ArcadeID, to origin: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canMove(id, to: origin, by: actor, in: world), let machine = world.arcades[id] else { return false }
        world.removeArcade(id)
        world.spawnArcade(at: origin, kind: machine.kind, owner: actor.team)
        world.furnitureMoved()
        return true
    }

    private static func place(_ world: World, commands: [ActorID: [Command]]) {
        for (id, list) in commands {
            for command in list {
                if case .moveDefense(let from, let to) = command {
                    guard let actor = world.actors[id], actor.isAlive,
                          let moving = arcadeID(at: from, of: actor.team, in: world) else { continue }
                    move(moving, to: to, by: actor, in: world)
                    continue
                }
                guard case .placeArcade(let origin, let kind) = command else { continue }
                guard let actor = world.actors[id], actor.isAlive else { break }
                place(at: origin, kind: kind, by: actor, in: world)
            }
        }
    }

    // MARK: - Paying out

    /// How many tokens this machine will let pile up before it stops.
    ///
    /// The anti-camping valve, and the answer to "why build a base" in one number.
    /// A machine in the open holds three, so standing at one never beats moving
    /// between them. A machine behind a wall that is STANDING holds five, because
    /// nothing is going to walk off with them - which turns it from a thing you
    /// babysit into a thing that earns while you are out playing the match.
    ///
    /// It is also precisely what a raid takes: breach somebody and their bank halves
    /// until they repair it.
    private static func bank(for arcade: Arcade, in world: World) -> Int {
        if arcade.isJackpot { return GameConfig.Arcade.jackpotBank }

        guard let owner = arcade.owner, !world.baseIsBreached(owner) else {
            return arcade.kind.openBank
        }
        return basePile(of: owner, in: world)
    }

    /// How many loose tokens a whole BASE will let pile up before every machine in
    /// it stops.
    ///
    /// ONE allowance for the room, not one each. Per machine was right while a base
    /// could only hold one; with four of them it meant four separate piles measured
    /// in four small overlapping radii, and the better part of twenty tokens on the
    /// floor. That is not a bank, it is litter - and worse, it silently deleted the
    /// rule: a cap that is never reached cannot say "come home and clear this",
    /// which is the one thing it is for.
    ///
    /// The machines' own banks still add up, so a base with a cabinet in it holds
    /// more than one with a single mini and coming home is worth proportionally
    /// more - but the total stops at a ceiling. Beyond that a bigger base earns by
    /// PAYING FASTER while you stand in it, which is what crowding already governs,
    /// rather than by leaving more on the ground while you are somewhere else.
    private static func basePile(of team: TeamID, in world: World) -> Int {
        var total = 0
        for machine in world.arcades.values where machine.owner == team {
            total += machine.kind.sealedBank
        }
        // Bigger with the arcade upgrade, or a faster machine would just fill
        // the same pile sooner - see Upgrades.arcadeRate.
        let boost = upgradeBoost(for: team, in: world)
        let ceiling = Double(GameConfig.Arcade.basePileCeiling) * boost
        return Int(min(ceiling, Double(total) * boost).rounded())
    }

    /// 1, or more with the owner's arcade upgrade (Nov 2026) - see BaseUpgrade.
    private static func upgradeBoost(for team: TeamID, in world: World) -> Double {
        1 + GameConfig.Upgrades.arcadeRate * Double(world.upgradeLevel(.arcades, of: team))
    }

    /// How much is already lying about, as far as THIS machine is concerned.
    ///
    /// The mirror of bank above, and they have to agree about what they are
    /// counting or the comparison is nonsense. A machine standing in the open or in
    /// a breached base answers for itself, in its own radius, because the map's four
    /// stand a long way apart and a breached base is not a room any more. A machine
    /// behind a standing wall answers for the whole base.
    ///
    /// It counts every loose token on that ground, including anything somebody
    /// spilled dying in there. That is deliberate: the cap is about how much is on
    /// the floor, and the floor does not care where it came from.
    private static func pile(for arcade: Arcade, in world: World) -> Int {
        guard let owner = arcade.owner, !world.baseIsBreached(owner) else {
            return world.uncollectedTokens(around: arcade)
        }
        return world.looseTokens(inside: owner)
    }

    /// How long the tokens it pays out survive on the ground.
    ///
    /// Without this the bank above is a fiction. Tokens live ten seconds, which
    /// is the right number for a machine standing in the open - the pile is a thing
    /// you catch, not a thing you find - but it means a full bank can never
    /// coexist: at 2.4 seconds a token the first has expired before the fifth
    /// exists, and a base that banks nothing is a base that pays nothing.
    ///
    /// Behind a shut wall they keep for the best part of a minute, which is the
    /// same argument as the bank itself: nobody is going to wander off with them.
    /// Not forever, though - leave your own machine alone all match and the oldest
    /// still rot, so it remains money you have to come home for.
    private static func lifetime(for arcade: Arcade, in world: World) -> Double {
        guard let owner = arcade.owner, !world.baseIsBreached(owner) else {
            return GameConfig.Arcade.tokenLifetime
        }
        return GameConfig.Arcade.sealedTokenLifetime
    }

    /// How long this machine waits between tokens.
    ///
    /// Faster behind a wall that is standing, and that multiplier is the answer to
    /// "why build a base". Not points for laying bricks - nobody plays for those -
    /// but the machine inside your walls paying half again as fast for as long as
    /// those walls are shut. It makes the wall an income rather than a chore, and
    /// makes repairing one the thing that turns the income back on.
    ///
    /// The map's own machines never qualify: they stand in the open, they belong to
    /// nobody, and being the risky way to earn is their whole job.
    private static func interval(for arcade: Arcade, in world: World) -> Double {
        if arcade.isJackpot {
            return GameConfig.Arcade.emitInterval * GameConfig.Arcade.jackpotRate
        }

        // A mini is slower wherever it stands - see ArcadeKind.rate.
        let base = GameConfig.Arcade.emitInterval * arcade.kind.rate

        guard let owner = arcade.owner else { return base }
        // Faster with the owner's arcade upgrade, open base or not.
        guard !world.baseIsBreached(owner) else {
            return base / upgradeBoost(for: owner, in: world)
        }

        // CROWDING. Every other machine in the same base slows this one down, as
        // though the room only has so many people in it to play them. It is what
        // replaced the one-machine cap: a limit you weigh rather than one you hit,
        // so a second machine is clearly worth standing up and a sixth is mostly
        // floor space. See GameConfig.Arcade.crowding for the arithmetic.
        //
        // Owned and sealed only. The map's four stand a long way apart and belong
        // to nobody, so there is nothing for them to crowd against; and a base
        // standing open has already lost the multiplier this modifies.
        let others = max(0, world.arcadeCount(ownedBy: owner) - 1)
        let crowded = 1 + GameConfig.Arcade.crowding * Double(others)

        return base * GameConfig.Arcade.sealedInterval * crowded
            / upgradeBoost(for: owner, in: world)
    }

    /// Starts and ends jackpots on the map's own machines.
    ///
    /// Rolled from the world's generator in the same fixed order as everything else
    /// here, so a seed still replays exactly - a jackpot is worth a dozen tokens to
    /// whoever is nearest, which is more than enough to send two runs of the same
    /// match in different directions.
    private static func rollJackpot(_ arcade: inout Arcade, in world: World, dt: Double) {
        guard arcade.owner == nil else { return }

        if arcade.jackpotRemaining > 0 {
            arcade.jackpotRemaining = max(0, arcade.jackpotRemaining - dt)
            return
        }

        arcade.jackpotCheck -= dt
        guard arcade.jackpotCheck <= 0 else { return }

        arcade.jackpotCheck = GameConfig.Arcade.jackpotInterval

        guard Double.random(in: 0..<1, using: &world.rng)
                < GameConfig.Arcade.jackpotChance else { return }

        arcade.jackpotRemaining = GameConfig.Arcade.jackpotDuration

        // Paid out at once rather than waiting for the next interval, so there is
        // something on the ground saying so from the moment it starts.
        arcade.emitTimer = 0
        world.record(.jackpot(at: arcade.centre))
    }

    private static func emit(_ world: World, dt: Double) {
        // Sorted keys rather than dictionary order: this draws from the world's
        // generator when it picks a tile, and dictionary order is not stable between
        // runs, so the obvious loop would quietly break seeded replays.
        for id in world.arcades.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var arcade = world.arcades[id] else { continue }

            rollJackpot(&arcade, in: world, dt: dt)

            // The timer runs down and then STAYS down. A machine that is blocked or
            // already full is ready the instant that stops being true, rather than
            // making you wait out another whole interval for something it was
            // holding all along.
            if arcade.emitTimer > 0 {
                arcade.emitTimer -= dt
                world.arcades[id] = arcade
                continue
            }

            guard pile(for: arcade, in: world) < bank(for: arcade, in: world),
                  let spot = world.freeSpot(around: arcade) else {
                world.arcades[id] = arcade
                continue
            }

            // One payout in fifteen is golden. Rolled per token rather than per
            // machine, so a jackpot - a dozen payouts in eight seconds - is also
            // where most golden ones turn up, without either rule having to know
            // the other exists.
            let golden = Double.random(in: 0..<1, using: &world.rng)
                < GameConfig.Arcade.goldenChance

            let value = golden
                ? GameConfig.Arcade.goldenValue
                : GameConfig.Arcade.tokenValue

            world.spawnGroundItem(.token(value), at: spot,
                                  lifetime: lifetime(for: arcade, in: world))
            arcade.emitTimer = interval(for: arcade, in: world)
            world.arcades[id] = arcade
        }
    }
}
