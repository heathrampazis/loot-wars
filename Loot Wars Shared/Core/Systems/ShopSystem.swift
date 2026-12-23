//
//  ShopSystem.swift
//  Loot Wars
//
//  Spending tokens.
//
//  Both halves of a purchase are checked before either happens: enough tokens, and
//  somewhere for the thing to go. Taking payment first and then discovering a full
//  bag is how a shop charges somebody for nothing, and it is the same ordering rule
//  the chest transfers follow.
//
//  The price is looked up here rather than sent in. Input asks for a bandage; what
//  a bandage costs is not something the interface should be able to be wrong about.
//

enum ShopSystem {

    static func update(_ world: World, commands: [ActorID: [Command]]) {
        refreshShelf(world)
        for (id, list) in commands {
            for command in list {
                // Re-read per command inside buy and sell: two taps can land in the
                // same tick, and the second has to see what the first did to the
                // purse and the bag.
                switch command {
                case .buyItem(let type): buy(type, by: id, in: world)
                case .sellItem(let slot): sell(from: slot, by: id, in: world)
                case .upgradeBase: upgradeBase(by: id, in: world)
                default: break
                }
            }
        }
    }

    /// What one of these costs, wherever it is sold from.
    ///
    /// Shelf prices and upgrade prices are both looked up here, so a card cannot
    /// show one number while the till charges another.
    // MARK: - The rotating shelf (Dec 2026)

    /// What is on the shelf now at the shop this actor is standing at - see
    /// GameConfig.Shop.rotating. Every kiosk has its own (Dec 2026: "every
    /// shop should be different too"); away from any, a shelf of its own.
    /// The fixed tabs' shelves when rotation is off.
    static func shelf(in world: World, for actor: Actor) -> [GameConfig.Shop.Item] {
        guard GameConfig.Shop.rotating else {
            return GameConfig.Shop.tabs.flatMap { tab -> [GameConfig.Shop.Item] in
                if case .shelf(let items) = tab.stock { return items.filter { world.unlocks.allows($0.type) } }
                return []
            }
        }
        refreshShelf(world)
        let key = world.reachableKiosk(for: actor)?.id.raw ?? -1
        if let drawn = world.shopShelves[key] { return drawn }
        // Not here yet: the host's is on its way.
        if world.isMirror { return [] }
        let drawn = drawShelf(in: world, key: key)
        world.shopShelves[key] = drawn
        return drawn
    }

    /// Forgets every shelf when the minute turns over, so each is drawn afresh.
    static func refreshShelf(_ world: World) {
        guard GameConfig.Shop.rotating else { return }
        // And once more when bombs come in, so the bomb is there from then.
        let minute = Int(world.elapsed / GameConfig.Shop.rotateEvery) * 2 + (world.bombsAllowed ? 1 : 0)
        guard !world.isMirror else { return }
        if minute != world.shopShelfMinute {
            world.shopShelfMinute = minute
            world.shopShelves = [:]
        }
        // With friends, every shelf is drawn on the host's phone before anybody
        // gets to it, and sent out, so everybody sees the same shop at the same
        // price - see World.isParty.
        guard world.isParty else { return }
        for key in [-1] + world.arcades.keys.map(\.raw) where world.shopShelves[key] == nil {
            world.shopShelves[key] = drawShelf(in: world, key: key)
        }
    }

