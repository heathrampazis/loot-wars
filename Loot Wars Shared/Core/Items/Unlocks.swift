//
//  Unlocks.swift
//  Loot Wars
//
//  Which of the game's extras are switched on for a match.
//
//  The basics are always in: walls and sealing a base, bombs and raiding, crates
//  and chests, bandages and medkits, and helmets and blasters up to Mythical.
//  Everything else arrives with levelling - see Roadmap - so a new player learns
//  the game a piece at a time instead of meeting it all in the first match.
//
//  A locked feature is not in the match AT ALL, for anybody: no crate rolls it,
//  no chest is stocked with it, the shop does not sell it and no bot is handed
//  it. One set per match, read off the World, so the match stays fair - and so
//  a future multiplayer lobby only has to agree on one set.
//

/// One thing that can be unlocked.
enum Feature: String, CaseIterable, Codable {
    case strength
    case confettiPoppers
    case miniArcade
    case speed
    case turrets
    case fireworks
    case regeneration
    case stinkBombs
    /// Reinforced walls (Dec 2026) - see ReinforceSystem.
    case reinforcedWalls
    case spikes
    case foamBombs
    case fullArcade
    case resistance
    case invisibility
    case discoBall
    case cosmicHelmet
    case cosmicBlaster
    /// The last thing on the roadmap (Dec 2026) - see Perk.ultimate.
    case mythicalDiscoBall

    /// What it looks like - the item it lets into the game.
    var item: ItemType {
        switch self {
        case .strength:      return .perk(.strength)
        case .miniArcade:    return .arcade(.mini)
        case .speed:         return .perk(.speed)
        case .turrets:       return .turret
        case .regeneration:  return .perk(.regeneration)
        case .stinkBombs:    return .stink
        case .reinforcedWalls: return .reinforce
        case .foamBombs:     return .foam
        case .confettiPoppers: return .popper
        case .spikes:        return .spikes
        case .fireworks:     return .fireworks
        case .fullArcade:    return .arcade(.full)
        case .resistance:    return .perk(.resistance)
        case .invisibility:  return .perk(.invisibility)
        case .discoBall:     return .perk(.overdrive)
        case .cosmicHelmet:  return .helmet(.cosmic)
        case .cosmicBlaster: return .blaster(.six)
        case .mythicalDiscoBall: return .perk(.ultimate)
        }
    }
}

struct Unlocks: Equatable, Codable {
    var features: Set<Feature>

    /// The newest unlocks, which crates hand out more often for a while - so
    /// something you have just unlocked actually turns up while it is new. See
    /// LootTable and Roadmap.unlocks(atLevel:).
    var featured: Set<Feature> = []

    /// Features this match goes without whatever else says - the testing
    /// switches included. The 3D world (Dec 2026) has no models for some
    /// things yet, so it holds them back.
    var withheld: Set<Feature> = []

    /// Everything - dev mode, the menu's backdrop, the How to Play pictures, and
    /// any World nobody has said otherwise about. Nothing featured.
    static let all = Unlocks(features: Set(Feature.allCases))

    /// The basics and nothing else.
    static let none = Unlocks(features: [])

    /// The feature an item belongs to, if it is one of the unlockable ones.
    static func feature(of type: ItemType) -> Feature? {
        Feature.allCases.first { $0.item == type }
    }

    /// Whether this item is one of the newest unlocks.
    func isFeatured(_ type: ItemType) -> Bool {
        Unlocks.feature(of: type).map { featured.contains($0) } ?? false
    }

    /// How many of the four single power-ups this match has.
    var singlePerkCount: Int {
        [Feature.strength, .speed, .regeneration, .resistance, .invisibility].filter { has($0) }.count
    }

    func has(_ feature: Feature) -> Bool { features.contains(feature) }

