//
//  GameConfig.swift
//  Loot Wars
//
//  Every tunable number in the game lives here. If you find yourself typing a
//  number anywhere else in Core, it probably belongs in this file instead.
//

import Foundation

enum GameConfig {

    /// The simulation always advances in steps of this size, no matter what the
    /// framerate is doing. That keeps movement identical on every device and makes
    /// bugs reproducible.
    static let fixedTimeStep: Double = 1.0 / 60.0

    /// What each thing you can do is worth.
    ///
    /// Points are awarded where the thing HAPPENS - inside the system that does it -
    /// rather than by something watching afterwards and inferring. A wall is scored
    /// by BuildSystem as it goes down, a kill by CombatSystem as it lands. Nothing
    /// has to reconstruct what took place by comparing one tick's state to the last,
    /// which is the version that goes wrong the first time two things happen at once.
    ///
    /// The shape of the table IS the design. Raiding pays best because it costs a
    /// bomb, a breach and a walk into somebody's base under fire. Building pays
    /// least per action because you do it forty times, at home, in safety - it
    /// should add up to something without making patience a way to win.
    enum Score {
        /// Points are not shown anywhere since flags (Nov 2026) - no timer, no
        /// score on screen, last one standing wins. They are still kept, out of
        /// sight, because XP and the bots' idea of "who is winning" read them.
        /// Taking a flag is the biggest thing you can do.
        static let flagCaptured = 150

        static let kill = 50

        /// Added per tier the victim was carrying - helmet rung plus blaster rung
        /// above the starter, so nought to twelve.
        ///
        /// A kill used to be worth the same whether you took down somebody fresh off
        /// a respawn or somebody in a Cosmic with a Blaster 6, which are not remotely
        /// the same job. This makes the second worth 110 against the first's 50, and
        /// it is self-balancing in a way a flat number cannot be: the player running
        /// away with the match is also the one worth the most to stop.
        ///
        /// Five rather than the eight I first wrote. Eight took fighting from 30% of
        /// the board to 41%, which would have made the leaderboard mostly a kill
        /// count and squeezed raiding and base work for room. At five it sits at 37 -
        /// up, which is the point, without swallowing the other three.
        static let killPerTier = 5

        /// On top of the kill, for catching somebody inside their own walls. Their
        /// ground and their advantage - taking it off them there is worth more.
        static let killInTheirBase = 25

        // MARK: - Stakes (Oct 2026)
        //
        // Dying used to cost nothing on the scoreboard and staying alive earned
        // nothing extra, so a match was eight people trading eliminations with no
        // reason to back off. These four give a life some weight.

        /// On top of the kill, for taking out a raider inside YOUR walls. The
        /// reverse of killInTheirBase, and the reason to stay home and hold it.
        static let homeDefence = 40

        /// What a bounty grows by for each elimination in a row. Somebody on a
        /// streak is worth this much per elimination to whoever stops them.
        static let bountyPerKill = 25
        /// How many in a row before a bounty shows. One lucky elimination is not
        /// a streak.
        static let bountyStreak = 2
        static let bountyCap = 150

        /// The share of your score lost when you are eliminated, and the most it
        /// can ever be. Small and capped, so a death stings without deciding the
        /// match - but it always costs something, so a life is worth keeping.
        static let deathShare: Double = 0.10
        static let deathCap = 50

        /// Nothing (Oct 2026), from 10. Opening crates was where most of a
        /// player's points came from, which scored looting rather than winning.
        /// A crate pays in what is inside it, and in a token.
        static let lootboxOpened = 0

        /// A rare crate, which is worth choosing over an ordinary one when both are
        /// in sight - but not worth a match spent hunting them. The gear inside is
        /// the actual prize.
        ///
        /// Nothing as well (Oct 2026), from 25 - see lootboxOpened.
        static let rareLootboxOpened = 0

        /// Per wall: nothing (Oct 2026). Laying walls is how you protect your
        /// points, not a way to earn them - it was a trickle anybody could farm by
        /// building, so the score now only moves for doing something to somebody.
        /// Finishing a base still pays (Base.sealed, Base.resealed).
        static let wallPlaced = 0

        /// Blowing a hole in somebody else's. Their wall cost them two points to
        /// put up; taking it down costs you a bomb and puts you somewhere dangerous.
        static let wallDestroyed = 15

        static let chestPlaced = 15


        /// Cracking somebody else's chest open. Paid once, for the whole act.
        ///
        /// Sized as roughly two items' worth of the old per-item rate plus the
        /// price of getting there. It is the end of the longest chain of work in
        /// the game - find a bomb, cross the map, breach a wall, survive the owner
        /// - and it should read as the biggest single thing you can do that is not
        /// a kill.
        ///
        /// Except that it did not: 55 against a kill's 100, for a chain of work a
        /// kill does not require. 90 puts a raid where that sentence always said it
        /// was, just under a kill and well clear of everything else.
        static let chestRaided = 90

        /// Zero, deliberately. A token is already its own reward - it buys the
        /// upgrade ladder - and paying score for it as well is the same act counted
        /// twice. At one point each, quadrupling token income made the economy the
        /// biggest slice of the board at 36% and pushed fighting into second, which
        /// would have turned the leaderboard into a measure of who did the most
        /// arcade laps. At zero the split sits at fighting 30, economy 30, raiding
        /// 24, base work 16 - which is the shape it had before the change.
        ///
        /// Left as a number rather than deleted, because it is a dial worth having.
        static let tokenCollected = 0

        /// Blowing up a machine. Between a wall at 15 and a chest emptied.
        static let arcadeDestroyed = 40

        /// The same for a mini, on the same ratio as everything else about it.
        ///
        /// Not the same number for both. A machine's destruction score is the one
        /// thing a raider gets for certain - the chest may be empty, the owner may
        /// come home - so paying the same for breaking the small one would quietly
        /// make the small one the better target, being cheaper to shoot apart.
        static let miniArcadeDestroyed = 24

        // MARK: - Holding what you built

        /// How often a standing base pays.
        ///
        /// Building had one payment and it was a lump sum: two points a wall and
        /// sixty for closing it. That prices the ACT of building and nothing about
        /// keeping it, so the correct play was to throw a base up, never look at it
        /// again, and spend the rest of the match somewhere else - which is exactly
        /// what everybody did, including the bots.
        ///
        /// Paying by the tick prices the thing the game is actually about. A wall
        /// you are still standing behind at the whistle earned all match; one that
        /// was opened in the second minute stopped earning the moment it was
        /// opened, and started again when you fixed it. It also gives raiding a
        /// second motive: breaking somebody's seal does not just take what is in
        /// there, it turns their income off.
        ///
        /// Twelve seconds, which is slow enough to read as a drip rather than a
        /// counter spinning, and quick enough that the difference between holding
        /// and losing a base is visible inside one raid.
        /// 3-minute matches (Oct 2026): 12 -> 7.
        /// 2-minute matches (Oct 2026): 7 -> 5.
        static let holdInterval: Double = 5

        /// Paid for a wall with no hole in it.
        ///
        /// 4, up from 3, and it now climbs (Oct 2026): holdStreakStep more for
        /// every tick in a row the wall has stood, up to holdStreakCap steps. A
        /// base kept shut pays 4, 5, 6 ... up to 10 a tick before what is in the
        /// chest - roughly 200 points over a match for one that goes up early and
        /// is never opened, against 50 for a kill. Upkeep is a real way to score.
        static let holdStanding = 4
        static let holdStreakStep = 1
        static let holdStreakCap = 6

        /// Paid for each item sitting in your chests, up to the cap.
        ///
        /// This is the answer to the other half of the question: why put anything
        /// in a chest at all? Storing used to be pure insurance - your pockets are
        /// lost when you die and a chest is not - and insurance is worth nothing
        /// when dying is cheap, so the honest answer was "do not bother, just find
        /// more". Now what is in the chest earns, every twelve seconds, for as long
        /// as you keep the wall shut round it. Banking is a scoring move.
        ///
        /// It is also what makes a raid worth the walk twice over. The items a
        /// raider carries out are not just supplies, they are the other team's
        /// income - and the same items go on earning for whoever took them home.
        static let holdPerStoredItem = 2

        /// The most items that can earn at once.
        ///
        /// Five. A base is a place worth two visits, not a warehouse - without a cap
        /// the best strategy is to never spend anything, which is the opposite of a
        /// game about spending supplies to win fights.
        static let holdItemCap = 5
    }

    /// Where tokens come from, other than the arcades.
    ///
    /// Tokens do not survive a match - every actor starts on zero and there is no
    /// carry-over - so the whole upgrade ladder has to be climbable inside five
    /// minutes. It was not: arcades alone paid a balanced player about 21, which
    /// reaches the third rung of seven. These two sources and the faster machines
    /// take that to about 89, which reaches the sixth.
    enum Tokens {
        /// Paid to whoever got the kill, ON TOP of what the victim was carrying.
        ///
        /// That second half is new and is why this number is half what it was. A
        /// kill used to pay this bounty plus half the victim's purse; it now pays
        /// this plus ALL of it - see Drops.tokenShare - so the flat fee is stacked
        /// on a variable reward that roughly doubled underneath it without anybody
        /// touching the fee. Against a victim carrying fifteen, a kill was paying
        /// twenty-six.
        ///
        /// Four, plus a token a tier, so a bare kill on somebody with nothing still
        /// clears the cheapest rung in the shop at six. What it no longer does is
        /// pay for two rungs before the purse is even counted.
        ///
        /// REDUCED (token pass): 4 -> 3.
        static let perKill = 3

        /// And more for a better-equipped victim, on the same nought-to-twelve scale
        /// the score bounty uses. Somebody fully kitted pays 20 tokens against a
        /// fresh spawn's 8.
        ///
        /// One rather than two. At two, a match paid about 129 tokens, which reaches
        /// Cosmic from bare-headed and undoes the whole point of the ladder being
        /// something you cannot finish. At one it pays 109 and reaches Mythical -
        /// still a long climb, with the top rung left as something to be denied.
        static let perTierKilled = 1

        /// Extra tokens for seeing a raider off inside your own walls - see
        /// Score.homeDefence.
        static let homeDefence = 5

        /// Every crate. Small, because you open a great many of them and it is the
        /// one source that needs no decision at all - at two a crate it out-earned
        /// both of the others put together.
        static let perLootbox = 1

        /// A rare one is worth going out of your way for, and this is part of why.
        /// REDUCED (token pass): 4 -> 3.
        static let perRareLootbox = 3

        /// Tokens for cracking somebody's chest. Still more than a rare crate,
        /// because a rare crate does not shoot back.
        ///
        /// 24, and the old note explaining why it was 3 is worth keeping as the
        /// mistake it was: "the haul out of a chest is the ITEMS, so this is a tip
        /// on top rather than a wage." True as far as it goes, and it left a raid
        /// paying less than a fifth of what a KILL pays - 14 - for a chain of work
        /// that starts with finding a bomb and ends with standing in somebody's
        /// base while they shoot at you.
        ///
        /// Tokens are the gear ladder, so this is not a tip: it is the other way a
        /// raid can pay off when the chest turns out to be full of bandages. At 24
        /// a raid is most of a helmet, which is what makes the trip worth planning
        /// rather than worth taking if you happen to be passing.
        ///
        /// REDUCED (token pass): 24 -> 15. Still the best-paying single act, but
        /// no longer most of a helmet in one go.
        static let perChestRaided = 15
    }

    /// What tokens buy.
    ///
    /// Grouped into tabs, and the SHAPE is the point rather than the contents: a
    /// second tab is a row added here, not a change to the shop. Only tabs that
    /// have something in them are drawn, so today that is one.
    ///
    /// Prices are set against what a match actually earns, which I worked out
    /// before choosing them rather than after. A machine holds about 1.7 tokens at
    /// a time and a full circuit of the five is 36 seconds, so somebody doing
    /// nothing else makes 14 a minute - and a player splitting their attention
    /// makes perhaps 20 across a five-minute match. A bandage at 5 is roughly a
    /// minute of collecting; a medkit at 12 is a real decision. The old spec's 3
    /// was written for eight-minute matches and would buy nine of them, which makes
    /// the arcades a vending machine rather than a choice.
    enum Shop {
        struct Item: Codable {
            let type: ItemType
            let price: Int
            /// The price before a sale, when it is on one (Dec 2026).
            var was: Int? = nil
        }

        /// What a tab is stocked with.
        ///
        /// Two kinds, because gear does not behave like a bandage. A shelf is the
        /// same for everybody; an upgrade depends on what you are already wearing,
        /// and listing all seven tiers would be seven cards where two will do and a
        /// shop full of things you cannot buy.
        enum Stock {
            case shelf([Item])
            case upgrades
        }

        struct Tab {
            let name: String
            let stock: Stock
        }

        /// GEAR and HEALING, and nothing else - now as GROUPS rather than as tabs.
        ///
        /// The shop draws all of this on one page; what these two still decide is
        /// the order it appears in, and where a price is looked up from. They are
        /// kept because that grouping is real - a rung of the ladder and a bandage
        /// are different kinds of purchase - and because the day this shop sells
        /// six things, the page will want them grouped.
        ///
        /// Both ladders share the gear tab, side by side: two cards, one headed
        /// Helmet and one headed Blaster, each showing the next rung up. They belong
        /// together because they are the same decision asked twice - what to spend
        /// the next handful of tokens on - and splitting them across two tabs made
        /// you flick between headings to compare two prices.
        ///
        /// BUILDING is gone. It sold a chest, which crates hand out anyway, and a
        /// machine, which was the one purchase that paid for itself - and a shop
        /// that sells you your own income is a shop that decides the match at the
        /// counter. Machines come out of rare crates now: one or two exist in a
        /// whole match, whoever finds one has something worth defending, and
        /// everybody else has something worth raiding.
        ///
        /// No bombs either, for the older reason: being both cheap and the way into
        /// somebody's base, a bomb on a shelf turned the shop into a raid vending
        /// machine.
        /// HEALING first, which is what puts the bandage and the medkit on the LEFT
        /// of the shelf and the two gear rungs on the right.
        ///
        /// Order is the only layout decision the config still makes, and it is
        /// worth making here rather than in the panel: healing is what you open the
        /// shop for in a hurry, and the left of a row is where a thumb and an eye
        /// both start. The ladder is the considered purchase and can afford to be
        /// the second thing read.
        static let tabs: [Tab] = [
            Tab(name: "HEALING", stock: .shelf([
                // Nov 2026, the shop nerf: 6 -> 9 and 11 -> 16. Heath: "items
                // shouldnt be so easily purchased from there".
                Item(type: .bandage, price: 9),
                // Eleven, down from fifteen. At fifteen a medkit was worse than a
                // bandage on every axis a player actually feels: 0.067 of a health
                // bar per token against 0.083, and the same two bars per slot once
                // you counted the deeper bandage stack. It was the premium option
                // that lost to the cheap one, which is not a choice, it is a trap.
                // At eleven it pays 0.091 a token and three bars a slot.
                Item(type: .medkit,  price: 16)
            ])),
            Tab(name: "GEAR", stock: .upgrades),

            // A bomb, back on the shelf (Oct 2026) - 18, between an Epic and a
            // Legendary rung, so it is a decision rather than a top-up. Never
            // sold out, and the quick offer pushes it (see ShopSystem.quickOffer);
            // one bought before the bomb grace ends waits until it can be thrown.
            Tab(name: "RAID", stock: .shelf([
                Item(type: .bomb, price: 26),  // 18 -> 26 (Nov 2026)
                // Wall blocks (Dec 2026): cheap, a bundle of Shop.wallBundle.
                Item(type: .wall, price: 5)
            ]))
        ]

        /// The most cards the shop can ever show at once, which is what the panel
        /// is sized for.
        ///
        /// Everything added together now rather than the widest tab, because the
        /// shop is one page: a fifth item makes the panel a row taller instead of
        /// quietly not being drawn. Read off the catalogue rather than written
        /// down, so nobody has to remember this exists.
        static var catalogueSize: Int {
            if rotating { return shelfSize + 2 }
            return tabs.reduce(0) { total, tab in
                switch tab.stock {
                case .shelf(let items): return total + items.count
                // A helmet rung and a blaster rung, and never more than that.
                case .upgrades: return total + 2
                }
            }
        }

        /// How long the quick-buy prompt sits still after a purchase before it is
        /// allowed to offer something else.
        ///
        /// The prompt no longer times out - it stays up for as long as there is
        /// something you can afford - so this is not a lifespan any more, it is
        /// just long enough for the green confirmation to be seen. Without it,
        /// buying a bandage swaps the card to the next offer on the following
        /// frame and the celebration plays on an item you did not buy.
        static let quickBuySettle: Double = 0.9

        /// The rotating shelf (Dec 2026: "shops should have different options
        /// each time ... essentials are often showing up over less essential
        /// items. they should change items every minute"). Every rotateEvery
        /// seconds the shelf is drawn afresh: essentialsShown from the
        /// essentials, then the rest from everything, by weight, no repeats.
        /// The gear ladder is always there beside it. False goes back to the
        /// fixed tabs.
        static let rotating = true
        static let rotateEvery: Double = 60
        /// Prices on the shelf at the start of a match, as a share of the list,
        /// climbing to full by fullPriceBy seconds (Dec 2026).
        static let earlyDiscount: Double = 0.7
        static let fullPriceBy: Double = 240
        /// 4 -> 5, and the specials take every place past the essentials
        /// (Dec 2026: "shops should get like power ups disco balls, foam bombs,
        /// spikes, turrets, kiosk etc and should be more common to occur to
        /// change up play styles").
        static let shelfSize = 5
        static let essentialsShown = 2
        /// Sales (Dec 2026: "items in shops should sometimes go on discount,
        /// not all the time but it will promote buying different items"):
        /// when a shelf is drawn, this chance that one thing on it is on
        /// sale - a special by preference, never the bomb - and then this
        /// chance of a second. The cut is one of saleCuts.
        static let saleChance = 0.45
        static let secondSaleChance = 0.2
        static let saleCuts: [Double] = [0.3, 0.4, 0.5]
        struct PoolItem {
            let item: Item
            let weight: Int
            let essential: Bool
        }
        static let pool: [PoolItem] = [
            // Essentials: healing, a bomb, walls - two of these every minute.
            PoolItem(item: Item(type: .bandage, price: 9), weight: 30, essential: true),
            PoolItem(item: Item(type: .medkit, price: 16), weight: 22, essential: true),
            PoolItem(item: Item(type: .bomb, price: 26), weight: 20, essential: true),
            PoolItem(item: Item(type: .wall, price: 3), weight: 24, essential: true),
            // Specials: the other three places, to change how a minute plays.
            // Specials cheaper all round (Dec 2026: "i find i am never buying
            // disco balls, spikes, foam/stink bombs, poppers").
            PoolItem(item: Item(type: .popper, price: 5), weight: 9, essential: false),
            // 12 / 16 -> 8 / 24 (Dec 2026: "a bit more common and be cheaper").
            // Defences cheap (Dec 2026: fewer in chests and crates, so the
            // shop is where you can always get them).
            PoolItem(item: Item(type: .reinforce, price: 5), weight: 24, essential: false),
            PoolItem(item: Item(type: .stink, price: 7), weight: 7, essential: false),
            PoolItem(item: Item(type: .foam, price: 8), weight: 8, essential: false),
            PoolItem(item: Item(type: .spikes, price: 4), weight: 10, essential: false),
            PoolItem(item: Item(type: .turret, price: 12), weight: 9, essential: false),
            PoolItem(item: Item(type: .arcade(.mini), price: 12), weight: 7, essential: false),
            PoolItem(item: Item(type: .perk(.strength), price: 11), weight: 6, essential: false),
            PoolItem(item: Item(type: .perk(.speed), price: 10), weight: 6, essential: false),
            PoolItem(item: Item(type: .perk(.regeneration), price: 11), weight: 6, essential: false),
            PoolItem(item: Item(type: .perk(.resistance), price: 12), weight: 6, essential: false),
            PoolItem(item: Item(type: .perk(.invisibility), price: 13), weight: 5, essential: false),
            PoolItem(item: Item(type: .perk(.overdrive), price: 22), weight: 5, essential: false),
            PoolItem(item: Item(type: .perk(.ultimate), price: 40), weight: 2, essential: false)
        ]

        /// Wall blocks bought at a time (Dec 2026).
        static let wallBundle = 3   // 9 blocks (was 2 / 6)
        /// Reinforcements bought at a time (Dec 2026: "should give you more
        /// than 1, more like 3").
        static let reinforceBundle = 3

        /// How many one purchase gives.
        static func bundle(of type: ItemType) -> Int {
            switch type {
            case .wall: return wallBundle
            case .reinforce: return reinforceBundle
            default: return 1
            }
        }

        /// How hurt you have to be before the prompt offers healing instead of a
        /// rung of the ladder.
        ///
        /// The same seven tenths as Player.tapHealBelow, and they should never
        /// drift apart: that is the line where the hotbar starts ringing the heal
        /// in your bag green, and this is the line where the shop starts offering
        /// to sell you one. Two different numbers for "you are low" is the game
        /// disagreeing with itself about the only thing the player is thinking
        /// about at that moment.
        ///
        /// It was half a bar, chosen to protect the prompt's budget of attention
        /// back when the prompt appeared for six seconds at a time and had a budget
        /// to protect. It does not any more.
        static let quickHealBelow: Double = 0.7

        /// How often the shop button nudges itself while you can afford something
        /// and have not been in. Long enough not to nag - and it now holds off
        /// entirely while the quick-buy prompt is up, since the prompt is saying
        /// the same thing in more detail.
        static let nudgeInterval: Double = 14

        /// What things NOT on the shelf are notionally worth, for selling back.
        ///
        /// Everything that came off the shelf but can still end up in your bag: a
        /// bomb, a chest, a machine. Priced at what each used to cost.
        ///
        /// Without this they are unsellable, which sounds harmless and is not - a
        /// chest you cannot place because your wall is open, or a machine your base
        /// has no room for, would sit in one of four slots for the rest of the
        /// match with no way out but the grass.
        static let offShelf: [ItemType: Int] = [
            .bomb: 11,
            // A rung under the bomb, as it is everywhere else. It was missing from
            // this list, so a stink bomb was the one thing the shop would not
            // take - see ShopSystem.sellPrice, which no longer lets that happen.
            .stink: 9,
            .foam: 12,
            .popper: 5,
            .spikes: 8,
            .sticky: 7,
            .reinforce: 10,
            .wall: 1,
            .fireworks: 30,
            // The starter blaster, in case one is ever in a bag rather than in a
            // hand. Half a Blaster 2.
            .blaster(.one): 6,
            .chest: 14,
            .arcade(.full): 24,
            .arcade(.mini): 14,
            // Priced with the mini machine, the thing it is found beside and worth
            // about the same to a base.
            .turret: 16,

            // The power-up. Never on the shelf - the whole point of a perk is that
            // it is found - but the shop still makes an offer for one, because
            // nobody decides for the player which of their things are junk.
            //
            // Kept deliberately low against what it does. At a fifth back that is
            // about four tokens, roughly a bandage, and it should stay there: the
            // day selling a perk is worth more than drinking one, the strongest
            // item in the game turns into a coin, which is the opposite of finding
            // something.
            .perk(.overdrive): 22,
            // The Mythical Disco Ball (Dec 2026), a little more - and still
            // never worth more sold than drunk.
            .perk(.ultimate): 30,

            // Fourteen for the singles. Not far under the disco ball, because the
            // floor here is set by the same worry: the day selling a perk beats
            // drinking one, the best items in the game turn into coins. At a fifth
            // back that is under three tokens, which is not a strategy.
            .perk(.strength): 14,
            .perk(.speed): 14,
            .perk(.regeneration): 14,
            .perk(.resistance): 14,
            .perk(.invisibility): 14
        ]

        /// What the shop pays for something you sell back, as a share of its price.
        ///
        /// A fifth, down from a third, and the reason is that a third was an
        /// income. Selling is the only source of tokens the bots do not have, and
        /// it is the one that needs no travel, no risk and no decision - just a
        /// crate opened and a tab tapped. At a third, a match's worth of clearing
        /// out came to about a quarter of everything else earned put together, in
        /// a game whose difficulty complaint is that the player has it too easy.
        ///
        /// At a fifth a spare Epic pays 2, a Legendary 4, a Mythical 8 and a
        /// Cosmic 14, which is what this was always meant to be: not money, but the
        /// difference between litter and a small consolation. The margin also stops the shop
        /// being a laundry - at anything near full price you could buy a bomb,
        /// think better of it, sell it back, and every price in here would stop
        /// meaning anything.
        /// 0.20 -> 0.13 (Nov 2026) with the dearer shop, so what selling pays
        /// stays about where it was.
        static let sellShare: Double = 0.13

        /// What something is notionally worth when nothing else names a price -
        /// the floor under ShopSystem.sellPrice, so no item is ever unsellable.
        static func priceByRarity(_ rarity: Rarity) -> Int {
            switch rarity {
            case .common:    return 6
            case .epic:      return 10
            case .legendary: return 14
            case .mythical:  return 20
            case .cosmic:    return 30
            }
        }

        /// What it costs to step UP one rung. One ladder of prices, and BOTH gear
        /// ladders use it.
        ///
        /// They are the same ladder now. Five rungs of helmet, Common to Cosmic;
        /// five rungs of blaster, Blaster 2 to Blaster 6; the loot tables have
        /// always dealt them out in pairs and the rarity colours now say so out
        /// loud - a Blaster 3 and an Epic helmet are both green. Two cards sitting
        /// side by side on one page, wearing the same colour, at two prices was the
        /// shop contradicting the ladder it was selling from.
        ///
        /// The previous attempt kept the CUMULATIVE cost of reaching each surviving
        /// tier identical to what it was before two rungs were deleted, which was
        /// arithmetically neat and produced a shop that looked broken: an Epic at
        /// 26 and then a Legendary at 20, because Epic had swallowed two deleted
        /// rungs and Legendary had swallowed none. Nobody reads a cumulative total.
        /// What a player reads is the number on the card in front of them, and that
        /// number going DOWN as the gear gets better is the shop telling them the
        /// ladder is nonsense. Monotonic beats neat.
        ///
        /// EVERY rung is priced, not just the ones crates no longer carry. An
        /// earlier version only listed the top of the ladder, which left anyone
        /// near the bottom staring at an empty tab - correct, in that the floor is
        /// where they should be looking, and indistinguishable from a broken shop.
        /// So the first rung is here and it costs less than a bandage: the shop is
        /// topping you up, not selling you a shortcut past the crates. The shape is
        /// what matters - cheap at the bottom, steep at the top, about 1.7x a rung -
        /// so the shop's real value is exactly where the crates stop.
        ///
        /// Priced against a match, and repriced because the match changed. Every
        /// sealed base now has a machine in it, so a player who raids collects
        /// something like 136 tokens in five minutes and an ordinary one around 70
        /// - against the 25 and 42 these prices were first written for.
        ///
        /// At 5/9/16/26/40 that made both full ladders 1.4 busy matches, and topping
        /// one ladder 71% of a single match. "Nobody tops out in one" had stopped
        /// being true, and the top of the ladder is supposed to be the thing most
        /// matches nobody has.
        ///
        ///     rung          price   cumulative   of a busy match
        ///     Common/Bl2        6           6         4%
        ///     Epic/Bl3         12          18        13%
        ///     Legendary/Bl4    22          40        29%
        ///     Mythical/Bl5     40          80        59%
        ///     Cosmic/Bl6       70         150       110%
        ///
        /// So one ladder is 150 and both are 300 - a bit over two busy matches, or
        /// four ordinary ones. Reaching the top rung of ONE ladder costs more than a
        /// good match earns, which is the line that was missing: a Cosmic has to be
        /// something you save across matches rather than something a good afternoon
        /// buys twice.
        ///
        /// Equal rather than merely similar, and the bots are the reason it has to
        /// be exact. A bot buys whichever offer is cheaper, so a ladder that was
        /// dearer at every rung would never be bought at all - seven bots would
        /// climb one ladder to the top and ignore the other. Priced level, the tie
        /// goes to the helmet, which puts the bot a rung ahead on that ladder, which
        /// makes the blaster cheaper next time. They alternate, for free, because
        /// the numbers are equal rather than because anybody wrote a rule.
        ///
        /// And every rung is lost on death, which is what stops a bought Cosmic from
        /// simply deciding the match. It is a lead to hold on to, not a purchase.
        ///
        /// Nov 2026, the shop nerf: 6/12/22/40/70 -> 10/20/36/60/100, about 1.6x.
        /// Heath: "I want the shop to be nerfed, items shouldnt be so easily
        /// purchased from there". Crates (and rare crates above all) are where
        /// gear should come from; the shop is a slow, dear top-up.
        static let gearPrices: [Int] = [10, 20, 36, 60, 100]

        static let helmetPrices: [HelmetTier: Int] = [
            .common: gearPrices[0], .epic: gearPrices[1], .legendary: gearPrices[2],
            .mythical: gearPrices[3], .cosmic: gearPrices[4]
        ]

        static let blasterPrices: [BlasterTier: Int] = [
            .two: gearPrices[0], .three: gearPrices[1], .four: gearPrices[2],
            .five: gearPrices[3], .six: gearPrices[4]
        ]
    }

    /// One-off awards for closing your own wall.
    ///
    /// The complaint this answers is the one that matters most: there was no reason
    /// to build. Two points a brick is not a reason - it is worth about a third of
    /// a kill for a whole base - so roaming and shooting people was simply the
    /// better game, and the base was a chore between fights.
    ///
    /// Sealing pays properly, once. Re-sealing after somebody has blown a hole in
    /// it pays a third of that, every time, which is the part that makes defending
    /// a base a thing you do rather than a thing you give up on - and it is capped
    /// by the fact that somebody has to breach you first for it to be available.
    enum Base {
        /// Bots' bases fill up as the match goes on rather than all at once
        /// (Nov 2026, flags). At the start a bot base is a wall, a flag and its
        /// chests; its money machine arrives at botMachineAt seconds and its
        /// turret (for Turret.botShare of bases) at botTurretAt. Heath: "enemy
        /// bases shouldnt spawn in with a heap of turrets and arcades too, it
        /// should progressively get added as the game progresses".
        static let botMachineAt: Double = 45

        /// How many sizes a base outline rolls for each side, keeping the
        /// biggest - see BaseLayoutFactory.rectangle. 1 = every size equally
        /// likely; more = bigger bases.
        static let layoutRolls = 2
        static let botTurretAt: Double = 90

        /// The most of each piece of furniture one base may hold.
        ///
        /// Caps rather than costs. Uncapped, a well-run base filled up with
        /// chests, machines and guns until it was a fortress printing money, and
        /// the player who got there first had nothing left to want. Two of each
        /// keeps a base a set of choices - which two spots, which machines - and
        /// keeps something worth raiding in every base rather than a vault.
        ///
        /// Minis and full cabinets both count towards the machines.
        static let maxChests = 2
        static let maxTurrets = 2
        static let maxArcades = 2

