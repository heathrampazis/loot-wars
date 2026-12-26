//
//  LootSystem.swift
//  Loot Wars
//
//  Opening lootboxes and picking things up.
//
//  Both halves are deliberately here rather than split between input and rendering:
//  the rule about how close you have to stand exists once, and an AI walking over a
//  bandage picks it up through exactly the same code a player does.
//

enum LootSystem {

    static func update(_ world: World, commands: [ActorID: [Command]], dt: Double) {
        openBoxes(world, commands: commands)
        sweepUpItems(world)

        // After the sweep, so something thrown down this tick is not picked back up
        // by the same tick that threw it.
        dropItems(world, commands: commands)

        // After the sweep, so something you reached on its very last tick still
        // counts as picked up rather than as having vanished under your feet.
        world.ageGroundItems(by: dt)
        world.tickLootboxRespawns(dt: dt)
    }

    // MARK: - Opening

    private static func openBoxes(_ world: World, commands: [ActorID: [Command]]) {
        for (id, list) in commands {
            guard let actor = world.actors[id], actor.isAlive else { continue }

            for command in list {
                guard case .openLootbox = command else { continue }

                guard let box = world.reachableLootbox(for: actor) else { break }

                world.removeLootbox(box.id)

                // A supply drop pays its own way: one piece of the best gear in
                // the game, and a fanfare - see SupplyDropSystem.
                if box.supply {
                    world.award(GameConfig.SupplyDrop.score, to: actor.team)
                    world.awardTokens(GameConfig.SupplyDrop.tokens, to: id)
                    var prize = SupplyDropSystem.roll(unlocks: world.unlocks, using: &world.rng)
                    // Never gear you have already passed.
                    for _ in 0..<8 where actor.ai == nil && !LootSystem.isUpgrade(prize, for: actor) {
                        prize = SupplyDropSystem.roll(unlocks: world.unlocks, using: &world.rng)
                    }
                    world.spawnGroundItem(prize, at: box.position)
                    world.record(.supplyDropOpened(at: box.position))
                    break
                }

                let rare = box.rare
                world.award(rare ? GameConfig.Score.rareLootboxOpened
                                 : GameConfig.Score.lootboxOpened, to: actor.team)
                world.awardTokens(rare ? GameConfig.Tokens.perRareLootbox
                                       : GameConfig.Tokens.perLootbox, to: id)

                // ONE item, rare or not. A rare crate is a better roll, not a
                // bigger pile: two things out of it made it briefly better than
                // raiding somebody, and raiding has to stay the best thing you can
                // do with a minute. It is also the difference between a crate you
                // cross the map for and a crate you camp.
                // Bots find power-ups more often than you do - see
                // AI.cratePerkBoost.
                let byBot = world.actors[id]?.ai != nil
                // Gear balance (Nov 2026): you find helmets and blasters a
                // little less often, bots a good deal more often and sometimes a
                // rung better, so they keep pace. Not on Easy.
                let balanced = world.difficulty != .easy
                // And late on, yours catch up (Nov 2026) - see Loot.lateGearFrom.
                let late = GameConfig.Loot.lateGear(at: world.matchProgress)
                let playerShare = balanced
                    ? GameConfig.Loot.playerGearShare
                        + (GameConfig.Loot.lateGearShare - GameConfig.Loot.playerGearShare) * late
                    : max(1, GameConfig.Loot.lateGearShare * late)
                let gearBoost = byBot ? world.difficulty.botGearShare : playerShare
                let behind = !byBot && late > 0 && world.kitBehindBots(id)
                let shares = LootSystem.buildShares(for: id, in: world)
                // A purple crate has no shares, only the table's own Walls.
                let flagless = world.actors[id].map { $0.ai == nil && world.flagLost($0.team) } ?? false
                let wallBoost: Double = flagless ? 0 : 1
                let defence = world.actors[id].map { LootSystem.defenceNeeds(of: $0, in: world) } ?? DefenceNeeds()
                // What you need right now leans the roll (Dec 2026) - see
                // LootSystem.needs. Bots roll as they always have.
                let need = byBot ? LootNeeds() : world.actors[id].map { LootSystem.needs(of: $0, in: world) } ?? LootNeeds()
                let rungUp = byBot
                    ? (balanced ? GameConfig.AI.crateRungUpChance : 0)
                    : late * GameConfig.Loot.lateRungUpChance
                        + (behind ? GameConfig.Loot.behindRungUpBonus : 0)
                var pickup = LootTable.roll(bombShare: world.bombShare,
                                            at: world.matchProgress,
                                            rare: rare,
                                            unlocks: world.unlocks,
                                            perkBoost: byBot ? world.difficulty.botPerkBoost : need.perk,
                                            // More heals for people on the
                                            // easier settings; bots unchanged.
                                            healBoost: byBot ? 1 : world.difficulty.crateHealBoost * need.heal,
                                            gearBoost: gearBoost * need.gear,
                                            wallBoost: wallBoost, reinforceBoost: wallBoost,
                                            buildShares: shares,
                                            defence: defence,
                                            bombBoost: byBot ? 1 : GameConfig.Loot.playerBombBoost * need.bomb,
                                            rungUpChance: rungUp,
                                            capRungUp: !byBot,
                                            using: &world.rng)
                // Less junk gear (3D, Dec 2026: "constantly feels like picking
                // up trash and selling"): a helmet or blaster that is no better
                // than what you wear or carry is rolled again with gear all but
                // taken out, so a crate gives you something you can use.
                // Better still (Dec 2026: "helmets and blasters should be in
                // lootboxes still, but should contain less junk ... the player
                // isnt able to upgrade at the same rate as enemies"): gear you
                // already beat becomes the next rung up of the same thing, so
                // a helmet out of a crate is always one you can wear. Only
                // when you are already at the top is it rolled again.
                if Bodies.solid, !byBot, let opener = world.actors[id],
                   case .item(let type) = pickup, type.isGear,
                   !LootSystem.isUpgrade(pickup, for: opener),
                   let better = LootSystem.nextRung(of: type, for: opener, unlocks: world.unlocks) {
                    pickup = .item(better)
                }
                if Bodies.solid, !byBot, let opener = world.actors[id],
                   !LootSystem.isUpgrade(pickup, for: opener) {
                    pickup = LootTable.roll(bombShare: world.bombShare,
                                            at: world.matchProgress,
                                            rare: rare,
                                            unlocks: world.unlocks,
                                            perkBoost: need.perk,
                                            healBoost: world.difficulty.crateHealBoost * need.heal,
                                            gearBoost: 0,
                                            wallBoost: wallBoost, reinforceBoost: wallBoost,
                                            buildShares: shares,
                                            defence: defence,
                                            bombBoost: GameConfig.Loot.playerBombBoost * need.bomb,
                                            using: &world.rng)
                }
                // Empty hands: a crate is where the first blaster comes from -
                // see Blaster.startsEmptyHanded.
                if let opener = world.actors[id], !world.isArmed(opener) {
                    var armed = false
                    if case .item(.blaster) = pickup { armed = true }
                    if !armed, (!byBot && world.difficulty.softHands)
                        || opener.dryCrates >= GameConfig.Blaster.dryCratesAtMost
                        || Double.random(in: 0..<1, using: &world.rng) < GameConfig.Blaster.firstBlasterChance {
                        pickup = .item(.blaster(rare ? .three : .two))
                        armed = true
                    }
                    world.actors[id]?.dryCrates = armed ? 0 : opener.dryCrates + 1
                }
                // A bot's crate with gear in it that neither the bot nor any person
                // could use pays its price in tokens instead.
                if byBot, case .item(let type) = pickup, type.isGear, let opener = world.actors[id],
                   !LootSystem.isUpgrade(pickup, for: opener), !LootSystem.wantedByPeople(pickup, in: world) {
                    pickup = .token(ShopSystem.sellPrice(of: type))
                }
                world.spawnGroundItem(pickup, at: box.position)

                // The one exception: a stink bomb comes as a pair. The second is
                // flung just clear so both can be seen, and walking over the crate
                // spot picks them both up.
                // Poppers come two or three at a time (Nov 2026).
                if pickup == .item(.popper) {
                    let count = Int.random(in: GameConfig.Popper.perCrate, using: &world.rng)
                    for _ in 1..<max(1, count) {
                        world.spawnGroundItem(pickup,
                                              at: world.scatteredSpot(near: box.position))
                    }
                }
                // Wall blocks by the handful (Dec 2026).
                if pickup == .item(.wall) {
                    let count = Int.random(in: GameConfig.Build.wallsPerCrate, using: &world.rng)
                    for _ in 1..<max(1, count) {
                        world.spawnGroundItem(pickup,
                                              at: world.scatteredSpot(near: box.position))
                    }
                }
                // Reinforcements come by the handful (Dec 2026).
                if pickup == .item(.reinforce) {
                    let count = Int.random(in: GameConfig.Reinforce.perCrate, using: &world.rng)
                    for _ in 1..<max(1, count) {
                        world.spawnGroundItem(pickup,
                                              at: world.scatteredSpot(near: box.position))
                    }
                }
                // Spikes come as a pair (Nov 2026).
                if pickup == .item(.spikes) {
                    for _ in 1..<max(1, GameConfig.Spikes.perCrate) {
                        world.spawnGroundItem(pickup,
                                              at: world.scatteredSpot(near: box.position))
                    }
                }
                if pickup == .item(.stink) || pickup == .item(.foam) {
                    let pair = pickup == .item(.foam)
                        ? GameConfig.Foam.perCrate : GameConfig.Loot.stinkBombsPerCrate
                    for _ in 1..<pair {
                        world.spawnGroundItem(pickup,
                                              at: world.scatteredSpot(near: box.position))
                    }
                }
                break   // one box per tick, however many times it was asked
            }
        }
    }