    /// One shop's shelf for this minute, from the seed, the minute and the
    /// shop - so a seed replays the same shops.
    private static func drawShelf(in world: World, key: Int) -> [GameConfig.Shop.Item] {
        let minute = UInt64(max(0, world.shopShelfMinute))
        var rng = SeededRandom(seed: world.shopSeed
                               &+ minute &* 0x9E37_79B9_7F4A_7C15
                               &+ UInt64(bitPattern: Int64(key)) &* 0xD1B5_4A32_D192_ED03)
        var left = GameConfig.Shop.pool.filter {
            world.unlocks.allows($0.item.type) && (world.wallsCostItems || $0.item.type != .wall)
        }
        // Past halfway to Reinforce.lateFull, reinforcements are an essential,
        // and likelier the later it gets (Dec 2026).
        let late = world.reinforceLate
        if late >= 0.25 {
            left = left.map { pooled in
                guard pooled.item.type == .reinforce else { return pooled }
                return GameConfig.Shop.PoolItem(item: pooled.item,
                                                weight: Int((Double(pooled.weight) * (1 + 2 * late)).rounded()) + 12,
                                                essential: true)
            }
        }
        // Leans to what you need when the shelf is drawn (Dec 2026: "work out
        // what the player needs at each moment") - the same reading crates
        // use, a little softer.
        // Not in a party match: the shop is everybody's.
        if let you = world.localPlayer, !world.sparesLocal, !world.isParty {
            let need = LootSystem.needs(of: you, in: world)
            let defence = LootSystem.defenceNeeds(of: you, in: world)
            left = left.map { pooled in
                let lean: Double
                switch pooled.item.type {
                case .bandage, .medkit: lean = need.heal
                case .perk:             lean = need.perk
                case .bomb:             lean = need.bomb
                case .spikes, .sticky:  lean = defence.trap
                case .turret:           lean = defence.turret
                case .arcade:           lean = defence.kiosk
                default:                lean = 1
                }
                guard lean != 1 else { return pooled }
                return GameConfig.Shop.PoolItem(item: pooled.item,
                                                weight: max(1, Int((Double(pooled.weight) * (1 + (lean - 1) * 0.7)).rounded())),
                                                essential: pooled.essential)
            }
        }
        var shelf: [GameConfig.Shop.Item] = []
        let scale = priceScale(in: world)
        func priced(_ item: GameConfig.Shop.Item) -> GameConfig.Shop.Item {
            GameConfig.Shop.Item(type: item.type, price: max(1, Int((Double(item.price) * scale).rounded())))
        }
        // A bomb on every shelf once they can be thrown (Dec 2026: "bombs are
        // a little too hard to find ... with the new shop changes") - it takes
        // one of the essential places.
        if world.bombsAllowed, !world.sparesLocal,
           let bomb = left.first(where: { $0.item.type == .bomb }) {
            shelf.append(priced(bomb.item))
            left.removeAll { $0.item.type == .bomb }
        }
        // The tutorial's shop lesson always finds a bandage.
        if world.sparesLocal, let bandage = left.first(where: { $0.item.type == .bandage }) {
            shelf.append(priced(bandage.item))
            left.removeAll { $0.item.type == .bandage }
        }
        func draw(_ from: (GameConfig.Shop.PoolItem) -> Bool) {
            let choices = left.filter(from)
            let total = choices.reduce(0) { $0 + $1.weight }
            guard total > 0 else { return }
            var roll = Int.random(in: 0..<total, using: &rng)
            for choice in choices {
                roll -= choice.weight
                if roll < 0 {
                    shelf.append(priced(choice.item))
                    left.removeAll { $0.item.type == choice.item.type }
                    return
                }
            }
        }
        while shelf.count < GameConfig.Shop.essentialsShown, left.contains(where: { $0.essential }) {
            draw { $0.essential }
        }
        // The rest from the specials; essentials again only if there are not
        // enough of those unlocked yet.
        while shelf.count < GameConfig.Shop.shelfSize, left.contains(where: { !$0.essential }) {
            draw { !$0.essential }
        }
        while shelf.count < GameConfig.Shop.shelfSize, !left.isEmpty { draw { _ in true } }
        // Now and then something is on sale (Dec 2026) - see Shop.saleChance.
        if !world.sparesLocal {
            let essential = Set(GameConfig.Shop.pool.filter(\.essential).map(\.item.type))
            for chance in [GameConfig.Shop.saleChance, GameConfig.Shop.secondSaleChance] {
                guard Double.random(in: 0..<1, using: &rng) < chance else { break }
                let open = shelf.indices.filter { shelf[$0].was == nil && shelf[$0].type != .bomb }
                let specials = open.filter { !essential.contains(shelf[$0].type) }
                let from = specials.isEmpty ? open : specials
                guard !from.isEmpty else { break }
                let index = from[Int.random(in: 0..<from.count, using: &rng)]
                let cut = GameConfig.Shop.saleCuts[Int.random(in: 0..<GameConfig.Shop.saleCuts.count, using: &rng)]
                let full = shelf[index].price
                let cheaper = max(1, Int((Double(full) * (1 - cut)).rounded()))
                guard cheaper < full else { continue }
                shelf[index] = GameConfig.Shop.Item(type: shelf[index].type, price: cheaper, was: full)
            }
        }
        return shelf
    }

