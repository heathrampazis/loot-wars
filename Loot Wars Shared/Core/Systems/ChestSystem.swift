//
//  ChestSystem.swift
//  Loot Wars
//
//  Putting chests down, and moving things in and out of them.
//
//  Every transfer below checks there is somewhere for the item to GO before taking
//  it from where it is. That ordering is the whole safety property: get it the wrong
//  way round and a tap on a full chest quietly deletes what you were holding, which
//  is the worst bug an inventory can have and the hardest to notice.
//

enum ChestSystem {

    static func update(_ world: World, commands: [ActorID: [Command]], dt: Double) {
        restock(world, dt: dt)
        mend(world, dt: dt)

        for (id, list) in commands {
            for command in list {
                // Re-read the actor per command rather than once per list: two taps
                // can land in the same tick, and the second must see what the first
                // did to the inventory.
                guard let actor = world.actors[id], actor.isAlive else { break }

                switch command {
                case .placeChest(let point):
                    place(at: point, by: actor, in: world)
                case .storeItem(let chest, let slot):
                    store(from: slot, by: id, into: chest, in: world)
                case .takeItem(let chest, let slot):
                    take(from: slot, of: chest, by: id, in: world)
                case .openLootbox:
                    // The same "open what I'm at" a crate answers - somebody
                    // else's chest opens like one (Dec 2026).
                    if let chest = world.reachableRaidChest(for: actor) {
                        openRaided(chest.id, by: id, in: world)
                    }
                case .move, .placeBlock, .removeBlock, .shoot,
                     .useItem, .throwToward, .dropItem, .buyItem, .sellItem, .upgradeBase, .placeSpikes, .placeSticky, .moveDefense,
                     .placeArcade, .placeTurret:
                    break
                }
            }
        }
    }

    // MARK: - Putting one down

    static func canPlace(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard actor.inventory.firstSlot(holding: .chest) != nil else { return false }

        // Two to a base - see GameConfig.Base.maxChests.
        guard world.chestCount(ownedBy: actor.team) < GameConfig.Base.maxChests else { return false }

        // Not until the base has been built - its wall shut once (Nov 2026).
        // Heath: "Everything should only be placeable as well once a base has
        // been built." Once it has, an open wall later is still your call, as
        // below.
        guard world.baseBuilt(actor.team) else { return false }

        // Never on a spike trap (Nov 2026): a trap is base furniture too.
        guard !world.spikeCovers(point) else { return false }

        // Shut NOW is not required, and that is a deliberate reversal.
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

        // The same ground rules a wall answers to: your own claim, nothing already
        // there. A chest is furniture in your base, not something you leave lying
        // in the open for anyone to walk up to.
        guard BuildSystem.isBuildableTile(point, for: actor.team, in: world) else { return false }

        // And placed from inside, like a wall - measured from the feet, so it is
        // standing on your own ground rather than leaning over the fence.
        guard world.claim(for: actor.team)?.contains(GridPoint(containing: actor.feet)) == true else {
            return false
        }

        // Never where it would box anybody in, or cover the spot people respawn
        // on - see World.keepsBaseOpen.
        guard world.keepsBaseOpen(placing: [point], for: actor.team) else { return false }

        // A chest is solid, so one appearing under somebody would shove them out of
        // the way - yourself included.
        let box = Box(tile: point)
        return !world.actors.values.contains { $0.isAlive && $0.hitbox.intersects(box) }
    }

    @discardableResult
    static func place(at point: GridPoint, by actor: Actor, in world: World) -> Bool {
        guard canPlace(at: point, by: actor, in: world) else { return false }

        var owner = actor
        guard let slot = owner.inventory.firstSlot(holding: .chest),
              owner.inventory.consume(at: slot) != nil else { return false }

        world.actors[actor.id] = owner
        let chest = world.spawnChest(at: point, owner: actor.team)

        // A bot's chest arrives with something in it. See GameConfig.Chest.stockCount
        // for why this is a credit rather than a simulation - and note it is bots
        // only, because a player's chest is theirs to fill.
        if actor.ai != nil { stock(chest, in: world) }

        world.award(GameConfig.Score.chestPlaced, to: actor.team)
        return true
    }