    /// The rung just above what this actor wears, of the same kind of gear,
    /// if there is one this match allows.
    static func nextRung(of type: ItemType, for actor: Actor, unlocks: Unlocks) -> ItemType? {
        switch type {
        case .helmet:
            return HelmetTier.allCases.first { $0 > actor.helmet && unlocks.allows(.helmet($0)) }.map { .helmet($0) }
        case .blaster:
            return BlasterTier.allCases.first { $0 > actor.blaster && unlocks.allows(.blaster($0)) }.map { .blaster($0) }
        default:
            return nil
        }
    }

    // MARK: - Crates that read you (Dec 2026)

    /// What a crate you open leans towards, by what you need at this moment
    /// (Dec 2026: "it should feel a bit dynamic. work out what the player
    /// needs at each moment of the game and cater to that a bit"). Each is a
    /// multiplier on that kind of row, never so strong the rest stop
    /// turning up:
    ///   heal - hurt, or under half a bar of healing on you: more; two
    ///          bars or more: fewer. A bit more again with your base open.
    ///   bomb - none on you once bombs are about: more; three or more:
    ///          fewer. A bit more again in the endgame.
    ///   gear - behind the bots' average helmet and blaster: more; well
    ///          ahead: fewer.
    ///   perk - no power-up running or held: more; holding one: fewer.
    /// Walls and reinforcements already read your base - see buildBoosts.
    static func needs(of actor: Actor, in world: World) -> LootNeeds {
        var need = LootNeeds()
        let more = GameConfig.Loot.needMore, less = GameConfig.Loot.needLess

        let health = Double(actor.health) / Double(max(1, actor.maxHealth))
        let healing = actor.inventory.slots.compactMap { $0 }
            .reduce(0.0) { $0 + $1.type.healFraction * Double($1.count) }
        if health < 0.5 || healing < 0.5 {
            need.heal = more
        } else if healing >= 2 {
            need.heal = less
        }
        if world.baseIsBreached(actor.team) { need.heal *= 1.2 }

        if world.bombsAllowed {
            let bombs = actor.inventory.count(of: .bomb)
            if bombs == 0 {
                need.bomb = more
            } else if bombs >= 3 {
                need.bomb = less
            }
            if world.inEndgame || world.finalBattle { need.bomb *= 1.3 }
        }

        let bots = world.actors.values.filter { $0.ai != nil && $0.isAlive }
        if !bots.isEmpty {
            let theirs = bots.reduce(0.0) { $0 + Double($1.helmet.rawValue + $1.blaster.rawValue) / 2 }
                / Double(bots.count)
            let yours = Double(actor.helmet.rawValue + actor.blaster.rawValue) / 2
            if yours < theirs - 0.4 {
                need.gear = more
            } else if yours > theirs + 0.6 {
                need.gear = less
            }
        }

        let holdsPerk = actor.inventory.slots.contains { $0?.type.perk != nil }
        if holdsPerk {
            need.perk = less
        } else if actor.perk == nil {
            need.perk = 1.35
        }
        return need
    }