    /// Whether this item may exist in a match.
    func allows(_ type: ItemType) -> Bool {
        if let feature = Unlocks.feature(of: type), withheld.contains(feature) { return false }
        switch type {
        case .perk(.strength):     return has(.strength)
        case .perk(.speed):        return has(.speed)
        case .perk(.regeneration): return has(.regeneration)
        case .perk(.resistance):   return has(.resistance)
        case .perk(.invisibility): return has(.invisibility) || GameConfig.Loot.testingInvisibility
        case .perk(.overdrive):    return has(.discoBall)
        case .perk(.ultimate):     return has(.mythicalDiscoBall)
        case .arcade(.mini):       return has(.miniArcade)
        case .arcade(.full):       return has(.fullArcade)
        case .turret:              return has(.turrets)
        case .stink:               return has(.stinkBombs)
        case .foam:                return has(.foamBombs) || GameConfig.Loot.testingFoam
        // Only once unlocked, in 3D too (Dec 2026: "items that havent been
        // unlocked shouldnt spawn in the game before they are unlocked ever").
        case .popper:              return has(.confettiPoppers)
        case .spikes:              return has(.spikes) || GameConfig.Loot.testingSpikes
        case .sticky:              return false   // off for now (Dec 2026: "remove the sticky traps from spawning")
        // Off for now (Dec 2026: "remove fireworks for now, they arent necessary
        // since there is only 1 wall tier atm") - not in the shop, chests,
        // supply drops or the roadmap. Was: has(.fireworks) || Loot.testingFireworks.
        case .fireworks:           return false
        case .helmet(.cosmic):     return has(.cosmicHelmet)
        case .blaster(.six):       return has(.cosmicBlaster)
        case .reinforce:           return has(.reinforcedWalls)
        case .bandage, .medkit, .bomb, .chest, .helmet, .blaster, .wall:
            return true
        }
    }

    /// The item, or the nearest thing to it that is allowed: Cosmic gear steps
    /// down to Mythical. Nil when there is no stand-in.
    func clamp(_ type: ItemType) -> ItemType? {
        if allows(type) { return type }
        switch type {
        case .helmet(.cosmic): return .helmet(.mythical)
        case .blaster(.six):   return .blaster(.five)
        // Where the big cabinet is held back (the 3D world), a mini instead.
        case .arcade(.full):   return allows(.arcade(.mini)) ? .arcade(.mini) : nil
        default:               return nil
        }
    }

    func clamp(_ pickup: Pickup) -> Pickup? {
        guard case .item(let type) = pickup else { return pickup }
        return clamp(type).map { .item($0) }
    }
}

/// The order things unlock in, one every five levels, and how much XP a level
/// takes.
///
/// Paced so the whole road takes a while - around forty matches - with the early
/// levels taking a match or so each, and each level costing a little more than
/// the last.
enum Roadmap {

    static let milestones: [(level: Int, feature: Feature)] = [
        // Twelve unlocks in 55 levels since Invisibility (Nov 2026): every four
        // or five levels rather than every five, and still topping out at 55.
        // Thirteen with Foam Bombs (Nov 2026), still inside 55.
        // Fourteen with Confetti Poppers (Nov 2026), early because they are a
        // fighting basic, and still inside 55.
        // Fifteen with Spikes (Nov 2026), still inside 55. Spikes moved to
        // level 3: Heath, "spikes should be unlocked very early". Nothing else
        // moved, so there is a longer gap between Stink Bombs and Regeneration.
        // Sixteen with Fireworks (Nov 2026), a late unlock: 49, straight after
        // the Disco Ball.
        // Seventeen with the Mythical Disco Ball (Dec 2026), the last of all,
        // and the road now tops out at 50: Heath, "it should unlock at level 50,
        // and all rank items should cap at level 50 and be redistributed
        // accordingly. It will be the last unlockable item." The first four are
        // where they were; from there it is one every three levels, in the same
        // order. Skins sit on the levels in between - see Skin.level.
        // Turrets 35 -> 6 (Dec 2026): Heath, "Spikes and base defenses need to
        // be accessible earlier". The Disco Ball and Fireworks moved up a little
        // into the gap it left.
        (3, .spikes),
        (4, .strength),
        // Kiosk and Turrets swapped (Dec 2026: "swap turret and kiosk") - the
        // kiosk, your own shop, at 6, and turrets at 10.
        (6, .miniArcade),
        // Straight after the kiosk (Dec 2026: "i want reenforced walls to be
        // unlocked after kiosk") - was 2, and 18 before that. Poppers move
        // up one to make room.
        (7, .reinforcedWalls),
        (8, .confettiPoppers),
        (10, .turrets),
        (13, .speed),
        (16, .stinkBombs),
        (20, .regeneration),
        (23, .foamBombs),
        (26, .fullArcade),
        (29, .resistance),
        (32, .invisibility),
        (36, .discoBall),
        (40, .fireworks),
        (44, .cosmicHelmet),
        (47, .cosmicBlaster),
        (50, .mythicalDiscoBall)
    ]