        /// How many berths - spots an actor could stand, see World+Footing - a
        /// respawn needs to be able to reach before it counts as somewhere you can
        /// move from. Six is a little room, not a corridor.
        static let spawnRoom = 6

        /// How far past the claim's edge a respawn will look for room when the
        /// base itself has none, in tiles.
        static let spawnSearchMargin = 4

        static let sealed = 60
        /// REDUCED (token pass): 8 -> 4.
        static let sealedTokens = 4
        static let resealed = 20

        /// The least ground a wall has to enclose before it counts as a base.
        ///
        /// The only thing standing between free-form building and a nine-wall phone
        /// box. A three-by-three ring encloses one tile for eight blocks, which
        /// would be a third of the cost of a real base for all of the income, so
        /// there has to be a floor somewhere.
        ///
        /// Sixteen - a four-by-four room - because the generated plans enclose 25
        /// to 49 and the point of allowing any shape at all is that somebody can
        /// build SMALLER and stranger than the plan if they want to. Sixteen is
        /// meaningfully cheaper than the plan and still unmistakably a base. What
        /// stops small being strictly better is the chest count below: a room that
        /// size gets one chest where a seven-by-seven gets three, so building small
        /// buys you a quicker wall and less to put in it.
        static let minimumRoom = 16

        /// How many chests appear the moment a wall closes, by the size of the room
        /// it closed round.
        ///
        /// The plan is a random rectangle between five and seven tiles a side, so
        /// enclosed floor runs from 25 tiles to 49 - near enough double. One chest
        /// in a five-by-five is a furnished room; one chest in a seven-by-seven is
        /// somebody who has moved out. Paying by area means the big awkward base
        /// that took longer to wall in is also the one worth breaking into, which
        /// is the right way round: the reward for the work is that other people
        /// want what you built.
        ///
        ///     25-29 tiles   1 chest
        ///     30-44 tiles   2 chests
        ///     45+ tiles     3 chests
        static func chestsOnSeal(forRoomOf tiles: Int) -> Int {
            switch tiles {
            case ..<30: return 1
            case ..<45: return 2
            default:    return 3   // held to Base.maxChests by World.furnish
            }
        }
    }

    enum Match {
        /// How long a match runs, in seconds.
        /// 3-minute matches (Oct 2026): 300 -> 180. Every match is three minutes
        /// now. The clocks that pace a match - crate respawns, arcade payouts,
        /// supply drops, bomb grace, bot raid and hunt urges, chest restocks - were
        /// scaled to about 0.6 to match (each marked "3-minute matches"), so a
        /// match plays out the same, faster. Combat timings were left alone.
        /// 2-minute matches (Oct 2026): 180 -> 120. Three minutes still had
        /// quiet stretches, so the same clocks were scaled again, to about two
        /// thirds (each marked "2-minute matches"). Combat timings still untouched.
        /// 2.5-minute matches (Oct 2026): 120 -> 150. Two felt too short. The
        /// busy clocks above stayed at their 2-minute pace, so the extra half
        /// minute is more of the same action; only the clocks that shape the
        /// match's arc moved back out to fit (each marked "2.5-minute matches").
        /// 150 -> 120 (Nov 2026, flags). There is no clock now (see timed);
        /// this only paces the ramps - loot bands, bombs, supply drops, the
        /// bots' late sharpening - so a shorter one gets a match to its
        /// late-game gear and pressure sooner.
        /// 120 -> 60 (Nov 2026, 3x faster): late-match gear and pressure
        /// inside the first minute.
        /// 60 -> 240 (Nov 2026): Heath, gear was coming "way too quickly, it
        /// should feel more progressive so that good gear feels rare". At 60
        /// the loot bands reached Legendary and Mythical inside the first
        /// minute. Matches stay fast (everything else runs on its own clock);
        /// only the gear ladder in the crates is slower.
        /// 240 -> 210 (Nov 2026): "the game also needs to speed up a bit".
        /// Everything paced by the match - loot bands, bombs, raid chests, bot
        /// upgrades, the late sharpening - arrives an eighth sooner.
        /// 210 -> 190 (Nov 2026): "the game duration to be a bit faster".
        /// 190 -> 140 (Dec 2026): Heath, "Its taking upwards of 10 minutes to
        /// complete a game. It should be almost halved." Everything paced by the
        /// match - supply drops, the bots' second bomb, base upgrades, the late
        /// sharpening and so the endgame push - comes about a quarter sooner.
        /// 140 -> 120 (Dec 2026): "games should be slightly faster".
        static let duration: Double = 120

        /// How long into a match before bombs start turning up, in seconds.
        ///
        /// Nothing can be raided until somebody is carrying the way in, so holding
        /// bombs back holds raiding back - and that buys everyone the first two
        /// minutes to loot, build and shut their walls without a hole appearing in
        /// them. Bases finish around the minute mark, so this leaves a breather
        /// after the wall goes up rather than cutting it fine.
        ///
        /// It applies to every source at once - crates, a bot's chest, and the
        /// supply floor bots get. A grace period with one way round it is not one.
        ///
        /// Ninety rather than a hundred and twenty. Two minutes was sized against
        /// bases that took most of that to close; they seal around the minute mark
        /// now that trips come round faster and carry more, so the last thirty
        /// seconds were not a breather, they were everybody standing about behind a
        /// finished wall with nothing to do. It is also most of why bombs FELT
        /// rare: for two of a five-minute match there were none, so the supply a
        /// player actually experienced was squeezed into the back three.
        ///
        /// Thirty now, for the same reason taken further: ninety seconds was nearly
        /// a third of the match with no bombs anywhere, and then a flood once they
        /// arrived. Thirty seconds lets them start turning up early, and
        /// bombRampEnd keeps that start a trickle rather than a flood - nobody
        /// has a wall worth blowing open yet anyway.
        /// 3-minute matches (Oct 2026): 30 -> 18.
        /// 2-minute matches (Oct 2026): 18 -> 12.
        /// 2.5-minute matches (Oct 2026): 12 -> 15.
        /// Match phases (Oct 2026): 15 -> 20, and tied to the opening - the
        /// opening IS the stretch with no bombs. See opening.
        /// Untied from the opening at 45s (Nov 2026): Heath, "enemies are
        /// getting bombs way to early". Crates, chests and the shop alike.
        /// 45 -> 30 (Nov 2026): "the games are a bit slower now".
        static let bombGrace: Double = 30

        /// The build phase (Dec 2026: "a grace period of 1 minute where players
        /// upgrade and build bases and get ready. PvP is not enabled"): nobody
        /// shoots or is hurt, no turrets fire, no flags are taken, and bombs
        /// wait for it too. Set on real matches only - see World.graceLength.
        static let buildGrace: Double = 60

        /// The opening phase: no bombs anywhere and no bots out hunting. Twenty
        /// seconds to loot, build and get a wall up before the raids start, so a
        /// match has a beginning instead of starting at full volume.
        /// 20 -> 8 (Nov 2026, one life): Heath wants it action packed from the
        /// moment the match starts. Bombs, raids and hunts from eight seconds.
        /// 8 -> 5 (Nov 2026, 3x faster).
        /// 5 -> 0 (Nov 2026): Heath, raids and flags "should really be active
        /// all the time from the start". Bombs still wait for bombGrace.
        static let opening: Double = 0

        /// The final stretch: every point earned is multiplied, so the last half
        /// minute can still turn the board over and nobody coasts to the whistle.
        static let finalStretch: Double = 30

        /// Whether a match has a clock at all. Off (Nov 2026, flags): a match
        /// runs until one player is left - see Flag. With it off there is no
        /// clock on screen, no final stretch and no ticking; `duration` is kept
        /// only to pace things that ramp through a match (loot bands, bombs,
        /// supply drops, the bots' late sharpening), and they hold at their
        /// late values once it has run. Heath: "There shouldnt be a timer
        /// anymore in the game".
        static let timed = false
        static let finalMultiplier = 2

        /// When the bomb supply reaches full strength, in seconds.
        ///
        /// From bombGrace to here a crate's bomb row climbs from bombStartShare
        /// of its weight to all of it, so the supply grows in rather than
        /// switching on. The bots' free top-up waits for this too, which keeps
        /// their raiding starting where it always has.
        /// 3-minute matches (Oct 2026): 90 -> 54.
        /// 2-minute matches (Oct 2026): 54 -> 36.
        /// 2.5-minute matches (Oct 2026): 36 -> 45.
        /// 45 -> 15 (Nov 2026, 3x faster).
        /// 15 -> 75 (Nov 2026), with bombGrace at 45: a trickle for the first
        /// half minute of bombs rather than full supply at once.
        /// 75 -> 55 (Nov 2026), with bombGrace.
        static let bombRampEnd: Double = 55

        /// How much of its weight the bomb row carries the moment bombs start.
        static let bombStartShare: Double = 0.35
    }

    /// Two lives each (Nov 2026). Heath: "there isn't enough drive to finish a
    /// game". Die twice and you are out for the rest of the match. The last
    /// player standing wins; if the clock runs out first, the most points wins.
    enum Lives {
        /// Lives per player once their FLAG has been captured (Nov 2026, flags):
        /// with the flag standing, respawns are unlimited. Before flags this was
        /// lives for the whole match.
        /// Lives per player. Die this many times and you never respawn.
        /// 2, then 1 (Nov 2026): one life tried and kept. One death and you are
        /// out, so every bot plays its "last life" from the start - see the
        /// lastLife values below.
        static let perPlayer = 1

        /// Whether anyone still in beats everyone who is out, whatever the
        /// points. Out players are placed by when they went: last out is best.
        /// false ranks everyone on points alone.
        static let survivorsRankFirst = true

        /// Seconds the match keeps running after YOU are knocked out, or after the
        /// last of the others is, so the moment is seen before the results come
        /// up. The bots do not play on without you.
        static let outLinger: Double = 3.0

        /// How a bot plays its last life. Pickier about fights, quicker to leave
        /// one, quicker to go home and mend. See AIBrain.wary. With one life
        /// this is how bots play all match.
        /// 0.85 and 0.5 at first; 0.8 and 0.42 (Nov 2026) so bots still play
        /// carefully but commit to a fight a little longer.
        /// Switched off with one life: see carefulLastLife.
        static let carefulLastLife = false
        static let lastLifeFightFitAt: Double = 0.8
        static let lastLifeOutgearedBy = 2
        static let lastLifeRetreatAt: Double = 0.42
        static let lastLifeMendBelow: Double = 0.7
    }

    /// Bed Wars style flags (Nov 2026). Every base has a flag in its middle.
    /// While it stands, you respawn. Once an enemy captures it, your next
    /// death is your last. Last one standing wins. This IS the game, not a
    /// mode. Heath: "players have a flag in the center of their base that
    /// allows them to respawn... once it is captured by an enemy/player, they
    /// can no longer respawn".
    enum Flag {
        /// Seconds an enemy has to stand by your flag to take it. Long enough
        /// for a defender to get back and stop it, short enough that a raider
        /// who got in unchallenged gets it.
        /// 3 at first; 0 (Nov 2026) - instant, the moment an enemy touches it.
        /// Heath: "flag steals should happen instantly". Contesting it no
        /// longer matters at 0; it only would if this went back above 0.
        /// 0 (instant) for a while; 2 (Nov 2026): Heath, "flag steals should
        /// take like 2 seconds". Contested again: the owner standing by it
        /// holds the capture.
        /// Then instant again, then 1 (Nov 2026): "it takes 1 second to raid a
        /// flag". The owner standing by it holds the capture again.
        static let captureTime: Double = 1
        /// How long a bot takes to take the PLAYER's flag (Dec 2026): two
        /// seconds rather than one, so a player who gets home in time can
        /// stop it. Heath: "it should just be a tad easier to defend".
        static let playerCaptureTime: Double = 2

        /// How close, in tiles from the flag, counts as standing by it.
        static let captureRadius: Double = 1.4

        /// How fast an abandoned capture unwinds, as a share of captureTime a
        /// second. Leave and come back quickly and you keep most of it.
        static let decayRate: Double = 0.5

        // 3D only (Dec 2026) - see FlagSystem. Raiders who outnumber the
        // owners at the flag still take it, at this rate; each taker after the
        // first adds extraTakerRate, up to mostTakersRate; and a part-taken
        // flag unwinds at half the 2D speed, so a raider knocked off it and
        // coming back keeps some of the work.
        static let contestedRate: Double = 0.5
        static let extraTakerRate: Double = 0.35
        static let mostTakersRate: Double = 1.7
        static let solidDecayRate: Double = 0.25

        /// Tokens to whoever takes it.
        static let capturedTokens = 20

        /// A flag goes up when its base is first sealed (Nov 2026). A base still
        /// not sealed this many seconds in gets its flag anyway, in the open -
        /// otherwise never building would mean never losing your respawns.
        static let placeBy: Double = 45
        /// Off (Dec 2026: "flags shouldnt be there by default, they should
        /// spawn once the base is built"): a flag goes up only when its base is
        /// first sealed. A team with no base is already on its last life.
        static let placeWithoutBase = false

        /// Seconds into a match before any flag can be taken. Everybody's base
        /// builds as they walk it (bots build theirs first thing), so this is
        /// the time to get a wall round your flag. "FLAGS CAN BE TAKEN" shows
        /// when it ends.
        /// 45 -> 25 (Nov 2026): faster matches.
        /// 25 -> 15 (Nov 2026, "speed up the game by like 3x").
        /// 15 -> 0 (Nov 2026): flags can be taken from the start - see
        /// Match.opening.
        static let safeFor: Double = 0
    }

    enum Map {
        /// Fifty-six a side, down from sixty-four.
        ///
        /// Not a balance change by itself - it is a TRAVEL change, and everything
        /// it does follows from that. Area drops by a quarter, crossing the map
        /// falls from about seventeen seconds to fifteen, the walk to a neighbour's
        /// wall gets a seventh shorter, and the slice of the map a phone can show
        /// at once goes from seven per cent to nine. Nobody is as far away as they
        /// were, which means more of the match happens where somebody can see it.
        ///
        /// Everything measured per unit of ground is scaled with it rather than
        /// left to get denser by accident - treePatchCount and lootboxCount below,
        /// and claimRadius and claimSpacing further down, which had to move or the
        /// eight claims would simply have clamped themselves against the edge. The
        /// map machines are the one exception and are left at four: they are
        /// contested landmarks rather than scenery, and a quarter fewer jackpots is
        /// an economy change wearing a map change's clothes.
        ///
        /// 56 -> 52 (Dec 2026): Heath, "maybe the map could be a bit smaller,
        /// just a bit" - alongside the shorter-matches pass. About a seventh
        /// less ground; trees, crates and the claim band scaled with it.
        /// 52 -> 48 (Dec 2026): "make the map a tad smaller now that there is
        /// less players" - six teams rather than eight (TeamID.count).
        /// 48 -> 46 (Dec 2026): "make the map a tad tad smaller".
        /// 46 square -> a circle 56 across (Dec 2026): "utilise a circular map".
        /// The grid is two tiles bigger than the circle. A circle that only
        /// just held the old square's ground had no room for the mountain, the
        /// lake and the fort as well as six bases, so there is about a tenth
        /// more ground to walk on than there was.
        static let radius: Double = 28
        static let width = 58
        static let height = 58

        /// How many tree clumps to try to place. Placement can fail when a spot is
        /// already taken, so treat this as a target rather than a guarantee.
        /// Thirty-five, down from forty-five with the map, so cover stays exactly
        /// as thick per tile of ground as it was.
        /// 35 -> 30 (Dec 2026) with the 52-tile map, the same density again.
        /// 30 -> 26 (Dec 2026) with the 48-tile map.
        /// 26 -> 24 (Dec 2026) with the 46-tile map.
        /// 24 -> 27 (Dec 2026) with the round map, the same density.
        static let treePatchCount = 27

        /// Clumps are square, and either of these sizes.
        static let treePatchSizes = [2, 3]

        /// Width and height of a team's base claim, in tiles. Odd, so it has a
        /// true centre tile to spawn on.
        static let claimSize = 9

        /// How far the ring of base claims sits from the middle of the map.
        ///
        /// Sized so every claim keeps a few tiles of breathing room from the map
        /// edge, and so adjacent bases are about 17 tiles apart centre to centre.
        /// Nothing goes in the middle: the centre of the map should be contested
        /// ground, not somebody's living room.
        /// The band claims are scattered in, measured from the middle of the map.
        ///
        /// A band rather than a ring. Eight bases used to sit on one circle at fixed
        /// angles, shuffled between the teams - so every match had the identical
        /// octagon and the only thing that changed was which corner of it was
        /// yours. You learned the map once and knew it forever: where your
        /// neighbours were, how far the walk was, which way to run.
        ///
        /// Nineteen to twenty-seven keeps the two things that ring was protecting.
        /// Nobody gets the middle, which stays contested open ground with the
        /// densest loot on it; and nobody is exiled to a corner where no raider
        /// would ever bother walking. Between those two, everything moves.
        /// Eighteen to twenty-three, scaled with the map. This HAD to move: the
        /// band is measured from the middle, so on a 56-tile map the old outer
        /// radius of twenty-seven put a claim eight tiles past what claimMargin
        /// allows, and all eight would have clamped flat against the edges - one
        /// fixed octagon again, which is the exact thing the band replaced.
        ///
        /// Simulated over three thousand maps, this layout is better behaved than
        /// the one it replaces: 3.6% of maps need the spacing relaxed against
        /// 4.9% before, none ever reach the floor, and the outermost claim
        /// overshoots the clamp by one tile rather than two.
        /// 17...21 (Dec 2026) with the 52-tile map: the same one-tile overshoot
        /// of claimMargin, and neighbours about thirteen tiles apart at the
        /// inner edge of the band, still clear of claimSpacing.
        /// 15...19 (Dec 2026) with the 48-tile map and six claims: the same
        /// one-tile overshoot of claimMargin, and neighbours about fifteen tiles
        /// apart at the inner edge (six sectors, not eight).
        /// 14...18 (Dec 2026) with the 46-tile map, the same overshoot.
        /// 16...20 (Dec 2026) on the round map. Every corner is checked against
        /// the mist, the mountain and the river's pool - see standsClear.
        static let claimRadius: ClosedRange<Double> = 16...20

        /// How far round its own eighth of the map a claim may wander, as a share
        /// of that sector.
        ///
        /// Sectors rather than free placement, and this is what keeps the layout
        /// FAIR while making it different. Dart-throwing eight claims at a 64-tile
        /// map produces maps where three teams share a corner and one has the whole
        /// west side - which is a different match for each of them, and nobody
        /// chose to play an unfair one. One sector each means everybody has
        /// neighbours; the jitter inside it means you never know where.
        static let claimSectorJitter: Double = 0.32

        /// The least distance allowed between two claim centres, in tiles.
        ///
        /// Claims are nine wide, so fourteen leaves five tiles of ground between
        /// two walls - enough for a corridor, a crate and a fight in it. Relaxed a
        /// tile at a time if a map cannot be laid out at fourteen, which happens on
        /// about three maps in a hundred, and never goes below the floor.
        /// Twelve now, with the map, leaving three tiles of ground between two
        /// walls rather than five. Still a corridor, and a tighter one: adjacent
        /// bases sit about twelve tiles apart centre to centre against fourteen,
        /// so the walk to somebody else's wall is a seventh shorter for everybody
        /// including whoever is coming for yours.
        static let claimSpacing: Double = 12
        static let claimSpacingFloor: Double = 10

        /// The least open ground, in tiles, between two claims on either axis
        /// (Dec 2026: "Bases should have at least 1 block buffer between
        /// them"). Checked on top of claimSpacing - see MapFactory.leavesGap.
        static let claimGap = 1

        /// How far a claim's centre must stay from the map's edge.
        static let claimMargin = 6

        /// Set this to replay one exact map. nil means a fresh map every launch -
        /// the seed used is printed to the console so you can pin it down here if
        /// something interesting (or broken) shows up.
        static let fixedSeed: UInt64? = nil
    }

    enum Player {
        /// Tiles travelled per second at full stick.
        ///
        /// Slower than it looks like it should be, and deliberately. How hard
        /// somebody is to hit is really the ratio between how fast they move and
        /// how fast a shot travels - trimming this and raising projectileSpeed
        /// together is what turns a firefight from a guessing game into aiming.
        static let moveSpeed: Double = 3.8

        /// Sprinting (Dec 2026): Heath, "i want to add sprinting to the game, it
        /// should feel seemless and not be as quick as the speed power up".
        ///
        /// No button. Keep the stick right over for a while with nothing else
        /// going on and you break into a run; shoot, get hit or lay a wall and
        /// you are back to a walk. So it is for getting about, not for dodging or
        /// for running out of a fight somebody is winning. Bots run by the same
        /// rule.
        ///
        /// Now and then, not most of the time ("it should be more uncommon"): a
        /// short burst on a long walk, and then a good rest before the next.
        static let sprintBoost: Double = 1.2      // the Speed power-up is 1.32
        /// Running on top of a speed power-up adds only a little, and running
        /// without one never catches somebody who has it.
        static let sprintOnTop: Double = 1.06
        /// How far over the stick has to be.
        static let sprintStick: Double = 0.9
        /// Seconds from a walk to flat out, and back.
        static let sprintUp: Double = 0.55
        static let sprintDown: Double = 0.18
        /// Seconds of steady walking before a run, how long one lasts, and how
        /// long until the next, however this one ended.
        static let sprintLeadIn: Double = 1.5
        static let sprintLength: Double = 2.5
        static let sprintRest: Double = 12
        /// Seconds of walking after a shot, a hit, and a wall going up.
        static let sprintAfterShot: Double = 0.35
        static let sprintAfterHit: Double = 1.4
        static let sprintAfterWall: Double = 0.4

        /// Health with no helmet on. Every tier scales up from here - see
        /// HelmetTier.maxHealth - so an actor's real maximum is actor.maxHealth,
        /// never this.
        static let baseHealth = 100

        /// Health coming back while you stand on your own ground: how big each
        /// portion is, how long between them, and how long after being shot it
        /// starts at all.
        ///
        /// PORTIONS rather than a trickle, and that is a rendering decision as much
        /// as a design one. A point of health every few frames is arithmetically
        /// identical to a portion every two seconds, but the screen reacts to a
        /// heal - a wash of green, a lift, motes coming off - and at sixty ticks a
        /// second the same actor is being re-announced constantly. Standing in your
        /// own base looked like being repeatedly zapped. Twelve deliberate pulses
        /// read as recovering; seven hundred tiny ones read as a fault.
        ///
        /// Ten per cent of your bar every second and a half: a full bar in about
        /// fifteen seconds, up from twenty-five. Quick enough that going home is a
        /// real way to play safe - step inside, catch your breath, go again - and
        /// still slower than a bandage, so it is a reason to go home between fights
        /// rather than a way to win one. The delay is unchanged and is what stops
        /// it ticking during a fight on your doorstep, where a defender who heals
        /// mid-firefight is a defender nobody can kill at home.
        ///
        /// Faster again (Oct 2026): 12% every 1.2 seconds after four quiet
        /// seconds, so a full bar in about ten. Going home to patch up was too
        /// slow to notice; a seven-second version was tried and made the player
        /// too hard to kill. Ten is a real reason to go home without making home
        /// a fortress.
        static let recoveryPortion: Double = 0.12
        static let recoveryTick: Double = 1.2
        static let recoveryDelay: Double = 4

        /// Seconds spent dead before respawning at your own claim.
        ///
        /// Ten, up from three, and it is the largest single change to what a death
        /// costs that this file contains. Three seconds was barely a pause - you
        /// lost your gear and your purse and were back in the match before the
        /// fight you lost had finished - so the only real price of dying was the
        /// stuff, and stuff is replaceable. Ten is a twelfth of a five-minute
        /// match spent watching it happen without you, and it applies to all eight
        /// teams alike.
        ///
        /// TWO THINGS QUIETLY DIED WITH IT, and they are worth writing down rather
        /// than discovering later. A purse lies there for Arcade.tokenLifetime
        /// (10s) and dropped gear for Loot.itemLifetime (13s); at a three-second
        /// respawn you had seven seconds and ten seconds respectively to get back
        /// to your own body, which across a map this size was a race you usually
        /// lost but could sometimes win. At ten you cannot win it: the purse
        /// expires on the same beat you stand up, and you respawn at your claim
        /// centre with three seconds to reach gear that may be forty tiles away.
        ///
        /// So both are now a straight transfer to whoever killed you, or to nobody
        /// if they do not bother. That may well be the right shape for a death to
        /// have - it makes a kill unambiguously worth taking - but it is a
        /// consequence of this number and not a decision anybody made. The dial
        /// that turns it back into a race is Arcade.tokenLifetime, not this one.
        /// 3-minute matches (Oct 2026): 10.0 -> 7.0.
        /// 2-minute matches (Oct 2026): 7.0 -> 5.0.
        /// 5 -> 3 (Nov 2026, flags): faster matches.
        static let respawnDelay: Double = 3.0

        /// The kit you come back in, by how far the match has run.
        ///
        /// Death strips everything, which is right, and for four minutes it stays
        /// right. It stops being right in the last ninety seconds: by then the map
        /// is full of Epics and Blaster 4s, and one death dropped you out of the
        /// match entirely - back to bare-headed with a starter blaster, against
        /// people three tiers up, with no time left to climb. The closing minutes
        /// were being decided by who had most recently died rather than by who was
        /// playing best, and the game's best gear was on show precisely when the
        /// people wearing it stopped being challenged.
        ///
        /// So a respawn is topped UP to a floor that rises with the clock. It never
        /// takes anything away - what you kept, you keep. It used to stay well under
        /// what the shop and the chests hand out; it now climbs to the top half of
        /// the ladder by the end, for the reason given below.
        /// Everybody respawns to the same floor, bots included, which is what stops
        /// the last minute filling up with free kills.
        /// (Until Nov 2026 the code only gave it to bots, despite this. With two
        /// lives that left your second life bare against kitted bots. Fixed in
        /// RespawnSystem: the player gets the floor and the heals too.)
        static let respawnFloor: [(progress: Double, helmet: HelmetTier, blaster: BlasterTier)] = [
            // Raised a long way, on purpose, and it is the main lever on a match
            // a strong player was winning at a walk. Death takes everything, and
            // the bots die far more often than a good player does - so under the
            // old floor (Epic and a Blaster 3, and only in the last forty-five
            // seconds) the seven of them spent the back half of every match
            // walking out of their bases in starter kit, while the player who had
            // stayed alive was in Mythical. The fights that decided the match were
            // not fights.
            //
            // It is still the same floor for everybody, player included, and it
            // still never takes anything away. What changes is that by the closing
            // minutes nobody is under-geared: everyone is in the top half of the
            // ladder, and gear stops being the reason a fight is won.
            (0.30, .common,    .two),
            (0.50, .epic,      .three),
            (0.70, .legendary, .four),
            (0.85, .mythical,  .five)
        ]

        /// Whether anybody gets respawnFloor and respawnHeals at all. Off (Nov
        /// 2026): everyone respawns with nothing but what is in their own chests.
        /// Heath: "all players spawn with nothing. If an enemy stores some good
        /// items in their chest they can use these."
        static let respawnsWithKit = false

        /// Healing handed back on a respawn, by how far the match has run.
        ///
        /// The gear floor's partner. A respawn late in the match used to come
        /// back with empty pockets, so even a well-geared bot lost the first
        /// exchange it walked into and had nothing to recover with. Topped up, not
        /// added to: a respawn starts with empty pockets anyway, so this is simply
        /// what is in them. Same for everybody.
        static let respawnHeals: [(progress: Double, items: [ItemType])] = [
            (0.45, [.bandage, .bandage]),
            (0.70, [.bandage, .bandage, .medkit, .medkit])
        ]

        static func respawnHealKit(at progress: Double) -> [ItemType] {
            respawnHeals.last(where: { progress >= $0.progress })?.items ?? []
        }

        /// What a respawn is worth right now, or nil in the opening half when it is
        /// worth nothing at all.
        static func respawnKit(at progress: Double)
            -> (helmet: HelmetTier, blaster: BlasterTier)? {
            guard let band = respawnFloor.last(where: { progress >= $0.progress }) else {
                return nil
            }
            return (band.helmet, band.blaster)
        }

        /// Seconds of immunity after respawning, so you cannot be spawn-camped.
        /// Shots pass straight through a protected actor rather than being absorbed,
        /// so it cannot be used as a shield either.
        static let spawnProtection: Double = 1.5
        // The hitbox is the whole standing figure: the sprite is drawn at exactly
        // these dimensions, so what you see is what you collide with.
        //
        // Keep the ratio between these two matching the artwork's own proportions
        // (currently 392 x 750, so 0.45 : 0.86) or the sprite will stretch.

        /// Half the figure's width, in tiles.
        /// How hurt you have to be before a TAP on a healing slot spends it.
        ///
        /// Healing used to take two presses and a piece of knowledge: pick the slot,
        /// then find the button above the corner - and nothing on screen says that
        /// button belongs to the slot you picked. Under this threshold the tap does
        /// the thing, because there is exactly one reason anybody touches a bandage
        /// at forty per cent health.
        ///
        /// Not always, and the line is where the answer stops being obvious. Above
        /// seventy per cent you might be topping up before a fight, saving the
        /// medkit, or about to sell it - so the tap still picks it out and the
        /// button still spends it. Below, hesitating is the expensive thing.
        static let tapHealBelow: Double = 0.7

        /// Below this a bandage or medkit tapped in the hotbar is used at once.
        /// Above it the tap picks the heal out instead - ready on the button above
        /// the corner, for when you want it. Half a bar is where hesitating starts
        /// to get you killed.
        static let instantHealBelow: Double = 0.5

        /// In a 3D match, half the round body's footprint instead - see Bodies.
        static var halfWidth: Double { Bodies.solid ? Bodies.figureHalf : 0.45 }

        /// Half the figure's height, in tiles. In a 3D match, half the round
        /// body's footprint - see Bodies.
        static var halfDepth: Double { Bodies.solid ? Bodies.figureHalf : 0.86 }
    }

    // How the map is split into plains, forest, snow and desert regions.
    enum Biomes {
        // Regions per map; every biome gets at least one, the rest come from extraRegionPool.
        static let regionCount = 6
        static let extraRegionPool: [Biome] = [.plains, .plains, .forest, .snow, .desert]

        // Tiles kept between region centres, and between a centre and the map edge.
        static let siteSpacing: Double = 16
        static let siteMargin = 4

        // Size in tiles of the wobble grid, and how far in tiles it bends region edges.
        static let warpCell = 7
        static let warpStrength: Double = 4.5

        // Radius in tiles of the round clearing round each base that takes the base's biome.
        static let baseClearing: Double = 8

        // Trees per area relative to plains; forests are dense, deserts sparse.
        static let treeDensity: [Biome: Double] = [.plains: 1.0, .forest: 3.0,
                                                   .snow: 1.0, .desert: 0.45]

        // Clear tiles kept between two clumps, where it differs from Trees.spacing.
        // Forest gaps are wider than a person is tall, so its many trees are always walkable.
        static let treeGap: [Biome: Double] = [.forest: 2.1, .desert: 1.0]
    }