    /// Base defences by how many the base still has room for (Dec 2026:
    /// "there needs to be more defences if the game knows the base doesnt
    /// have any. no need to over spawn them though once max defenses are
    /// placed"). Placed and carried both count. Before the first seal there
    /// is nowhere to put one, so the crate rolls as usual.
    ///   none yet: Loot.defenceNone; some room left: defenceSome;
    ///   full: defenceFull.
    static func defenceNeeds(of actor: Actor, in world: World) -> DefenceNeeds {
        let team = actor.team
        guard world.wallsCostItems, world.baseBuilt(team) else { return DefenceNeeds() }
        let bag = actor.inventory
        func lean(room: Int, of most: Int) -> Double {
            if room <= 0 { return GameConfig.Loot.defenceFull }
            if room >= most { return GameConfig.Loot.defenceNone }
            return GameConfig.Loot.defenceSome
        }
        let traps = GameConfig.Spikes.maxPerBase
        let turrets = GameConfig.Base.maxTurrets
        let kiosks = Bodies.solid ? 1 : GameConfig.Base.maxArcades
        return DefenceNeeds(
            trap: lean(room: traps - world.spikeCount(ownedBy: team)
                            - bag.count(of: .spikes) - bag.count(of: .sticky), of: traps),
            turret: lean(room: turrets - world.turretCount(ownedBy: team) - bag.count(of: .turret), of: turrets),
            kiosk: lean(room: kiosks - world.arcadeCount(ownedBy: team) - bag.count(of: .arcade(.mini)), of: kiosks))
    }

