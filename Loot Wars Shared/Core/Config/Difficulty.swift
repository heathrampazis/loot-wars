//
//  Difficulty.swift
//  Loot Wars
//
//  How hard the bots play, set by your rank (Dec 2026) - see Rank. It used
//  to be picked in Settings; the rank replaced that row.
//
//  Four settings, in order: Easy, Medium, Hard, Hardcore - one per rank,
//  Bronze to Platinum.
//
//  HARD is the game exactly as it is tuned everywhere else - every number in
//  GameConfig.AI is the hard game, and choosing Hard changes nothing. EASY eases
//  the bots right off: they aim worse, react slower, raid and hunt less often,
//  never turn on whoever is winning, and get none of their quiet help
//  (power-up luck, faster bomb top-ups, toughened turrets). MEDIUM sits between
//  the two. HARDCORE goes past Hard: sharper aim, quicker reactions, more
//  raiding, more help, and bigger gangs on the leader.
//
//  It also sets how much the game helps YOU (Oct 2026) - what used to be the
//  separate Assisted controls switch. Easy aims for you, heals you at half
//  health, switches power-ups on in a fight and throws your poppers and stink
//  bombs at whoever you are shooting. Medium does the same, lighter.
//  Hard only steps in to stop a death with a heal you are carrying, and
//  throws your poppers and stink bombs (Dec 2026). Hardcore
//  leaves you on your own. One choice, so Hard and Hardcore really are hard -
//  nobody plays Hardcore with the aim done for them.
//
//  Your health, damage, loot, prices and the scoring are the same on all four.
//

enum Difficulty: Int, CaseIterable, Codable {
    // Declared easiest first, which is the order Settings cycles through. The
    // raw values are what Prefs saves: Easy and Hard kept the numbers they
    // shipped with, so a saved choice still means the same thing.
    case easy = 0
    case medium = 2
    case hard = 1
    case hardcore = 3

    var title: String {
        switch self {
        case .easy:     return "Easy"
        case .medium:   return "Medium"
        case .hard:     return "Hard"
        case .hardcore: return "Hardcore"
        }
    }

    /// The next setting along, wrapping round - what a tap in Settings picks.
    var next: Difficulty {
        let all = Difficulty.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }

    /// How much wider a bot's aim wobble is. Roughly the share of aim-limited
    /// shots that land: Easy 23%, Medium 31%, Hard 43%, Hardcore 53% - see
    /// GameConfig.AI.aimSpread.
    /// XP for a match is multiplied by this - see Progress.award. Harder pays
    /// better: not enough to make Easy a chore, enough to see on the results.
    var xpMultiplier: Double {
        switch self {
        // Wider apart than before (Oct 2026): the help you get is part of the
        // setting now, and there is no separate bonus for turning it off.
        case .easy:     return 1.0
        case .medium:   return 1.15
        case .hard:     return 1.3
        case .hardcore: return 1.45
        }
    }


    // MARK: - Help for the player - see AssistSystem

    /// How far off a shot can be and still be bent onto somebody, in radians,
    /// or nil for no aim help.
    var assistAimCone: Double? {
        switch self {
        case .easy:     return 0.6    // about 34 degrees either side (25 until Dec 2026)
        case .medium:   return 0.35   // about 20 (15 until Dec 2026)
        case .hard, .hardcore: return nil
        }
    }

    /// Below this share of health a heal you are carrying is used for you, or
    /// nil for never. On Hard it is a last-ditch save, not a habit.
    var assistHealBelow: Double? {
        switch self {
        case .easy:     return 0.6
        case .medium:   return 0.45
        case .hard:     return 0.25
        case .hardcore: return nil
        }
    }

    /// Whether a power-up you are carrying switches on for you in a fight.
    var assistPerks: Bool { self == .easy || self == .medium }

    /// Whether a popper or stink bomb you are carrying is thrown for you at
    /// whoever you are shooting at (Dec 2026). Never a bomb or fireworks.
    /// Hard too since Dec 2026 - "they arent really being assisted with
    /// enough" - and Hard is the default. Hardcore leaves it to you.
    var assistThrows: Bool { self != .hardcore }