    /// The token kiosks - the shop on the map in a 3D match (Dec 2026). They
    /// are the map's machines: in 3D each of the map's arcades is a kiosk,
    /// paying out tokens as the machine did, and the shop is used at one.
    enum Kiosk {
        /// Its round foot, for collision - see Arcade.hitbox.
        static let radius = 0.58
        /// How close you must be, past its foot, to use it.
        static let reach = 1.1
    }

    enum Trees {
        /// Collision radius as a fraction of half a clump's width, per clump size.
        /// Chosen to sit between the star art's inner and outer radius.
        static let collisionRadiusFactor: [Int: Double] = [2: 0.82, 3: 0.89]

        /// Idle spin, radians per second. A full turn takes roughly 35 to 105 seconds.
        static let minSpin: Double = 0.06
        static let maxSpin: Double = 0.18

        /// Clear space kept between two clumps, in tiles.
        static let spacing: Double = 0.75

        /// Room to spare, in tiles, on top of a player's own size wherever a
        /// clump has to leave a way through - between two clumps, beside a base
        /// and along the edge of the map. See MapFactory.isClear.
        static let passageMargin: Double = 0.2
    }

    /// Player help: auto building, and the help the difficulty gives - see
    /// AssistSystem and Difficulty.assistAimCone.
    enum Assist {
        /// Seconds between two heals used for you.
        static let healGap: Double = 0.6

        /// You count as in a fight - for switching a power-up on for you - if a
        /// person shot or bombed you, or you them, this recently (Dec 2026:
        /// people only - see Actor.secondsSincePvP - and 1 -> 2.5s, so a
        /// fight is not over between two shots). Or if you are shooting at
        /// somebody right now.
        static let perkFightWithin: Double = 2.5
        /// "Low on health" for regeneration and the disco ball: below this
        /// share. 0.75 -> 0.5 (Dec 2026): they were going on for a scratch.
        static let regenBelow: Double = 0.5
        /// With no heals at all, regeneration or the disco ball go on below
        /// this share even outside a fight - the only thing left to heal with.
        static let strandedBelow: Double = 0.35
        /// Speed goes on for you only when getting away: below this share of
        /// health, within fleeWithin seconds of a fight, and moving away from
        /// the nearest enemy within fleeRangeShare of blaster range.
        static let speedBelow: Double = 0.45
        static let fleeWithin: Double = 4
        static let fleeRangeShare: Double = 1.3

        /// Throws for you (Dec 2026) - a popper or stink bomb goes at the
        /// person you are shooting at. Your shot has to be within this many
        /// radians of them (about 40 degrees either side)... 0.35 -> 0.5 (Dec
        /// 2026): Heath, "it needs to be more effective at shooting the poppers".
        /// 0.5 -> 0.7: "they arent really being assisted with enough".
        static let throwCone: Double = 0.7
        /// ...and one throw for you this many seconds after the last, so a bag
        /// of poppers is a fight's worth, not one burst. 2.5 -> 1.6 -> 1.2
        /// (Dec 2026).
        static let throwGap: Double = 1.2
        /// How far a throw made for you can go, in tiles - most of the
        /// blaster's 10, where one thrown by hand stops at Bomb.throwRange (6).
        /// Most fights happen past six tiles, so on the hand range most of them
        /// never got a throw (Dec 2026).
        static let throwReach: Double = 9
        /// A popper needs them at least this far off, in tiles: any closer and
        /// it is a point-blank lob the blaster does better.
        static let popperFrom: Double = 1.2
        /// A stink bomb needs them - and where it lands, on them - at least
        /// this far off. The cloud is seven tiles across, so any nearer and you
        /// would be stood in your own gas - it hurts the thrower too.
        static let stinkFrom: Double = GameConfig.Stink.radius + 0.6

        /// Building for you: a recommended wall tile this close to your feet, in
        /// tiles, goes up as you walk past it...
        static let buildReach: Double = 1.6
        /// Further, for a gap your walls already reach on two sides - a corner,
        /// or one tile left in a run - so cutting a corner does not leave it open.
        static let closeReach: Double = 2.6
        /// ...one at a time, this many seconds apart, so the wall is seen going up
        /// rather than appearing all at once.
        static let buildGap: Double = 0.45
        /// The gap while you are walking along the outline itself, so the wall
        /// keeps pace with you down the route.
        static let buildGapAlongPath: Double = 0.22
        /// The smallest side of the square auto building makes, in tiles. Eight
        /// in a nine-tile claim: a roomy base with a tile to spare round it,
        /// rather than the tightest square that counts.
        static let baseSide = 8
        /// Seconds you have to stay just outside your base's outline before it
        /// moves out to meet you. Long enough that walking past, or out of the
        /// base, leaves it where it is.
        static let followDelay: Double = 1.2
        /// Whether auto building moves your base out to meet you when you stand
        /// just outside it, and starts it round wherever you are.
        ///
        /// Off (Oct 2026): it sticks to the recommended square, which keeps
        /// bases square. It only reshapes once you build off the square yourself
        /// - see World.basePlan. True brings the following back.
        static let followsYou = false
    }

    enum AI {
        /// Seconds between one raid bomb and the next from the same bot
        /// (Dec 2026), so each one lands and is seen on its own.
        static let raidThrowGap: Double = 1.2
        /// Master switch. Off gives you the quiet map back for testing anything else.
        static let enabled = true

        /// How many of the other actors get a brain. Drop it to 1 while
        /// watching a single bot's behaviour. 7 -> 5 (Dec 2026) with
        /// TeamID.count 8 -> 6: six players a match, for shorter games.
        static let botCount = 5

        /// How long a bot holds a direction before picking a new one. Randomised
        /// per decision, so seven bots never change their minds in unison.
        static let decisionInterval: ClosedRange<Double> = 1.2...3.0

        /// How fast a bot can turn, in radians per second. This is the single
        /// number that decides whether movement reads as steering or as snapping.
        /// Roughly a half-turn per second.
        static let turnRate: Double = 4.5

        /// How far a change of mind can swing the heading, in radians (about 60°).
        /// Large enough to be a real change, small enough not to look like a glitch.
        static let wanderTurn: Double = 1.1

        /// How far ahead to look for obstacles, in tiles. Several distances, so a
        /// bot starts easing away early rather than turning at the last moment.
        static let probeDistances: [Double] = [1.0, 2.0, 3.2]

        /// How much of the figure's own half-width the probe reaches out to on each
        /// side of the direction it is checking.
        ///
        /// Nine tenths rather than all of it. Probing the exact silhouette makes a
        /// bot refuse gaps it would fit through by a hair and stand outside its own
        /// doorway; a shade under leaves it willing to try a tight one, and the
        /// wedge check will get it out again if the try was wrong.
        static let probeWidthShare: Double = 0.9

        /// How far ahead the width is checked for, in tiles.
        ///
        /// Only the near probe. Beyond about a tile and a half the question stops
        /// being "do I fit" and becomes "which way should I go", and demanding a
        /// whole body's clearance three tiles out has a bot rejecting directions
        /// that would have been perfectly clear by the time it arrived - which is a
        /// bot turning on the spot in its own base, the very thing this is here to
        /// stop. A wedge happens where the bot already is.
        static let probeWidthRange: Double = 1.5

        /// How long a stretch of going nowhere counts as being stuck, and how far a
        /// bot has to cover in it to prove otherwise.
        ///
        /// Three quarters of a second and a third of a tile. Both deliberately
        /// generous: a bot pressed against a wall at a shallow angle really does
        /// crawl, and calling that stuck would have bots abandoning perfectly good
        /// errands every time they brushed past something. A genuinely wedged one
        /// covers no ground at all, so there is a wide gap between the two and the
        /// threshold can sit in the middle of it.
        static let stuckWindow: Double = 0.75
        static let stuckDistance: Double = 0.33

        /// How long it backs out for once it has decided it is stuck.
        ///
        /// A second. The turn alone eats half of it - four fifths of a half-turn at
        /// the turn rate above - so anything much shorter and the bot is still
        /// swinging round when it goes back to walking at whatever wedged it.
        static let shoveDuration: Double = 1.0

        /// Angles to try when the way ahead is blocked, in radians, smallest first,
        /// so a bot takes the gentlest turn that works.
        static let avoidanceAngles: [Double] = [0.45, 0.9, 1.5, 2.1, 2.7, 3.14]

        /// How close to the map edge a bot has to get before it starts curving
        /// back inward, in tiles.
        static let edgeMargin: Double = 8

        /// How hard it curves inward when right up against the edge. 0 ignores the
        /// edge entirely, 1 turns straight for the middle. Anything near 1 looks
        /// like a bot fleeing the wall, so keep it gentle.
        static let edgeBias: Double = 0.65

        /// How far a bot will notice and go after an enemy, in tiles. Shorter than
        /// the blaster's range, so a fight starts with a bot closing in rather than
        /// sniping from off screen.
        /// The furthest a bot will ever start a fight from - before the screen has
        /// its say. See AIBrain.fightRanges: the real limit is usually what the
        /// camera can show, and this is only the ceiling on top of that.
        static let engageRange: Double = 14   // 12 -> 14 (Nov 2026), more pvp

        /// How much of the visible half-height a bot may fight across.
        ///
        /// Under one, so a bot is on screen BEFORE it starts shooting rather than
        /// exactly at the edge. This is the number that fixes being shot by things
        /// you cannot see: the ranges below used to be three independent constants
        /// with no relationship to the camera at all, and on a phone in landscape
        /// the camera shows under five tiles up or down while bots were engaging at
        /// twelve. Two and a half screens away, firing.
        static let visibleMargin: Double = 0.92

        /// How long a bot will keep at a fight it is getting nothing out of.
        ///
        /// Counted only while it has NO shot - so a real firefight never trips it,
        /// however long it runs. What it catches is the bot orbiting a base trying
        /// to reach somebody stood behind their own wall, which it can neither
        /// shoot through nor walk through, forever.
        static let fightPatience: Double = 4.0

        /// And it leaves that fight alone for this long afterwards, so it does not
        /// simply re-acquire the same unreachable target on the next tick. Being
        /// actually shot cancels it - giving up on somebody you cannot reach is
        /// sensible, ignoring somebody hitting you is not.
        static let fightCooldown: Double = 6.0

        // MARK: - Shopping

        /// Bots leave these tiers to the crates while waiting is still a plan.
        ///
        /// Set at exactly where the loot table stops. Buying a Common for six
        /// tokens is six tokens not spent on a Legendary, and a bot would have
        /// found that Common in a crate within the minute anyway - so below this
        /// line spending is worse than saving. Above it there is no other way up.
        ///
        /// Epic now rather than Rare, and it is the same line in the new ladder's
        /// terms: the late crate band tops out at Legendary, so Legendary is the
        /// first rung worth a token.
        ///
        /// WHAT THIS COULD NOT SAY, and what made it a bug rather than a policy:
        /// the shop offers exactly the rung ABOVE what you are wearing, so the tier
        /// tested against this line is never the one the bot HAS - it is the one it
        /// wants next. A bot wearing nothing is offered Common and asked whether
        /// Common clears Epic. It does not. Wearing Common it is offered Epic and
        /// asked whether Epic clears Epic. It does not either. The same holds one
        /// rung at a time all the way up, so the bar did not read "save for a
        /// Legendary", it read "buy nothing, ever, until a crate has already
        /// carried you past Epic on its own".
        ///
        /// Seven bots therefore spent every match banking tokens they could not
        /// spend, and finished in whatever gear the crates happened to hand them.
        /// That is most of what "the other players are not competitive" was.
        ///
        /// The line itself is kept, because the reasoning behind it is sound. What
        /// it was missing is an expiry - see buysAnythingAfter.
        static let buysHelmetsAbove: HelmetTier = .epic
        static let buysBlastersAbove: BlasterTier = .three

        /// When waiting for a crate stops being a plan.
        ///
        /// Past this, a bot buys the rung in front of it whatever it is. The whole
        /// argument for saving was "a crate will hand you one of those within the
        /// minute", and there are only so many minutes: a bot a third of the way
        /// into a match still wearing nothing is not being patient, it is being
        /// farmed.
        ///
        /// A third rather than halfway, because gear compounds - the tokens buy
        /// fights and the fights buy tokens - and a ladder started at a hundred
        /// seconds has the rest of the match to pay itself back. Started at a
        /// hundred and fifty it mostly does not.
        ///
        /// 0.15 now (Oct 2026, "the player wins every game"): bots were still in
        /// starter kit for the first minute and a half of a match, which is where
        /// the player's lead was being built. Gear compounds, so starting the ladder
        /// earlier is most of what makes a bot a fight in the first half.
        /// 0.15 -> 0.05 (Nov 2026): bots buy gear from the shop from almost the
        /// start, part of letting them keep pace with the player.
        /// 0.05 -> 0.4 (Nov 2026): gear came too fast; with Match.duration 240
        /// that is about 95 seconds in.
        /// 0.4 -> 0.55 (Nov 2026): bots hold off on cheap gear rungs longer,
        /// so their kit climbs more slowly.
        static let buysAnythingAfter: Double = 0.55

        /// How little healing a bot has to be carrying before it buys some.
        ///
        /// Bots could not buy a bandage at all: upgradeToBuy reads the gear tab and
        /// nothing anywhere read the other one. So a bot that ran dry had exactly
        /// one answer - walk to a crate and hope - while carrying forty tokens past
        /// a shop selling bandages at six.
        ///
        /// Deliberately the same number the raiding gates use rather than a new
        /// one, so the two cannot drift apart: emergencyHealingStock is the line
        /// below which a bot stops raiding and goes looking for supplies, and this
        /// is that same bot buying them instead of walking.
        static let buysHealingBelow = emergencyHealingStock

        /// Seconds before a bot with no bombs left is handed one.
        ///
        /// A deliberate cheat, and bots only. Bombs come from crates at one in
        /// seven, which is fine on average and useless in particular: a bot that
        /// draws badly for two minutes simply cannot raid, and raiding is most of
        /// what makes the bases worth anything. This is a floor under that, not a
        /// supply - it only ever tops an EMPTY pocket up to one.
        ///
        /// Sixty rather than the forty I first wrote. A bot opening crates draws
        /// about four bombs across a match; at forty seconds this could hand it
        /// twelve, which would have made the cheat the main source and the crates
        /// decoration. At sixty its ceiling is eight and its realistic contribution
        /// is a good deal less, because it only ever fires on an empty pocket.
        /// Down from 60. Raiding is the best thing in this game and the thing
        /// least likely to happen, and the reason is banal: a bot with no bomb
        /// cannot raid, and bots spend bombs on walls faster than crates hand them
        /// out. This is the supply line for the whole activity, so it is the dial
        /// that moves it - about a third more bombs across a match, which is about
        /// a third more raids.
        ///
        /// Down again, from 42, and not simply because raiding should be commoner.
        /// Taking a chest now costs two seconds stood still on it and starts over
        /// if anybody lands a shot, so an attempt converts far less often than it
        /// used to. More attempts is the counterweight to that rather than a buff
        /// on top of it: about the same number of chests changing hands, arrived at
        /// by trying more often and succeeding less.
        ///
        /// Down again to 26, with the raid urge below. Bases now have turrets that
        /// hit back, so fewer raids land; the supply line has to keep up.
        ///
        /// 20 now, with the raid urge below: bots raiding more is how they score
        /// more, and an urge with no bomb behind it buys nothing.
        /// 3-minute matches (Oct 2026): 20 -> 12.
        /// 2-minute matches (Oct 2026): 12 -> 8.
        /// 8 -> 5 (Nov 2026, flags) -> 20 (Nov 2026): Heath, bots "dont just
        /// instantly get bombs, the player takes a while to even start getting
        /// these". Starts at bombSupplyFrom.
        /// 20 -> 15 (Nov 2026): raids landing more often moves a match on.
        static let bombSupplyInterval: Double = 15

        /// Seconds into a match before the bots' free bomb starts (Nov 2026).
        /// 40 -> 90 (Nov 2026): bots were raiding before the player had a bomb.
        /// 90 -> 60 (Nov 2026): games had slowed down.
        /// 60 -> 45 (Nov 2026), the same.
        static let bombSupplyFrom: Double = 45

        /// How many bombs the free top-up fills a bot to (Nov 2026): one, and
        /// two once the match is bombSupplyCapLateFrom along, because an
        /// upgraded wall takes two bombs (Upgrades.wallHealth) and a raid
        /// that stalls for a bomb mid-breach is no raid.
        static let bombSupplyCap = 1
        static let bombSupplyCapLate = 2
        /// 0.4 -> 0.3 -> 0.15 (Nov 2026): bots upgrade from Upgrades.botsFrom,
        /// so a bot needs its second bomb from about then too.
        static let bombSupplyCapLateFrom: Double = 0.15

        /// Bots leave the PLAYER's base alone until the player has had a fair
        /// chance to raid someone themselves (Nov 2026). Heath: "the player is
        /// getting raided too early before they would even have the chance to
        /// raid another player". Open once the player has carried a bomb for
        /// playerRaidHeadStart seconds, or at playerRaidBy whatever happens.
        /// 20 / 150 -> 15 / 110 -> 10 / 90 (Nov 2026): games had slowed down.
        /// 90 -> 60 (Dec 2026, shorter matches).
        /// 10 / 60 -> 25 / 110 (Dec 2026): Heath, "it feels like enemies just
        /// infiltrate bases before the player even gets the opportunity to
        /// even get a bomb. It needs to be balanced a bit." Bots' free bombs
        /// start at 45 seconds; a player finds theirs in crates, and a minute
        /// was often before the first one. Until then the player's flag cannot
        /// be taken by a bot either - see FlagSystem.
        /// 25 / 110 -> 15 / 80 (Dec 2026): Heath, "now the player isnt being
        /// raided at all. im happy with getting raided, it should just be a tad
        /// easier to defend". Raids come back sooner; how MANY come at once is
        /// what was cut - see playerBaseRaiders.
        static let playerRaidHeadStart: Double = 10
        static let playerRaidBy: Double = 55   // 80 -> 55 (Dec 2026)

        /// At most this many bots raiding the PLAYER's base at once, by any
        /// route - a raid of their own, a third party, a raid party on the
        /// leader, the endgame's flag raids (Dec 2026). Heath: "theres a lot of
        /// 3rd partying etc. it just needs to be more balanced, im still happy
        /// with it being hard". Two, and three in the final battle. A raid
        /// already under way is never called off by this.
        static let playerBaseRaiders = 2
        static let finalPlayerBaseRaiders = 3
        /// A third party joins a raid on the player's base only if nobody else
        /// is raiding it yet - so a raid on you is one raid, not a pile-on.
        static let playerThirdPartyRaiders = 1

        /// Where a fight sits inside whatever range is available, as fractions of
        /// it. Fractions rather than tile counts so they can never again drift out
        /// of step with what is on screen.
        static let preferredFraction: Double = 0.72
        static let minimumFraction: Double = 0.48
        static let disengageFraction: Double = 1.35

        /// Inside this share of the engage range, a bot fights whoever is there and
        /// does not think about it. Arm's length: somebody this close is a problem
        /// whatever else was on your list.
        static let pressingFraction: Double = 0.45

        /// How much better equipped a bot has to be before it stops bothering with
        /// somebody, in tiers.
        ///
        /// Punching down pays almost nothing now that a kill is priced by what the
        /// victim was carrying - a Cosmic killing a fresh spawn earns 50 and 8
        /// tokens, where the same minute spent on a chest earns far more. So the
        /// bounty already says this is a poor use of a strong bot's time; this is
        /// the AI agreeing with it.
        static let punchDownSlack = 4

        /// How much gear makes somebody worth crossing open ground for, at the
        /// near edge of the band - and how much MORE is wanted at the far edge.
        ///
        /// The requirement grows with the distance, which is the part that matters.
        /// A flat threshold barely changed anything: by the middle of a match almost
        /// everybody is carrying enough to clear it, so seven bots still converged
        /// from the edge of vision. Sliding it from 3 up to 9 across the band means
        /// somebody a step away is worth fighting and the same person at maximum
        /// range is not - which is the actual complaint.
        ///
        /// Measured over 150,000 encounters with gear that climbs across a match:
        /// engagements fall from 100% to 79% overall, 62% early on when nobody has
        /// anything worth taking, and 95% late when everyone does. Late being high
        /// is correct - by then a fight IS the game.
        /// Lowered from 3 and 6 to 2 and 5, which is a smaller step than it looks.
        ///
        /// Modelled across 150,000 encounters, those two numbers move the share of
        /// sightings that become fights from 45% to 60%, and the sharper aim below
        /// takes the share of shots that land from 45% to 54%. Multiplied, the
        /// pressure a player is under goes from 0.20 to 0.33 - two thirds more -
        /// which is a large enough change in one pass that going further on either
        /// dial at the same time would have been guessing. 2 and 4 was the first
        /// draft and put it at 0.35; the difference is not worth the risk of
        /// overshooting into unfair, and the dial is right here if it is not enough.
        ///
        /// A bot still walks away from a naked spawn across the map. It just comes
        /// for anybody carrying anything.
        /// Nov 2026, one life: Heath, "players are too soft... i dont mind them
        /// going ham at each other... difficult and action packed from the
        /// moment we play".
        /// 2 -> 0: a bot comes for anybody it can see, starter kit or not.
        static let worthChasingGear = 0
        /// 5 -> 2 (Nov 2026, one life), with worthChasingGear.
        static let worthChasingAtRange = 2




        /// How often a bot looks around for enemies, in seconds. Threats cannot
        /// wait for the ordinary decision timer - up to three seconds to notice
        /// someone shooting at you is most of why fights never started - but line
        /// of sight is far too expensive to run every tick.
        static let threatScanInterval: Double = 0.1

        /// How far to the side a bot's shot may stray, in TILES, at whatever range
        /// it happens to be firing from.
        ///
        /// A distance, not an angle, and the difference matters the moment fights
        /// move closer. As an angle - which this was, at 0.12 radians - the miss
        /// shrinks with the range: the same wobble that threw a shot a whole tile
        /// wide at eight tiles throws it half that at four. Bringing fights into
        /// view would have quietly doubled every bot's accuracy, which is the exact
        /// opposite of what shortening them was for.
        ///
        /// Set at 1.0 because the player is 0.9 tiles across, so a bot's aim is
        /// uncertain by about one body width wherever it is standing - which is
        /// what 0.12 radians used to work out at, at the range fights used to
        /// happen at.
        /// The arithmetic is worth stating because this is the single number that
        /// decides how hard the game is. The noise is uniform across the spread and
        /// the target is 0.9 tiles wide, so an aim-limited hit rate is 0.45 /
        /// spread: 54% at 0.83, 45% at 1.0, 35% at 1.3.
        ///
        /// 1.3, up from 0.83. It went DOWN to 0.83 when the complaint was that the
        /// game was too easy, and that was the right move against the game as it
        /// was then - but a bot at 54% is a bot that wins nearly every exchange it
        /// starts, and everything since has quietly made losing one cost more:
        /// death takes all your gear now, not two rungs of it.
        ///
        /// Fixed the other way round, this is also the number to be most careful
        /// with. Doubling a bot's accuracy does not make a game harder, it makes it
        /// unfair - the player still has to be able to cross open ground - and the
        /// same is true in reverse, so this is a third off rather than a half.
        ///
        /// 1.05 now (Oct 2026): the player was winning every match with little
        /// competition. That puts an aim-limited hit rate at about 43%, up from 35% -
        /// sharper, still short of the 54% that made every exchange a loss.
        ///
        /// 0.92 (Oct 2026, later): still too easy, the player rarely died. About
        /// 49% now - a bot wins a fair exchange about half the time.
        /// 0.88 (Nov 2026, with lives): a touch sharper so you die a little more
        /// often, about 51%. 0.83 (about 54%) felt unfair before.
        /// 0.85 (Nov 2026, one life): Heath wants it intense and difficult and
        /// asked for bots that fight harder. About 53%, before the late ramp.
        static let aimSpread: Double = 0.85

        /// Chance, at each change of mind, that a bot reverses the way it is
        /// circling. Never reversing reads as a machine on rails; reversing every
        /// tick reads as a machine having a fit.
        static let strafeFlipChance: Double = 0.35

        /// How long a bot takes to react to an enemy it has just noticed.
        /// Quicker off the mark, by about a fifth. Enough that walking round a
        /// corner into somebody is no longer a free first shot, not so quick that
        /// they stop feeling like people.
        ///
        /// 0.15...0.3 now, about a quarter quicker again, with the aim above.
        /// 0.12...0.24 (Oct 2026, later), a fifth quicker again with the aim.
        /// 0.11...0.22 (Nov 2026, with lives), a little quicker again.
        /// 0.10...0.20 (Nov 2026, one life), with the aim above.
        static let reactionDelay: ClosedRange<Double> = 0.10...0.20

        /// The opening seconds in which bots hit EACH OTHER softer (Nov 2026).
        /// With one life, bots were knocking each other out in the first few
        /// seconds, before anyone had looted. They still fight and can still
        /// knock each other out, just less often: a bot's shot at another bot
        /// lands at botTruceDamage of its strength at the start, climbing to full
        /// by botTruce seconds. The player is not part of it either way. Heath:
        /// "they can still shoot and sometimes kill, but make it less likely".
        static let botTruce: Double = 15
        /// 1 = off. Was 0.4 (Nov 2026); Heath then: "i dont mind them going ham
        /// at each other". Back to 0.4 later the same day, climbing to
        /// botVsBotDamage, when the field was emptying too early.
        /// 0.4 -> 0.55 (Dec 2026), with botVsBotDamage, for shorter matches.
        static let botTruceDamage: Double = 0.55

        /// And for the rest of the match, bot on bot lands at this share (Nov
        /// 2026, one life). Bots were wiping each other out and leaving a 1v1
        /// for the last minute; this keeps the field full. The ramp above climbs
        /// to this, not to one. The player is never part of it: full damage
        /// both ways. Heath: "more players alive longer".
        /// 1 = off (was 0.6), see botTruceDamage. Then 0.55 (Nov 2026): Heath,
        /// "players are still not lasting long enough. the end of the game
        /// should feel like a pvp frenzy, not just 1-2 players left". Bots
        /// still fight each other all match, at full aggression; each fight
        /// just takes nearly twice as long to finish, so more of them are
        /// still standing for the end. The player is never part of it.
        /// 0.55 -> 0.8 (Dec 2026): matches were running past ten minutes, and
        /// bots taking twice as long to finish each other off was a large part
        /// of it - Heath wanted them "almost halved".
        /// 0.8 -> 0.9 (Dec 2026): "games should be slightly faster".
        static let botVsBotDamage: Double = 0.9
        /// Bots are handed a power-up now and then (Dec 2026: "Maybe enemies
        /// need more power ups") - one at a time, every perkSupplyInterval.
        static let perkSupplyInterval: ClosedRange<Double> = 35...55
        /// Bot on bot, while the one hit has no base yet (Dec 2026) - see
        /// World.botDamageShare.
        static let noBaseBotDamage: Double = 0.35

        /// Bots sharpen up towards the end (Nov 2026). From lateFrom of the way
        /// through the match to the whistle, their aim spread tightens by up to
        /// lateAimTighten and their reactions quicken by up to lateReactionQuicken.
        /// Heath: "increase the difficulty slightly towards the end". Small on
        /// purpose: about 51% hit rate at the start, about 54% by the end.
        static let lateFrom: Double = 0.6
        static let lateAimTighten: Double = 0.07
        static let lateReactionQuicken: Double = 0.15

        // MARK: The endgame (Nov 2026)
        //
        // Heath: "Enemies towards the end of the game should be smarter about
        // winning the game... targeting players that still have their flag
        // end game, going harder at PvP when a player doesn't have their flag
        // anymore... they should be coming at you, the player shouldnt have to
        // work too hard to find the remaining players... Should need to protect
        // the base at the end if you still have your flag". See
        // World.endgame and AIBrain.endgamePush.

        /// With this many people left in, the endgame is in full swing (with
        /// eight at the start: 6 left is halfway there, 5 is three quarters).
        static let endgameAt = 4
        /// The endgame push starts once World.endgame reaches this.
        /// 0.55 -> 0.4 (Dec 2026, shorter matches): with eight starting, the
        /// push is on once two are out (was three), or as the late stretch
        /// begins to bite.
        static let endgameFrom: Double = 0.4
        /// Health share a bot needs to join the push. Lower than fightFitAt and
        /// with no heals asked: at the end it is win or go home.
        /// 0.45 -> 0.3 (Dec 2026): Heath, bots "shouldnt be hiding in their
        /// base" at the end. Matches endgameMendBelow, so there is no band of
        /// health in which a bot neither pushes nor mends and just loiters.
        static let endgameFightFitAt: Double = 0.3
        /// In the endgame a bot breaks off a fight only below this share.
        static let endgameRetreatAt: Double = 0.28
        /// How many bots at once go after one person in the endgame.
        static let endgameGang = 3
        /// How much nearer a target FEELS in the endgame: the player (so the
        /// bots come to you rather than you hunting for them), and anybody whose
        /// flag is gone (one more kill puts them out).
        static let endgamePlayerPull: Double = 0.7
        static let endgameFlaglessPull: Double = 0.6

        /// The final battle (Nov 2026): this many left in, or fewer, you
        /// included. Heath: "At the end of the game it also shouldn't be so
        /// difficult to find the players, it should feel like a final battle,
        /// where they are hunting you as well." Every bot left goes after
        /// somebody, the player pulls harder still, no cap on how many come at
        /// once, no wandering off after loot - and the player's screen shows
        /// where everybody is (GameScene.updateEnemyCompass).
        static let finalBattleAt = 4
        /// The enemy markers on the edge of the player's screen come later
        /// than the final battle itself (Dec 2026): only once this many are
        /// left in, you included - you and the last two. Heath: "make the
        /// enemy UAV indicators appear later, like last couple of players left
        /// type of thing, they are appearing way too early". With six players
        /// the final battle starts at four left, which was half the match.
        static let enemyMarkersAt = 3
        static let finalPlayerPull: Double = 0.45
        static let finalGang = 4
        /// And a base whose flag still stands is worth this many tiles of walk
        /// to raid - more again for the player's.
        static let endgameFlagRaidReach: Double = 60
        /// 10 -> 25 (Dec 2026): Heath, "the enemies really needs to be
        /// targetting raids of players with flags left, especially at the end
        /// of the game, regardless of whether the player is camped in the base".
        static let endgamePlayerBaseBonus: Double = 25

        // MARK: Endgame sieges (Dec 2026)
        //
        // Flag raids come before anything voluntary in the endgame - see
        // AIBrain.endgameFlagRaid - and a bot short of bombs no longer goes off
        // hunting the person behind the wall instead: it goes to the wall and
        // waits for the next one, which comes quickly now.