    // MARK: - Crates that read your base (Dec 2026)

    /// Walls and reinforcements as shares of a crate this actor opens, by
    /// what their base needs right now (Dec 2026: "spawn the walls decently
    /// commonly until they arent as necessary (ie once the base is built and
    /// only really spawn upgraded walls until the base is upgraded etc). once
    /// raided, bring in the walls again ... priority based and dynamic").
    /// In order:
    ///   1. Blocks missing (no base yet, or holes after a raid) - Walls, more
    ///      the more is missing, less what you already carry.
    ///   2. Whole, plain blocks left - reinforcements the same way.
    ///   3. Nothing to do, or carrying enough - a trickle of each.
    /// A person whose flag is gone gets next to none - Loot.flaglessWallShare.
    /// Nil where Walls aren't items (the old free-build modes).
    static func buildShares(for id: ActorID, in world: World) -> BuildShares? {
        guard world.wallsCostItems, let actor = world.actors[id] else { return nil }
        let tuning = GameConfig.Loot.self
        let team = actor.team
        // Bots keep theirs, so they are no better armed for losing a flag.
        if actor.ai == nil, world.flagLost(team) {
            return BuildShares(walls: tuning.flaglessWallShare, reinforce: tuning.flaglessWallShare)
        }
        let carriedWalls = actor.inventory.count(of: .wall) * GameConfig.Build.blocksPerItem + actor.wallCredit
        let carriedReinforce = actor.inventory.count(of: .reinforce) * GameConfig.Reinforce.blocksPerUse

        let missing = blocksMissing(for: actor, in: world)
        if missing > 0 {
            let short = missing - carriedWalls - carriedReinforce
            let walls = short > 0
                ? min(tuning.wallsShareMax, tuning.wallsShareMin + tuning.wallsSharePerBlock * Double(short))
                : tuning.wallsTrickle
            return BuildShares(walls: walls,
                               reinforce: world.baseBuilt(team) ? tuning.reinforceWhileBuilding : tuning.reinforceTrickle)
        }
        let plain = ReinforceSystem.workLeft(for: team, in: world) - carriedReinforce
        if plain > 0 {
            return BuildShares(walls: tuning.wallsTrickle,
                               reinforce: min(tuning.reinforceShareMax,
                                              tuning.reinforceShareMin + tuning.reinforceSharePerBlock * Double(plain)))
        }
        return BuildShares(walls: tuning.wallsTrickle, reinforce: tuning.reinforceTrickle)
    }