    /// Puts an item back into raided bot chests, a little at a time.
    ///
    /// Iterated in id order rather than dictionary order: this draws from the
    /// world's generator, and a dictionary's iteration order is not stable between
    /// runs, so doing it the obvious way would quietly break seeded replays.
    private static func restock(_ world: World, dt: Double) {
        for id in world.chests.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var chest = world.chests[id], chest.selfStocking else { continue }

            // A looted chest waits for its base to be sealed again, which fills
            // it in one go (Dec 2026) - see World.furnish.
            guard !chest.looted else { continue }

            // Nothing comes back while there is a hole in the wall.
            //
            // The owner has to shut the base before it starts paying again, which
            // is what stops a raider standing in a broken base collecting an item
            // every half minute forever. Repair is the thing that turns the supply
            // back on, rather than a chore with no reward attached.
            //
            // PAUSED, not reset, and that one word was the whole "enemy bases never
            // have anything in them" problem. This used to shove the timer back up
            // to the full restockInterval on every frame the wall was open - so
            // restockAfterRaid, the short wait a robbed chest is supposed to get,
            // was overwritten before it could ever tick. It was unreachable by
            // construction: you cannot empty a chest without breaching the base
            // that holds it, so the short clock never once ran in a real match. The
            // actual turnaround was the grace period, plus the walk home, plus the
            // repair, plus a full 28 seconds - and then another 28 for the second
            // item, and another for the third.
            guard !world.baseIsBreached(chest.owner) else { continue }

            chest.restockTimer -= dt

            if chest.restockTimer <= 0 {
                chest.restockTimer = GameConfig.Chest.restockInterval

                // Room for more: put something back. Full: bring what is already in
                // there up to date instead.
                //
                // A full chest used to simply park its timer, which meant a base
                // nobody raided sat on its opening-minute Commons for the whole
                // match - the chests that were hardest to reach were the ones
                // holding the most out-of-date loot. Now the same clock that
                // refills a raided chest ages an unraided one forwards.
                let held = chest.contents.slots.compactMap { $0 }.reduce(0) { $0 + $1.count }

                if held < GameConfig.Chest.restockCeiling {
                    add(oneItemTo: &chest, in: world)

                    // A chest stripped to the boards puts back TWO on its first
                    // tick rather than one. One item in a chest is not a reason to
                    // cross a map and blow a hole in something, so a base coming
                    // back from a raid one item at a time spent most of its
                    // recovery not being worth raiding - which is the same as still
                    // being empty, just with a longer wait attached.
                    if held == 0 { add(oneItemTo: &chest, in: world) }
                } else {
                    refresh(&chest, in: world)
                }
            }

            world.chests[id] = chest
        }
    }

    /// Fills a chest and puts it on the restock clock.
    ///
    /// Called for a chest a bot has just put down, and for the one every base
    /// starts the match with - see World's setup. Both want the same thing: a base
    /// that is worth breaking into before anybody has done anything.
    ///
    /// Draws from world.rng in a fixed order, so a seed still replays exactly.
    static func stock(_ id: ChestID, in world: World) {
        guard var chest = world.chests[id] else { return }

        chest.selfStocking = true

        let count = Int.random(in: GameConfig.Chest.stockCount, using: &world.rng)
        for _ in 0..<count { add(oneItemTo: &chest, in: world) }

        world.chests[id] = chest
    }

    private static func add(oneItemTo chest: inout Chest, in world: World) {
        let rows = stockRows(in: world)
        let total = rows.reduce(0) { $0 + $1.weight }
        var pick = Int.random(in: 0..<total, using: &world.rng)

        for entry in rows {
            if pick < entry.weight {
                _ = chest.contents.add(entry.item)
                return
            }
            pick -= entry.weight
        }
    }

    /// The band the match is in, minus anything it is too early for.
    ///
    /// Same grace period the crates observe: a chest full of bombs in the first two
    /// minutes would be a way round the one thing the grace period is for.
    private static func stockRows(in world: World) -> [(item: ItemType, weight: Int)] {
        // Locked gear steps down a rung (Cosmic to Mythical) rather than
        // vanishing, so a late chest stays a late chest before Cosmic is
        // unlocked. Anything with no stand-in is left out.
        var rows = GameConfig.Chest.stockTable(at: world.matchProgress)
            .compactMap { row in world.unlocks.clamp(row.item).map { (item: $0, weight: row.weight) } }
        // Fireworks in every band while testing - see Loot.fireworksTestWeight.
        if GameConfig.Loot.testingFireworks, GameConfig.Loot.fireworksTestWeight > 0,
           world.unlocks.allows(.fireworks) {
            rows.append((item: .fireworks, weight: GameConfig.Loot.fireworksTestWeight / 3))
        }
        return world.bombsAllowed ? rows : rows.filter { $0.item != .bomb && $0.item != .popper && $0.item != .fireworks }
    }

    // MARK: - Keeping pace with the match

    /// Swaps the most out-of-date thing in a full chest for something the match
    /// would hand out now.
    ///
    /// Replaces rather than adds - the chest holds exactly what it held, so this
    /// cannot be farmed by leaving a base alone, and a raid on an old base is worth
    /// making rather than worth more.
    ///
    /// One conversion, then upgrades only. A chest with nothing but supplies in it
    /// turns ONE of them into gear and no more, because a rule that kept converting
    /// would end every long match with chests full of helmets and no bandages in
    /// them anywhere.
    private static func refresh(_ chest: inout Chest, in world: World) {
        let rows = stockRows(in: world)
        let gear = rows.filter { $0.item.isGear }
        guard !gear.isEmpty else { return }

        guard let slot = staleSlot(in: chest, against: gear) else { return }

        let total = gear.reduce(0) { $0 + $1.weight }
        var pick = Int.random(in: 0..<total, using: &world.rng)

        var replacement: ItemType?
        for entry in gear {
            if pick < entry.weight { replacement = entry.item; break }
            pick -= entry.weight
        }

        guard let item = replacement,
              let removed = chest.contents.consume(at: slot) else { return }

        // Put the old one back if the new one will not fit. Everything else in this
        // file checks there is room BEFORE it takes, and it cannot here - freeing
        // the slot is sometimes what makes the room - so this is the same safety
        // property arrived at from the other end. A chest quietly losing an item to
        // an upgrade that never landed is the bug that ordering exists to prevent.
        if !chest.contents.add(item) { _ = chest.contents.add(removed) }
    }

    /// Takes a chunk out of a chest, and bursts it if that was the last of it.
    ///
    /// The one door damage comes through, whether from a bullet or a blast, so
    /// there is exactly one place that knows what a broken chest does. Returns
    /// whether the chest was there to be hit at all.
    ///
    /// Your own is not damageable, and that is not politeness - you can walk into
    /// your own base and open your own chest by tapping it, so a stray shot taking
    /// one apart would only ever be an accident you could not undo.
    @discardableResult
    static func hit(_ chestID: ChestID,
                    for amount: Int,
                    by id: ActorID,
                    of team: TeamID,
                    in world: World) -> Bool {
        // Chests are not shot open any more (Dec 2026: "enemy chests shouldnt be
        // shot, they should be opened and looted like regular items"). A shot
        // or a blast still stops at one, and does nothing to it - see
        // openRaided for how one is taken now.
        guard world.chests[chestID] != nil else { return false }
        _ = (amount, id, team)
        return true
    }

    /// The old way in, kept for reference: damage, then crack. Unused.
    @discardableResult
    private static func damage(_ chestID: ChestID,
                               for amount: Int,
                               by id: ActorID,
                               of team: TeamID,
                               in world: World) -> Bool {
        guard var chest = world.chests[chestID] else { return false }
        guard chest.owner != team else { return true }

        chest.health -= amount

        // Starts the mending clock over. Plink at a chest and wander off and you
        // have achieved nothing; the only way to take one is to stay and finish it.
        chest.secondsSinceHit = 0
        chest.mendTimer = GameConfig.Chest.mendTick

        guard chest.health <= 0 else {
            world.chests[chestID] = chest
            world.record(.chestHit(chestID, at: chest.position))
            return true
        }

        world.chests[chestID] = chest
        crack(chestID, by: id, in: world)
        return true
    }

    /// Damage coming back to chests nobody is shooting any more.
    ///
    /// The same shape as ArcadeSystem.mend, and deliberately the same shape: a
    /// delay first, then portions on a tick, so mending never races a raider in
    /// real time. What it undoes is damage that was not followed up on.
    private static func mend(_ world: World, dt: Double) {
        for id in world.chests.keys.sorted(by: { $0.raw < $1.raw }) {
            guard var chest = world.chests[id] else { continue }

            chest.secondsSinceHit += dt

            guard chest.health < GameConfig.Chest.health,
                  chest.secondsSinceHit >= GameConfig.Chest.mendDelay else {
                world.chests[id] = chest
                continue
            }

            chest.mendTimer -= dt

            guard chest.mendTimer <= 0 else {
                world.chests[id] = chest
                continue
            }

            chest.mendTimer = GameConfig.Chest.mendTick

            let portion = Double(GameConfig.Chest.health) * GameConfig.Chest.mendPortion
            chest.health = min(GameConfig.Chest.health,
                               chest.health + max(1, Int(portion.rounded())))
            world.chests[id] = chest
        }
    }

    /// Somebody else's chest, broken open.
    ///
    /// A raider does not OPEN a chest. Standing in a base you bombed your way into,
    /// tapping through a storage panel slot by slot to decide what to carry - with
    /// the owner running home - was an inventory-management screen in the middle of
    /// the most exciting thing this game does. Worse, it made the fight optional:
    /// you could stand in the panel indefinitely.
    ///
    /// So it behaves like the crate it always should have been. The thing bursts, a
    /// few items land on the grass, and from there it is the ordinary business of
    /// walking over loot while somebody shoots at you. Nothing is decided in a menu.
    ///
    /// The chest itself is destroyed, which is what makes rebuilding a wall worth
    /// doing: the base is not merely emptied, it is unfurnished, and it refurnishes
    /// when the wall goes back up. See World.recordSealIfNeeded.
    ///
    /// The owner still opens their own normally - storing and retrieving is not
    /// raiding, and it happens in your own base with nobody shooting at you.
    ///
    /// Reached only from hit(), which has already checked the owner and taken the
    /// last of the health off. It re-checks the owner anyway, because a function
    /// that destroys somebody's property and pays somebody else for it should not
    /// depend on its one caller staying its one caller.
    /// Somebody else's chest, opened (Dec 2026) - walked up to and opened like
    /// a crate, by the player (AssistSystem opens it as you reach it, as it
    /// does a crate) and by bots alike. The best of what is inside spills on
    /// the grass, as a cracked chest's did; the rest goes with the raid. The
    /// chest stays, standing open and empty, until its owner seals the base
    /// again - see World.furnish.
    /// Gear out of a chest you open is something you can wear (Dec 2026:
    /// "blasters and helmets are not appearing enough in chests (at least
    /// upgrades)"): a helmet or blaster you already beat becomes the next rung
    /// up - the same rule as crates (LootSystem.nextRung). Yours, not bots'.
    private static func forOpener(_ type: ItemType, actor: Actor, in world: World) -> ItemType {
        guard actor.ai == nil, type.isGear,
              !LootSystem.isUpgrade(.item(type), for: actor),
              let better = LootSystem.nextRung(of: type, for: actor, unlocks: world.unlocks) else { return type }
        return better
    }

    /// What a raided chest really hands over (Dec 2026, less junk): a second
    /// helmet no better than the first, or one past the top of your ladder,
    /// comes out as what it would have sold for. So does gear in a bot's haul
    /// that nobody could use.
    private static func prizes(_ spill: [ItemStack], for actor: Actor, in world: World) -> [Pickup] {
        var dressed = actor
        return spill.map { stack in
            let prize = Pickup.item(forOpener(stack.type, actor: actor, in: world))
            guard case .item(let type) = prize, type.isGear else { return prize }
            guard LootSystem.isUpgrade(prize, for: dressed)
                    || (actor.ai != nil && LootSystem.wantedByPeople(prize, in: world)) else {
                return .token(ShopSystem.sellPrice(of: type))
            }
            _ = dressed.acquire(type)
            return prize
        }
    }

    static func openRaided(_ chestID: ChestID, by id: ActorID, in world: World) {
        guard let actor = world.actors[id], actor.isAlive,
              var chest = world.chests[chestID],
              chest.owner != actor.team, !chest.looted,
              canReach(chest, from: actor) else { return }

        let spill = best(of: chest, at: world.matchProgress)
        // Onto ground the opener can walk onto - see reachableSpillSpot -
        // flying out of the open chest.
        for prize in prizes(spill, for: actor, in: world) {
            world.spawnGroundItem(prize,
                                  at: world.reachableSpillSpot(from: chest.position, toward: actor.position),
                                  from: chest.position)
        }

        chest.contents = Inventory()
        chest.looted = true
        world.chests[chestID] = chest

        world.recordRaid(of: chest.owner)
        if !spill.isEmpty {
            world.tally(id) { $0.chestsRaided += 1 }
            world.award(GameConfig.Score.chestRaided, to: actor.team)
            world.awardTokens(GameConfig.Tokens.perChestRaided, to: id)
        }
        // The same event the old crack sent, so the burst, the sound, the
        // tutorial and How to Play all hear it.
        world.record(.chestCracked(at: chest.position, items: spill.count))
    }

    /// What a raided chest gives up: the best of it, bombs last - see crack.
    private static func best(of chest: Chest, at progress: Double) -> [ItemStack] {
        let held = chest.contents.slots.enumerated().compactMap { slot, stack in
            stack.map { (slot: slot, stack: $0) }
        }
        func rank(_ type: ItemType) -> Int {
            type == .bomb ? -1 : type.rarity.rawValue
        }
        let ranked = held.sorted { left, right in
            let a = rank(left.stack.type)
            let b = rank(right.stack.type)
            return a == b ? left.slot < right.slot : a > b
        }
        return ranked.prefix(GameConfig.Chest.raidSpill(at: progress)).map { $0.stack }
    }

    private static func crack(_ chestID: ChestID, by id: ActorID, in world: World) {
        guard let actor = world.actors[id],
              let chest = world.chests[chestID],
              chest.owner != actor.team else { return }

        // The BEST of what was in there rather than whatever was at the front, and
        // that is the difference between a raid and a rummage: you do not scoop the
        // nearest thing out of a box you broke open under fire, you take the helmet.
        //
        // Sorted by rarity and then by the slot it sat in, so the tie between two
        // items of the same rung is broken by a fact about the chest rather than by
        // whatever order the array happened to be in. The same chest in the same
        // state spills the same things on every run of the same seed.
        let held = chest.contents.slots.enumerated().compactMap { slot, stack in
            stack.map { (slot: slot, stack: $0) }
        }

        // Bombs LAST, whatever their rarity says (Oct 2026). A bomb is Mythical,
        // so it used to be the first thing out of every chest that had one - and
        // a raid that always pays for the next raid is a chain nobody has to
        // earn. Now it comes out only when the chest has little else in it.
        func rank(_ type: ItemType) -> Int {
            type == .bomb ? -1 : type.rarity.rawValue
        }

        let ranked = held.sorted { left, right in
            let a = rank(left.stack.type)
            let b = rank(right.stack.type)
            return a == b ? left.slot < right.slot : a > b
        }

        let spill = ranked.prefix(GameConfig.Chest.raidSpill(at: world.matchProgress))
            .map { $0.stack }

        for prize in prizes(spill, for: actor, in: world) {
            world.spawnGroundItem(prize, at: world.scatteredSpot(near: chest.position))
        }

        world.removeChest(chestID)

        // Left alone no longer. Stamped here as well as on the breach, because a
        // base standing open can be robbed without anybody putting a fresh hole in
        // it, and the pressure this feeds is about being untouched rather than
        // about being bombed. See World.secondsSinceRaid.
        world.recordRaid(of: chest.owner)

        // Paid like the best crate on the map, because that is what it is: a rare
        // lootbox you had to spend a bomb and cross somebody's base to reach.
        //
        // And paid only if something came out. Breaking an empty chest is still
        // worth doing - it costs the owner the chest - but it is not a haul, and a
        // flat fee for opening a box that turned out to be bare is fifty-five
        // points for walking into a room. That mattered little while an empty chest
        // could not be a target; bases are now judged on more than their contents,
        // so bare ones will genuinely get visited.
        if !spill.isEmpty {
            world.tally(id) { $0.chestsRaided += 1 }
            world.award(GameConfig.Score.chestRaided, to: actor.team)
            world.awardTokens(GameConfig.Tokens.perChestRaided, to: id)
        }

        world.record(.chestCracked(at: chest.position, items: spill.count))
    }

    /// The slot worth replacing, or nil if the chest is already current.
    ///
    /// Gear the band has left behind goes first, and the two ladders are judged
    /// SEPARATELY - a helmet is compared against the helmets on offer and a blaster
    /// against the blasters. Ranking them on one scale would be arithmetic on two
    /// different things, and would eventually decide a Common helmet outranks a
    /// Blaster 4.
    ///
    /// Failing that, and only in a chest holding no gear at all, a supply slot is
    /// converted, so that a base sitting on two bandages still becomes worth
    /// breaking into.
    private static func staleSlot(in chest: Chest,
                                  against gear: [(item: ItemType, weight: Int)]) -> Int? {
        let helmetFloor = gear.compactMap { helmet(in: $0.item) }.min()
        let blasterFloor = gear.compactMap { blaster(in: $0.item) }.min()

        var worst: (slot: Int, gap: Int)?
        var holdsGear = false

        for (index, stack) in chest.contents.slots.enumerated() {
            guard let stack, stack.type.isGear else { continue }
            holdsGear = true

            var gap = 0

            if let worn = helmet(in: stack.type), let floor = helmetFloor, worn < floor {
                gap = rungs(from: worn, to: floor, in: HelmetTier.allCases)
            } else if let held = blaster(in: stack.type), let floor = blasterFloor, held < floor {
                gap = rungs(from: held, to: floor, in: BlasterTier.allCases)
            }

            guard gap > 0 else { continue }

            // Furthest behind first; ties fall to the lower slot, so the same chest
            // in the same state always makes the same swap.
            if worst == nil || gap > worst!.gap { worst = (index, gap) }
        }

        if let worst { return worst.slot }
        guard !holdsGear else { return nil }

        // Nothing but supplies. The last occupied slot, so the conversion is
        // deterministic rather than a second draw on the generator.
        return chest.contents.slots.lastIndex(where: { $0 != nil })
    }

    private static func helmet(in type: ItemType) -> HelmetTier? {
        if case .helmet(let tier) = type { return tier }
        return nil
    }

    private static func blaster(in type: ItemType) -> BlasterTier? {
        if case .blaster(let tier) = type { return tier }
        return nil
    }

    /// How many rungs apart two tiers are on their own ladder.
    private static func rungs<T: Comparable>(from lower: T, to upper: T, in ladder: [T]) -> Int {
        ladder.filter { $0 > lower && $0 <= upper }.count
    }

    // MARK: - Moving things in and out

    /// Whether this actor is close enough to be rummaging in this chest.
    ///
    /// Checked on every transfer, not only when the panel opens. The world keeps
    /// running while a chest is open - you can be shot, and an explosion can shove
    /// you out of reach - so an open panel is a picture of a chest, never a claim
    /// on it.
    static func canReach(_ chest: Chest, from actor: Actor) -> Bool {
        // Further in the 3D world (Dec 2026: "interact with the chest from a
        // further distance").
        let reach = GameConfig.Chest.openReach + (Bodies.solid ? Bodies.chestReachBonus : 0)
        return actor.hitbox.expanded(by: reach).intersects(chest.hitbox)
    }

    /// Putting something IN is still yours alone - stocking somebody else's base
    /// is not a thing anyone wants to do.
    private static func store(from slot: Int, by id: ActorID,
                              into chestID: ChestID, in world: World) {
        guard var actor = world.actors[id],
              var chest = world.chests[chestID],
              chest.owner == actor.team, !chest.looted,
              canReach(chest, from: actor),
              let stack = actor.inventory.stack(at: slot) else { return }

        // Room first, then move. Never the other way round. The whole stack in
        // one tap (Dec 2026: "it should attempt to add all items from the slot
        // in the 1 tap"), for as long as the chest has room.
        var moved = 0
        while moved < stack.count, chest.contents.canAccept(stack.type),
              actor.inventory.stack(at: slot)?.type == stack.type,
              actor.inventory.consume(at: slot) != nil {
            _ = chest.contents.add(stack.type)
            moved += 1
        }
        guard moved > 0 else { return }

        world.actors[id] = actor
        world.chests[chestID] = chest
    }

    /// Taking something OUT needs only that you are standing at it.
    ///
    /// Not owner-only, and that asymmetry is the whole of chest raiding. A chest
    /// that only its owner could open would be a safe, and a safe behind a wall is
    /// worth nothing to anyone who breaks the wall - which would leave bombs with
    /// nothing to be for.
    private static func take(from slot: Int, of chestID: ChestID,
                             by id: ActorID, in world: World) {
        // Your own only. Somebody else's is not opened, it is broken - see crack -
        // so this whole path is now the owner's own housekeeping, which is why
        // nothing here scores: taking your things back out of your own chest is
        // not an achievement.
        guard var actor = world.actors[id],
              var chest = world.chests[chestID],
              chest.owner == actor.team, !chest.looted,
              canReach(chest, from: actor),
              let stack = chest.contents.stack(at: slot) else { return }

        // Same question the ground asks, so a helmet that would be worn where it
        // fell is worn when it comes out of a chest too - and a bag with no room
        // is no obstacle to an upgrade, because an upgrade does not need a slot.
        guard actor.canAcquire(stack.type),
              chest.contents.consume(at: slot) != nil else { return }
        _ = actor.acquire(stack.type)

        world.actors[id] = actor

        // Emptying your own chest puts it on the short restock clock.
        //
        // This whole path is the owner's now - a raider breaks a chest rather than
        // opening it, and the broken one is gone until the wall goes back up. So
        // what this handles is a bot pulling its spare helmet out after respawning,
        // and the right answer is that the chest starts refilling straight away
        // rather than waiting out a full interval for a hole its owner made.
        //
        // The clock RESTARTS rather than carrying on, so taking two things in a row
        // does not bank the wait.
        chest.restockTimer = GameConfig.Chest.restockAfterRaid
        world.chests[chestID] = chest
    }
}
