//
//  Rank.swift
//  Loot Wars
//
//  Your rank (Dec 2026). Heath: "I want to add ranks for the game, which
//  define the difficulty of the game, and give the player something to work
//  towards outside each game. Bronze, Silver, Gold, Platinum, Diamond levels.
//  If a player doesnt have a good match, they will go down in ranking, so the
//  player will always be versing other players at their own skill level."
//
//  Four ranks, each pointsPerRank rank points (RP) wide, on one running
//  total. A match moves it by where you placed - see change(place:of:at:) -
//  and the total alone says your rank, so there is nothing else to keep in
//  step: fall below a rank's floor and you are back in the one under it. No
//  shields and no floors (Heath's pick). Platinum is the top, with no
//  ceiling - Diamond went (Dec 2026): "i want platinum to be the top rank".
//
//  The rank IS the difficulty: it replaced the Easy / Medium / Hard /
//  Hardcore setting, one rank each - see difficulty.
//
//  Shown on the menu as the shield on your level badge, and nowhere else
//  (Heath: no separate rank screen) - see RankArt.
//
//  The rules live here in Core, beside Roadmap's. Remembering the total is
//  the app's job - see Prefs.rankPoints and Progress.settleRank.
//

enum Rank: Int, CaseIterable {
    case bronze, silver, gold, platinum

    var title: String {
        switch self {
        case .bronze:   return "Bronze"
        case .silver:   return "Silver"
        case .gold:     return "Gold"
        case .platinum: return "Platinum"
        }
    }

    /// How hard the bots play, and how much help you get, at this rank.
    var difficulty: Difficulty {
        switch self {
        case .bronze:   return .easy
        case .silver:   return .medium
        case .gold:     return .hard
        case .platinum: return .hardcore
        }
    }

    /// Rank points from one rank to the next. 250 -> 100 (Dec 2026): Heath,
    /// "i feel like im not ranking up / ranking down, it should happen at a
    /// faster rate". About four good matches up a rank at Gold, and about
    /// four bad ones down. A total saved on the old width is rescaled the
    /// first time it is read - see Prefs.rankPoints.
    static let pointsPerRank = 100

    /// Where this rank starts, in rank points.
    var floor: Int { rawValue * Rank.pointsPerRank }

    /// The rank above, or nil at Platinum.
    var next: Rank? { Rank(rawValue: rawValue + 1) }

    static func rank(forPoints points: Int) -> Rank {
        let index = max(0, points) / pointsPerRank
        return Rank(rawValue: min(index, Rank.allCases.count - 1)) ?? .bronze
    }

    /// Your rank, how far into it, and how far it goes - nil at Platinum,
    /// which has no top.
    static func progress(forPoints points: Int) -> (rank: Rank, into: Int, needed: Int?) {
        let rank = Rank.rank(forPoints: points)
        return (rank, max(0, points) - rank.floor, rank.next == nil ? nil : pointsPerRank)
    }

    // MARK: - A match

    /// What each place is worth in a six-player match, first to last. Other
    /// sizes read the same curve stretched to fit - see change.
    static let placePoints: [Double] = [30, 20, 10, -5, -15, -25]

    /// Gains shrink and losses grow as you climb: Bronze is quick to get out
    /// of and easy to stay out of; Platinum has to be held.
    var gainScale: Double {
        switch self {
        case .bronze:   return 1.3
        case .silver:   return 1.15
        case .gold:     return 1.0
        case .platinum: return 0.85
        }
    }

    var lossScale: Double {
        switch self {
        case .bronze:   return 0.6
        case .silver:   return 0.8
        case .gold:     return 1.0
        case .platinum: return 1.25
        }
    }

    /// The rank points a match moves you by.
    ///
    /// - Parameters:
    ///   - place: 0 for first.
    ///   - players: how many were in the match.
    ///   - rank: the rank you played it at.
    static func change(place: Int, of players: Int, at rank: Rank) -> Int {
        let table = placePoints
        let last = max(1, players - 1)
        let at = Double(min(max(0, place), last)) / Double(last) * Double(table.count - 1)
        let low = Int(at)
        let high = min(low + 1, table.count - 1)
        let base = table[low] + (table[high] - table[low]) * (at - Double(low))
        let scaled = base >= 0 ? base * rank.gainScale : base * rank.lossScale
        return Int(scaled.rounded())
    }
}