    /// Wall blocks this actor's base is still missing: the plan the build
    /// assistant shows for you, the generated layout for a bot.
    private static func blocksMissing(for actor: Actor, in world: World) -> Int {
        if actor.ai == nil {
            let walls = world.enclosure(of: actor.team).ownWalls
            guard let plan = world.basePlan(for: actor.team, walls: walls, towardsMiddle: true) else {
                return world.baseBuilt(actor.team) ? 0 : 20
            }
            return plan.gaps.filter { world.map[$0].blockOwner == nil }.count
        }
        return world.upcomingBuildTiles(for: actor.team, count: .max).count
    }

    // MARK: - Putting something down

    private static func dropItems(_ world: World, commands: [ActorID: [Command]]) {
        for (id, list) in commands {
            for command in list {
                guard case .dropItem(let slot, let toward) = command else { continue }

                // Re-read per command: two drops can land in one tick, and the
                // second has to see what the first did to the bag.
                guard var actor = world.actors[id], actor.isAlive,
                      let stack = actor.inventory.stack(at: slot),
                      let spot = toward.flatMap({ spotToFling(from: actor, toward: $0, in: world) })
                        ?? spotToThrow(from: actor, in: world) else { continue }

                // In 3D the whole stack goes (Dec 2026: "Items should drop the
                // full stack, there is no point in dropping 1 at a time"),
                // flying out of you and landing in a little spread round the
                // spot. 2D drops one, where it lands.
                let count = Bodies.solid ? stack.count : 1
                var dropped = 0
                for _ in 0..<count {
                    guard actor.inventory.consume(at: slot) != nil else { break }
                    let at = dropped == 0 ? spot : world.scatteredSpot(near: spot)
                    world.spawnGroundItem(.item(stack.type), at: at,
                                          from: Bodies.solid ? actor.position : nil)
                    dropped += 1
                }
                guard dropped > 0 else { continue }
                world.actors[id] = actor
            }
        }
    }

    /// Where a flicked item lands (3D, Dec 2026): out along the flick, as far
    /// as there is clear ground for it, and never under the thrower's feet.
    private static func spotToFling(from actor: Actor, toward: Vec2, in world: World) -> Vec2? {
        guard toward.length > 0.01 else { return nil }
        let heading = toward.normalized()
        let box = actor.hitbox
        for distance in GameConfig.Drops.flingDistances {
            let spot = actor.position + heading * distance
            guard world.isClearForDrop(spot), !box.contains(spot) else { continue }
            return spot
        }
        return nil
    }