        /// The free bomb top-up in the endgame: this often, and up to this many.
        /// Two opens any upgraded wall; three lets one bomb go in a fight
        /// without ending the siege.
        static let endgameBombSupplyInterval: Double = 6
        static let endgameBombSupplyCap = 3
        /// The endgame top-up is slowed by the difficulty's bombSupplyScale no
        /// more than this (Dec 2026). Easy's 5x made it thirty seconds a bomb,
        /// so a bot waiting at a wall for its next one just stood there - Heath:
        /// "enemies are hovering around my base without bombs and just staying
        /// there". Nine seconds on Easy and Medium now; Hard and Hardcore as
        /// they were.
        static let endgameBombScaleCap: Double = 1.5
        /// A bot short of bombs for a wall waits at it - or sets off for it, or
        /// for somebody shut in behind it - only if enough will have come in
        /// within this many seconds of getting there (Dec 2026). Otherwise it
        /// moves on: another base, another person, a crate. See
        /// AIBrain.secondsToBreach.
        /// 10 -> 5 (Dec 2026): a bot waiting at a wall reads as hovering, and
        /// it holds one of the places on the player's base while it waits.
        static let siegePatience: Double = 5
        /// How many bombs a bot keeps back from fights in the endgame while any
        /// flag it could raid still stands - enough to open an upgraded wall.
        static let endgameBombReserve = 2
        /// Going home to mend in the endgame: only this low, and only back up
        /// to this. On the old numbers a bot on its last life went home below
        /// 70% and stayed until 90%, so late in a match half the bots were
        /// sitting in their bases.
        static let endgameMendBelow: Double = 0.3
        static let endgameMendUntil: Double = 0.6

        // MARK: Moving without circling or wedging (Nov 2026)
        //
        // Heath: "enemies are circling often and getting stuck in objects and
        // wont snap out of it".

        /// Seconds between switching strafe direction in a fight (and when
        /// pacing at a flag or at home), so a bot dodges side to side rather
        /// than orbiting its target in one long circle.
        static let strafeFlipEvery: ClosedRange<Double> = 0.5...1.2

        // Shooting at somebody you cannot see (Nov 2026). Heath: "enemies
        // should be a bit smarter at identifying there is an invisible
        // player. they should see the sparkles and have a bit of an idea to
        // try and shoot the player. When in foam, the same should apply, they
        // should try shoot through the foam, knowing the player is in there
        // somewhere. they might not shoot in the right spot, maybe they will.
        // A hit marker will indicate to the enemy they are shooting in roughly
        // the right spot." See AIBrain.updateSuspicion.

        /// How far away a bot can notice somebody unseen, in tiles.
        static let suspectRange: Double = 9
        /// Chance per second of noticing them, right beside them - half that
        /// at suspectRange. Foam is easier: you watched them go in.
        static let invisibleNoticeRate: Double = 0.6
        static let foamNoticeRate: Double = 1.4
        /// How long a suspicion lasts without anything new to go on.
        static let suspectMemory: Double = 2.5
        /// How far off a fresh guess can be, in tiles - and the least it ever
        /// gets to, however many hits land.
        static let suspectErrorInvisible: Double = 1.8
        static let suspectErrorFoam: Double = 1.3
        static let suspectErrorFloor: Double = 0.35
        /// Each landed hit halves the error - the bot's hit marker.
        static let suspectHitTightens: Double = 0.5
        /// Seconds between fresh guesses.
        static let suspectRetarget: Double = 0.55
        /// How far it leans in or out while strafing, to hold the middle of its
        /// fighting range instead of drifting round at whatever gap it had.
        static let strafeRangeLean: Double = 0.45
        /// Circling an obstacle: over orbitWindow seconds a bot that has walked
        /// at least orbitPath tiles but ended up within orbitNet of where it
        /// began is going round in circles, and is treated like a stuck one.
        static let orbitWindow: Double = 3.0
        static let orbitPath: Double = 4.0
        static let orbitNet: Double = 1.1
        /// After this many stuck windows in a row the bot is wedged, and is
        /// lifted out to the nearest free spot within snapReach tiles.
        static let snapAfterStrikes = 2
        static let snapReach: [Double] = [0.5, 0.8, 1.1, 1.5]

        /// Below this share of its health, a bot breaks off and runs for home -
        /// but only while an enemy is actually near. Once it is safe it gets back
        /// to work rather than cowering in its base for the rest of the match.
        ///
        /// Briefly 0.25 (Oct 2026), then back to 0.35: bots seeing every fight
        /// through read as reckless rather than hard. They are tougher now by
        /// being choosier - see mendBelow, fightFitAt and outgearedBy - not by
        /// refusing to run.
        /// Nov 2026, one life: Heath, "players are too soft... i dont mind them
        /// going ham at each other... difficult and action packed from the
        /// moment we play".
        /// 0.35 -> 0.25: bots stay in a fight much longer.
        static let retreatHealthFraction: Double = 0.25

        // Picking fights, and going home to mend (Oct 2026). A bot used to walk
        // back out into the open on a sliver of health with nothing in its bag.
        // Now it goes home, lets its base heal it, and only goes looking for a
        // fight again when it is whole and carrying heals - and it leaves people
        // with much better gear alone unless they come to it.

        /// Below this share of health, with not enough healing in the bag to get
        /// back to mendUntil, a bot stops what it is doing and goes home to mend.
        /// 0.55 -> 0.4 (Nov 2026, one life): less time at home.
        static let mendBelow: Double = 0.4
        /// ...and stays there, letting its base heal it, until it is back to this.
        static let mendUntil: Double = 0.9

        /// A bot only STARTS a fight - one nobody forced on it - at this share of
        /// health or more, and carrying emergencyHealingStock. Shot at, or with
        /// somebody in its base, it fights whatever shape it is in.
        /// Nov 2026, one life: Heath, "players are too soft... i dont mind them
        /// going ham at each other... difficult and action packed from the
        /// moment we play".
        /// 0.7 -> 0.5, and no heals needed to start one (AIBrain.fitToPickFight).
        static let fightFitAt: Double = 0.5

        /// How much better somebody's gear has to be (Actor.gearWorth, helmet tier
        /// plus blaster tier) before a bot will not pick a fight with them. Three
        /// is two rungs of helmet and one of blaster, or thereabouts: a fight it
        /// would expect to lose.
        /// 3 -> 4 (Nov 2026, one life): bots take on better-kitted people.
        static let outgearedBy = 4
        /// And when one of them does start on it anyway, it breaks off at this
        /// share of health rather than retreatHealthFraction.
        static let outgearedRetreat: Double = 0.6

        /// How far from the middle of its base a mending bot paces, in tiles.
        static let mendPaceRadius: Double = 1.5

        // Patching up. These read as one set of habits: finish the fight, catch
        // your breath, top up, and never spend a medkit on a scratch - unless you
        // are about to die, when none of that matters.

        /// Below this, a bot patches up immediately, mid-fight, under fire,
        /// whatever is to hand. Dying with a full inventory is the worst outcome
        /// there is.
        static let criticalHealthFraction: Double = 0.35

        /// When calm, a bot tops up once it has lost this much. Above it, the heal
        /// would mostly be thrown away.
        static let topUpHealthFraction: Double = 0.85

        /// How much of a break-off is "get away from them" versus "get home". Close
        /// up, distance is all that matters; with daylight between you, home does.
        static let breakOffDistance: Double = 8

        /// Having been shot this recently counts as still being in the fight.
        static let combatRecency: Double = 3.0

        /// How close a visible enemy has to be for a bot to power up BEFORE the
        /// fight rather than once it is already in it. Inside this the shooting is
        /// about to start, and a perk drunk now is a perk working in the first
        /// exchange, which is the one that decides most fights.
        static let perkEnemyRange: Double = 9

        /// Below this share of health a bot drinks regeneration whenever it has
        /// one, fighting or not.
        static let perkRegenBelow: Double = 0.65

        /// Seconds a bot will carry a power-up without a good moment before using
        /// it anyway.
        ///
        /// 15 now, from 25: a power-up sat in a bot's pocket is one you never
        /// have to face.
        /// 3-minute matches (Oct 2026): 15 -> 10.
        /// 2-minute matches (Oct 2026): 10 -> 7.
        static let perkPatience: Double = 7

        /// How much likelier a power-up is in a crate a BOT opens.
        ///
        /// A deliberate thumb on the scale, like the bomb top-up in
        /// AISystem.resupply, and for the same reason: power-ups make fights
        /// harder and more fun, and the player should meet them in bots' hands
        /// more often than they find them in crates. Two and a half times takes a
        /// bot's crate from about one in eleven being a power-up to about one in
        /// five early, and one in seven to one in three late. The player's crates
        /// are untouched.
        /// 2.5 -> 1.8 (Nov 2026): the crates' own power-up rows went up by
        /// about 1.6x, so this came down to keep bots only a little ahead of
        /// where they were.
        static let cratePerkBoost: Double = 1.8

        /// Gear from crates a bot opens (Nov 2026): helmets and blasters this
        /// many times as likely, and crateRungUpChance of being a rung better.
        /// Heath: "player upgrades a bit less quickly and enemies upgrade
        /// faster". Not on Easy. See Loot.playerGearShare for your side.
        /// 1.5 and 0.25 at first; 2 and 0.4 (Nov 2026) - Heath: "it would be
        /// nice to see some slightly stronger players too, i feel like the
        /// player always upgrades before the others".
        /// 1.25 -> 1.0 and 0.1 -> 0.04 (Nov 2026): Heath, "enemies
        /// shouldnt be getting tier 2 loot as fast as they are".
        static let crateGearBoost: Double = 1.0
        static let crateRungUpChance: Double = 0.02   // 0.04 -> 0.02 (Dec 2026: bots were out-gearing you)

        /// How far a bot will go for a rare crate (Nov 2026). Inside this many
        /// tiles it drops what it is doing and goes - just under defending its
        /// base and an open supply drop. Heath: "Enemies should really target
        /// these rare lootboxes where possible". Several bots wanting the same
        /// crate is the point: it is where the fights should be.
        static let rareCrateRange: Double = 40

        /// What a standing flag adds to a base's raid worth (Nov 2026, flags).
        /// More than anything in it: taking a flag is how you win.
        static let flagWorth: Double = 120

        /// Whether a bot needs emergencyHealingStock to set out on a raid.
        /// Off (Nov 2026, flags): raids are the game now.
        static let raidNeedsHeals = false

        /// A raid that has got through (wall open, flag still up) only bails
        /// out below this share of health (Nov 2026, flags). Otherwise the
        /// usual retreat line.
        static let raidBailAt: Double = 0.15

        /// How close an open enemy base with its flag up has to be for a bot
        /// to join in - take the flag itself and fight whoever is there (Nov
        /// 2026, flags). See AIBrain.thirdParty.
        /// 26 -> 12 (Nov 2026): "third party raids need to chill, it should
        /// only be if a player is in the area" - about the distance a bot
        /// would actually see or hear it.
        static let thirdPartyRange: Double = 12

        /// At most this many bots raiding one base at once (Nov 2026). A third
        /// party, or a new raid on an open base, is skipped once it has this
        /// many. The raid already under way carries on regardless.
        static let maxRaidersPerBase = 2
        /// One more in 3D (Dec 2026: "more effective at stealing flags").
        static var raidersPerBase: Int { Bodies.solid ? 3 : maxRaidersPerBase }

        /// Your base takes fewer at once (Dec 2026: "raid attempts are still
        /// feeling like getting pummeled attempt after attempt ... it shouldnt
        /// be as intense but still challenging").
        static let playerRaidersCap = 2
        static func raiders(on team: TeamID, in world: World) -> Int {
            world.isPersonsBase(team) ? min(raidersPerBase, world.difficulty.raidersOnPeople) : raidersPerBase
        }
        /// And a breather once you have shut it again after a raid: no new
        /// raid on it for this long. Raids already under way carry on.
        static let playerRaidRest: Double = 20   // 45 -> 20 (Dec 2026: "get raided a bit more")

        /// How near a defender has to be for a raiding bot to turn its gun on
        /// them while it carries on with the raid - taking the flag, bombing
        /// the wall, cracking the chest (Nov 2026). Heath: "enemies arent
        /// shooting the player when trying to capture flag, they should do
        /// both".
        static let raidShootRange: Double = 7

        /// How much nearer a cracked wall tile counts when a bot picks where
        /// to bomb (Nov 2026) - see Upgrades.wallHealth.
        static let crackedWallPull: Double = 6

        /// A bot in a fight throws a foam bomb to get away once below this
        /// share of its health (Nov 2026) - see AIBrain.foamToThrow.
        static let foamBelow: Double = 0.45

        /// Seconds between a bot's confetti poppers in a fight (Nov 2026) -
        /// see AIBrain.fightPopper. Shares the bomb's timer.
        static let popperInterval: Double = 2.5

        /// How much less a base is worth raiding per upgrade level (Nov 2026)
        /// - see AIBrain.raidGoal. Enough to pick a soft base over a hard one
        /// at the same distance, not enough to leave hard ones alone.
        static let raidLevelCost: Double = 8
        /// How much less a fully reinforced base is worth raiding (Dec 2026),
        /// in proportion to how much of its wall is reinforced. Raid pressure
        /// builds at raidPressurePerSecond (1.2), so a fully reinforced base
        /// waits about 25 s longer between raids.
        static let raidReinforcedCost: Double = 30

        /// And even once the shooting stops, a beat before patching up. Winding a
        /// bandage on the same frame the last bullet lands is a tell that nobody is
        /// home.
        static let settleDelay: Double = 1.5

        /// A bot will spend at most this many times the wound it is fixing. A
        /// medkit on a scratch technically works and is a terrible idea.
        static let maximumOverheal: Double = 2.0

        /// Unless it is at least this hurt, in which case topping up beats hoarding.
        static let overhealBelowFraction: Double = 0.5

        /// Seconds between treatments, so a hurt bot does not empty its whole
        /// inventory in a single tick.
        static let healInterval: Double = 1.2

        /// Each bot's thresholds are nudged by its own factor, so seven of them do
        /// not all reach for a bandage at the same instant.
        static let cautionRange: ClosedRange<Double> = 0.85...1.15

        /// How close to lined up a bot needs to be before lobbing a bomb, in
        /// radians. Generous - a bomb goes off on whatever it hits, so it does not
        /// need the precision a shot does.
        static let throwTolerance: Double = 0.45

        /// Raids throw closer and straighter than fights (Nov 2026, flags): a
        /// bomb at a wall is only thrown within raidThrowRange tiles and with
        /// the aim within raidThrowTolerance of the wall. At throwRange and
        /// throwTolerance a bomb could sail past the corner it was meant for.
        static let raidThrowRange: Double = 3.5
        static let raidThrowTolerance: Double = 0.22

        /// Bombs in a fight. A bot throws one at the person it is fighting, but
        /// never at the cost of a raid: it always keeps one back to open a wall
        /// with, and throws that last one only when it would get it back anyway.
        /// See AIBrain.fightBomb.
        ///
        /// How many it keeps back for raiding.
        static let fightBombReserve = 1

        /// Seconds between two bombs thrown in fights.
        static let fightBombInterval: Double = 5

        /// How far it throws at a person, as a share of the full throw. Less than
        /// all of it, because people move, and a bomb thrown at the very end of
        /// its range has the longest flight to be dodged in.
        static let fightBombReach: Double = 0.8

        /// The last bomb may go when a new one is due within this many seconds -
        /// see AISystem.resupply, which tops an empty pocket back up to one. The
        /// raid it was kept for waits a few seconds at most, and is usually still
        /// a walk away.
        static let fightBombRestockWithin: Double = 4

        /// Or when the bot is down to this share of its health. Everything in its
        /// bag is lost when it dies, the reserve bomb included, so throwing it now
        /// costs no raid that dying would not.
        static let fightBombDesperateBelow: Double = 0.3

        /// How a bot deals with gas, and the reason a stink bomb used to be worth
        /// nothing at all.
        ///
        /// The item was buffed twice on its damage and stayed useless both times,
        /// because damage was never the problem: NOBODY WAS EVER IN THE CLOUD.
        /// avoidGas ran above the goal list, every frame, for every bot, against
        /// every cloud on the map, with a 3.5 tile look-ahead in front of a 2.9
        /// tile cloud - so a bot began turning before it could possibly have
        /// touched one - and when it was somehow caught inside anyway it took a
        /// weight of 1.0, which threw the heading away and replaced it with the
        /// exactly optimal vector out. Perfect information, zero reaction time,
        /// perfect escape. A cloud landing squarely on a bot's feet was answered on
        /// the very next tick.
        ///
        /// So the numbers below are all about being late and imperfect, which is
        /// the same fix `reactionDelay` above makes for spotting a person - and for
        /// the same reason, written there: nobody reacts instantly, and a bot that
        /// does feels like a machine.

        /// How far ahead a bot looks, in tiles. Barely past its own feet now, so
        /// bots clip the edges of clouds instead of giving them a wide berth.
        static let gasLookAhead: Double = 1.6

        /// Seconds of standing in it before a bot starts getting out.
        ///
        /// This is the buff. Scaled by the bot's own caution, so the nervy ones
        /// notice sooner - and at 0.5 a cloud thrown onto somebody gets two doses
        /// into them before they have begun to move, which is the difference
        /// between an item that does something and an item that is a warning sign.
        static let gasReaction: Double = 0.5

        /// How hard it swerves: a nudge for one seen ahead, most of the heading for
        /// one it is standing in.
        ///
        /// Not 1.0 any more. A bot leaving a cloud now takes a slightly wrong line
        /// out and spends an extra fraction of a second in it, because the escape
        /// is blended with whatever it was doing rather than replacing it.
        static let gasSwerve: Double = 0.5
        static let gasFlee: Double = 0.85

        /// What is left of all that when the bot is running for its life.
        ///
        /// Gas used to outrank fleeing, which quietly removed the best thing a
        /// stink bomb can do: cut off the way out. A bot being shot at would
        /// calmly reroute around a cloud laid across its escape. At 0.3 it would
        /// rather choke than be shot, which is the correct answer and makes
        /// throwing one at a fleeing enemy worth doing.
        static let gasPanic: Double = 0.3

        /// How close a bot has to be to somebody's claim before raiding it even
        /// occurs to it, in tiles.
        ///
        /// This is the VANDALISM range - opening a wall for its own sake, with no
        /// particular prize behind it. Eighteen rather than fourteen: still short
        /// enough that it reads as blowing open what you walk past, long enough
        /// that walking past happens.
        static let raidRange: Double = 18

        /// How often a bot gets the itch to go and rob somebody.
        ///
        /// The counterpart to Build.urgeInterval, and pitched against it. Building
        /// comes round every six to ten seconds and takes a trip home; raiding
        /// comes round every thirty-five to sixty and takes a trip across the map.
        /// Over a five-minute match that is five or six raid attempts per bot, or
        /// forty-odd on a map of eight - where before it was whatever happened to
        /// fall through the gaps between building, stashing and looting, which
        /// measured close to none.
        ///
        /// Spent on the ATTEMPT rather than on success, so a bot that cannot reach
        /// anybody does not re-ask every tick for the rest of the match.
        ///
        /// Down to 26...45 alongside the bomb supply, and the pair is what moves
        /// this: an urge with no bomb behind it is a bot standing at a wall it
        /// cannot open, so shortening one without the other buys nothing. Together
        /// they take a bot's ceiling from about six attempts a match to about eight
        /// and a half. A ceiling rather than a count - most never find a target in
        /// range, and of those that do, a good many now end with somebody putting a
        /// shot into the raider two seconds from the chest.
        ///
        /// 20...36 now, and faster still while somebody is running away with the
        /// match - see leaderRush. The complaint was that the player was never
        /// raided at all, and a clock this slow meant most bots got four or five
        /// goes a match, most of which went on each other.
        ///
        /// 14...26 now. Raids are where points are, and a bot that raids twice as
        /// often scores like it - which is what keeps the scoreboard a contest
        /// rather than the player against seven bots on 400.
        /// 3-minute matches (Oct 2026): 14...26 -> 8...16.
        /// 2-minute matches (Oct 2026): 8...16 -> 5...11.
        /// 5...11 -> 4...8 (Nov 2026, one life): Heath wants bots to raid more.
        /// 4...8 -> 3...5 (Nov 2026, flags): faster matches.
        static let raidUrgeInterval: ClosedRange<Double> = 3...5

        /// How far a bot will travel for an enemy chest it could get at.
        ///
        /// Longer than raidRange, because this one is worth the walk: a chest with
        /// something in it is the only thing on the map that repays crossing it.
        /// 48 now, so more bases are in reach of more bots.
        static let robRange: Double = 48

        /// How long a bot keeps coming back to a base it has started on.
        ///
        /// Generous, because what it is paying for is already spent: by the time
        /// this is running the bot has crossed the map and usually put a bomb
        /// through a wall, and the whole complaint it answers is bots abandoning
        /// raids they had already done the expensive part of. Half a minute is
        /// long enough to survive a fight and still finish, short enough that a bot
        /// which genuinely cannot get in gives up rather than orbiting a base for
        /// the rest of the match.
        ///
        /// It does not tick down during a fight - see AIBrain.think - so a raid
        /// interrupted by a long scrap is not quietly timed out by it.
        /// 3-minute matches (Oct 2026): 30 -> 18.
        /// 2-minute matches (Oct 2026): 18 -> 12.
        /// 12 -> 25 (Nov 2026, flags): long enough to cross the map, blow the
        /// wall and still remember to go in for the flag.
        static let raidHold: Double = 25

        /// How far outside a base a bot will still consider itself mid-raid.
        ///
        /// Well past the walls, because being driven back is the normal way a raid
        /// is interrupted: a bot that only counted as raiding while standing inside
        /// would lose the thread exactly when it most needs to keep it.
        static let raidReturnRange: Double = 22

        // What a standing machine adds to a base's worth as a target; arcades are the main
        // reason to raid, since wrecking one pays points and cuts the owner's income.
        static let machineWorth = 40

        // Extra worth on a base a person owns, so bots raid the player for points even when
        // there is nothing in their chests.
        /// 20 -> 80 (Nov 2026): Heath, "the player should be getting
        /// targetted/raided a bit more, even if the player is in the base".
        static let playerBaseWorth: Double = 80

        /// And what a mini adds. Counted per machine rather than once for the base
        /// now that a base can hold several - see World.lootValue, where a room
        /// with three machines in it correctly prices above one with a single
        /// cabinet.
        static let miniMachineWorth = 24

        /// What a base gains as a target for every second nobody has touched it,
        /// and the most it can gain.
        ///
        /// The anti-turtle clock, and it exists because of a specific hole: a
        /// player's chests are not stocked for them - a player's chest is theirs to
        /// fill - so a player who never stores anything owns a base with nothing in
        /// it, and the raid test could not see a reason to go. Bots stock their own
        /// chests and restock them, so bots raided each other all match and the
        /// player was never once broken into.
        ///
        /// Making empty chests attractive would have been the wrong fix - there is
        /// genuinely nothing in them. What IS true is that a base nobody has
        /// touched for two minutes belongs to somebody who has been building,
        /// banking and earning unopposed, and that is worth a bomb whatever is in
        /// the chest. Half a point a second, capped at 60: after two quiet minutes
        /// a base is worth six items more than it was, which will pull a raider
        /// across most of a map.
        ///
        /// It applies to everybody. Bot bases get raided constantly and keep
        /// resetting theirs, so in practice the pressure accumulates on whoever is
        /// being left alone - which is the player, and which is the point.
        /// 3-minute matches (Oct 2026): 0.5 -> 0.8.
        /// 2-minute matches (Oct 2026): 0.8 -> 1.2.
        static let raidPressurePerSecond: Double = 1.2
        static let raidPressureCap: Double = 60
        static let raidDistanceCost: Double = 1.0

        /// What a base has to be worth before a bot will cross the map to open it
        /// rather than get on with the match. Above a single item, so a lone
        /// bandage behind a wall is not a reason to go anywhere.
        /// 10 now: the wall alone (breachWorth) clears it, so any sealed base is a
        /// raid worth having.
        static let raidWorthOpening = 10

        /// What one bomb through a standing wall is worth going for.
        ///
        /// On the same scale as everything else in raidWorth, where a unit is a
        /// tile of walking: forty means a sealed base is worth about ten seconds of
        /// travel on its own, before anything that happens to be inside it.
        ///
        /// Under a stocked bot base's 55, deliberately. A rich base should still
        /// beat a bare one - that is the whole reason a base is priced rather than
        /// just measured - but the bare one should not price at ZERO, which is what
        /// it did, and which is why the one base on the map whose chests nobody
        /// fills for it went a whole match without being visited.
        ///
        /// The real payoff is 45 to 75 score, three to five tiles at
        /// Score.wallDestroyed. Forty rather than sixty because a raider does not
        /// always get the bomb where it meant to.
        static let breachWorth: Double = 40

        // MARK: - Hunting

        /// How far clear of the field somebody has to be before bots come looking
        /// for them personally.
        ///
        /// On World.lead's scale, where 1 is a runaway. Lower than leaderChaseAt
        /// (0.35) would have every bot abandoning its match to chase a narrow lead;
        /// much higher and the pressure arrives too late to matter, because by then
        /// the leader has already won and is simply being told about it.
        ///
        /// This is the answer to "the player can roam all game without much
        /// threat". Nothing in the brain ever went and FOUND anybody: fights were
        /// acquired by line of sight inside twelve tiles and dropped again at
        /// sixteen, so a player who kept moving was never followed by anything. A
        /// good player therefore chose every fight they were in, which is most of
        /// what dominating a match consists of.
        ///
        /// 0.38 now, from 0.45: the hunting starts a little earlier in a runaway,
        /// while it is still a contest rather than a formality.
        ///
        /// 0.32 now, with leaderChaseAt: the ganging up starts sooner.
        /// 0.32 -> 0.25 (Nov 2026, one life): they come for the leader sooner.
        static let huntsLeaderAt: Double = 0.25

        /// Bots come looking for YOU (Dec 2026: "Games feel empty, no pvp,
        /// just roaming looking for players ... should feel decently chaotic
        /// the whole time"): a bot with its hunt urge ready goes after you if
        /// you are within playerHuntRange, unless playerHuntersCap others
        /// already are.
        static let playerHuntRange: Double = 26
        static let playerHuntersCap = 2

        /// How long between one bot's hunts.
        ///
        /// Deliberately long and deliberately staggered. Seven bots hunting at once
        /// is a mob; on twenty-five to fifty seconds apiece, one or two of the seven
        /// are out looking at any moment and the rest are playing the match. That is
        /// the difference between the leader being under pressure and the leader
        /// being griefed.
        /// 3-minute matches (Oct 2026): 25...50 -> 15...30.
        /// 2-minute matches (Oct 2026): 15...30 -> 10...20.
        /// 10...20 -> 5...10 (Nov 2026, one life): bots go looking for people
        /// twice as often.
        /// 5...10 -> 4...7 (Nov 2026, flags): faster matches.
        /// 4...7 -> 3...5 (Nov 2026): "it should feel a bit more pvp".
        static let huntUrgeInterval: ClosedRange<Double> = 3...5

        /// How long a bot will keep looking before giving up and going back to its
        /// own match.
        ///
        /// A hunt that has found nobody is a bot walking away from its base for
        /// nothing, and thirty seconds of that is a tenth of a match spent on an
        /// errand with no payoff. It gives up, takes a fresh urge, and gets on.
        /// 3-minute matches (Oct 2026): 30 -> 18.
        /// 2-minute matches (Oct 2026): 18 -> 12.
        static let huntPatience: Double = 16   // 12 -> 16 (Nov 2026), more pvp

        /// A bounty this size is worth a detour: a bot with its hunt urge ready
        /// goes after anybody carrying one within bountyHuntRange tiles, on any
        /// difficulty. A streak should make you a target.
        static let bountyHuntsAt = 50

        /// Hunting whoever is near (Nov 2026) - see AIBrain.nearbyWorthHunting.
        /// Within this many tiles, and only while fewer than nearbyHuntGang
        /// other bots are already after them, so the player is not swarmed.
        static let nearbyHuntRange: Double = 13
        static let nearbyHuntGang = 2
        static let bountyHuntRange: Double = 24

        /// How far off a bot can pick a hunt's trail up from.
        ///
        /// The mark only refreshes on a clear view inside this, so a hunt tracks
        /// where somebody WAS rather than where they are. Wider than the twelve a
        /// fight is acquired at, because noticing somebody across a clearing and
        /// being close enough to shoot at them are different things.
        static let huntSight: Double = 18   // 16 -> 18 (Nov 2026), more pvp

        /// How close counts as having reached the mark.
        ///
        /// Standing here with nobody in sight is what makes a trail go cold: the
        /// mark is dropped and the hunt falls back on the quarry's base. Small,
        /// because "where they were" is a spot and not an area.
        static let huntArrival: Double = 1.5



        /// This is the counterweight to a runaway leader. Get far enough ahead and
        /// seven opponents start preferring you, which is also what makes their kill
        /// bounty worth having.
        static let leaderPull: Double = 0.4

        /// How big a lead over the field counts as running away with it.
        ///
        /// The scale behind World.lead, which is what points the bots at whoever is
        /// running away with the match.
        ///
        /// Modelled against what a match actually pays. A bot that seals its base,
        /// lays a couple of dozen walls, opens a dozen crates and gets a kill or two
        /// finishes around 420; seven of them land in a 350 to 500 spread. A player
        /// doing the same finishes level with them. A player who has learned the
        /// raid loop - bomb the wall, crack the chest, wreck the machine, bank it,
        /// repeat - finishes near 1,200, because one raid pays 55 plus 40 plus the
        /// items and takes under a minute.
        ///
        /// Down from 700 to 560, which moves WHEN rather than whether. At seven
        /// hundred an expert read 0.54 half way through and nothing pointed at them
        /// before that; the first half of a match had no answer to anybody, and the
        /// first half is where a runaway is built. At 560 the same player crosses
        /// huntsLeaderAt around the end of the first third, which is early enough
        /// to be a contest and late enough not to be a punishment for a good
        /// opening.
        ///
        /// What must not change is the bottom of the ramp. An ordinary player
        /// reads 0.01 and a decent one about 0.50; seven bots with nobody running
        /// away read about 0.14 among themselves, which is below every threshold
        /// that hangs off this. Somebody learning the game still never meets any of
        /// it. That is the requirement, and the reason this is a measure of what
        /// you are doing to the other seven teams rather than a difficulty setting.
        /// 3-minute matches (Oct 2026): 560 -> 480.
        /// 2-minute matches (Oct 2026): 480 -> 420.
        /// 2.5-minute matches (Oct 2026): 420 -> 450.
        static let leadScale: Double = 450

        /// The scale behind World.behind, which is what a losing bot sharpens up
        /// against - aim, reaction and how soon it starts spending.
        ///
        /// Its own number, because behind and lead are not the same measurement.
        /// lead compares a team against the AVERAGE of the other seven; this
        /// compares it against the BEST of them, and a maximum saturates far more
        /// easily than a mean. One constant serving both meant the thresholds on
        /// the two sides were not comparable quantities, which is the sort of thing
        /// that looks tidy and quietly makes every number above it a guess.
        ///
        /// Held at 700 - the value both sides shared - so this change moves the
        /// leader-pointing half only. The losing half already fires when it should:
        /// against one runaway on three times the field, all seven bots correctly
        /// read as fully behind and all seven sharpen up.
        /// 3-minute matches (Oct 2026): 700 -> 600.
        /// 2-minute matches (Oct 2026): 600 -> 520.
        /// 2.5-minute matches (Oct 2026): 520 -> 560.
        static let deficitScale: Double = 560