    /// What this costs at the shop this actor is at: the shelf's price, which
    /// is cheaper early in a match (Shop.earlyDiscount), else the list price.
    static func price(of type: ItemType, for actor: Actor, in world: World) -> Int? {
        if GameConfig.Shop.rotating, !type.isGear,
           let onShelf = shelf(in: world, for: actor).first(where: { $0.type == type }) {
            return onShelf.price
        }
        return price(of: type)
    }

    /// The price scale at this point in the match: Shop.earlyDiscount at the
    /// start, climbing to full by Shop.fullPriceBy (Dec 2026: "shop items are
    /// too expensive for certain times") - early is when there are fewest
    /// tokens about.
    static func priceScale(in world: World) -> Double {
        let along = min(1, max(0, world.elapsed / GameConfig.Shop.fullPriceBy))
        return GameConfig.Shop.earlyDiscount + (1 - GameConfig.Shop.earlyDiscount) * along
    }

    static func price(of type: ItemType) -> Int? {
        if GameConfig.Shop.rotating, let pooled = GameConfig.Shop.pool.first(where: { $0.item.type == type }) {
            return pooled.item.price
        }
        for tab in GameConfig.Shop.tabs {
            guard case .shelf(let items) = tab.stock else { continue }
            if let item = items.first(where: { $0.type == type }) { return item.price }
        }

        switch type {
        case .helmet(let tier):  return GameConfig.Shop.helmetPrices[tier]
        case .blaster(let tier): return GameConfig.Shop.blasterPrices[tier]
        case .bandage, .medkit, .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .arcade, .turret, .reinforce, .wall, .perk: return nil
        }
    }

    /// The gear tab's offers, without the caller needing to know which tab that is.
    static func upgradeOffers(for actor: Actor,
                              unlocks: Unlocks = .all) -> [GameConfig.Shop.Item] {
        // Every gear tab's offer, gathered - there are two of them now, one per
        // ladder, and the callers that want "what could this actor climb next"
        // want both. The bots buy the cheaper of them and the quick prompt offers
        // the same, so neither had to learn that the shop was reorganised.
        GameConfig.Shop.tabs.indices.flatMap { index -> [GameConfig.Shop.Item] in
            guard case .upgrades = GameConfig.Shop.tabs[index].stock else { return [] }
            return offers(on: index, for: actor, unlocks: unlocks)
        }
    }