    /// Somewhere BEHIND the actor an item can actually be left.
    ///
    /// Behind, and that is the whole of it. Thrown forwards, an item landed in the
    /// direction you were already travelling, so dropping something on the run put
    /// it exactly where your next step took you and the pickup sweep handed it
    /// straight back - you could only ever get rid of anything by stopping first.
    /// Dropped over your shoulder, walking away from it is the default rather than
    /// something you have to arrange.
    ///
    /// Behind means opposite the WALK, not opposite the aim, and the two are
    /// different on a twin-stick game: running one way while shooting another is
    /// the normal state of a fight, and it is the walking that decides where you
    /// are about to be. The aim is the fallback for somebody standing still, who
    /// has no direction of travel to be opposite to.
    ///
    /// The compass sweep behind it is unchanged: the spot still has to be reachable
    /// - not inside a wall, a tree or a crate - AND outside the thrower's own
    /// hitbox, so a drop against a wall at your back still finds somewhere to go
    /// rather than being refused.
    ///
    /// No randomness here, unlike a death drop. A fixed search order keeps a seeded
    /// match reproducible without touching the world's generator at all.
    private static func spotToThrow(from actor: Actor, in world: World) -> Vec2? {
        let travel = actor.moveInput.length > 0.01
            ? actor.moveInput.normalized()
            : (actor.aim.length > 0.01 ? actor.aim.normalized() : Vec2(x: 1, y: 0))

        // Over the shoulder. The sweep below starts here and works round.
        let facing = travel * -1
        let box = actor.hitbox
        let turn = 2 * Double.pi / 8

        for step in 0..<8 {
            let heading = Vec2.fromAngle(facing.angle + Double(step) * turn)

            for distance in GameConfig.Drops.throwDistances {
                let spot = actor.position + heading * distance
                guard world.isClearForDrop(spot), !box.contains(spot) else { continue }
                return spot
            }
        }

        // Walled in on every side at every distance. Refuse rather than drop it
        // somewhere it cannot be picked up again - keeping the item is the kinder
        // failure by a long way.
        return nil
    }

    // MARK: - Picking up

    /// Returns false when the actor has no use for it, and the pickup stays put.
    /// Walking over something and having it vanish is worse than leaving it.
    private static func take(_ pickup: Pickup, by actor: inout Actor, in world: World) -> Bool {
        switch pickup {
        case .item(let type):
            // Gear you already beat stays on the grass - see Actor.wantsFromGround.
            guard actor.wantsFromGround(type) else { return false }

            // And a machine you have nowhere to put stays there too.
            //
            // One to a base, so a second is unplaceable the moment it is picked up
            // - it would ride around in a slot until it was sold. That was merely
            // untidy while everybody had to find their own; now that bots are
            // issued one when their wall shuts, seven actors who cannot use a
            // machine would still have been sweeping every one off the map before
            // the player reached it, and the player is the only one who still has
            // to FIND theirs. Left where it fell, it is still there when they get
            // to it.
            //
            // The refusal that used to stand here is gone with the one-machine cap.
            // It read: leave a machine on the ground if this team already has one,
            // so that seven bots who could not use a second would stop sweeping
            // them off the map before the player found one. Nobody is full up any
            // more - a base takes as many as it has floor for - so there is nothing
            // left to protect the player from. See ArcadeSystem.canPlace for what
            // replaced the cap.

            // Worked out BEFORE acquire, because acquire is precisely what stops
            // it being true: a helmet that beats yours is on your head by the time
            // that call returns, and asking afterwards compares it with itself.
            let worn: Bool
            switch type {
            case .helmet(let tier):  worn = tier > actor.helmet
            case .blaster(let tier): worn = tier > actor.blaster
            case .bandage, .medkit, .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .arcade, .turret, .reinforce, .wall, .perk:
                worn = false
            }

            // Worn if it beats what is on, bagged if it does not - and that rule
            // lives on the Actor, so walking over a helmet and pulling one out of a
            // chest cannot come to different conclusions.
            guard actor.acquire(type) else { return false }

            world.record(.pickedUp(type, by: actor.id, worn: worn))
            return true

        case .token(let value):
            actor.tokens += value
            world.tally(actor.id) { $0.tokensEarned += value }
            world.award(GameConfig.Score.tokenCollected * value, to: actor.team)
            world.record(.tokensPickedUp(value, by: actor.id))
            return true
        }
    }