        /// What a full leader's base is worth on top of what is in it.
        ///
        /// Forty-five, read against the other terms in chestWorthRobbing: a stocked
        /// chest is 30 to 40, a machine 25, an unraided base builds up to 60, and a
        /// tile of walking costs 1. So a runaway leader's base outweighs an equally
        /// stocked one forty-five tiles further off - most of the width of the map,
        /// which makes them the target - while a bot standing next to a rich base
        /// still opens the one in front of it rather than trekking across the world.
        ///
        /// Raised to 100. At 45 a runaway's base was one option among several and
        /// usually lost to a nearer bot base, so the player doubling everybody's
        /// score was never once broken into. At 100 a full runaway is THE target:
        /// worth more than any stocked bot base, and - past leaderChaseAt - worth
        /// crossing the whole map for (see AIBrain.chestWorthRobbing).
        /// 100 -> 140 (Nov 2026, one life): a leader's base is worth more of a
        /// trip, so whoever is winning gets raided.
        static let leaderWorth: Double = 140

        /// How much faster the raid and hunt urges come round while somebody else
        /// is running away with the match, at a full runaway lead.
        ///
        /// The adaptive half of the difficulty, and deliberately a change in what
        /// bots DO rather than in how strong they are: nobody gets more damage or
        /// health for being behind. At 1.5 a bot facing a full runaway gets the
        /// itch two and a half times as often, and since the leader's base and the
        /// leader are now what that itch points at, the pressure lands on them.
        /// An ordinary match reads well under leaderChaseAt and never feels it.
        static let leaderRush: Double = 1.5

        // MARK: - Dodging

        /// A raider being shot at weaves rather than walking a straight line.
        ///
        /// Before this a raider under fire walked dead straight at the chest, which
        /// is the easiest thing in the game to hit - anybody leading their shot, or
        /// any turret, landed nearly all of them. Now the heading swings either
        /// side of the line on a short beat, which throws a leading aim off
        /// without costing much ground.
        ///
        /// Swing in radians either side, period in seconds for one full weave.
        /// Kept inside what a bot can turn (turnRate) so the swing is not damped
        /// into a wobble.
        static let dodgeSwing: Double = 0.85
        static let dodgePeriod: Double = 1.2

        /// What counts as being under threat: hit this recently, or an enemy this
        /// close, or a turret with this bot in its sights.
        static let dodgeMemory: Double = 1.5
        static let dodgeRange: Double = 9

        /// The lead at which somebody is worth chasing wherever they are.
        ///
        /// Was a cliff: level with the best score at all, which made the leader
        /// worth crossing the map for and the team one point behind them worth
        /// ignoring - a coin toss on a scoreboard that moves in fifties. At 0.35 it
        /// is a judgement instead, and one nobody in an ordinary match ever trips.
        ///
        /// 0.3 now, so a player pulling clear meets it earlier in the match.
        /// 0.3 -> 0.25 (Nov 2026, one life).
        static let leaderChaseAt: Double = 0.25

        // MARK: - Ganging up on the leader

        /// The most bots that will gang up on a runaway at once - raiding their
        /// base together, or piling into a fight with them.
        ///
        /// Three, not seven. One bot at a time was never a threat to a good player;
        /// seven at once is a mob and no fun. Two or three turning up together is a
        /// fight you have to win rather than one you can wait out.
        static let gangSize = 3

        /// How close a bot has to be to a fight with the runaway to join it. It
        /// hears the shooting and comes to it.
        static let pileOnRange: Double = 20

        /// How close a bot has to be to the runaway's base to join a raid another
        /// bot has started on it.
        static let raidPartyRange: Double = 50

        /// How much of its aim wobble a bot being left behind gets back.
        ///
        /// A third, and no more. Tightening aim is the crudest difficulty dial
        /// there is and the least pleasant to play against - a bot that cannot miss
        /// is not a better opponent, it is a wall - so this is deliberately the
        /// smallest of the three levers. Most of the answer to a dominant player is
        /// meant to be seven bots turning up at their base, not seven bots shooting
        /// straighter.
        static let pressureAim: Double = 0.35

        /// How much quicker a bot that is losing looks up.
        ///
        /// Moves the reaction draw towards the bottom of its range without ever
        /// reaching it: the floor stays, because a bot that reacts instantly reads
        /// as a machine however far behind it is.
        static let pressureReaction: Double = 0.6

        /// How far behind a bot has to be before it stops saving for the best gear.
        ///
        /// Below this it holds out for a rung the shop is the only way to reach.
        /// Past it the bar drops by one, which is the difference between saving for
        /// an upgrade and having a gun now - the right call for somebody losing.
        static let pressureBuysAt: Double = 0.45

        /// How far away a bot will notice a crate worth walking to, in tiles.
        static let lootSearchRange: Double = 26

        /// How far a bot will break off what it is doing for a piece of gear on the
        /// ground that beats what it is holding.
        ///
        /// Shorter than lootSearchRange, and that is the point: this is not "go
        /// looting", it is "do not walk past that". A bot deciding what to do next
        /// weighs gear against building, raiding and everything else, and by the
        /// time the question reaches the bottom of the list where collecting lives,
        /// it has usually already committed to an armful of walls - so a Blaster 5
        /// lying eight tiles away would sit there until it expired.
        ///
        /// Fourteen tiles is about three seconds of walking, against a drop that
        /// lies on the grass for ten. Far enough to catch anything a bot could
        /// plausibly have seen, short enough that nobody crosses a map for it and
        /// arrives to find it gone.
        /// 14 -> 18 (Nov 2026, bot looting): it now sits above raids and the
        /// endgame push, so the reach can afford to be a little longer.
        static let upgradeSearchRange: Double = 18

        /// Carrying less healing than this - at most one bandage - a bot drops what
        /// it is doing and goes shopping.
        ///
        /// Raised from 50 when the bandaid went. The rule has always meant "one or
        /// none of the smallest supply", and at 50 with nothing below a bandage it
        /// would have meant "completely empty" instead - a bot setting off for
        /// supplies only once it had none left, which is exactly too late.
        ///
        /// Deliberately a near-empty bag rather than a comfortable one. Set at a
        /// comfortable level it beats building almost permanently, because with
        /// crates everywhere there is always one worth a detour, and bases never
        /// get built.
        /// Lowered from 60, which was two bandages or a medkit.
        ///
        /// This number does double duty - it is also the bar a bot has to clear
        /// before it will set out to rob somebody - and at 60 it was quietly the
        /// biggest brake on raiding: a bot with a single bandage was judged too
        /// poorly supplied to cross the map, which is most bots for most of a
        /// match. At 40 one bandage is enough to go with.
        ///
        /// Both uses move together on purpose. The bar being the SAME number is
        /// what keeps the two branches from wanting the bot in opposite directions:
        /// anything that fails the raid test wanted supplies anyway.
        static let emergencyHealingStock = 40

        /// How far a bot will detour for an item lying on the ground, in tiles.
        /// Shorter than the crate range - a dropped item is worth a few steps, not
        /// a march across the map.
        /// 8 -> 12 (Nov 2026, bot looting).
        static let itemSearchRange: Double = 12

        // Bot looting (Nov 2026). Heath: "enemies need to be a bit smarter with
        // like ground items like they should try pick them up and chase supply
        // drops etc." See AIBrain.itemWorthGrabbing and itemAtItsFeet.

        /// Anything a bot would pick up, this close, is taken on the way -
        /// whatever errand it is on short of a raid. "Do not walk past it."
        static let grabReach: Double = 5

        /// How far a bot detours for something useful: bombs, fireworks,
        /// poppers, foam, stink, spikes, and healing while it is short.
        static let usefulItemReach: Double = 13

        /// Carrying less healing than this, a bandage or medkit on the grass
        /// counts as useful rather than a spare. Above emergencyHealingStock,
        /// which is the "drop everything and go shopping" bar.
        static let comfortableHealingStock = 100

        /// What a pickup has to be worth to count as prized (gear upgrades,
        /// perks, fireworks - reach upgradeSearchRange) or useful (reach
        /// usefulItemReach). See AIBrain.groundWorth for the table.
        static let prizedWorth: Double = 8
        static let usefulWorth: Double = 4

        /// Added to the distance when ranking pickups, so a prize a few tiles
        /// further on still beats a token at the bot's feet.
        static let grabDistanceBias: Double = 2

        /// Mid-fight, a better helmet or blaster, a perk, fireworks, or healing
        /// while hurt this close is grabbed - the gun keeps firing on the way.
        static let fightGrabReach: Double = 3.5

        /// Below this share of health, healing counts for the mid-fight grab.
        static let fightGrabHurtAt: Double = 0.6

        /// A supply drop that landed this recently makes every bot re-think at
        /// once, instead of each noticing on its own decision clock.
        static let dropNoticeWindow: Double = 0.1

        /// How far a bot will go for a token lying on the ground.
        static let tokenSearchRange: Double = 16

        /// How far away a bot will notice an arcade machine worth walking to.
        ///
        /// This is what actually sends bots to arcades. Reacting to loose tokens
        /// was never going to: they live ten seconds, so at the moment a bot picks
        /// a goal there is usually nothing lying there to react to. A bot has to
        /// walk to the MACHINE and let the payouts happen while it is standing
        /// there. Kept under the crate range, so a crate still wins from far off.
        static let arcadeSearchRange: Double = 22

        /// Close enough to a machine to count as having swept it.
        static let arcadeReach: Double = 1.2

        /// Give up on a crate it has not reached in this long, in seconds. Without
        /// this, a bot cut off from a crate walks at it until the match ends.
        static let lootPatience: Double = 8

        /// And ignore crates entirely for this long afterwards, so it does not
        /// immediately turn back to the one it just abandoned.
        static let lootCooldown: Double = 4

        /// Draws each bot's current goal above its head. Useful while tuning
        /// behaviour, noise the rest of the time.
        static let showDebugLabels = false
    }

    /// Base upgrades, bought with the UPGRADE BASE button in your base
    /// (Nov 2026) - see
    /// BaseUpgrade. Bots buy them too (AIBrain.wantsBaseUpgrade).
    enum Upgrades {
        /// Levels per upgrade. 3 -> 0 (Dec 2026): Heath, "remove the base
        /// upgrades so its all just the 1 level for now". With no level to buy,
        /// ShopSystem.basePrice is nil, so the sign outside your base never
        /// shows, bots never buy, and every base plays at level 0 - plain walls
        /// (one bomb), base arcade rate, base turrets. Everything below is kept
        /// as it was: set this back to 3 to bring upgrades back.
        static let maxLevel = 0

        /// What the NEXT base level costs: to reach level 1, 2 and 3. Each
        /// buys all three upgrades at once, so dearer than one used to be
        /// (20 / 40 / 65 each) and cheaper than three.
        static let prices: [Int] = [35, 65, 100]

        /// Arcades: this much faster per level, and the pile they build up
        /// to grows by the same share, so it really is more tokens.
        /// +25% / +50% / +75%.
        static let arcadeRate: Double = 0.25

        /// Turrets, per level: damage, health and fire rate.
        /// Level 3 is +45% damage, +60% health and +24% fire rate.
        static let turretDamage: Double = 0.15
        static let turretHealth: Double = 0.20
        static let turretFireRate: Double = 0.08

        /// How much bombing an enemy wall tile takes, by level. A bomb does
        /// bombWallDamage to a tile it lands on, falling to bombWallEdgeShare
        /// of that at Bomb.wallRadius (65 at the edge), and it adds up.
        ///
        /// Any upgrade means ONE BOMB NEVER BREAKS IT (Nov 2026). Heath:
        /// "bombs shouldnt be able to 1 tap walls when they are upgraded
        /// thats the whole point". Every level is two bombs; the level is how
        /// much of a hole the second one leaves:
        ///   0: 60   one bomb, the whole blast comes down, as before
        ///   1: 110  two bombs, the whole blast
        ///   2: 140  two bombs, most of it (out to about 1.7 tiles)
        ///   3: 170  two bombs, only the tile hit; a third for the rest
        /// Your own bombs still open your own walls at once.
        static let wallHealth: [Int] = [60, 110, 140, 170]
        static let bombWallDamage = 100
        static let bombWallEdgeShare: Double = 0.65
        /// A wall a bomb cracked but did not bring down heals itself (Nov
        /// 2026): after crackMendDelay without another bomb, crackMendShare of
        /// its health back every crackMendTick - a level 1 wall is whole again
        /// about 13 seconds after the bomb. Heath: "walls should auto heal if
        /// they didnt get destroyed by bomb". The second bomb has to follow
        /// the first.
        static let crackMendDelay: Double = 8
        static let crackMendTick: Double = 0.5
        static let crackMendShare: Double = 0.06

        /// How far into a match before bots start buying upgrades. 0.2 ->
        /// 0.35 (Nov 2026), and the level they will go to climbs with the
        /// match (botLevelCap), so bot bases toughen up as the game goes on
        /// rather than all turning into two-bomb walls in the first minute -
        /// Heath: "the game should still flow well".
        /// 0.35 -> 0.15 (Nov 2026): "maybe enemies should get those base
        /// upgrades faster".
        static let botsFrom: Double = 0.15

        static func botLevelCap(at progress: Double) -> Int {
            switch progress {
            // 0.6 / 0.85 -> 0.35 / 0.6 (Nov 2026): bots upgrade sooner.
            case ..<0.35: return 1
            case ..<0.6:  return 2
            default:      return maxLevel
            }
        }

        /// Tokens a bot keeps back after buying one, so it can still pay
        /// for healing.
        static let botReserve = 10
    }

    enum Build {
        /// How much blaster damage a player's own wall takes before it breaks
        /// when they shoot it - see WallSystem. Sixty: five shots from a starter
        /// blaster, two from the best, so it is quick when you mean it.
        static let wallShotHealth = 60

        /// Whether a player's own walls can be shot down at all. Off since Dec
        /// 2026: Heath, "I want to make it so that the player cannot break their
        /// own walls by shooting them." Your shots still stop at them.
        static let ownWallsShootable = false

        /// Your OWN arcade or turret, shot by you, comes loose instead (Dec
        /// 2026): it is picked up off its spot and drops at your feet as the
        /// item, ready to stand up somewhere else. Heath: "they can however
        /// break arcades and turrets to place them in a new spot by shooting
        /// them. Chests shouldnt be broken though." This much blaster damage
        /// does it - five shots from a starter blaster, as a wall was...
        static let packUpHealth = 60
        /// ...each within this many seconds of the last, or it starts over...
        static let packUpWindow: Double = 3
        /// ...and only with no enemy this close, so stray shots at a raider
        /// standing behind your turret never pack it away mid-fight.
        static let packUpSafeRange: Double = 9

        /// Seconds without a shot before a damaged wall is whole again, so stray
        /// shots in a fight never add up to a hole you did not mean to make. The
        /// health bar goes with it. Two, down from four: the bar was hanging about
        /// after you had stopped shooting.
        static let wallMendDelay: Double = 2

        /// How long a bot goes without thinking about its base after a trip home.
        ///
        /// Long gaps, and more walls per trip. Short frequent trips finish a base
        /// just as fast but leave a bot commuting for most of the first two
        /// minutes - it barely loots, so it turns up to fights with nothing to
        /// patch itself up with. Same build time either way; this version spends
        /// the difference out on the map.
        ///
        /// Shortened along with the bomb supply, and the two have to move together.
        /// Bombs are the key to a base, so making them commoner without making
        /// bases go up faster does not produce more raiding - it produces bases
        /// that are never finished, which is the same as no bases, which is nothing
        /// to raid. The gap is what balances the two: walls have to arrive faster
        /// than bombs take them away.
        /// Down to 3...5. Walls are FREE - there is no material, no cost, nothing
        /// a bot has to go and fetch first - so the only thing that was ever making
        /// a base take four minutes to go up was this timer, and a bot dawdling
        /// over a job that costs it nothing is a bot that looks like it forgot.
        static let urgeInterval: ClosedRange<Double> = 3...5

        /// Wall blocks (Dec 2026) - see ItemType.wall and World.wallsCostItems.
        /// A start on the base, not the whole of it (a base is about 32).
        /// Items, each laying blocksPerItem blocks (Dec 2026): 6 is 18 blocks,
        /// a good start on a base of about 32.
        /// 3 -> 5 -> 8 (Dec 2026: "im struggling to finish my base", then no
        /// free trickle for you): 24 blocks, most of a base of about 32 - a
        /// crate or a shop visit finishes it.
        /// 8 -> 0 (Dec 2026: "shouldnt spawn in with walls"): every block is
        /// found or bought - crates lean hard to Walls while you have no base
        /// (Loot.buildShares).
        static let startingWalls = 0
        /// Blocks one Walls item lays - the same three a reinforcement does.
        static let blocksPerItem = 3
        /// A couple to patch with after a respawn.
        static let respawnWalls = 0
        /// A crate's handful.
        static let wallsPerCrate: ClosedRange<Int> = 2...3   // fewer again (Dec 2026: "walls everywhere")
        /// The bots' floor under their supply: one every few seconds while
        /// their base still needs walls and they are short.
        /// The bots' trickle while their base has gaps (Dec 2026) - see
        /// BuildSystem.supply. One item (three blocks) every 6 s on top of
        /// the 24 they start with: done in about the time it takes you to
        /// find a crate.
        /// 6 -> 4.5 now nobody starts with any (Dec 2026).
        static let wallEvery: Double = 3   // 4.5 -> 3 (Dec 2026: bots build quickly)
        /// Bots start with these (you start with startingWalls) - Heath:
        /// "im happy for enemies to make their bases quite quickly".
        static let botStartingWalls = 6
        static let wallCap = 3

        /// Walls laid per trip.
        ///
        /// More walls per trip rather than more trips: the walk home is what a trip
        /// actually costs, so a bigger armful finishes the base faster without
        /// eating into the time a bot spends out on the map looting.
        /// 12...16, up from 8...12. The walk home is what a trip actually costs,
        /// so a bigger armful finishes the base sooner without adding a single
        /// extra commute - and with the urge timer shortened as well, the two
        /// together roughly halve the time a base spends unfinished.
        static let blocksPerVisit: ClosedRange<Int> = 12...16

        /// Seconds between individual walls. Quick enough to read as somebody
        /// laying a run of them, slow enough that you can still see it happen.
        /// 0.22, quicker but still one at a time. This is the number to be careful
        /// with: the run of blocks appearing is the only part of base-building
        /// anybody actually watches, and at much under a fifth of a second it stops
        /// reading as somebody laying them and starts reading as a wall being
        /// switched on.
        static let placeInterval: Double = 0.22

        /// How close a bot must be to the tile it is laying, in tiles.
        static let reach: Double = 2.2

        /// How far inside the claim the bot stands to lay an edge tile. Without
        /// this it would stand on the wall line itself, which for the bottom edge
        /// puts its feet outside the claim and the placement is refused.
        static let standIn: Double = 1.2

        /// Abandon a building trip that has taken this long - something is in the
        /// way and the bot has a match to be playing.
        static let patience: Double = 25

        /// How far behind the leading base a bot has to be before building stops
        /// waiting for its turn, as a share of the whole wall.
        ///
        /// Bots do not fall behind by building slowly - they fall behind by being
        /// interrupted, and the ones in the contested middle of the map get
        /// interrupted most. Left alone that compounds: the bot that is losing
        /// fights is also the one whose base never closes. A quarter of a wall is
        /// far enough to be bad luck rather than noise.
        static let catchUpGap: Double = 0.25

        /// Seconds between walls while there is a HOLE in a finished base.
        ///
        /// Repairing is not building, and it was running at building's pace: a
        /// raided base took the best part of a minute to close, during which its
        /// chests refuse to restock, so one bomb bought a quiet base for far longer
        /// than the raid itself lasted. Patching a hole you are standing in front
        /// of should look urgent, and the sooner it is shut the sooner there is
        /// something in it worth coming back for.
        /// Quicker again now that every base has something in it worth breaking
        /// into from the first minute: holes are commoner, so a hole has to be a
        /// wound rather than a condition.
        static let repairInterval: Double = 0.08

        /// How long after being bombed before a team may lay walls again.
        ///
        /// A raid is a round trip - through the wall, into the chest, back out -
        /// and at repair speeds a hole could close while the raider was still
        /// reading the chest, which turns the best part of the game into being
        /// trapped in somebody's cellar. Twelve seconds is about two trips to a
        /// chest and back at walking pace.
        ///
        /// It is not free for the raider either: twelve seconds is also plenty of
        /// time for the owner to come home, and the owner is not prevented from
        /// defending - only from answering a raid with masonry.
        /// 3-minute matches (Oct 2026): 12 -> 8.
        /// 2-minute matches (Oct 2026): 8 -> 5.
        /// 5 -> 12 (Nov 2026, flags): a raider needs time to get through the
        /// hole and two seconds at the flag before the owner can wall it shut.
        /// 12 -> 15 (Nov 2026): a raid gets a little longer before the hole
        /// can be walled up, so more of them finish.
        /// 15 -> 20 (Dec 2026, shorter matches): flags falling sooner is what
        /// brings the end of a match forward.
        /// 20 -> 10 (Dec 2026): "Build block should be shorter" - the BUILD
        /// BLOCKED wait after a raid before you can wall the hole again.
        static let raidGrace: Double = 10

        /// Walls laid per trip while patching a breach.
        ///
        /// Sized against the damage, which is smaller than it feels: measured over
        /// the wall line, one bomb takes out three tiles and never more than three,
        /// so this covers a two-bomb hole in a single trip with something in hand.
        ///
        /// Deliberately not larger. An armful that runs out mid-repair costs a
        /// decision interval - one to three seconds of standing about before the
        /// bot re-commits - but an armful far bigger than the hole just keeps it at
        /// home laying wall nobody breached, and time at home is time not raiding.
        ///
        /// Raised with the bomb supply. More bombs means more holes and bigger
        /// ones, and an armful sized for yesterday's hole is how a base ends up
        /// permanently half open - at which point nobody needs a bomb to get in and
        /// the whole exchange stops being a raid.
        /// Walls laid per trip on a base that has never been shut.
        ///
        /// The biggest armful there is, because the first wall is the only one
        /// where finishing it is worth more than anything else the bot could be
        /// doing - until it is up there is no chest, no machine, no income and
        /// nothing for anybody to raid, which is three quarters of the game
        /// waiting on a job that costs nothing to do.
        ///
        /// A plan is 24 to 32 tiles, so at this size a base is two trips.
        static let blocksWhenUnsealed: ClosedRange<Int> = 16...22

        static let blocksWhenBreached: ClosedRange<Int> = 16...20

        /// Walls laid per trip by a bot that is behind.
        ///
        /// Roughly double the usual armful, and this is the half of catching up
        /// that does the work. Simulated, the bypass alone barely moved anything -
        /// because the urge timer was never what was holding a laggard back. Being
        /// interrupted was. A bot that is pulled away from home constantly gets few
        /// chances, so the fix is not more chances, it is making each one count.
        static let blocksWhenBehind: ClosedRange<Int> = 18...24
    }

    /// The stink bomb, and what it leaves behind.
    ///
    /// Priced as a way of taking GROUND rather than as a second way of taking
    /// health. Stand in it for the full nine seconds and it costs about four fifths
    /// of a bar - whatever helmet you are wearing - which is enough that nobody
    /// walks through casually and still short of ending your match on its own. What it is really for is
    /// making two tiles unusable: a doorway, the gap you were about to break
    /// through, or the ground under somebody who has nowhere good to go.
    /// Fireworks (Nov 2026) - see ItemType.fireworks. The ultimate raiding
    /// item: a bigger blast than a bomb all round, and enough wall damage to
    /// open a level 3 wall (170 - see Upgrades.wallHealth) right out to the
    /// edge of the blast. Only in raid chests (late) and supply drops.
    enum Fireworks {
        /// On a person: this, or damageShare of their health, falling to
        /// rimShare of it at peopleRadius. A bomb is 90 / 0.5 / 1.8 / 0.4.
        static let damage = 120
        static let damageShare: Double = 0.65
        static let peopleRadius: Double = 2.8
        static let rimShare: Double = 0.45
        /// Chests, turrets and machines; walls. A bomb's are 1.4 and 2.0.
        static let blastRadius: Double = 2.2
        static let wallRadius: Double = 3.0
        /// Wall damage at the centre (a bomb's is 100): 65% of it at the
        /// edge is still 182, over a level 3 wall's 170.
        static let wallDamage = 280
        /// A chest takes 120 from a bomb, a turret 150.
        static let chestDamage = 220
        static let turretDamage = 260
        /// The chance a carried firework comes off a body.
        static let dropChance = 0.8
        /// It darts rather than lobs (Nov 2026): Heath, "the firework should
        /// dart at the target like a real firework". Nearly twice a bomb's
        /// speed (9), and a little further (a bomb's throw is 6).
        static let speed: Double = 17
        static let range: Double = 8
    }

    /// Spike traps (Nov 2026) - see SpikeSystem and ItemType.spikes.
    /// Reinforced walls (Dec 2026) - see ReinforceSystem and ItemType.reinforce.
    /// The river (Dec 2026, back again) - see River in Core/Grid.
    enum River {
        static let enabled = true
    }

    /// Places worth walking to (Dec 2026) - see POI.
    enum POIs {
        static let enabled = true
        /// Standing at a tower's foot draws the camera back. Off (Dec 2026:
        /// "the watch tower doesnt need to be able to go up the ladder").
        static let lookout = false
        /// The fort's side, in tiles: a courtyard of size - 2 inside the ring.
        static let fortSize = 7
        static let towerCount = 3   // 2 -> 3 (Dec 2026: "maybe a couple more kiosks and watch towers")
        /// The windmill's side, in tiles (Dec 2026: "I want to also add the
        /// windmill").
        static let windmillSize = 3
        /// Tiles kept between a place and any base. 3 -> 5 (Dec 2026: "dont
        /// spawn too close to bases so there is enough room and space").
        static let claimClearance: Double = 5
        /// Centre to centre between places.
        static let spacing: Double = 12
        /// How near the foot of a tower's ladder counts as on the lookout.
        static let lookoutReach: Double = 0.9
    }

    enum Reinforce {
        /// Wall blocks one use bolts onto: the nearest of your own in reach.
        static let blocksPerUse = 3   // 2 -> 3 (Dec 2026)
        /// A crate gives a handful (Dec 2026: Heath, "they should drop and
        /// stack to be quite a few"), so a wall can be done semi quickly.
        static let perCrate = 3...4
        /// How far from you, in tiles, a block can be and still get one.
        static let reach: Double = 2.4
        /// A bot inside its own base reaches further - it walks there anyway,
        /// and its walls should end up done (Dec 2026: "enemies should also be
        /// reenforcing their walls").
        static let botReach: Double = 7
        /// How much further than reach the second and third blocks may be,
        /// so a use is nearly always the full three (Dec 2026).
        static let carryOn: Double = 2.5
        /// What a reinforced block takes (Dec 2026: "should take 2 bombs to
        /// destroy"): two bombs' worth less a little, whatever the base level
        /// (Upgrades.bombWallDamage is 100).
        static let health = 180
        /// The bots' own supply (Dec 2026: "enemies should upgrade their walls
        /// more so that by end of the game bases are basically upgraded ...
        /// slower"): one reinforcement every so often once their base is built
        /// and the build phase is over, quicker in the endgame. Each is
        /// blocksPerUse blocks.
        static let botEvery: Double = 24
        static let botEveryEndgame: Double = 8
        static let botCap = 2

        /// Reinforcement takes over as the match goes on (Dec 2026: "there
        /// needs to be more reenforced wall action, almost replacing regular
        /// walls later in the game"): from lateFrom seconds to lateFull the
        /// bots' wait falls from botEvery to botEveryLate, crates lean from
        /// Walls to reinforcements (Loot.reinforceLate*), and the shop counts
        /// them as an essential past halfway.
        static let lateFrom: Double = 30
        static let lateFull: Double = 210
        static let botEveryLate: Double = 9
    }

    enum Spikes {
        /// A bite: this, or damageShare of the victim's health, whichever is
        /// more. "A lot of damage" - most of a bomb, from something you only
        /// see once it has got you.
        static let damage = 60
        static let damageShare: Double = 0.35
        /// Seconds it shows for everybody after a bite, and before it can bite
        /// again (standing on it keeps hurting).
        static let revealTime: Double = 4
        static let rearmTime: Double = 2
        /// Most a base can hold. 6 -> 3 (Dec 2026): Heath, "You should only be
        /// able to place 3 spikes in a base".
        static let maxPerBase = 3
        /// How many come out of a crate.
        static let perCrate = 2
        /// How close to the base's walls a bot sets them - see
        /// AIBrain.spikesToPlace. Raiders come in through the wall.
        static let botWallBand = 2
    }

    /// Confetti poppers (Nov 2026) - see ItemType.popper. A bomb for fights:
    /// about two fifths of a bomb on a person, a smaller blast, and next to
    /// nothing on a wall - two to crack open a plain wall, and an upgraded one
    /// shrugs them off. Commoner, two or three a crate, six to a slot.
    enum Popper {
        /// On a person: this, or damageShare of their health, whichever is
        /// more, falling to rimShare of it at peopleRadius. A bomb is 90 /
        /// 0.5 / 1.8.
        /// 34 / 0.2 / 1.5 -> 38 / 0.22 / 1.8 (Nov 2026): Heath, "just a tad
        /// more effective in pvp, maybe have a greater reach to players... a
        /// tad bit more damage". The reach now matches a bomb's.
        /// 38 / 0.22 / 1.8 / 0.45 -> 50 / 0.3 / 2.1 / 0.55 (Dec 2026: "Poppers
        /// need to be better") - still well under a bomb, and walls untouched.
        /// 50 / 0.3 / 2.1 / 0.55 -> 58 / 0.33 / 2.6 / 0.7 (Dec 2026: "too
        /// difficult to use and not worth it ... easier / bigger radius"):
        /// a near miss still lands most of it.
        static let damage = 58
        static let damageShare: Double = 0.33
        static let peopleRadius: Double = 2.6
        static let rimShare: Double = 0.7
        /// What it does to everything else. A bomb's are 1.4 and 2.0.
        /// wallRadius 1.4 -> 0.9 (Nov 2026): only the tile it hits.
        static let blastRadius: Double = 1.4   // 1.1 -> 1.4 (Dec 2026)
        static let wallRadius: Double = 0.9
        /// Wall damage to the tile it lands on (a bomb's is 100) - see
        /// Upgrades.wallHealth. 40 -> 16 (Nov 2026): Heath, "poppers are making
        /// raids too common and easy, they should not be as effective on walls
        /// and more used in pvp". About 13 lands on the tile hit, so a plain
        /// wall (60) takes five on the same tile, each within eight seconds of
        /// the last; an upgraded one, nine or more. Bombs are for walls.
        static let wallDamage = 16
        /// A chest takes 120 from a bomb, a turret 150. Machines are left
        /// standing. 40 / 45 -> 25 / 30 (Nov 2026), the same reason.
        static let chestDamage = 25
        static let turretDamage = 30
        /// How many come out of a crate.
        static let perCrate: ClosedRange<Int> = 3...4   // 2...3 -> 3...4 (Dec 2026)
    }