    /// What this actor is being offered on a tab right now.
    ///
    /// A shelf is the same for everybody. The gear tab is not: it offers the ONE
    /// step up from whatever you are wearing, so the cards change as you climb and
    /// nobody is shown four tiers they cannot reach yet. Empty once you are wearing
    /// the best there is.
    ///
    /// - Parameter unlocks: what this match has. The ladders stop at Mythical
    ///   until Cosmic is unlocked, and nothing locked is put on a shelf.
    static func offers(on tab: Int, for actor: Actor,
                       unlocks: Unlocks = .all) -> [GameConfig.Shop.Item] {
        guard GameConfig.Shop.tabs.indices.contains(tab) else { return [] }

        switch GameConfig.Shop.tabs[tab].stock {
        case .shelf(let items):
            return items.filter { unlocks.allows($0.type) }


        case .upgrades:
            var offers: [GameConfig.Shop.Item] = []

            let helmets = HelmetTier.allCases.filter { unlocks.allows(.helmet($0)) }
            let blasters = BlasterTier.allCases.filter { unlocks.allows(.blaster($0)) }

            if let next = nextTier(above: actor.helmet, in: helmets),
               let price = GameConfig.Shop.helmetPrices[next] {
                offers.append(.init(type: .helmet(next), price: price))
            }

            if let next = nextTier(above: actor.blaster, in: blasters),
               let price = GameConfig.Shop.blasterPrices[next] {
                offers.append(.init(type: .blaster(next), price: price))
            }

            return offers
        }
    }

    /// Everything the shop will sell this actor right now, in catalogue order.
    ///
    /// The panel is one page, so this is what a page is: both gear rungs followed
    /// by the shelf. The TABS are still what the config groups by - they are how
    /// prices are looked up, and they order this list - but nobody pages through
    /// them any more, and a shop with four things in it never needed anybody to.
    ///
    /// Shorter than the full catalogue when a ladder has run out: somebody wearing
    /// the best helmet in the game is offered three things, not three things and a
    /// blank.
    static func everythingOffered(to actor: Actor, in world: World) -> [GameConfig.Shop.Item] {
        guard GameConfig.Shop.rotating else {
            return GameConfig.Shop.tabs.indices.flatMap { offers(on: $0, for: actor, unlocks: world.unlocks) }
        }
        return shelf(in: world, for: actor) + upgradeOffers(for: actor, unlocks: world.unlocks)
    }

    /// The next rung up, or nil at the top.
    ///
    /// Walks the cases rather than doing arithmetic on raw values, so a tier
    /// inserted into the middle of either ladder is picked up without anyone having
    /// to remember this exists.
    private static func nextTier<T: Comparable>(above current: T, in ladder: [T]) -> T? {
        ladder.first { $0 > current }
    }

    /// Whether this actor could buy this right now. The purchase itself asks this,
    /// and so does the tap, so nothing is ever charged for something it cannot have.
    static func canBuy(_ type: ItemType, actor: Actor, in world: World) -> Bool {
        guard actor.isAlive, world.unlocks.allows(type),
              let price = price(of: type, for: actor, in: world) else { return false }
        guard actor.tokens >= price, actor.canAcquire(type) else { return false }
        // Only what is on the shelf this minute, or the gear ladder.
        if GameConfig.Shop.rotating, !type.isGear,
           !shelf(in: world, for: actor).contains(where: { $0.type == type }) { return false }
        return !isSoldOut(type, actor: actor, in: world)
    }

    /// Whether the SHOP itself refuses this, as opposed to you not affording it.
    ///
    /// The bomb (Oct 2026), and nothing else. Before that it was nothing, and this
    /// is the second reason it went. It was written
    /// for machines - one to a base, so the card greyed out once you had one - and
    /// that argument had already stopped applying when the shop stopped selling
    /// them; ShopSystem.price returns nil for a machine, so canBuy was refusing
    /// before this was ever consulted. Lifting the one-machine cap took the
    /// reasoning away as well as the caller.
    ///
    /// Kept as a function rather than deleted because canBuy asks it and something
    /// on a future shelf will want it - a per-match limit, a thing sold out for
    /// everyone. A shape with nothing in it is easier to find than a concept that
    /// has to be reintroduced.
    ///
    /// Nothing, again (Oct 2026). The bomb was the last thing it refused - one at
    /// a time, and none before the opening grace - and a greyed-out bomb read as
    /// "not for you" when raiding is the thing the shop should be selling hardest.
    /// A bomb bought early still cannot be thrown until the grace ends; that rule
    /// lives in BombSystem, where it belongs.
    static func isSoldOut(_ type: ItemType, actor: Actor, in world: World) -> Bool {
        false
    }