    /// Whether this actor is standing on something their BAG has no room for.
    ///
    /// Almost exactly the sweep's own test now, which it has not been for a while.
    /// wantsFromGround used to turn gear down for being a rung you had already
    /// beaten, and this did not - so a player could stand on a Common helmet, be
    /// refused, and be told nothing. That special case is gone; gear is taken if it
    /// can be held, like everything else.
    ///
    /// One refusal is still not covered: a machine when your base already has one.
    /// That is deliberate, because the hint this drives says "hold an item to sell
    /// it", and selling something does not help - you have nowhere to put a second
    /// machine however much room is in the bag. A full bag remains a strict subset
    /// of what the sweep turns down, so this can never claim a refusal about
    /// something that is quietly being collected.
    ///
    /// A token is excluded because a token is never refused: it goes to a counter
    /// rather than into a pocket, so it cannot be the thing somebody is standing
    /// over wondering about.
    static func blockedPickup(for actor: Actor, in world: World) -> Bool {
        guard actor.isAlive else { return false }
        let reach = pickupReach(of: actor)

        return world.groundItems.values.contains { item in
            guard reach.contains(item.position) else { return false }
            guard case .item(let type) = item.pickup else { return false }
            return !actor.canAcquire(type)
        }
    }

    /// Where an actor picks things up: its hitbox. In a 3D match (Dec 2026:
    /// "a weird delay when picking up items") the body is a slimmer box and
    /// the items are drawn bigger, so you stood visibly on top of something
    /// before your box reached its middle - the reach grows by about an item's
    /// half-width there.
    private static func pickupReach(of actor: Actor) -> Box {
        Bodies.solid ? actor.hitbox.expanded(by: Bodies.pickupReach) : actor.hitbox
    }

    private static func sweepUpItems(_ world: World) {
        guard !world.groundItems.isEmpty else { return }

        var collected: [GroundItemID] = []

        for actorID in Array(world.actors.keys) {
            guard var actor = world.actors[actorID], actor.isAlive else { continue }

            let reach = pickupReach(of: actor)

            for item in world.groundItems.values {
                guard !collected.contains(item.id) else { continue }

                // The actor's real hitbox, the same one walls and crates are tested
                // against. No separate pickup radius to drift out of step with it.
                guard reach.contains(item.position) else { continue }

                if take(item.pickup, by: &actor, in: world) {
                    collected.append(item.id)
                }
            }

            world.actors[actorID] = actor
        }

        for id in collected {
            world.removeGroundItem(id)
        }
    }
}

extension LootSystem {
    /// Whether any person in the match would be glad of this (Dec 2026: "there
    /// is still a bit too much junk spawning that the player doesnt want").
    /// Gear nobody playing could wear never reaches the ground. With every
    /// person out it is only the bots' business, so the answer is yes.
    static func wantedByPeople(_ pickup: Pickup, in world: World) -> Bool {
        let people = world.actors.values.filter { $0.ai == nil && !$0.isOut }
        return people.isEmpty || people.contains { isUpgrade(pickup, for: $0) }
    }

    /// Gear this actor would be glad of: better than what they wear and than
    /// anything like it already in their bag. Anything that is not gear is.
    static func isUpgrade(_ pickup: Pickup, for actor: Actor) -> Bool {
        let carried = actor.inventory.slots.compactMap { $0?.type }
        switch pickup {
        case .item(.helmet(let tier)):
            return tier > actor.helmet && !carried.contains { if case .helmet(let t) = $0 { return t >= tier }; return false }
        case .item(.blaster(let tier)):
            return tier > actor.blaster && !carried.contains { if case .blaster(let t) = $0 { return t >= tier }; return false }
        default:
            return true
        }
    }
}