    /// Foam bombs (Nov 2026) - see ItemType.foam. A smoke screen: anybody
    /// standing in the cloud is hidden from everybody else - not drawn, not
    /// targeted by bots, turrets or aim help - and it hurts nobody.
    enum Foam {
        /// How far the cloud reaches, in tiles - eight across, a bit bigger
        /// than a stink cloud, so a fight can disappear into it.
        static let radius: Double = 4.0
        /// How long it stands, in seconds.
        static let duration: Double = 9
        /// Seconds to billow out to full, and to thin away at the end.
        static let spread: Double = 0.5
        static let fade: Double = 1.4
        /// How thick it has to be to hide somebody.
        static let hidesAtDensity: Double = 0.5
        /// Comes out of a crate as a pair, like stink bombs.
        static let perCrate = 2
    }

    enum Stink {
        /// How far the cloud reaches, in tiles.
        ///
        /// 3.5, up from 2.9 and 2.2 before that - seven tiles across.
        ///
        /// The ceiling on this is the BASE: a claim is nine tiles across, so seven
        /// closes about three quarters of the width of somebody's home and still
        /// leaves a corner of it to stand in. A cloud that swallowed a whole base
        /// would not be a way of taking ground, it would be a way of ending a match
        /// from outside the walls, and that is still the line this does not cross.
        ///
        /// Seven tiles is also what makes CROSSING one cost something. At a walk of
        /// 3.8 tiles a second the far side is 1.8 seconds away, which is two doses
        /// and change - where six tiles was 1.5 seconds and could be shrugged off.
        static let radius: Double = 3.5

        /// Seconds it stands for, and how long it takes to billow out and to thin
        /// away at the end. A cloud that arrived and vanished instantly would be a
        /// trap rather than a hazard - you can see this one coming and you can see
        /// it going.
        static let duration: Double = 9
        static let spread: Double = 0.45
        static let fade: Double = 1.6

        /// How thick it has to be before it bites, on the same nought-to-one scale
        /// the renderer draws. Tying both to one number is what stops gas you can
        /// barely see from still taking your health.
        static let bitingDensity: Double = 0.35

        /// Damage per dose as a SHARE of the victim's health bar, and seconds
        /// between doses.
        ///
        /// A share rather than a flat six, and this is the whole reason nobody had
        /// any use for a stink bomb. Six a dose was written when a health bar was a
        /// health bar; the helmet ladder runs to 3.57 times a bare head, so the
        /// same cloud that took half a bar off somebody bare-headed took a seventh
        /// of one off a Cosmic. It got weaker exactly as the match got more
        /// dangerous, which meant that by the time you had a stink bomb and a
        /// target worth using it on, it did nothing to them.
        ///
        /// Eleven per cent a dose, every 0.7 seconds, up from seven.
        ///
        /// Seven was set against a full eight-second stay, which came to 80% of a
        /// bar and read as about right on paper. What it actually meant in a match
        /// was 15% for the only exposure that ever happened - a crossing - because
        /// the bots never stood in one. That is an item nobody has a use for.
        ///
        /// So it is priced against the SHORT stay instead, which is the real one.
        /// Crossing seven tiles is two or three doses, 22% to 33%. Being caught by
        /// one thrown at your feet, with the half second of reaction the bots now
        /// have, is about the same. Being pinned in one during a fight is four or
        /// five doses and better than half a bar.
        ///
        /// A full stay is now past a kill, and the note that used to be here argued
        /// against exactly that - "a death sentence with a radius". The difference
        /// is what it takes to get there: eight unbroken seconds inside a cloud you
        /// can see the edge of, which is not a thing that happens to somebody who
        /// is paying attention. What the old note was really defending was that
        /// walking in and turning straight back out should be survivable, and at
        /// one dose for the round trip it comfortably is.
        ///
        /// Still a share of the bar rather than a flat number, for the reason
        /// above: the helmet ladder runs to 3.57 times a bare head, and a flat dose
        /// is what made this stop working on the people worth throwing one at.
        static let doseShare: Double = 0.11
        static let doseInterval: Double = 0.7

        /// The gas lingers on you (Nov 2026): after a dose, lingerShare of max
        /// health every lingerInterval for linger seconds, even once you are out
        /// of the cloud. Topped up by every dose, so it keeps going while you stay
        /// in, and never stacks on top of a dose (lingerInterval is longer than
        /// doseInterval). Heath: "Stink Bombs should have a lingering damage
        /// after entering the smoke to make the item better".
        static let linger: Double = 3.0
        static let lingerInterval: Double = 0.8
        static let lingerShare: Double = 0.05
    }

    enum Bomb {
        /// How far a bomb can be lobbed, in tiles. It goes off where it lands even
        /// over open ground, so a throw into nothing is a wasted bomb rather than
        /// one that quietly disappears.
        static let throwRange: Double = 6

        /// How far in front of the thrower it appears, so nobody drops one on their
        /// own feet.
        static let launchOffset: Double = 0.5

        /// Tiles per second. Slower than a bullet on purpose - a bomb should look
        /// thrown, and the flight is the warning a defender gets.
        static let speed: Double = 9

        /// Everything within this of the blast loses its walls, in tiles.
        static let blastRadius: Double = 1.4

        /// How far a blast takes WALLS, in tiles (Nov 2026, flags) - wider than
        /// blastRadius, which still governs people, chests, machines and
        /// turrets. Heath: bots "need to be getting through"; a hole two or three
        /// tiles wide is one a raider can actually walk into.
        static let wallRadius: Double = 2.0

        /// Damage to a person caught right in the blast, falling to nothing at
        /// the edge. Terrain and trees are untouched - only walls come down.
        /// Walls, chests and turrets have their own numbers.
        ///
        /// A direct hit takes this much, or damageShare of the target's health
        /// if that is more. Without the share a bomb that hurt at the start of a
        /// match would be a scratch by the end of it, once everybody wears a
        /// good helmet. Together: three quarters of a bare head, and about two
        /// fifths of anybody's later on. Two direct hits and a few shots is a kill;
        /// one is not.
        ///
        /// Nov 2026, "bombs should also be more effective in battle for PvP":
        /// 75 -> 90 and 0.4 -> 0.5, people caught out to peopleRadius rather
        /// than blastRadius, and the falloff gentler - the rim still takes
        /// rimShare of a direct hit rather than nothing.
        static let damage = 90
        static let damageShare: Double = 0.5
        static let peopleRadius: Double = 1.8
        static let rimShare: Double = 0.4

        /// How big the bomb is drawn, in tiles.
        static let spriteSize: Double = 0.55
    }

    enum Drops {
        /// Chance the lowest droppable tier survives its owner's death.
        ///
        /// Not a certainty on purpose. A guaranteed drop makes every kill a
        /// transaction; a chance makes one a gamble, and makes finding a Cosmic on
        /// the ground feel like something happened rather than like arithmetic.
        static let baseChance = 0.35

        /// Added per tier above that, so the good stuff is likelier to survive -
        /// which is what makes hunting a well-equipped actor worth the risk.
        ///
        /// Up from 0.08 because the helmet ladder lost two rungs, and left alone
        /// that would have quietly dropped the best helmet in the game from an 80%
        /// chance of surviving its owner to 67% - the top of the ladder no longer
        /// reaching the cap simply because there were fewer steps up to it.
        ///
        /// The number is what makes both ladders top out AT the cap, and it can be
        /// one number for both because they are finally the same shape. A helmet
        /// spans five droppable rungs, Common through Cosmic; a blaster spans five
        /// droppable rungs, Blaster 2 through Blaster 6. Nobody starts holding a
        /// Common and everybody starts holding a Blaster 1, which is why the two
        /// ladders have different lengths on paper and the same length here. The
        /// old 0.08 hid that: it was sized for the helmet ladder and left the best
        /// blaster in the game surviving a death two thirds of the time while the
        /// best helmet managed four fifths, for no reason anybody had chosen.
        static let chancePerTier = 0.115

        static let maximumChance = 0.80


        /// The share of your unspent tokens that spills on the ground when you die.
        ///
        /// All of it, and it SPILLS rather than evaporating. Tokens that simply
        /// vanished would be a punishment nobody sees land - a number in the corner
        /// quietly emptying while you are watching the respawn clock - and a
        /// punishment you cannot see teaches nothing. A purse on the grass is
        /// legible from both ends: the person who killed you gets paid for it, and
        /// you get to watch somebody else pick your money up.
        ///
        /// It was a half, and the note here said the full wipe was the version
        /// worth trying if that was not enough. It was not enough. It also brings
        /// tokens into line with everything else death takes: your gear goes
        /// completely, your bag goes completely, and a purse that survived at
        /// fifty per cent was the one thing dying was gentle about.
        ///
        /// The failure mode named when this was a half is now live and worth
        /// watching for: with nothing left to lose, the correct play after every
        /// death is to spend down to zero the moment you can afford anything, and
        /// the cheapest rung is six tokens. If saving towards a Cosmic stops
        /// happening at all, this is the number that did it.
        ///
        /// What used to soften it was that the money is not gone, it is on the
        /// floor where you died - so a death was a race for your own purse that you
        /// could occasionally win. That is no longer true, and the number that
        /// changed was not in this enum. A purse lives Arcade.tokenLifetime (10s)
        /// and respawning now costs Player.respawnDelay (10s), so the purse expires
        /// on the same beat you stand up. It is a transfer to whoever killed you,
        /// or to nobody.
        ///
        /// Whether that is right is a live question. It makes a kill unambiguously
        /// worth taking, which is good; it also means the one thing that made
        /// dying survivable is gone, and losing a fight now costs the gear, the
        /// purse and a twelfth of the match. If deaths start to feel like being
        /// removed from the game rather than set back in it, Arcade.tokenLifetime
        /// is the dial - not this one, and not the respawn.
        ///
        /// Points are deliberately NOT touched. Score is the win condition, and
        /// taking it away on death compounds in the wrong direction: whoever is
        /// losing dies most, so they would lose most score, and the match would be
        /// decided in its first two minutes. It also punishes fighting, in a game
        /// whose whole second half is meant to be fighting.
        ///
        /// REDUCED (token pass): 1.0 -> 0.5. Killing a bot used to hand over its
        /// whole purse, which is where a good player's income snowballed. Half
        /// spills; the other half stays with the victim.
        ///
        /// Oct 2026: the other half no longer stays - the victim drops to zero
        /// and only this share reaches the ground. See CombatSystem.kill.
        static let tokenShare: Double = 0.5

        /// The odds that one item off a carried healing stack lands on the ground.
        ///
        /// ONE item, not the stack: enough that winning a hard fight tops you up a
        /// little, not enough that a body is a shop. You spend supplies winning a
        /// fight, and before this you always walked away poorer than you arrived,
        /// however well you shot.
        /// Seven in ten, up from a half.
        ///
        /// The half was arithmetic that read as stinginess. A bot's bag is rarely
        /// full - it spends its supplies staying alive - so with two occupied slots
        /// a coin flip each, a body handed you nothing about a quarter of the time
        /// and one thing most of the rest. The fight that earned it had taken ten
        /// seconds and most of a health bar. At seven in ten a kill nearly always
        /// pays something back, which is the feeling the rule was written for.
        static let healingChance = 0.7

        /// The odds that one bomb, or one stink bomb, comes off a body.
        ///
        /// Supplies rather than gear, so the same "one item, not the stack" rule
        /// applies. A bomb was the one thing a kill never yielded, which made
        /// killing a raider on your own doorstep oddly hollow: they had walked
        /// across the map to break your wall open, and the tool they were going to
        /// do it with evaporated with them.
        ///
        /// Slightly under healing, because a bomb is worth more than a bandage and
        /// this is the supply line for raiding: at a half you could keep yourself
        /// in bombs by winning fights, which would make the shop's bomb price - and
        /// the crate rows that ration them - decoration.
        static let suppliesChance = 0.55

        /// The odds a bomb comes off a body, on its own and well under the stink
        /// bomb's. Bots are topped up with a bomb whenever their pockets are empty
        /// (AISystem.resupply), so at the shared 0.55 every bot you killed was half
        /// a bomb - which, once crates stopped handing them out, would have been
        /// where nearly all of yours came from.
        ///
        /// 0.2 (Oct 2026), after a spell at 0.1 that was so rare it felt like
        /// never: one carried bomb in five comes off the body - sometimes, not a
        /// supply. Only bots actually carrying one can drop it, and the two-on-
        /// the-ground cap (Loot.maxLooseBombs) still applies.
        static let bombDropChance = 0.2

        /// The odds that a chest or a machine somebody was carrying survives them.
        ///
        /// Lower again, and the lowest of the three on purpose: a machine in a bag
        /// is the most valuable object in the game and there are one or two on the
        /// whole map. Finding one on a body should be a story somebody tells, not a
        /// thing that happens on a Tuesday - but it has to be POSSIBLE, because
        /// killing somebody who is carrying one and watching it vanish is the game
        /// quietly deleting the best thing on the map.
        static let carriedStructureChance = 0.35

        /// How far a drop is flung from where its owner fell, in tiles. Enough that
        /// a helmet and a blaster from the same kill land side by side instead of
        /// stacked on top of each other.
        static let scatterRadius = 0.75

        /// Tries this many spots before settling for the exact spot of the death -
        /// a drop flung into a tree is a drop nobody can reach.
        static let scatterAttempts = 8

        /// How far in front of you an item you deliberately drop is thrown, in
        /// tiles, nearest first.
        ///
        /// The shortest of these still clears the player's own hitbox, which is
        /// 0.9 by 1.72. It has to: land one inside your own box and the pickup
        /// sweep hands it straight back on the next tick, and dropping an item
        /// would silently do nothing at all.
        static let throwDistances: [Double] = [1.25, 1.6, 2.0]
        /// How far a flicked item goes (3D, Dec 2026), furthest first.
        /// Shorter (Dec 2026: "not launch the item so far").
        static let flingDistances: [Double] = [1.6, 1.3, 1.05]
    }

    enum Perks {
        /// Invisibility (Nov 2026): how long a hit shows an invisible player's
        /// outline to everybody, how close a bot has to be to notice one
        /// anyway, and how often an unseen player gives off a glint. Heath:
        /// "invisible from enemy players except for a slight sparkle
        /// occasionally... When hitting an invisible player their silhouette
        /// should appear temporarily (just while they are hit)".
        static let revealTime: Double = 0.6
        static let spotRange: Double = 1.5
        /// 1.1 -> 1.9 (Nov 2026): Heath, "there needs to be less sparkle".
        static let sparkleInterval: Double = 1.9

        /// How long a perk runs.
        ///
        /// Nine seconds, down from twelve and fifteen, and the cut is the price of
        /// putting all four powers in one bottle. A perk is now the strongest thing
        /// you can be holding, and the answer to "how do you keep that fair" is
        /// time rather than strength - a short window you have to spend well reads
        /// as a decision, where a long weak one reads as a status effect you
        /// happened to be wearing.
        ///
        /// Seven, down from nine, and still the same for all four. Nine was written
        /// as "about one fight at this game's ranges", and that was true of a fight
        /// you walk into knowing it is coming - most of them are shorter, and the
        /// back half of a nine-second perk was routinely spent walking around
        /// powered up with nobody to use it on. Seven is the fight and not the walk
        /// away from it.
        ///
        /// It matters more now there are four of them and they turn up half again
        /// as often: the moment should stay a moment.
        static let duration: Double = 7

        /// Seconds between portions of health.
        ///
        /// Portions, not a trickle, for the third time in this project and the same
        /// reason as home recovery and gas damage: every point of healing makes the
        /// screen react, so sixty a second is not a warm glow, it is a strobe.
        ///
        /// A second flat now rather than 1.25. Over a nine-second perk that is nine
        /// beats instead of seven, and beats are what makes healing legible - the
        /// bar has to visibly step up often enough that you can tell it is the perk
        /// doing it and not luck.
        static let tickInterval: Double = 1

        /// Share of a full health bar handed back per beat.
        ///
        /// 5% seven times is about 35% of a bar across the perk, against the 78%
        /// the old regeneration paid over fifteen seconds. Barely more than one medkit,
        /// on purpose: this is no longer the whole item, it is one quarter of it,
        /// and it now arrives alongside thicker skin, which is the same defence
        /// bought twice. Stacked at the old rate the two together simply refused to
        /// let a fight resolve.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Disco heal 0.05 -> 0.08 a second.
        static let healPortion: Double = 0.08

        /// How much faster you move.
        ///
        /// Down from a third again to about a fifth. Enough to be the reason you
        /// reach the wall first or break off a fight you are losing, and no longer
        /// enough to make everyone else look like they are standing still - which
        /// is what a third again looked like once it came free with the damage.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Disco speed 1.22 -> 1.3.
        static let speedBoost: Double = 1.3

        // MARK: - The three that each do one thing
        //
        // Every one of these is ABOVE the disco ball's version of the same power,
        // which reads backwards for the weaker item and is the point. A single that
        // is worse at its one job than the item which also does three others is
        // strictly dominated - no situation makes finding it good news - and an
        // item nobody is pleased to find is exactly what the old four-perk version
        // was. Less overall, better in its lane.
        //
        // Modestly above, though. Far enough that the right tool is worth reaching
        // for, near enough that the disco ball is still the one you hope for.

        /// A fifth again becomes a third again. Speed on its own has to be worth
        /// drinking for the chase or the escape alone, with no shots or health
        /// behind it - and at 1.22 it was not, it was a bonus attached to a better
        /// item rather than a reason to pick a bottle up.
        static let soloSpeedBoost: Double = 1.32

        /// 1.45, up from 1.35: a third again was barely felt next to the disco
        /// ball's quarter. Now it is close to half again - over seven seconds,
        /// about one and a half extra hits landed in a close fight.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Strength 1.45 -> 1.6.
        static let soloDamageBoost: Double = 1.6

        /// 9% a beat, up from 7%, so about 63% of a bar across the perk against
        /// the disco ball's 35%. Still short of the 78% the old regeneration paid,
        /// which arrived alongside thicker skin; this one does not.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Regeneration 0.09 -> 0.13 a second.
        static let soloHealPortion: Double = 0.13

        /// The share of each hit that still lands while resistance runs - four
        /// tenths shrugged off. Below the disco ball's 0.72, for the same reason
        /// every single beats it at its one job.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Resistance 0.6 -> 0.5 (half damage).
        static let soloDamageTaken: Double = 0.5

        /// How much harder your shots hit.
        ///
        /// Down from two fifths to a quarter. At mid tiers that is still often a
        /// shot fewer to a kill, which is the whole point of it, but it no longer
        /// combines with the resistance below to win a duel outright against
        /// somebody playing better than you.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Disco damage 1.25 -> 1.4.
        static let damageBoost: Double = 1.4

        /// The share of incoming damage you still take.
        ///
        /// Everything, not only bullets - a bomb that goes off beside you, a lungful
        /// of gas. "Resistant to bullets" is what it is FOR, but a perk that let a
        /// blast through at full strength would be a perk with a footnote, and the
        /// only way anybody would ever learn the footnote is by dying to it.
        ///
        /// 0.72, up from 0.6. On its own, 0.6 was a duel-winner; arriving with the
        /// healing, the speed and the damage it was a different game for twelve
        /// seconds. The rule of thumb across all four of these numbers is that
        /// every one of them had to become something you NOTICE rather than
        /// something you win with, because you get all four.
        /// Nov 2026 power-up pass: Heath, "it should feel good to use a power
        /// up... Don't make it too OP". Disco damage taken 0.72 -> 0.6.
        static let damageTaken: Double = 0.6

        // MARK: - The Mythical Disco Ball (Dec 2026)
        //
        // Every power, and each one past even the single that does only that -
        // see Perk.ultimate. The same seven seconds as the rest: it is stronger,
        // not longer. Rare enough (Loot.ultimateWeight) that this is a moment,
        // not a habit.

        /// Faster than Swiftness (1.32).
        static let ultimateSpeedBoost: Double = 1.4
        /// Harder than Strength (1.6).
        static let ultimateDamageBoost: Double = 1.8
        /// Tougher than Resistance (0.5): two fifths of every hit lands.
        static let ultimateDamageTaken: Double = 0.4
        /// Quicker than Regeneration (0.13 a beat).
        static let ultimateHealPortion: Double = 0.16
    }

    enum SupplyDrop {
        /// When the first one lands, as a share of the match. Past half way, so
        /// it lands on a map where everybody has gear worth fighting with and a
        /// base worth leaving for a minute.
        /// 0.55 -> 0.2 (Nov 2026) with Match.duration 240 -> 0.25: the first
        /// drop lands a minute in, then every `interval`.
        /// 0.25 -> 0.45 (Nov 2026): Heath, "They should spawn later in the
        /// game, not so early" - about 85s in now, when there is gear worth
        /// fighting with and fewer people left to share it.
        static let firstAt: Double = 0.45

        /// Seconds between drops after the first, and how many a match gets.
        /// Three over the back 45%: one every forty-five seconds or so, so there
        /// is nearly always one to go and fight over in the closing minutes.
        /// 3-minute matches (Oct 2026): 45 -> 27.
        /// 2-minute matches (Oct 2026): 27 -> 18.
        /// 18 -> 10 (Nov 2026, 3x faster) -> 75 (Nov 2026): "there are too many
        /// supply drops" - three landed ten seconds apart. Now one about every
        /// minute and a quarter.
        /// 75 -> 50 and 3 -> 5 (Nov 2026): "increase the supply drops appearing
        /// as well making them a bigger part of the game... dont overdo it".
        /// About 48s in, then every 50s: one is nearly always on its way, and
        /// never two landing on top of each other.
        /// 50 -> 45 (Nov 2026), with the later start: the same five fit.
        static let interval: Double = 45
        static let maxDrops = 5

        /// Seconds a drop is locked after it lands. Long enough for everybody who
        /// saw it come down to get there - which is the point: the countdown is
        /// what turns a crate into a fight.
        /// 3-minute matches (Oct 2026): 20 -> 12.
        /// 2-minute matches (Oct 2026): 12 -> 8.
        /// 2.5-minute matches (Oct 2026): 8 -> 10.
        /// 10 -> 6 (Nov 2026, 3x faster).
        /// 6 -> 9 (Nov 2026): at six seconds only a bot already close could
        /// get there in time, so drops were often "basically free".
        /// 9 -> 11 (Nov 2026): Heath, "Supply drops should feel very
        /// contested" - long enough for the far side of the map to arrive.
        static let unlockTime: Double = 11

        /// Where they may land: within this share of the map's half-width of the
        /// middle, which is the contested ground, and at least this many tiles
        /// clear of every base, so nobody gets one delivered to their doorstep.
        /// 0.62 -> 0.5 (Nov 2026): nearer the middle, so everybody is about
        /// as far from it as everybody else - contested.
        static let spread: Double = 0.5
        static let baseClearance: Double = 5
        /// And not on top of an earlier drop still waiting to be opened.
        static let dropSpacing: Double = 12

        /// What opening one pays, on top of the gear. More than a rare crate by a
        /// distance - you usually have to win a fight to get your hands on it.
        static let score = 50
        /// REDUCED (token pass): 8 -> 5 - the gear is the prize.
        static let tokens = 5

        /// What is inside: ONE item, always a Mythical or Cosmic helmet or
        /// blaster. Cosmic is the rarer half.
        static let loot: [(pickup: Pickup, weight: Int)] = [
            (.item(.helmet(.mythical)), 35),
            (.item(.helmet(.cosmic)),   15),
            (.item(.blaster(.five)),    35),
            (.item(.blaster(.six)),     15),
            // Fireworks (Nov 2026): one of the two places they come from -
            // see GameConfig.Fireworks. About one drop in five.
            (.item(.fireworks),         25),
            // The Mythical Disco Ball (Dec 2026): about one drop in eight, where
            // unlocked - see Perk.ultimate.
            (.item(.perk(.ultimate)),   18)
        ]

        /// How far a bot will go to contest a LOCKED drop, in tiles. An open one
        /// pulls bots from anywhere - see AIBrain.supplyWorthContesting.
        /// 40 -> 50 (Nov 2026, bot looting): "chase supply drops". Drops land
        /// near the middle, so this now reaches from almost every base.
        /// 50 -> 64 (Nov 2026): the whole map comes for a locked drop -
        /// "very contested".
        static let botInterest: Double = 64

        /// Inside this, a bot simply runs in and takes an open drop - it will not
        /// stop to fight, even under fire. The hot-commodity rule. Only for a bot
        /// that is first in line - see botBeatenBy.
        static let botGrabRange: Double = 12

        /// Within this of a drop, in tiles, every enemy is a rival for it. A bot
        /// here fights anybody it can see, whatever they are wearing, because
        /// whoever is left standing when it opens is whoever gets it.
        static let botContestRadius: Double = 12

        /// How far from a LOCKED drop a bot waits, in tiles. It circles at this
        /// distance rather than standing on the crate, so a crowd forms a ring
        /// with sight lines across it instead of a huddle.
        static let botHoldRadius: Double = 5

        /// Seconds left on the lock when waiting bots stop circling and move in.
        static let botMoveInAt: Double = 2.5

        /// How much nearer an enemy has to be to an open drop, in tiles, before a
        /// bot stops running for it and shoots them instead. Running at a crate
        /// somebody else will reach first just hands it to them.
        static let botBeatenBy: Double = 2
    }

    enum Loot {
        /// Helmets and blasters at or below your own rung stay on the ground
        /// (Dec 2026, "temporarily, i may change this"). False takes them as
        /// spares again.
        static let leavesWorseGear = false   // Dec 2026: "make it so we can pick up helmets and blasters again"
        /// Helmets and blasters out of crates, against everything else
        /// (Dec 2026: "less blasters and helmets in general spawning (junk)").
        /// Chests and the shop are untouched.
        /// 0.5 -> 0.9 now junk is turned into the next rung (Dec 2026).
        static let gearWeight: Double = 1.9   // 0.9 -> 1.25 -> 1.6 -> 1.9 (Dec 2026)
        /// Crate mix (Dec 2026: "there needs to be more healing and less walls
        /// again, it feels like there are walls everywhere and its junk ...
        /// more pvp items like bombs and power ups. More attacking items make
        /// the game more fun over defensive"): healing, power-ups and
        /// throwables up, Walls and reinforcements down (the shop has them),
        /// traps down.
        static let healWeight: Double = 1.6
        /// How hard a crate leans when you need something, or have plenty of
        /// it (Dec 2026) - see LootSystem.needs.
        static let needMore: Double = 1.8
        static let needLess: Double = 0.55
        /// Spikes, turrets and kiosks in crates (and shelves), by how much room
        /// the base has for them (Dec 2026) - see LootSystem.defenceNeeds.
        static let defenceNone: Double = 3.0
        static let defenceSome: Double = 1.6
        static let defenceFull: Double = 0.1
        static let perkWeight: Double = 2.0
        static let attackWeight: Double = 1.4
        static let wallWeight: Double = 0.35
        static let trapWeight: Double = 0.35
        /// Walls and reinforcements as a share of a crate, by what the
        /// opener's base needs (Dec 2026: "spawn the walls decently commonly
        /// until they arent as necessary ... once raided, bring in the walls
        /// again ... priority based and dynamic") - see LootSystem.buildShares.
        /// Building (no base, or holes after a raid): Walls from wallsShareMin,
        /// plus wallsSharePerBlock for every block still missing beyond what
        /// you carry, up to wallsShareMax. Whole with plain blocks left:
        /// reinforcements the same way. Carrying enough already, or nothing
        /// left to do: the trickle shares. Everything else in the crate keeps
        /// its proportions in what is left.
        static let wallsShareMin: Double = 0.2
        static let wallsSharePerBlock: Double = 0.015
        static let wallsShareMax: Double = 0.42
        static let reinforceShareMin: Double = 0.14
        static let reinforceSharePerBlock: Double = 0.012
        static let reinforceShareMax: Double = 0.34
        /// Reinforcements while still building (they fill holes too).
        static let reinforceWhileBuilding: Double = 0.04
        /// Not needed right now (carrying enough, or all done).
        static let wallsTrickle: Double = 0.025
        static let reinforceTrickle: Double = 0.02
        /// Walls, and reinforcements, in the crates a person opens once their
        /// flag is gone, one in a hundred each (Dec 2026: "once the players
        /// flag gets lost, really reduce the spawns of walls by a lot from
        /// lootboxes, they are junk"). A base with no flag has little left to
        /// defend, and its holes were asking for Walls in nearly half of them.
        static let flaglessWallShare: Double = 0.01
        /// How often helmets and blasters come out of crates YOU open, as a share
        /// of the table's weight (Nov 2026). Heath: the player upgrades much
        /// faster than the bots. 0.8 is a fifth less gear. Not on Easy. See
        /// AI.crateGearBoost for the bots' side.
        /// 1.0 -> 0.5 (Dec 2026: "reduce the number of helmets and blasters
        /// that spawn"): fewer, and each is still one you can wear.
        static let playerGearShare: Double = 0.5   // 0.8 -> 1.0 -> 0.5

        /// Late-game catch-up for YOUR crates (Nov 2026). Heath: "gear is a bit
        /// better late game, like easier to get some better loot towards the
        /// end. dont make it too overpowered though... as the enemies all get
        /// good gear". From lateGearFrom of the match to lateGearFull, your
        /// share of gear climbs from playerGearShare to lateGearShare, and gear
        /// you find gets up to lateRungUpChance of being a rung better - capped
        /// at Legendary and Blaster 4 (rareGearCap), so Mythical and up still
        /// come from supply drops, raid chests and the shop. Behind the bots
        /// still in (by behindBy rungs of helmet plus blaster, against their
        /// average) adds behindRungUpBonus on top. On every difficulty.
        static let lateGearFrom: Double = 0.5
        static let lateGearFull: Double = 0.85
        static let lateGearShare: Double = 0.6   // 1.1 -> 0.6 (Dec 2026)
        static let lateRungUpChance: Double = 0.15
        static let behindBy: Double = 1.5
        static let behindRungUpBonus: Double = 0.1

        /// How far into the late ramp the match is, nought to one.
        static func lateGear(at progress: Double) -> Double {
            min(1, max(0, (progress - lateGearFrom) / max(0.01, lateGearFull - lateGearFrom)))
        }

        /// TESTING ONLY (Nov 2026) - set back to false before release. While
        /// true, Invisibility is in every match whatever your level, and turns
        /// up in crates invisibilityTestBoost times as often as a normal single
        /// power-up. Heath: "for testing, make invisibility perks common".
        static let testingInvisibility = false
        static let invisibilityTestBoost = 6

        /// Foam bombs for everybody whatever their level, while they are being
        /// tried out (Nov 2026). Set false to put them behind level 25.
        // Off (Dec 2026: "items that havent been unlocked shouldnt spawn in
        // the game before they are unlocked ever").
        static let testingFoam = false