    /// What the shop pays for something out of your bag.
    ///
    /// A third of what it sells for, floored at one token. The margin is not
    /// meanness, it is what stops the shop being a laundry: at anything near full
    /// price you could buy a bomb, decide against it and sell it back, and the
    /// prices of everything else would stop meaning anything.
    ///
    /// Everything has a price, including things nobody would call junk. Deciding
    /// FOR the player which of their items are rubbish is the sort of rule that is
    /// right ninety per cent of the time and infuriating the rest - a spare Rare is
    /// junk to somebody wearing an Epic and a lifeline to somebody who just
    /// respawned. The shop makes an offer; you decide.
    static func sellPrice(of type: ItemType) -> Int {
        // A bomb is not on the shelf any more, so it has no price to take a share
        // of - but it is still a thing you can be carrying four of with a wall
        // nowhere in sight, which is exactly the situation this feature is for.
        // EVERYTHING sells (Oct 2026). Anything without a shelf price or an
        // off-shelf one used to be worth nothing, and the shop would refuse it -
        // stink bombs were, and a player holding one down saw nothing happen. A
        // price by rarity catches anything either list misses, now and in future.
        let price = price(of: type)
            ?? GameConfig.Shop.offShelf[type]
            ?? GameConfig.Shop.priceByRarity(type.rarity)
        return max(1, Int((Double(price) * GameConfig.Shop.sellShare).rounded(.down)))
    }

    /// Everything this actor is carrying, with what the shop would give for it.
    ///
    /// Indexed by slot, because that is what a sale names - two slots can hold the
    /// same item and only one of them should shrink.
    static func sellOffers(for actor: Actor) -> [(slot: Int, stack: ItemStack, price: Int)] {
        (0..<Inventory.slotCount).compactMap { slot in
            guard let stack = actor.inventory.stack(at: slot) else { return nil }
            return (slot: slot, stack: stack, price: sellPrice(of: stack.type))
        }
    }

    private static func sell(from slot: Int, by id: ActorID, in world: World) {
        guard var actor = world.actors[id], actor.isAlive,
              let stack = actor.inventory.stack(at: slot) else { return }

        let paid = sellPrice(of: stack.type)
        guard paid > 0, actor.inventory.consume(at: slot) != nil else { return }

        actor.tokens += paid
        world.actors[id] = actor
        world.record(.sold(slot: slot, tokens: paid, by: id))
    }