    /// The level the roadmap ends at, and the highest level there is. Nothing
    /// unlocks past the last milestone, so there is nothing to level up for.
    static var finalLevel: Int { milestones.last?.level ?? 1 }

    /// The XP that reaches the final level. Anything over it counts for nothing,
    /// so it is where a player's total stops.
    static var maxXP: Int {
        (1..<finalLevel).reduce(0) { $0 + xpToNext(from: $1) }
    }

    /// Whether this level is the top one.
    static func isMax(_ level: Int) -> Bool { level >= finalLevel }

    /// XP to go from this level to the next.
    ///
    /// About a fifth quicker than it was (120 + 4 per level), all the way along:
    /// the first few levels still take a proper match each, but the whole road is
    /// around forty matches rather than the best part of fifty.
    static func xpToNext(from level: Int) -> Int {
        96 + 3 * max(1, level)
    }

    /// Where a running XP total puts you: the level, and how far into it.
    ///
    /// Stops at the final level. There it reads as a full bar - `into` equal to
    /// `needed` - so anything drawing progress shows it complete.
    static func level(forXP xp: Int) -> (level: Int, into: Int, needed: Int) {
        var level = 1
        var left = max(0, xp)
        while !isMax(level), left >= xpToNext(from: level) {
            left -= xpToNext(from: level)
            level += 1
        }
        if isMax(level) {
            let needed = xpToNext(from: level)
            return (level, needed, needed)
        }
        return (level, left, xpToNext(from: level))
    }

    /// Everything unlocked by this level.
    ///
    /// The newest one is FEATURED for the ten levels after it unlocks - crates
    /// favour it - so it is something you actually get to use while it is new,
    /// not a card on the roadmap you meet once a week.
    static func unlocks(atLevel level: Int) -> Unlocks {
        let reached = milestones.filter { $0.level <= level }
        let fresh = reached.filter { level - $0.level < featuredLevels }
        return Unlocks(features: Set(reached.map { $0.feature }),
                       featured: Set(fresh.map { $0.feature }))
    }

    /// How many levels a new unlock stays featured for.
    static let featuredLevels = 10

    /// How long a match runs at this level, in seconds.
    ///
    /// Two and a half minutes at every level now (Oct 2026) - it used to grow to five as
    /// the game filled up. Kept as a function of level so it can vary again.
    /// Everything that runs on the match's progress - loot bands, the late-game
    /// respawn kit, supply drops - stretches to fit.
    static func matchLength(atLevel level: Int) -> Double {
        GameConfig.Match.duration
    }

    /// What a finished match is worth.
    ///
    /// Finishing pays something whatever happened, so a bad match still moves the
    /// bar; placing pays more the higher you came; and score pays a share, capped
    /// so one runaway match cannot skip half the roadmap.
    static func matchXP(score: Int, place: Int) -> Int {
        let finish = 60
        let placing = [120, 90, 70, 55, 45, 35, 30, 25]
        let forPlace = placing[min(max(0, place), placing.count - 1)]
        let forScore = min(150, max(0, score) / 3)
        return finish + forPlace + forScore
    }
}