        /// Spikes for everybody whatever their level, while they are being
        /// tried out (Nov 2026). Set false to put them behind level 3.
        static let testingSpikes = false

        /// Fireworks for everybody whatever their level, while they are being
        /// tried out (Nov 2026). Set false to put them behind level 49. Where
        /// they come from is not changed: raid chests and supply drops only.
        static let testingFireworks = false

        /// While testing, fireworks also turn up in ordinary crates at this
        /// weight, and raid chests and supply drops get it added on (Nov 2026):
        /// Heath, "make them really common for testing". About one crate in
        /// six. Set to 0 to leave them only where they normally are. Back to 0
        /// (Nov 2026): Heath, "make the fireworks rare again".
        static let fireworksTestWeight = 0
        /// How much commoner they are while testing. 4 -> 1 (Nov 2026): Heath,
        /// "make the foam bombs a regular rarity... a bit rarer than the stink
        /// bombs". Normal weights are in LootTable and Chest.stockTables.
        static let foamTestBoost = 1

        /// How much of its band's bomb weight an ORDINARY crate keeps (Nov 2026,
        /// flags), climbing through the match: roughly 1 crate in 30 is a bomb
        /// early and 1 in 15 late (a guess from the band weights). Purple crates keep it all. Heath: "bombs
        /// should be slightly more common for the player... especially as the
        /// game progresses. dont just happy trigger bombs everywhere".
        ///
        /// Then "bombs are way too common now, especially early game": none at
        /// all from ordinary crates before ordinaryBombFrom of the match (60s
        /// of the 240s pacing), then climbing from ordinaryBombEarly to
        /// ordinaryBombLate by the end of it. Was 0.15 -> 0.5 from the start.
        static func ordinaryBombShare(at progress: Double) -> Double {
            guard progress >= ordinaryBombFrom else { return 0 }
            let along = min(1, (progress - ordinaryBombFrom) / max(0.01, 1 - ordinaryBombFrom))
            return ordinaryBombEarly + (ordinaryBombLate - ordinaryBombEarly) * along
        }
        static let ordinaryBombFrom: Double = 0.25
        /// 0.05 / 0.25 -> 0.12 / 0.4 (Dec 2026: "bombs are a little too hard
        /// to find ... enemies are raiding but me as the player feels like im
        /// not at that level yet").
        static let ordinaryBombEarly: Double = 0.16
        static let ordinaryBombLate: Double = 0.4
        /// Crates you open lean further to bombs than a bot's (Dec 2026) -
        /// bots have their own supply (AISystem.resupply).
        static let playerBombBoost: Double = 3.2   // 1.6 -> 2.2 -> 2.7 -> 3.2 (Dec 2026)

        /// Rare crates (Nov 2026): Heath, "rare lootboxes should also only spawn
        /// on arcade sites and be more rare... I want rarer loot to feel rare
        /// and meaningful". One spot by each map arcade (GeneratedMap.rareSites).
        /// The first crate at each lands rareSiteFirst seconds in, the next
        /// site rareSiteStagger later, and each comes back rareSiteRespawn
        /// seconds after it is opened. With four machines that is about ten a
        /// match, against twenty-odd before, and always in a known, contested
        /// place. Ordinary crates are never rare now, so rareChance, rareCap and
        /// startingRareShare are no longer used.
        /// 20 / 10 / 45...65 -> 10 / 5 / 25...35 (Nov 2026, 3x faster) ->
        /// 30 / 15 / 60...90 (Nov 2026): "rare lootboxes are spawning too
        /// often". And never more than rareSiteCap standing at once.
        /// 30 / 15 / 60...90, one at once -> 20 / 8 / 40...60, three at once
        /// (Dec 2026): "at these interesting locations, spawn rare lootboxes
        /// commonly". There are about seven sites now - see
        /// MapFactory.rareSpots.
        static let rareSiteFirst: Double = 20
        static let rareSiteStagger: Double = 8
        static let rareSiteRespawn: ClosedRange<Double> = 40...60
        static let rareSiteCap = 3

        /// How many rungs a rare crate lifts the gear it rolls (Nov 2026). Was
        /// one; two makes a rare crate the best thing on the map rather than a
        /// slightly better crate. Still at least blue either way.
        /// 2 -> 1 (Nov 2026), with rareGearCap: two rungs and a blue floor made
        /// a rare crate hand out Legendary and Mythical from the first minute,
        /// better than any raid. Heath: "the lootboxes / rare lootboxes
        /// shouldnt feel as rewarding as raids".
        static let rareRungs = 1

        /// The best gear a rare crate can give (Nov 2026). Mythical and Cosmic
        /// come from raiding chests - see Chest.stockTables.
        static let rareGearCap: Rarity = .legendary

        /// Lootboxes scattered across the map.
        /// The share of purple crates that are a bomb - the ONLY crates that hold
        /// one (see LootTable.plain). A share rather than a weight, so it is the
        /// same at level 1 as at level 50 however much else the crate can hold.
        ///
        /// One in five: somewhat common, level with the power-ups and a little
        /// under the gear, so a purple crate is a bomb often enough to be the
        /// place you look for one and rarely enough that it is not what the crate
        /// is for.
        ///
        /// 0.25 now, one in four - a touch more after playtesting.
        static let rareBombShare: Double = 0.25

        /// How much likelier a power-up is in a purple crate than its band says.
        /// Three times: about one purple crate in six is a power-up.
        /// 3.0 -> 2.0 (Nov 2026): power-ups move towards raid chests.
        static let rarePerkBoost: Double = 2.0   // with the crates' perk rows up 1.6x (Nov 2026)

        /// And gear (which a purple crate then bumps a rung - see
        /// LootTable.upgraded). One and a half: about a third of purple crates.
        /// 1.5 -> 1.25 (Nov 2026), with rareGearCap.
        static let rareGearBoost: Double = 1.25

        /// The most bombs that may be lying on the ground at once.
        ///
        /// Late in a match every bot is carrying one and dying often, so death
        /// drops alone used to carpet the map. At the cap, crates roll without the
        /// bomb row and bodies drop none; once one is picked up or expires, they
        /// come back.
        static let maxLooseBombs = 2

        /// How much likelier a crate is to hand out a just-unlocked item - see
        /// Unlocks.featured. Twice, so it turns up a few times in the matches
        /// after it unlocks without crowding out everything else.
        static let featuredBoost: Double = 2.0

        /// How many stink bombs a crate hands out when it rolls one. Matches
        /// ItemType.maxStack for a stink bomb, so a crate fills one slot.
        static let stinkBombsPerCrate = 2

        /// How heavily a machine sits in a rare crate's table.
        ///
        /// Better than one rare crate in four now, with rare crates at one in eight
        /// - so a match turns up three or four machines between eight teams, where
        /// it used to turn up one.
        ///
        /// This has been raised twice and the reasoning changed the second time.
        /// Scarcity was originally the point: the most valuable thing anybody can
        /// own, one or two on the map, a story when you found one. What playing it
        /// showed is that a machine is not really a PRIZE, it is furniture - it is
        /// the thing that makes a base worth breaking into, and at one or two a
        /// match seven bases out of eight had nothing in them but a chest somebody
        /// had already emptied. Raiding needs somewhere to raid more than machines
        /// need to be rare.
        ///
        /// Four or five is still not one each. Whoever has one has something worth
        /// defending, everybody else has somewhere worth going, and that gap is the
        /// part that matters.
        /// 150, and it is no longer the only source - see the arcade rows in the
        /// ordinary mid and late bands. Between them a map turns up about four and
        /// a third machines for eight teams, against one and a half before, so most
        /// bases have one by the end and none of them start with one.
        ///
        /// Still worth being the rare crate's headline. Whoever opens one gets the
        /// machine early, which is the whole difference between owning the economy
        /// and catching up with it.
        ///
        /// Trimmed to 120 alongside the mini, with bases now capped at two machines:
        /// a machine should be something you are pleased to find, not something
        /// every crate run turns up.
        static let rareArcadeWeight = 120

        /// And how heavily a MINI sits in an ordinary one.
        ///
        /// Against band totals of 338 down to 315 once the perks are in, twenty-six
        /// is about one crate in thirteen - and a shade likelier late than early,
        /// because the bands shrink while this does not.
        ///
        /// Over the twenty-odd crates somebody opens that is roughly one and a half
        /// a match. Deliberately a number you can count on rather than a number you
        /// hope for: the cabinet is the prize and stays behind a rare crate, and
        /// this is the thing that makes a base an economy instead of a lottery
        /// ticket. A base with no machine in it has nothing to defend and nothing
        /// worth breaking into, and that used to be seven bases out of eight.
        ///
        /// Down to 20 - about one crate in sixteen, a little over one a match.
        static let miniArcadeWeight = 20

        /// A turret, out of any crate, a little rarer than a mini machine.
        ///
        /// Rarer because it is worth more to a base than a mini - it keeps the other
        /// things in it safe - and because the bots are handed one on seal three
        /// times in four already. At 20 against the mini's 26 it is about one crate
        /// in seventeen, a little over one a match: enough that most players will
        /// find one, few enough that a second is a decision about whether to double
        /// up or carry it for later.
        ///
        /// Now a Mythical (purple) find, and weighted like one: 9, about one crate
        /// in thirty-five - roughly one every other match for somebody opening
        /// crates steadily. Bots still get theirs on seal, so this is what makes a
        /// turret in YOUR base something you earned.
        ///
        /// By match progress since Dec 2026, commonest early: Heath, "Spikes and
        /// base defenses need to be accessible earlier". About one crate in
        /// fifteen in the first third, when a base most needs one, falling back
        /// to the old rate late on.
        static func turretWeight(at progress: Double) -> Int {
            switch progress {
            case ..<0.35: return 22
            case ..<0.70: return 14
            default:      return 9
            }
        }

        /// Share of crates on the map that are the good ones.
        ///
        /// One in eight. At one in six they were everywhere, and a thing you see
        /// constantly is not rare however it is drawn - the glow stopped meaning
        /// anything within a minute. At one in fourteen, where this began, a whole
        /// match turned up under one machine between eight players and the economy
        /// those machines drive never started. One in eight is the closest this can
        /// sit to "everywhere" while a glowing crate is still worth changing
        /// direction for: a map of forty holds five.
        ///
        /// Rolled per crate rather than counted out, so no two maps hold the same
        /// number.
        ///
        /// SUPERSEDED by startingRareShare, rareChance and maxRareCrates. Kept for
        /// reference.
        static let rareShare: Double = 0.125

        /// Share of crates that start the match rare: about one in fourteen, two or
        /// three on a map of forty. Enough that there is something purple to go for in the
        /// opening, few enough that it is still a find.
        static let startingRareShare: Double = 0.07

        /// The chance a crate comes back RARE when it respawns, by how far the
        /// match has run.
        ///
        /// Rare crates are an event now rather than a feature of the map: none in
        /// the opening, a trickle from the middle on, a few more towards the end
        /// when the gear inside matters most. Rolled per respawn with the world's
        /// generator, so a seed replays.
        static func rareChance(at progress: Double) -> Double {
            guard progress >= rareFrom else { return 0 }
            let along = min(1, (progress - rareFrom) / (1 - rareFrom))
            return rareChanceEarly + (rareChanceLate - rareChanceEarly) * along
        }
        ///
        /// Loosened after the first pass - none until 30%, 3% rising to 10%, at
        /// most three - which left whole matches with barely one in sight. Now:
        /// from 15%, 10% rising to 22%, at most four; about three in the
        /// opening map.
        static let rareFrom: Double = 0.15
        ///
        /// 12% rising to 34% now (Oct 2026), from 10% to 22%: purple crates are
        /// the only crates with bombs in them, and late in a match there were not
        /// enough of them about for the raiding the end of a match is for.
        static let rareChanceEarly: Double = 0.12
        static let rareChanceLate: Double = 0.34

        /// The most rare crates standing on the map at once, so a lucky run of
        /// respawns cannot carpet the map with them.
        static let maxRareCrates = 4

        /// The same cap in the last stretch of a match, where it rises so the
        /// higher late chance above is not simply held back by it.
        static let maxRareCratesLate = 6
        static let rareCapRisesAt: Double = 0.6

        static func rareCap(at progress: Double) -> Int {
            progress >= rareCapRisesAt ? maxRareCratesLate : maxRareCrates
        }

        /// How heavily ONE of the three plain power-ups sits in a crate's table,
        /// by how far the match has run.
        ///
        /// Written as the weight itself rather than a base to be multiplied. It used
        /// to be one number that both this and the disco ball were scaled off, which
        /// worked while they wanted the same curve and stopped working the moment
        /// they did not: the singles needed to climb and the disco ball needed to
        /// hold still, and a shared base cannot do both without a fudge factor that
        /// falls as the base rises. Two curves, two functions, each number the thing
        /// it actually is.
        ///
        /// 7 / 9 / 12, down a fifth from the 9 / 12 / 15 these were first set to.
        /// That first pass was solved against fourteen crates a match, which is what
        /// an ordinary player opens; somebody who knows the map opens twenty to
        /// twenty-five, and at the old weights that put two and a half to nearly
        /// three singles in their hands - often enough that having one stopped being
        /// a thing that happened and started being a state you were usually in.
        ///
        /// The figures now. The three together are 6.2% of an early crate and 12.5%
        /// of a late one, which is 1.2 a match for an ordinary player and 1.8 to 2.2
        /// for somebody opening everything they walk past. So you reliably meet one,
        /// often two, occasionally three - rare enough to be a find, common enough
        /// to have an opinion about which of the three you would rather have, which
        /// is the entire reason there are three.
        ///
        /// Still well above where this started. The original 5 / 6 / 7 came out at
        /// 0.96 a match, the wrong side of one, and most matches had none at all - a
        /// power-up you meet less than once is a mechanic nobody plans around.
        ///
        /// The climb across the match is the part that has not moved: twice as
        /// likely late as early, against a little over half again before any of
        /// this. Seven seconds of faster feet is worth more in a late fight than an
        /// early one, and late is when the match is being decided and a crate needs
        /// to be able to change something.
        static func singlePerkWeight(at progress: Double) -> Int {
            // Per single, and there are four now rather than three - so each was
            // trimmed to keep the singles' total where it was (20 / 28 / 36
            // against 21 / 27 / 36). Resistance is a new kind of power-up, not more
            // power-ups.
            //
            // Tried at 7 / 10 / 12 (Oct 2026) and they were everywhere. Bots get
            // their extra power-ups from AI.cratePerkBoost instead, so the
            // player's crates stay as they were.
            //
            // 5 / 7 / 9 -> 9 / 11 / 13 (Nov 2026), with the disco ball below:
            // Heath, "power ups need to be more common because they make
            // gameplay interesting". About one crate in seven early and one in
            // five late, from one in eleven and one in seven.
            switch progress {
            case ..<0.35: return 9
            case ..<0.70: return 11
            default:      return 13
            }
        }

        /// The same, for the disco ball.
        ///
        /// Deliberately flat where the singles climb, and these numbers are chosen
        /// to hold its ABSOLUTE rate still - about 0.19 a match, exactly what it was
        /// before the singles moved - rather than to hold some ratio against them.
        /// The table grows underneath it as the singles get heavier, so standing
        /// still here is a weight rise of its own.
        ///
        /// It is the one power-up that ends a fight by itself, and "rarer than it
        /// was" was never the ask. Everything the change handed out went to the
        /// singles that each do one thing.
        ///
        /// Up one in every band (from 4 / 4 / 5) when it came back, the smallest
        /// step these weights take: about a fifth to a quarter likelier, so it
        /// turns up a little more often without becoming the usual find.
        static func overdriveWeight(at progress: Double) -> Int {
            switch progress {
            // 5 / 5 / 6 -> 7 / 8 / 9 (Nov 2026) - see singlePerkWeight.
            case ..<0.35: return 7
            case ..<0.70: return 8
            default:      return 9
            }
        }

        /// The Mythical Disco Ball in a crate (Dec 2026): never in the first
        /// third of a match, then about a fifth as often as the disco ball. It
        /// is the ultimate power-up, so finding one should be a moment - raid
        /// chests and supply drops are where it mostly turns up.
        static func ultimateWeight(at progress: Double) -> Int {
            switch progress {
            case ..<0.35: return 0
            case ..<0.70: return 1
            default:      return 2
            }
        }

        /// Thirty-four, down from forty-two with the map. Density is held flat on
        /// purpose, so shrinking the map is a change to how FAR things are and
        /// not to how much there is - a fifth fewer crates on a fifth less
        /// ground. What does change is that eight people are now competing over
        /// thirty-four of them instead of forty-two, which is the contest the
        /// smaller map was for.
        /// 34 -> 24 -> 20 (Nov 2026): Heath wants fewer crates, so loot is
        /// something you fight over rather than trip over.
        /// 20 -> 18 (Dec 2026) with the 52-tile map, density held.
        /// 18 -> 15 (Dec 2026) with the 48-tile map and six players.
        /// 15 -> 14 (Dec 2026) with the 46-tile map.
        /// 14 -> 20 -> 28 (Dec 2026: "spawn more lootboxes").
        /// 28 -> 31 (Dec 2026) with the round map, density held.
        static let lootboxCount = 31

        /// Minimum distance between two lootboxes, in tiles, so they do not cluster.
        static let lootboxSpacing: Double = 3.0   // 3.5 -> 3.0 so 28 fit

        /// The crate's footprint, in tiles. Matches the art's proportions
        /// (704 x 474), and LootboxRenderer draws the sprite at exactly this size.
        static let lootboxSize = Vec2(x: 0.95, y: 0.64)

        /// How far past your own hitbox you can reach to open a crate. Small,
        /// because a solid crate means you are already touching it.
        static let openReach: Double = 0.3

        /// How long a drop lies on the ground before it disappears.
        ///
        /// Short on purpose: it keeps the map from silting up with everything
        /// anybody ever dropped, and it puts a clock on a kill - the helmet you
        /// just knocked off somebody is only yours if you go and get it.
        ///
        /// Thirteen rather than ten, because ten was a clock on the WRONG thing.
        /// A kill usually arrives in the middle of a fight with somebody else, and
        /// the three seconds spent finishing that fight were coming out of the time
        /// left to collect - so the reward for winning a hard fight was routinely
        /// expiring while it was still being won.
        static let itemLifetime: Double = 13

        /// How long before that it starts flashing, so nobody watches a drop
        /// vanish without warning.
        static let itemWarningTime: Double = 4

        /// Seconds before an opened crate comes back - somewhere new since Dec
        /// 2026 (World.freshCrateTile). Without this the map is stripped bare
        /// a minute into a match.
        /// 3-minute matches (Oct 2026): 45 -> 27.
        /// 2-minute matches (Oct 2026): 27 -> 18.
        /// 18 -> 10 (Nov 2026, 3x faster).
        static let respawnDelay: Double = 7   // 10 -> 7 (Dec 2026)

        /// The least distance, in tiles, between where a crate was opened and
        /// where it comes back (Dec 2026: "Lootboxes should spawn more
        /// randomly, it seems they have set positions").
        static let respawnMoveAway: Double = 8
    }

    enum Chest {
        /// How many items burst out of somebody else's chest when it is cracked.
        ///
        /// A raided chest is not opened, it is BROKEN - see ChestSystem.crack. So
        /// this is not "how much can you carry away", it is how much of what was in
        /// there survives being smashed. The rest is gone, for the same reason a
        /// lootbox does not leave a pile: a container that gave up everything would
        /// make one raid worth four crates and turn the rest of the map into
        /// scenery.
        ///
        /// Three, up from two, and what comes out is now the BEST three rather
        /// than the first three - see ChestSystem.crack.
        ///
        /// Those two changes together are most of "a raid should be worth making".
        /// A chest is 3 or 4 items and a quarter of the table is gear, so two items
        /// off the front meant a raid handed you two bandages more often than not.
        /// Taking the best of what is in there is also just what a person does: you
        /// do not scoop the nearest thing out of a box you have broken open under
        /// fire, you take the helmet.
        ///
        /// Still short of what a fresh chest holds, so the victim loses more than
        /// the raider gains - which is what makes a raid an attack rather than a
        /// transfer, and is the reason defending one is worth doing.
        ///
        /// Grows with the match (Nov 2026): 3, then 4 from raidSpillGrowsAt, so a
        /// late raid pays out more as well as better. See raidSpill(at:).
        static let raidSpill = 3
        static let raidSpillLate = 4
        static let raidSpillGrowsAt: Double = 0.5

        static func raidSpill(at progress: Double) -> Int {
            progress >= raidSpillGrowsAt ? raidSpillLate : raidSpill
        }

        /// How much punishment a chest takes before it bursts.
        ///
        /// A chest is SHOT open now. It used to be a two second count that began on
        /// a tap and reset if anybody hit you, and the count was there for a good
        /// reason - before it, a raid was "walk in, tap, walk out" and the owner
        /// sprinting home always arrived too late to matter. It bought a defence
        /// window and it worked.
        ///
        /// What it cost was the raid itself. The player tapped once and then stood
        /// still for two seconds doing nothing, in the middle of the most active
        /// thing in the game, with a progress bar over their head - and one bullet
        /// sent it back to nothing, so in any contested raid the bar was pure
        /// frustration and never finished. Health buys the same window and spends
        /// it on something to DO. It is also the language the board already speaks:
        /// arcades are shot apart, and a chest that works the same way needs no
        /// explaining.
        ///
        /// 170, which is 3.1 seconds of a starting blaster, 1.8 of a Blaster 3 and
        /// 1.1 of a Blaster 5. Wider than the flat two seconds it replaces, and
        /// deliberately: the gear you raided for should make the next raid quicker.
        /// The bottom of that range is still long enough for somebody who heard the
        /// bomb to cross their own base and start shooting.
        ///
        /// The interrupt is gone and is not missed. Being shot at already stops you
        /// breaking a chest, because you cannot hold an aim on a box and dodge at
        /// the same time - the mechanism is now the fight rather than a rule about
        /// one.
        static let health = 170

        /// A chest left alone mends, exactly as a machine does.
        ///
        /// Without it, every chest on the map would be chipped down over five
        /// minutes by stray fire and the map would end up made of ruins nobody
        /// chose to break. The delay is the part that matters: mending only ever
        /// undoes damage nobody followed up on, so breaking a chest stays something
        /// you commit to rather than an errand you run in instalments.
        ///
        /// Quicker to come back than a machine, because there is so much less of
        /// it: four seconds of quiet and then a seventh of the box a second, so an
        /// abandoned chest is whole again about eleven seconds after the shooting
        /// stops.
        static let mendDelay: Double = 4
        static let mendPortion: Double = 0.14
        static let mendTick: Double = 1.0

        /// What a bomb takes off one at the centre of the blast, falling away to
        /// nothing at the rim exactly as it does for a person.
        ///
        /// Damage rather than destruction, which is what a bomb does to an actor
        /// and not what it does to a machine. A bomb that burst a chest outright
        /// would hand the whole raid back to the raider: lob one through the hole
        /// you just made from outside the wall, and the defence window this is all
        /// built around never opens at all. 120 of 170 means a bomb is most of a
        /// chest and never all of it - you still have to go in.
        static let bombDamage = 120

        /// What a bot's chest is holding the moment it goes down.
        ///
        /// A shortcut, and worth being honest about which one: bots do not hoard
        /// loot over a match and deposit it, they are simply credited with having
        /// done so. The alternative was a bot walking back to its own chest often
        /// enough to fill it, and it turned out never to do that.
        ///
        /// Sized against a crate, which is worth about 17.5% of a health bar. At
        /// two or three items averaging 42 points each this is a hundred-odd points
        /// of healing plus most of a bomb - six crates or so, for a bomb spent, a
        /// wall breached and a walk into somebody's base under fire. Raise
        /// stockCount before the weights if raids feel thin; it is the blunter dial.
        /// Three or four, up from two or three. A chest is the reason to cross the
        /// map and break a wall, and two items was a thin return on a bomb, a
        /// breach and a walk under fire.
        /// 3...4 -> 4...5 (Nov 2026): raid chests are where the good loot is.
        static let stockCount: ClosedRange<Int> = 4...5

        /// The wait after a raid, specifically.
        ///
        /// Shorter than the standing interval. A raided base should come back to
        /// life rather than be finished for the match - the first item is the one
        /// that makes it worth calling on again, and everything after it can take
        /// its time.
        ///
        /// Eleven rather than sixteen, now that a stripped chest survives instead
        /// of being destroyed. The two changes are one decision: what makes raiding
        /// keep happening is bases being worth a second visit, and both the old
        /// rules pushed the other way - one removed the chest, the other made the
        /// wait long enough that nobody would have come back for what was in it.
        /// 3-minute matches (Oct 2026): 8 -> 5.
        /// 2-minute matches (Oct 2026): 5 -> 3.5.
        static let restockAfterRaid: Double = 3.5

        /// Seconds between a raided bot chest putting one item back.
        ///
        /// Slow enough that emptying one still means something - a raider gets the
        /// lot and the next caller finds bare boards - and quick enough that the
        /// same base is worth a second visit later in a match.
        ///
        /// Halved to 14, and the honest note is that this number was never the one
        /// doing the damage: the restock clock was being reset every frame while
        /// the wall was open, so a raided chest waited a full interval AFTER the
        /// repair no matter what this said. With that fixed, 28 would have been
        /// about right - but the raid loop wants to turn over faster than that, so
        /// it is 14 and the first tick after a raid puts back two items rather than
        /// one. A robbed base is worth calling on again about half a minute later
        /// instead of ninety seconds later, which is the difference between a map
        /// with places to break into and a map of empty rooms.
        /// 3-minute matches (Oct 2026): 14 -> 8.
        /// 2-minute matches (Oct 2026): 8 -> 5.5.
        static let restockInterval: Double = 5.5

        /// The most a chest will refill itself to. Still under what a fresh one
        /// holds, so the first raid on a base is always the best one.
        /// 3 -> 4 (Nov 2026), so a late chest has four to give - see raidSpill.
        static let restockCeiling = 4

        /// What a chest holds, and it MOVES with the match.
        ///
        /// One table meant a chest raided in the last minute paid out the same
        /// opening-minute Commons as one raided in the first, so raiding got less
        /// rewarding exactly as it got harder. Four bands now, and only the GEAR
        /// rows differ between them.
        ///
        /// Two rungs per band, and the LOW one moves up with the high one. That is
        /// the difference from the first attempt at this: leaving a Common in the
        /// late table meant a raid you had planned, bombed your way into and
        /// carried out under fire could still hand you a helmet worth nothing.
        /// Every rung on offer is now a rung worth the walk at the time it is
        /// offered.
        ///
        /// The top band reaches Mythical, which the crates never do and the earlier
        /// bands never do. Cosmic stays behind the token ladder - the very top rung
        /// should be climbed rather than found - but the second-best helmet in the
        /// game being the prize for a late raid is exactly the reward the closing
        /// minutes were missing.
        ///
        /// GEAR IS UP and bandages are down, which is the other half of a raid
        /// being worth making. Gear held 34 of 138 - a quarter - and bandages held
        /// 42% on their own, so the commonest outcome of bombing a wall, walking
        /// into somebody's base and breaking their chest under fire was a couple of
        /// bandages. That is a crate, and a crate costs nothing.
        ///
        /// Bombs 3 now (Oct 2026), from 22: crates only hand them out from purple
        /// ones, and a chest that was a bomb nearly every raid undid that. A chest
        /// also gives its bomb up last - see ChestSystem.crack.
        ///
        /// 46 of 142 now (bombs trimmed from 26 to 22 so they stay a find), a
        /// third, against 42 for bandages. With three
        /// or four items in a fresh chest and the best three of them coming out,
        /// 73% of chests hand over a piece of gear, against 43% before - modelled
        /// over 200,000 chests rather than guessed at. The rest still pay in
        /// healing and bombs, which is what lets you keep raiding.
        ///
        /// Raid chests are THE place for good loot now (Nov 2026). Heath: chests
        /// "should be where the player gets better loot... not the best loot in
        /// raid chests at the start of the game, but towards the end it gets
        /// better". Five bands, each a rung or so ahead of the crates at the
        /// same point, and the top two reach past anything a crate gives
        /// (rare crates stop at Legendary - Loot.rareGearCap):
        ///   0.00  Common / Epic, Blaster 2 / 3 - about what a crate gives
        ///   0.25  Epic / Legendary, Blaster 3 / 4, more power-ups
        ///   0.50  Legendary, some Mythical, Blaster 4, some 5
        ///   0.70  Legendary / Mythical, Blaster 4 / 5
        ///   0.88  Mythical, some Cosmic, Blaster 5, some 6
        /// Power-ups in every band, rising (Nov 2026, "power ups need to be
        /// more common").
        /// Cosmic and Blaster 6 step down to Mythical and 5 until unlocked (see
        /// ChestSystem.stockRows). Healing thins out as gear takes over.
        /// Dec 2026: "there needs to be more heals in chests too as well as
        /// gear upgrades and less defensive items ... more bombs and more
        /// player upgrades and power ups and heals". Healing about x1.4,
        /// helmets and blasters about x1.4, bombs 3 -> 9, power-ups about
        /// doubled; spikes, reinforcements and Walls cut right down (the
        /// shop sells them cheaply).
        static let stockTables: [(from: Double, rows: [(item: ItemType, weight: Int)])] = [
            (0.00, [
                (.bandage, 48), (.medkit, 26), (.bomb, 9), (.stink, 10), (.foam, 5), (.popper, 18), (.spikes, 2), (.reinforce, 6), (.wall, 3),
                (.helmet(.common), 18), (.helmet(.epic), 17),
                (.blaster(.two),   18), (.blaster(.three), 17)
            ] + perkRows(single: 2, disco: 2, ultimate: 0)),
            (0.25, [
                (.bandage, 40), (.medkit, 28), (.bomb, 9), (.stink, 10), (.foam, 5), (.popper, 18), (.spikes, 2), (.reinforce, 6), (.wall, 3),
                (.helmet(.epic), 25), (.helmet(.legendary), 10),
                (.blaster(.three), 25), (.blaster(.four), 10)
            ] + perkRows(single: 6, disco: 4, ultimate: 0)),
            (0.50, [
                (.bandage, 31), (.medkit, 31), (.bomb, 9), (.stink, 10), (.foam, 5), (.popper, 18), (.spikes, 2), (.reinforce, 6), (.wall, 3), (.fireworks, 2),
                (.helmet(.epic), 11), (.helmet(.legendary), 25), (.helmet(.mythical), 7),
                (.blaster(.three), 11), (.blaster(.four), 25), (.blaster(.five), 7)
            ] + perkRows(single: 8, disco: 6, ultimate: 2)),
            (0.70, [
                (.bandage, 25), (.medkit, 34), (.bomb, 9), (.stink, 8), (.foam, 4), (.popper, 18), (.spikes, 2), (.reinforce, 6), (.wall, 3), (.fireworks, 3),
                (.helmet(.legendary), 22), (.helmet(.mythical), 18),
                (.blaster(.four), 22), (.blaster(.five), 18)
            ] + perkRows(single: 8, disco: 6, ultimate: 2)),
            (0.88, [
                (.bandage, 22), (.medkit, 34), (.bomb, 9), (.stink, 8), (.foam, 4), (.popper, 18), (.spikes, 2), (.reinforce, 6), (.wall, 3), (.fireworks, 4),
                (.helmet(.legendary), 11), (.helmet(.mythical), 25), (.helmet(.cosmic), 8),
                (.blaster(.four), 11), (.blaster(.five), 25), (.blaster(.six), 8)
            ] + perkRows(single: 10, disco: 8, ultimate: 3))
        ]