    /// The one thing worth offering out of the blue, or nil.
    ///
    /// What the quick-buy prompt shows, and it is deliberately ONE thing: a prompt
    /// that appears unasked has to be answerable at a glance, and three choices is
    /// a shop, which is what the shop is for.
    ///
    /// It is a gear prompt that yields to an emergency, rather than a shop that
    /// happens to sell gear. The ladder is what people forget to spend on and what
    /// decides fights, so it is the default answer; patching up takes over only
    /// when you are down past half a bar, where a bandage you can afford beats a
    /// rung you would have to survive to enjoy.
    ///
    /// The gear offer is the cheaper of the two rungs - the same rule the bots buy
    /// on, so the prompt never suggests something a bot would call a mistake.
    static func quickOffer(for actor: Actor, in world: World) -> GameConfig.Shop.Item? {
        guard actor.isAlive else { return nil }

        let shelf = ShopSystem.shelf(in: world, for: actor)
            .filter { canBuy($0.type, actor: actor, in: world) }

        // Hurt, and it is offering to fix that. The biggest healing item you can
        // afford rather than the cheapest, because this fires when you are already
        // losing and half a solution is what gets you killed holding change.
        if Double(actor.health) < Double(actor.maxHealth) * GameConfig.Shop.quickHealBelow,
           let best = shelf.filter({ $0.type.isHealing }).max(by: { $0.price < $1.price }) {
            return best
        }

        // Then a bomb, if you have none on you. Raiding is the best thing you
        // can do with a minute and the quick offer is the shop's loudest voice,
        // so it says "bomb" before it says "rung". Not before bombs can be
        // thrown, when it would only be a thing to carry.
        // Wall blocks while your base still wants them and you are short
        // (Dec 2026).
        if world.wallsCostItems, actor.inventory.count(of: .wall) < 3,
           world.nextBuildTile(for: actor.team) != nil,
           let walls = shelf.first(where: { $0.type == .wall }) {
            return walls
        }

        let bomb = shelf.first { $0.type == .bomb }
        if world.bombsAllowed, let bomb, actor.inventory.count(of: .bomb) == 0 {
            return bomb
        }

        // Otherwise the ladder, cheapest rung first. This is the purchase people
        // forget - healing is remembered because bleeding is loud, and a rung is
        // remembered only if something says so.
        if let rung = upgradeOffers(for: actor, unlocks: world.unlocks)
            .filter({ canBuy($0.type, actor: actor, in: world) })
            .min(by: { $0.price < $1.price }) {
            return rung
        }

        // A second bomb before the odds and ends.
        if world.bombsAllowed, let bomb {
            return bomb
        }

        // And failing all of those, anything at all off the shelf, cheapest first.
        //
        // This last line is most of why the prompt is ever on screen. A rung costs
        // between 9 and 40 and a bandage costs 6, so for most of a match the honest
        // answer to "can I afford the next rung" is no while the answer to "can I
        // afford anything" is yes - and the prompt used to say nothing through all
        // of it. Saving towards a rung is a real choice, but it has to be a choice
        // somebody makes rather than one the interface makes for them by going
        // quiet.
        // Not wall blocks nobody needs.
        return shelf.filter { $0.type != .wall }.min(by: { $0.price < $1.price })
    }

    private static func buy(_ type: ItemType, by id: ActorID, in world: World) {
        guard var actor = world.actors[id],
              canBuy(type, actor: actor, in: world),
              let price = price(of: type, for: actor, in: world) else { return }

        actor.tokens -= price
        _ = actor.acquire(type)
        // Walls and reinforcements come as a bundle (Dec 2026) - see
        // Shop.bundle(of:).
        for _ in 1..<max(1, GameConfig.Shop.bundle(of: type)) { _ = actor.acquire(type) }
        world.actors[id] = actor
        world.record(.purchase(type, by: id))
    }

    // MARK: - Base upgrades (Nov 2026)

    /// What this team's base costs to take up a level, or nil once it is at
    /// the top. One purchase raises arcades, turrets and walls together - see
    /// BaseUpgrade and GameConfig.Upgrades.prices.
    static func basePrice(for team: TeamID, in world: World) -> Int? {
        let level = world.baseLevel(of: team)
        let prices = GameConfig.Upgrades.prices
        guard level < GameConfig.Upgrades.maxLevel, prices.indices.contains(level) else { return nil }
        return prices[level]
    }

    static func canUpgradeBase(actor: Actor, in world: World) -> Bool {
        guard actor.isAlive, let price = basePrice(for: actor.team, in: world) else { return false }
        return actor.tokens >= price
    }

    private static func upgradeBase(by id: ActorID, in world: World) {
        guard var actor = world.actors[id],
              canUpgradeBase(actor: actor, in: world),
              let price = basePrice(for: actor.team, in: world) else { return }
        actor.tokens -= price
        world.actors[id] = actor
        for upgrade in BaseUpgrade.allCases { world.raiseUpgrade(upgrade, of: actor.team) }
        world.record(.baseUpgraded(level: world.baseLevel(of: actor.team), by: id))
    }
}
