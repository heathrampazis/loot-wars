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
//  Shown on the menu as the shield on your level badge, and in full on the
//  RANK page behind it (Dec 2026) - see RankArt and RankSheetContent.
//
//  ELO (Dec 2026): Heath, "I want to see ELO, how much ELO to next rank etc...
//  I want to see checkpoints for different ranks". The points are shown as
//  ELO, ten times what they were so the numbers read like a rating, and
//  climbing is just as quick. Capped at maxPoints. Every checkpointEvery
//  there is a CHECKPOINT: once you have reached one you can never drop below
//  it, so a bad run never undoes everything - see floor(forBest:).
//
//  The rules live here in Core, beside Roadmap's. Remembering the total is
//  the app's job - see Prefs.rankPoints and Progress.settleRank.
//

enum Rank: Int, CaseIterable {

    /// Ranks are off for now (Dec 2026): Heath, "for now, i want to turn off
    /// the ... ELO system (bronze silver, gold etc)". Nothing is settled,
    /// Settings picks the difficulty again, the profile badge is purple with
    /// the profile icon, and the profile sheet is just the roadmap. True
    /// brings all of it back.
    static let enabled = false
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
    /// 100 -> 1000 (Dec 2026), with every match's points ten times bigger,
    /// for ELO: the same pace, numbers that read like a rating.
    static let pointsPerRank = 1000

    /// The most ELO there is (Dec 2026): two ranks' worth of Platinum to climb.
    /// Heath: "it should just have a limit at a reasonable number".
    static let maxPoints = 5000

    /// A checkpoint every this much ELO (Dec 2026) - 500, 1000, 1500... Once you
    /// have reached one, you cannot fall below it.
    static let checkpointEvery = 500

    /// Every checkpoint there is, lowest first.
    static let checkpoints: [Int] = Array(stride(from: checkpointEvery, to: maxPoints, by: checkpointEvery))

    /// The lowest your ELO can go, given the most you have ever had: the
    /// highest checkpoint you have reached, or nought.
    static func floor(forBest best: Int) -> Int {
        checkpoints.last { $0 <= best } ?? 0
    }

    /// Where a match leaves you: moved by the change, kept off the floor your
    /// best has earned, and under the top.
    static func apply(_ change: Int, to points: Int, best: Int) -> Int {
        min(maxPoints, max(floor(forBest: max(best, points)), points + change))
    }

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
    /// Ten times what they were since ELO (Dec 2026).
    static let placePoints: [Double] = [300, 200, 100, -50, -150, -250]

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