    /// How far into a match before bots start raiding, nought to one, on top
    /// of the opening's no-raid stretch. Easy holds raids back until a third of
    /// the way in, so there is time to build and settle before anyone comes.
    var raidsFrom: Double {
        switch self {
        case .easy:     return 0.33
        case .medium, .hard, .hardcore: return 0
        }
    }

    /// How much likelier bandages and medkits are in a crate a PLAYER opens
    /// (Oct 2026). More heals all round, most on Easy; Hardcore unchanged.
    var crateHealBoost: Double {
        switch self {
        case .easy:     return 2.4   // 1.8 until Dec 2026
        case .medium:   return 1.8   // 1.5 until Dec 2026
        case .hard:     return 1.3
        case .hardcore: return 0.8   // 1.0 until Dec 2026
        }
    }

    // MARK: - Match length

    /// How long a match runs, in seconds.
    ///
    /// Longer the harder it gets (Oct 2026). With no help and sharper bots,
    /// everything takes longer on Hard and Hardcore - a fight, a base, a raid -
    /// and two and a half minutes left no time to do anything but survive. The
    /// phases (opening, final 30) are fixed lengths and everything that runs on
    /// match progress stretches to fit, so a longer match is more of the middle.
    var matchLength: Double {
        switch self {
        // The same pace on every setting since there is no clock (Nov 2026,
        // flags) - this only paces the match's ramps. Was 2:30 / 3:00.
        case .easy, .medium, .hard, .hardcore: return GameConfig.Match.duration
        }
    }

    var aimSpreadScale: Double {
        switch self {
        case .easy:     return 2.6   // 1.85 until Dec 2026
        case .medium:   return 1.75   // 1.4 until Dec 2026
        case .hard:     return 1
        case .hardcore: return 0.68   // 0.85 until Dec 2026
        }
    }

    /// How much slower (or quicker) a bot is to react to somebody it has just
    /// seen.
    var reactionScale: Double {
        switch self {
        case .easy:     return 3   // 2.2 until Dec 2026
        case .medium:   return 1.9   // 1.5 until Dec 2026
        case .hard:     return 1
        case .hardcore: return 0.5   // 0.75 until Dec 2026
        }
    }

    /// How much longer (or shorter) a bot waits between raids, and between hunts.
    ///
    /// Easy 3.5, up from 2.4 (Oct 2026): Easy should feel easy, and raids were
    /// still the thing that made it not.
    var urgeScale: Double {
        switch self {
        case .easy:     return 3.5
        case .medium:   return 1.6
        case .hard:     return 1
        case .hardcore: return 0.55   // 0.75 until Dec 2026
        }
    }

    /// How much longer (or shorter) before a bot with no bomb is handed one.
    var bombSupplyScale: Double {
        switch self {
        case .easy:     return 5
        case .medium:   return 1.8
        case .hard:     return 1
        case .hardcore: return 0.5   // 0.7 until Dec 2026
        }
    }

    /// How much likelier a power-up is in a crate a bot opens.
    var botPerkBoost: Double {
        switch self {
        case .easy:     return 1
        // Medium 1.75 -> 1.4, Hardcore 3.5 -> 2.5 (Nov 2026), with
        // AI.cratePerkBoost.
        case .medium:   return 1.4
        case .hard:     return GameConfig.AI.cratePerkBoost
        case .hardcore: return 3.2   // 2.5 until Dec 2026
        }
    }

    /// How far into a match before a bot buys whatever gear it can afford.
    var buysAnythingAfter: Double {
        switch self {
        // Up by 0.15 across the board (Nov 2026) - see AI.buysAnythingAfter.
        case .easy:     return 0.75
        case .medium:   return 0.5
        case .hard:     return GameConfig.AI.buysAnythingAfter
        case .hardcore: return 0.3   // 0.45 until Dec 2026
        }
    }