        /// Every power-up at the same weight, the disco ball at its own, and the
        /// Mythical Disco Ball at its own - none in the early bands (Dec 2026).
        /// Locked ones are dropped by ChestSystem.stockRows.
        private static func perkRows(single: Int, disco: Int,
                                     ultimate: Int) -> [(item: ItemType, weight: Int)] {
            [(.perk(.strength), single), (.perk(.speed), single),
             (.perk(.regeneration), single), (.perk(.resistance), single),
             (.perk(.invisibility), single), (.perk(.overdrive), disco)]
                + (ultimate > 0 ? [(.perk(.ultimate), ultimate)] : [])
        }

        /// The band the match is currently in.
        static func stockTable(at progress: Double) -> [(item: ItemType, weight: Int)] {
            stockTables.last { progress >= $0.from }?.rows ?? stockTables[0].rows
        }

        /// What you BUMP INTO, which is no longer the same as what you see.
        ///
        /// The drawn chest follows the artwork's shape; this does not, and the
        /// difference is deliberate. A figure is 1.72 tiles tall, so the gap between
        /// a chest and the wall behind it is the tightest space in the game - see
        /// MovementSystem.push, which exists because actors wedge in it. Shaping
        /// this box to a redrawn, taller chest took the height from 0.70 to 0.82 and
        /// closed every one of those gaps by another eighth of a tile, which put the
        /// bots straight back to standing in their own furniture.
        ///
        /// So the height is the number the wedging was solved against and the art
        /// does not get a vote in it. ChestRenderer draws the picture at its true
        /// shape, standing on the bottom of this box, and the lid overhangs by about
        /// a tenth of a tile - which is what a chest lid does.
        ///
        /// The width came down from 1.05 and can stay down: narrower only ever
        /// widens the gap it has to be walked past in. Down again from 0.95 to
        /// keep Furniture.inset clear of the tile's sides, so a chest sits in its
        /// tile rather than touching the walls either side of it.
        static let size = Vec2(x: 1 - Furniture.inset * 2, y: 0.70)

        /// How far past your own hitbox you can reach to open one. Small, because a
        /// chest is solid and you are already touching it when you are beside it.
        static let openReach: Double = 0.3
    }

    enum Arcade {
        /// Paid for blowing up somebody's machine.
        ///
        /// 5, down from 25.
        ///
        /// It was priced when a machine was a thing one or two players on the map
        /// had - "about a quarter of a match's income in one go" was the note, and
        /// that was true. Every sealed base is issued one now, so the same lump sum
        /// was payable eight times a match, and wrecking machines became 59% of what
        /// a raid was worth. A raid should pay for what you carry out of it.
        ///
        /// It is not zero, because breaking one still has to beat ignoring it. Five
        /// is a bandage - enough to be worth the seconds it costs, nowhere near
        /// enough to be the reason you came.
        static let destroyedReward = 5

        static let miniDestroyedReward = 3

        /// How far from a broken machine's middle its tokens land, in tiles.
        ///
        /// The reward is SPILLED rather than paid: it lands on the grass around
        /// the wreck, one token at a time, and whoever walks over it has it. So
        /// breaking a machine and dying before you pick anything up pays nobody
        /// but whoever gets there next - quite possibly its owner. Out past the
        /// footprint's edge, so the coins visibly fly OUT of the cabinet.
        static let spillNearest = 1.0
        static let spillFurthest = 1.9

        /// How much shooting a machine takes to break.
        ///
        /// 520, doubled, because at 260 a Blaster 6 finished one in 1.6 seconds and
        /// the whole "raiding is too easy" complaint lived in that number. The note
        /// under the old value claimed it was a deliberate act that gave the owner
        /// a window to come home and make you regret it. It was not. It was two
        /// seconds.
        ///
        ///     blaster        at 260      at 520
        ///     Blaster 1     6.6s        19.2s
        ///     Blaster 3     2.9s         8.3s
        ///     Blaster 6     1.6s         2.9s
        ///
        /// A defender twenty tiles out needs about seven seconds to get home, so
        /// this is the number that decides whether the trip is worth starting. Now
        /// it is: anybody below the top of the ladder has to commit real time,
        /// standing still, inside somebody's base, to break their machine - and a
        /// starter blaster should not be doing it at all, which nineteen seconds
        /// says clearly enough.
        ///
        /// It also restores the choice the old comment claimed and did not deliver:
        /// the seconds spent wrecking are seconds not spent on the chest, and both
        /// are on the clock the owner is walking home along.
        /// Down from 520, and the reason is the mending below rather than the
        /// number itself. At 520 a Blaster 3 needed five and a half seconds of
        /// standing still in somebody's base to break one machine, which nobody
        /// ever has; the machines were not tough, they were simply never the thing
        /// a raid had time for. At 340 it is three and a half - long enough to be a
        /// commitment, short enough to fit inside a raid you are already making.
        ///
        /// Easy to break and easy to keep, rather than hard to break and gone
        /// forever once it is: see mendPortion.
        static let health = 340

        /// A mini has noticeably less in it, and that is its main weakness rather
        /// than a rounding of its payout. Three hundred and twenty against five
        /// hundred and twenty is eleven seconds of Blaster 3 against seventeen: a
        /// raider passing through can take a mini apart on their way to something
        /// else, where a full cabinet is a decision to stand still and commit.
        static let miniHealth = 200

        /// Machines on the map. Deliberately few: an arcade you have to travel to
        /// is a place worth fighting over, one on every corner is furniture.
        ///
        /// Four rather than five. A small cut on purpose - map machines are only
        /// about six per cent of what a player earns in a match, so this is worth
        /// roughly a rung of the ladder over five minutes. It is here for the
        /// crowding rather than the economy: five on a map whose bases already sit
        /// on a ring of radius eighteen meant there was usually one within a few
        /// seconds of wherever you were standing, and a machine you stumble over is
        /// not a place worth fighting over.
        ///
        /// Six (Dec 2026: "I want there to be some more shops around the map"):
        /// in the 3D world these are the shop kiosks, and four left whole
        /// stretches of the map a long walk from one.
        ///
        /// Seven (Dec 2026: "maybe a couple more kiosks"). It said nine, but on the
        /// round map only none to two ever found room; now all seven do - see
        /// nearer.
        static let count = 7

        /// Footprint in tiles. The art measures 496 x 808 opaque pixels - a ratio
        /// of 0.61 against the 0.67 of a 2 x 3 block, close enough to sit on the
        /// grid without stretching.
        static let footprintWidth = 2
        static let footprintHeight = 3

        /// A mini is two by two. The WIDTH is shared - both machines are two tiles
        /// across, which is what lets one stand anywhere the other would and makes
        /// "swap a full one for a mini" a real choice about depth rather than a
        /// different placement puzzle.
        static let miniFootprintHeight = 2

        /// How much clear ground a machine on the MAP needs around it, in tiles.
        ///
        /// Two, not one. One ring is where a token lands; two is what makes a
        /// landed token reachable - a token on the ring with a tree or the map edge
        /// behind it is one you can see and cannot walk to. Over 3,000 generated
        /// maps this costs nothing: every map still fits all five.
        ///
        /// Machines bought and placed in a base are exempt, and have to be: a base
        /// is nine tiles across and two rings of clearance inside a wall is not a
        /// thing that exists.
        static let clearance = 2

        /// Seconds between payouts.
        ///
        /// Down from 4. Together with the sealed-base multiplier below, a machine
        /// standing behind a finished wall now pays about one token every two
        /// seconds rather than one every four - which is what turns it from a
        /// twenty-four token ornament into the reason to own a base.
        /// REDUCED (token pass): 3.2 -> 3.9. Machines were the biggest single
        /// source of tokens and let a player buy the ladder far too early.
        /// 3-minute matches (Oct 2026): 3.9 -> 2.4.
        /// 2-minute matches (Oct 2026): 2.4 -> 1.6.
        /// More tokens (Oct 2026): 1.6 -> 1.25, about 28% more from every
        /// machine - the map's and the ones in bases (miniRate scales off this).
        static let emitInterval: Double = 1.25

        /// What a shut wall is worth, as a multiplier on the interval.
        ///
        /// The LARGER half of the answer now, which is a reversal. It used to be
        /// the smaller one: a faster interval only helps somebody who visits often
        /// enough to outpace it, while the bank paid everybody who came home at all,
        /// so the pile was doing the work.
        ///
        /// That was the problem. A pile is collected whole on every visit, so income
        /// scaled with nothing but how often you walked home, and with a machine now
        /// standing in every sealed base that came to more tokens than anybody could
        /// spend. The bank is smaller and this is slower in absolute terms but a
        /// bigger share of the difference - a third faster than an open machine, at
        /// 2.4 seconds a token against 3.2 - so the reward for owning one goes to
        /// whoever is actually around to work it.
        /// REDUCED (token pass): 0.75 -> 1.0. A sealed base no longer makes its
        /// machines faster, only safer - camping your own machine was about 40% of
        /// a player's income.
        static let sealedInterval: Double = 1.0

        /// How much slower a mini pays, as a multiplier on the interval.
        ///
        /// Sixty per cent more, so behind a standing wall a mini pays every 3.84
        /// seconds against a cabinet's 2.4. Together with the smaller bank that
        /// puts a mini at about two thirds of a full machine - and two of them,
        /// which cost eight tiles of base against six, comfortably ahead of one.
        /// That is the trade the two sizes are for.
        static let miniRate: Double = 1.6

        /// Health coming back into a machine nobody is shooting: how long after the
        /// last shot it starts, how big each portion is, and how long between them.
        ///
        /// Five seconds, then a tenth of its own maximum every second - so a machine
        /// left alone is whole again about fifteen seconds after the shooting stops,
        /// and a mini a touch sooner in absolute terms because a tenth of it is less.
        ///
        /// The delay is the part that matters. Without it, mending fights the
        /// raider in real time and taking a machine down becomes a damage race; with
        /// it, mending only ever undoes damage nobody followed up on. That is the
        /// behaviour this is for - a machine you put two shots into and walked away
        /// from is a machine you have not dented, so breaking one has to be a thing
        /// you commit to rather than an errand you run in instalments over a match.
        ///
        /// Portions on a tick rather than a smooth trickle, exactly as a person
        /// recovers at home - see GameConfig.Player.recoveryPortion for that
        /// argument, which is about the screen as much as the arithmetic. A bar
        /// that climbs in ten visible steps reads as repairing; one that creeps up
        /// a pixel a frame reads as a rendering fault.
        static let mendDelay: Double = 5
        static let mendPortion: Double = 0.10
        static let mendTick: Double = 1.0

        /// How often a bot's free machine on seal is the small one.
        ///
        /// Two thirds. The free machine exists so that every base is worth visiting
        /// at all, and the cabinet is the thing that should be worth going out of
        /// your way for - handing all seven bots the good one for nothing would
        /// make finding one yourself mean nothing.
        static let botMiniShare: Double = 0.65

        /// How much every extra machine in the same base slows all of them down.
        ///
        /// THE REASON THE CAP COULD GO. A base used to hold exactly one machine,
        /// and that single rule was carrying the whole economy: the safest income
        /// on the map, uncapped, in a room you can fit six machines into, works out
        /// at about 860 tokens a match - nearly three full gear ladders, against a
        /// raiding player's entire income of around 136. Simply removing the cap
        /// would have ended the shop.
        ///
        /// So machines crowd instead. Each one in a base is slowed by 30% of itself
        /// per other machine standing there, as though the room only has so many
        /// people in it to play them. One machine is 165 tokens a match, two full
        /// and two mini is 278, and six is 343 - so building your base out is
        /// clearly worth doing and tops out at about twice one machine rather than
        /// nine times.
        ///
        /// A cost you weigh rather than a wall you hit, which is the difference
        /// between this and putting the cap back at three. It also prices itself
        /// into the raiding side for free: a base with four machines in it is worth
        /// far more to break into than a base with one, and now actually reads that
        /// way to the bots.
        static let crowding: Double = 0.30

        static let tokenValue = 1

        /// A golden token, and how often one comes out instead of an ordinary one.
        ///
        /// Five, down from ten, and the number it is now equal to is the point: the
        /// first rung of the gear ladder costs five. One golden token is exactly one
        /// step up, which is a relationship a player can feel without being told,
        /// where ten was "most of a rung and change" and meant nothing in
        /// particular.
        ///
        /// Ten was also too much money. It made the expected value of a payout 1.72
        /// tokens against a face value of 1, so most of what the arcades paid came
        /// from the windfall rather than from the machine - and the windfall is
        /// rolled per token, so it favoured whoever stood at a cabinet longest. At
        /// five the expected value is 1.32, which narrows the gap between playing
        /// the match and guarding a machine by about a fifth. That gap is the thing
        /// this economy has always had to watch: an arcade is meant to reward
        /// holding ground, not sitting on it.
        ///
        /// The chance is unchanged at one payout in twelve or so, which is the
        /// third value it has had and the one between the other two. One in fifteen
        /// was a thing you heard about; one in ten was often enough that a golden
        /// token stopped being a find and became part of the rate. Halving the
        /// PRIZE rather than thinning the odds keeps it a thing you spot on the
        /// grass and change your route for, which is the whole reason it exists.
        static let goldenValue = 5
        /// REDUCED (token pass): 8% -> 5%.
        static let goldenChance = 0.05

        /// A jackpot: how long one lasts, how often each map machine rolls for one,
        /// and the chance it takes.
        ///
        /// Only the map's machines, and that asymmetry is the design. The machine
        /// in your base pays you for staying home; a jackpot is the opposite offer -
        /// drop what you are doing, cross open ground, and stand in the middle of
        /// the map next to a thing that is loudly announcing itself. Two ways to
        /// earn that want opposite behaviour out of you is worth more than either
        /// of them being slightly better.
        ///
        /// Rolled every twenty seconds by each of five machines at one in eight.
        /// Nine jackpots across a match, one somewhere every thirty-three seconds,
        /// and a jackpot running somewhere about a quarter of the time.
        ///
        /// That last figure is the one to tune against, and it is not about
        /// fairness but about meaning: with five machines and an eight second
        /// jackpot, much past a quarter leaves one going at all times, and a thing
        /// that is always happening stops being an event and becomes the weather.
        /// At 29% it was starting to feel like the weather.
        /// 3-minute matches (Oct 2026): 8 -> 5.
        /// 2-minute matches (Oct 2026): 5 -> 3.5.
        static let jackpotDuration: Double = 3.5
        /// 3-minute matches (Oct 2026): 20 -> 12.
        /// 2-minute matches (Oct 2026): 12 -> 8.
        static let jackpotInterval: Double = 8
        static let jackpotChance = 0.12

        /// What a jackpot does to the two numbers that decide a machine's output.
        ///
        /// BOTH, and this is the lesson the sealed-base bank taught the hard way:
        /// the cap binds, not the rate. A machine that paid four times as fast but
        /// still stopped at four uncollected would produce exactly four tokens and
        /// a lot of waiting, which is not a jackpot, it is the same machine with
        /// impatience. Lifting the ceiling with the rate is what turns it into a
        /// pile worth sprinting for.
        static let jackpotRate = 0.22
        static let jackpotBank = 8

        /// How many of its own tokens a machine will let pile up before it stops.
        ///
        /// This is the anti-camping valve, and it is the only reason standing at a
        /// machine does not beat moving between them. At three, a machine left
        /// alone is full in eighteen seconds and then pays nothing.
        static let maxUncollected = 3

        static let miniUncollected = 2

        /// And how many it will let pile up behind a wall that is standing.
        ///
        /// Part of why you build a base, and it used to be most of it. A machine in
        /// the open stops at three, because standing at one is not supposed to beat
        /// moving between them; one behind your own shut wall banks five, because
        /// nothing is going to walk off with them.
        ///
        /// 5, down from 8. Still more than a machine in the open holds, because a
        /// base is still meant to be the better place to own one - but the pile is
        /// no longer where most of that advantage lives. It moved to the two things
        /// that cannot be carried off in one visit: the rate, which is a third
        /// faster behind a shut wall, and the shelf life, where a token keeps for
        /// 45 seconds against 10 in the open.
        ///
        /// The pile was the problem. A bank of 8 refilling in 16 seconds is a
        /// machine that pays out its whole cap between visits however often you
        /// call, so income scaled with nothing but how often you walked home.
        static let sealedUncollected = 5

        /// A mini holds three. The other half of "about two thirds": the interval
        /// decides what it pays while you stand there, and the bank decides what it
        /// is worth coming home to.
        static let miniSealedUncollected = 3

        /// How far out from the footprint a token still counts as this machine's,
        /// for the cap above. Just past the ring it drops them on.
        ///
        /// Only used by machines standing in the OPEN now, and by a base somebody
        /// has broken into. A sealed base counts its whole floor instead - see
        /// ArcadeSystem.basePile.
        static let collectionRadius: Double = 1.5

        /// The most loose tokens a base will let lie on its floor before every
        /// machine in it stops.
        ///
        /// Six. "A few to collect, and then it waits for you" is the whole feel this
        /// is for, and six is about two handfuls - enough that a cabinet's bank of
        /// five still means something on its own, small enough that walking in
        /// reads as clearing a pile rather than wading through one.
        ///
        /// It is a CEILING on the machines' own banks added together, not a
        /// replacement for them: a base with a single mini still stops at three, so
        /// what coming home is worth still scales with what you have built. It only
        /// bites once a base holds more than about one cabinet's worth, which is
        /// exactly the case that was producing twenty tokens of litter.
        ///
        /// This does not cap income, and that distinction matters. Stand in your own
        /// base and the tokens are picked up as they land, so the pile never gets
        /// near this and the rate is whatever crowding allows. It caps what
        /// accumulates while you are somewhere ELSE - which is the thing that should
        /// have a limit on it.
        /// REDUCED (token pass): 6 -> 4, so leaving a base to bank is worth less.
        static let basePileCeiling = 4

        /// How far off a tile's centre a token is nudged when it has to share.
        ///
        /// Tokens prefer an empty tile and only double up when every clear spot
        /// round the machine is taken - see World.freeSpot. When they do, this stops
        /// the second one being drawn exactly on top of the first, which made three
        /// tokens look like one and a working machine look like a stopped one.
        ///
        /// In tiles, so a quarter of one either way: visibly two things, still
        /// obviously on the same square, and nowhere near far enough to land
        /// somewhere you cannot reach.
        static let tokenNudge: Double = 0.22

        /// How long a token lies there.
        ///
        /// The same clock loot runs on, kept as its own number so the two can be
        /// tuned apart later. Note what this does to maxUncollected above: at one
        /// token every six seconds and ten seconds of life, a machine averages
        /// under two on the ground and never reaches the cap of three. The despawn
        /// IS the cap now - the pile is a thing you catch, not a thing you find.
        static let tokenLifetime: Double = 10

        /// And how long one lasts inside a base whose wall is standing.
        ///
        /// The bank above needs this to mean anything: eight tokens at two seconds
        /// apart take sixteen to accumulate, so on a ten-second clock the first has
        /// rotted before the fifth exists and the pile can never form. Forty-five
        /// seconds is long enough to come home to and short enough that leaving it
        /// all match still loses you the oldest of them.
        static let sealedTokenLifetime: Double = 45

        /// Minimum gap between two machines, in tiles.
        static let spacing: Double = 12   // 16 -> 12 so nine fit
        /// When that leaves too few on a round map: how far the rest keep from a
        /// base, and from each other, tried in turn (Dec 2026).
        static let nearer: [(clearance: Double, spacing: Double)] = [(4, 10), (3, 8)]

        /// How far a machine keeps from any claim. Tokens are supposed to be worth
        /// leaving home for.
        static let claimClearance: Double = 5
    }

    enum Turret {
        /// How far it can see and shoot, in tiles.
        ///
        /// Level with a blaster's twelve. It was eight, two thirds of a blaster, on
        /// the theory that out-ranging it was the skill - and in practice that was
        /// the whole counter: stand at ten tiles, shoot it to bits, never take a
        /// hit. A turret you can dismantle from outside its reach is scenery.
        ///
        /// Walls still block it both ways, so it guards the room and the doorway
        /// rather than the open ground around a base. And it will not open up on
        /// the player from off the edge of their screen - see TurretSystem.canEngage
        /// - which is the same courtesy the bots extend.
        static let range: Double = 12

        /// Damage per shot and shots a second.
        ///
        /// A Blaster 2's bullet at under half a player's rate - 16 at 2.2 a second,
        /// 35 a second against the 54 of the weakest blaster anybody carries. Enough
        /// to take a bare-headed raider in about three seconds of standing still,
        /// which is the point: the raid step that takes time is the step it
        /// punishes. Nowhere near enough to win a straight duel with somebody who
        /// turns round and shoots back, which is the other point.
        ///
        /// Raised to 20 at 2.4 a second - 48 a second, up from 35 - alongside the
        /// turret learning to lead its shots. The two together are what turned it
        /// from something raiders walked past into something they have to deal
        /// with: the damage was never the real problem, the misses were.
        static let damage = 20
        static let fireRate: Double = 2.4

        /// How much of a moving target's travel it aims ahead for, as a share of
        /// a perfect lead.
        ///
        /// It used to aim at where you ARE, and a shot takes most of a second to
        /// cross its range, so anybody simply walking was never hit. Not the whole
        /// lead: at ninety per cent a steady walk still gets clipped, while
        /// changing direction - actually dodging - beats it, which is the skill it
        /// should be asking for.
        static let leadShare: Double = 0.9

        /// How fast the barrel swings, in radians a second, and how close to on
        /// target it has to be before it fires.
        ///
        /// It TRACKS rather than snapping, and the turn rate is a real mechanic as
        /// well as the look: somebody running across its front can get most of the
        /// way before it has come round, while somebody standing still at a chest
        /// is under fire within half a second. The tolerance is loose because a
        /// bullet is not a laser, and a turret that waited to be perfect would
        /// hardly ever shoot.
        static let turnRate: Double = 5.0
        static let fireTolerance: Double = 0.18

        /// How fast an idle barrel sweeps, in radians a second. Slow - one full turn
        /// every twelve seconds or so - so it reads as watching rather than spinning.
        static let idleSweep: Double = 0.5

        /// How finely the line of sight is checked, in tiles. A quarter: finer than
        /// the thinnest thing that stops a bullet, which is a wall tile.
        static let sightStep: Double = 0.25

        /// How far past its centre a shot starts - see Turret.muzzle. Clear of its
        /// own two-tile body with a little to spare.
        static let muzzleReach: Double = 1.25

        /// How much punishment it takes.
        ///
        /// 300: a little over three seconds of a Blaster 3 standing still, while it
        /// shoots back at 35 a second. Raised from 220, which went down before it
        /// had really made its point - a turret should be something a raider has
        /// to commit to, not something they clip on the way past. A fair duel
        /// against somebody with good gear, a losing one for somebody fresh off a
        /// respawn. Still under a machine's 340 because it fights back and a
        /// machine does not.
        ///
        /// Up again to 360, with the bomb pulled back below, so that clearing one
        /// takes a bomb AND a proper exchange of fire rather than either alone.
        static let health = 360

        /// Taken off it by a bomb at the centre of the blast, falling off to nothing
        /// at the rim.
        ///
        /// Most of one and never all of it, for the reason the chest's number gives:
        /// a bomb that burst it outright would let a raider clear it through the
        /// hole from outside, and the defence would never get to fire a shot.
        ///
        /// 150 of its 360 now. A bomb softens it; it does not do the job.
        static let bombDamage = 150

        /// Turrets in BOT bases, which are deliberately stronger than the player's.
        ///
        /// A difficulty lever, and the one place the game quietly favours the bots
        /// (Heath's call): raiding a bot base should be the hard part of a match,
        /// and a player's own turret does not need to be anything like as good for
        /// the player to be well defended - the bots are not as good at dealing
        /// with one as a person is.
        ///
        /// 25 at 2.7 a second is 67 a second against a normal turret's 48, on 460
        /// health against 360. A bomb (150) is now about a third of one.
        static let botDamage = 25
        static let botFireRate: Double = 2.7
        static let botHealth = 460

        /// A turret left alone mends, as a machine does. See Arcade.mendDelay.
        static let mendDelay: Double = 5
        static let mendPortion: Double = 0.12
        static let mendTick: Double = 1.0

        /// What breaking one pays whoever did it.
        ///
        /// Between a mini machine and a cabinet: it is worth more to its owner than
        /// a small machine, since it is the thing keeping everything else in the
        /// base safe, and less than a cabinet, which is the base's whole income.
        /// REDUCED (token pass): 8 -> 5.
        static let destroyedReward = 5
        static let destroyedScore = 60

        /// How often a bot's base is handed one on seal.
        ///
        /// Nine in ten, up from three in four: an unguarded bot base was the easy
        /// meal that let a good player run away with a match. The odd one without
        /// is still worth keeping - part of what makes raiding interesting is the
        /// base that turns out to have nothing guarding it.
        static let botShare: Double = 0.9
    }

    enum Blaster {
        /// Tiles per second.
        ///
        /// Against a target crossing your sights this matters more than damage
        /// does, because it decides how far ahead you have to aim - but push it too
        /// high and shots stop reading as shots and start reading as missiles
        /// teleporting out of the barrel.
        ///
        /// At the eight tiles bots fight at: 14 needs 2.17 tiles of lead, 15 needs
        /// 2.03, 18 needs 1.69. Since a target is only 0.9 tiles wide, every one of
        /// those still demands real leading, so the gameplay difference across that
        /// range is small and the visual difference is not.
        static let projectileSpeed: Double = 15

        /// Nobody starts with a blaster (Dec 2026, a test: Heath, "not having a
        /// weapon at the start of the game and having to get the blaster
        /// unlock. basically removing blaster 1"). The first rung is then
        /// empty hands: at the start and after every death, until a blaster is
        /// found, bought or waiting in your chest. False brings Blaster 1 back.
        static let startsEmptyHanded = true
        /// The chance that a crate opened with empty hands has a blaster in it,
        /// and how many can come up without one before the next is certain.
        static let firstBlasterChance: Double = 0.4
        static let dryCratesAtMost = 2
        /// How far a bot with empty hands leaves its half-built base for a
        /// crate, and for a blaster on the ground, in tiles.
        static let unarmedCrateReach: Double = 10
        /// Seconds into the match before one does: you should be able to get
        /// yours first.
        static let unarmedCrateFrom: Double = 14
        static let unarmedGrabReach: Double = 14
        /// Shots per second while the stick is held over.
        static let fireRate: Double = 4.5
        /// Tiles a shot travels before fizzling out.
        ///
        /// 10, down from 12 (Oct 2026). Still past where bots like to fight (0.72
        /// of the 12-tile engage range, about 8.6).
        ///
        /// The player's shots have a second limit on top: they stop at the edge
        /// of the screen - see ProjectileSystem.offScreen - so nothing can be hit
        /// that the player cannot see, just as bots may not shoot the player from
        /// off screen (AIBrain.canOpenFire).
        static let range: Double = 10
        /// How far in front of an actor's centre the weapon is gripped, in tiles.
        /// Shared by the simulation and the renderer, so the shot leaves the barrel
        /// you can see rather than a point near it - see BlasterTier.muzzleOffset.
        static let holdDistance: Double = 0.28

        /// How far up the figure the weapon is held, in tiles. Rendering only.
        ///
        /// Just below the eyes, which sit between 0.99 and 1.17 tiles up. The
        /// largest blaster art reaches about 0.37 tiles above the grip, so this is
        /// as high as it can be held without the barrel crossing the face - and the
        /// eyes are the whole expression on these characters.
        static let holdHeight: Double = 0.62

        /// How far the weapon may tilt off horizontal, in radians (45°).
        ///
        /// This is the number that decides whether rotation looks right or looks
        /// broken. A weapon free to swing the full circle has to mirror itself as
        /// it passes vertical, and that flip happens independently of the figure -
        /// which is the snap that reads as janky. Kept inside 45° of horizontal it
        /// never approaches vertical, so the only flip left is the character
        /// turning round, and the weapon turns with it.
        static let maxTilt: Double = 0.785

        /// How big the weapon is drawn, in tiles. The art is square with the gun
        /// filling more of it at higher tiers, so a Blaster6 looks like a Blaster6.
        static let spriteSize: Double = 1.0
        /// Half the width of a projectile, in tiles. Only used for drawing today;
        /// hit detection arrives with health at M5.
        static let projectileRadius: Double = 0.18

        /// Whether running dry is a thing that happens at all.
        ///
        /// Off. The bar was a second resource to watch in a game whose fights last
        /// four seconds, and what it actually did was punish the player for holding
        /// a trigger the bots were never going to hold - they fire in bursts by
        /// nature, so the mechanic taxed exactly one of the eight actors on the map.
        ///
        /// The machinery below stays, and stays wired: the magazine, the recharge
        /// delay and the drip are all still here and still correct. Only the check
        /// that stops a shot is skipped, and the bar is not drawn. Turning this back
        /// on is one word, which is the point of leaving it in.
        static let usesAmmo = false

        /// Shots you can fire before running dry.
        ///
        /// Scaled up with the fire rate, so a magazine still lasts about four and a
        /// half seconds of holding the trigger - and each shot now takes a smaller
        /// bite out of the bar, so it drains at a pace you can read.
        static let magazineSize = 20

        /// Quiet time after your last shot before ammo starts coming back. This is
        /// what makes bursts better than holding the trigger down.
        static let rechargeDelay: Double = 1.0

        /// Seconds per bullet once recharging has started.
        static let rechargeInterval: Double = 0.35
    }

    // MARK: - Night

    /// Some matches are played at night. The same game in every way; only how
    /// it is drawn changes - see NightOverlay.
    enum Night {
        /// The share of matches that fall at night.
        ///
        /// Off (Oct 2026): every match is played by day. The night code is all
        /// still here - set this back to 0.2 to bring it back.
        static let chance: Double = 0
    }

    // MARK: - Furniture

    /// Things stood up in a base: arcades, turrets and chests.
    enum Furniture {
        /// How far each one sits in from the edge of the tiles it takes, in
        /// tiles, on every side. Drawn and solid alike.
        ///
        /// They used to fill their tiles exactly, so a machine stood flush
        /// against the wall beside it and the next machine along, and a base
        /// read as crammed rather than laid out. A small gap all round makes each
        /// piece sit IN its space. The tiles taken are the same, so where things
        /// can go does not change; only how they look in it, and how close you
        /// can stand.
        static let inset: Double = 0.1
    }
}