    /// Whether the bots turn on a runaway leader: urges ticking faster, the
    /// leader's base priced up, hunting them. Off on Easy, so being ahead is not
    /// punished.
    var pressesTheLeader: Bool { self != .easy }

    /// Whether bots gang up on the leader - piling into fights and raids on
    /// them - and how many at once. None on Easy or Medium.
    var gangSize: Int {
        switch self {
        case .easy, .medium: return 0
        case .hard:          return GameConfig.AI.gangSize
        case .hardcore:      return GameConfig.AI.gangSize + 1
        }
    }

    /// Whether bot bases get the toughened turret - see Turret.fortified.
    var fortifiesBotTurrets: Bool { self == .hard || self == .hardcore }

    /// The highest level a bot will buy each base upgrade to (Nov 2026) -
    /// see BaseUpgrade.
    var botUpgradeCap: Int {
        switch self {
        case .easy:     return 1
        case .medium:   return 2
        case .hard, .hardcore: return GameConfig.Upgrades.maxLevel
        }
    }

    // MARK: - Easy on you (Dec 2026)
    //
    // Heath: "easy mode needs to be significantly more easy". The raids on you,
    // the bots that come looking for you and their free power-ups were all
    // added without asking the difficulty, so Easy had crept up with the rest.
    // These are about people only: bots treat each other the same everywhere.
    // Medium takes a share of it, and Hardcore goes the other way: "soften
    // medium too, and make hardcore even harder". Hardcore's bots are sharper,
    // keener and better armed; they still do the same damage as anybody.

    /// How much of a bot's damage gets through to a person.
    var damageToPeople: Double {
        switch self {
        case .easy:     return 0.45
        case .medium:   return 0.75
        case .hard:     return 1
        case .hardcore: return 1
        }
    }

    /// The most bots raiding a person's base at once.
    var raidersOnPeople: Int {
        switch self {
        case .easy:     return 1
        case .medium:   return 1
        case .hard:     return GameConfig.AI.playerRaidersCap
        case .hardcore: return GameConfig.AI.playerRaidersCap + 1
        }
    }

    /// When a person's base is first fair game: so long after they first hold a
    /// bomb, or by this many seconds in whatever happens.
    var raidHeadStart: Double {
        switch self {
        case .easy:     return 45
        case .medium:   return 25
        case .hard:     return GameConfig.AI.playerRaidHeadStart
        case .hardcore: return 5
        }
    }
    var raidPeopleBy: Double {
        switch self {
        case .easy:     return 150
        case .medium:   return 95
        case .hard:     return GameConfig.AI.playerRaidBy
        case .hardcore: return 40
        }
    }

    /// The breather after a person shuts their base again.
    var raidRest: Double {
        switch self {
        case .easy:     return 60
        case .medium:   return 40
        case .hard:     return GameConfig.AI.playerRaidRest
        case .hardcore: return 10
        }
    }

    /// How many bots may set out across the map to find a person.
    var huntersOnPeople: Int {
        switch self {
        case .easy:     return 0
        case .medium:   return 1
        case .hard:     return GameConfig.AI.playerHuntersCap
        case .hardcore: return GameConfig.AI.playerHuntersCap + 1
        }
    }

    /// Seconds a bot takes over a person's flag.
    var peoplesFlagTime: Double {
        switch self {
        case .easy:     return 5
        case .medium:   return 3
        case .hard:     return GameConfig.Flag.playerCaptureTime
        case .hardcore: return 1.5
        }
    }

    /// Helmets and blasters in the crates bots open, against the usual.
    var botGearShare: Double {
        switch self {
        case .easy:     return 0.55
        case .medium:   return 0.8
        case .hard:     return GameConfig.AI.crateGearBoost
        case .hardcore: return 1.4
        }
    }

    /// Whether bots are handed a power-up now and then.
    var botsGetPerks: Bool { self != .easy }

    /// With Blaster.startsEmptyHanded: the first crate a person opens always
    /// has a blaster in it, and they come back from a death holding one.
    var softHands: Bool { self == .easy }
}
