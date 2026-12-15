//
//  Prefs.swift
//  Loot Wars
//
//  The only thing this game remembers between launches.
//
//  Deliberately tiny, and deliberately the FIRST thing of its kind: until now
//  nothing in the project touched UserDefaults, which meant every match started
//  from absolute zero - including the tutorial, so a player on their tenth match
//  was still being taught how to build a wall.
//
//  What belongs here is what is true of the PLAYER rather than of a match. A match
//  is World's business and dies with it; how many matches somebody has played, and
//  which lessons they have already been taught, outlive it. Nothing here may ever
//  affect what happens inside a match - see the roadmap's meta rule - so this is a
//  memory of what you have seen, never of what you have earned.
//
//  Not in Core/. Core is the simulation and has no idea a device exists; a saved
//  preference is a fact about an installation.
//

import Foundation

enum Prefs {

    private static let store = UserDefaults.standard

    private enum Key {
        static let matchesStarted = "matchesStarted"
        static let matchesFinished = "matchesFinished"
        static let bestScore = "bestScore"
        static let wins = "wins"
        static let taughtSelling  = "taughtSelling"
        static let taughtHolding  = "taughtHolding"
        static let taughtDropping = "taughtDropping"
        static let lessonsVersion = "lessonsVersion"
        static let soundOn = "soundOn"
        static let render3D = "render3D"
        static let timeOfDay = "timeOfDay"
        static let tutorialDone = "tutorialDone"
        static let vibrationOn = "vibrationOn"
        static let tipsOn = "tipsOn"
        static let leftHanded = "leftHanded"
        static let totalXP = "totalXP"
        static let devMode = "devMode"
        static let difficulty = "difficulty"
        static let rankPoints = "rankPoints"
        static let rankScale = "rankScale"
        static let rankBest = "rankBest"
        static let rankMatchOpen = "rankMatchOpen"
        static let playerName = "playerName"
        static let recentBotNames = "recentBotNames"
        static let reviewAskedVersion = "reviewAskedVersion"
        static let skin = "skin"
    }

    /// Bumped whenever a lesson CHANGES, which wipes every "you have seen this"
    /// flag on the device.
    ///
    /// This exists because of a real bug and is worth keeping for the next one. The
    /// build lesson was gated on being your first ever match, the match counter had
    /// been running for several builds by the time the lesson itself was finished,
    /// and the result was a tutorial that could never appear on the only device it
    /// had to appear on. A flag saying "already seen" is a claim about a version of
    /// a lesson, not about the player, and the version has to be part of it.
    /// Two, down from three. The build lesson was retired - not learned, retired:
    /// it became a standing reminder that a base has no walls in it, which is a
    /// fact about the match rather than about the player, so there is nothing left
    /// for a device to remember about it. Lowering the count is what wipes the old
    /// flag off every device that already has one.
    private static let lessons = 2

    /// How many matches this player has ever begun.
    ///
    /// It gates nothing. It used to gate the tutorial and that was a mistake worth
    /// leaving a note about: a match count cannot tell whether anybody learned
    /// anything, and it had already been running for several builds by the time the
    /// lesson it switched off was finished. It stays because "matches played" is
    /// the first line of the stats screen the roadmap wants next.
    static var matchesStarted: Int {
        get { store.integer(forKey: Key.matchesStarted) }
        set { store.set(newValue, forKey: Key.matchesStarted) }
    }

    /// Whether each lesson has been LEARNED, which is not the same as shown.
    ///
    /// Counting matches was the first attempt at this and it was wrong twice over.
    /// It could not tell the difference between somebody who had built a wall and
    /// somebody who had spent their first match being shot at in a field - and it
    /// switched the tutorial off after one match either way. A lesson ends when the
    /// player does the thing: one item sold. Until then it is offered again next
    /// match, because it has not worked yet.
    ///
    /// Every read runs the version check first, so a lesson that has been rewritten
    /// is offered again to everybody.
    static var taughtSelling: Bool {
        get { migrateIfNeeded(); return store.bool(forKey: Key.taughtSelling) }
        set { store.set(newValue, forKey: Key.taughtSelling) }
    }

    /// Dragging an item off the bar drops it (3D, Dec 2026).
    static var taughtDropping: Bool {
        get { migrateIfNeeded(); return store.bool(forKey: Key.taughtDropping) }
        set { store.set(newValue, forKey: Key.taughtDropping) }
    }

    /// The one lesson that teaches itself by happening: the first time your own
    /// base pays out, the game says what the number was for.
    static var taughtHolding: Bool {
        get { migrateIfNeeded(); return store.bool(forKey: Key.taughtHolding) }
        set { store.set(newValue, forKey: Key.taughtHolding) }
    }

    private static func migrateIfNeeded() {
        guard store.integer(forKey: Key.lessonsVersion) != lessons else { return }
        store.set(lessons, forKey: Key.lessonsVersion)
        store.set(false, forKey: Key.taughtSelling)
        store.set(false, forKey: Key.taughtHolding)
        store.set(false, forKey: Key.taughtDropping)
    }

    /// Matches played to the whistle, and the best you have ever scored.
    ///
    /// The first two things the menu has to say. A title screen with nothing on it
    /// but a play button is a door; a title screen that knows your best score is
    /// the start of a reason to press it again - and these are the two rows the
    /// stats screen in the roadmap begins with.
    static var matchesFinished: Int {
        get { store.integer(forKey: Key.matchesFinished) }
        set { store.set(newValue, forKey: Key.matchesFinished) }
    }

    static var bestScore: Int {
        get { store.integer(forKey: Key.bestScore) }
        set { store.set(newValue, forKey: Key.bestScore) }
    }

    /// Matches won - last one standing. What the menu shows since flags (Nov
    /// 2026), in place of the best score. bestScore is kept but no longer shown.
    static var wins: Int {
        get { store.integer(forKey: Key.wins) }
        set { store.set(newValue, forKey: Key.wins) }
    }

    /// Records the end of a match. Everything here is a count, so finishing
    /// badly can never take anything away from you.
    static func finishedMatch(won: Bool) {
        matchesFinished += 1
        if won { wins += 1 }
    }

    // MARK: - Settings

    /// Sound on or off - every sound goes through SoundPlayer, which asks this.
    /// On until somebody turns it off, so a missing value means on.
    static var soundOn: Bool {
        get { store.object(forKey: Key.soundOn) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.soundOn) }
    }

    /// The 3D world (Dec 2026, beta) - see Stage3D. Off until somebody turns
    /// it on, and read when a match starts, so it applies from the next one.
    /// The 3D world's time of day (Dec 2026): "day", "sunset" or "night" -
    /// see Stage3D.TimeOfDay.
    static var timeOfDay: String {
        get { store.string(forKey: Key.timeOfDay) ?? "day" }
        set { store.set(newValue, forKey: Key.timeOfDay) }
    }

    /// Whether the tutorial match has been played through to its free part
    /// (Dec 2026) - see TutorialDirector.
    static var tutorialDone: Bool {
        get { store.bool(forKey: Key.tutorialDone) }
        set { store.set(newValue, forKey: Key.tutorialDone) }
    }

    /// Always 3D now (Dec 2026: "Remove the 2D mode from being an option of
    /// the game, it should all be in 3D"). The Settings row is gone, and an
    /// old stored "off" is ignored. The 2D renderers stay in the code.
    static var render3D: Bool {
        get { true }
        set { _ = newValue }
    }

    /// Vibration on or off - every buzz goes through Haptics, which asks this.
    /// On until somebody turns it off.
    static var vibrationOn: Bool {
        get { store.object(forKey: Key.vibrationOn) as? Bool ?? true }
        set { store.set(newValue, forKey: Key.vibrationOn) }
    }

    /// Mirror the controls: move stick on the right, aim stick on the left. Read
    /// by GameScene when it lays the controls out at the start of a match.
    static var leftHanded: Bool {
        get { store.bool(forKey: Key.leftHanded) }
        set { store.set(newValue, forKey: Key.leftHanded) }
    }

    /// The name over your head and on the leaderboard, typed on the title screen. Always
    /// cleaned - see PlayerNames.clean - and "You" until one is chosen.
    /// The bots' names from the last couple of matches, newest first, so the
    /// next match can leave them out - see World.avoidNames.
    /// The app version the rate prompt was last asked in, so it asks at most
    /// once per version - see RatePrompt.
    static var reviewAskedVersion: String? {
        get { store.string(forKey: Key.reviewAskedVersion) }
        set { store.set(newValue, forKey: Key.reviewAskedVersion) }
    }

    static var recentBotNames: [String] {
        get { store.stringArray(forKey: Key.recentBotNames) ?? [] }
        set { store.set(Array(newValue.prefix(14)), forKey: Key.recentBotNames) }
    }

    /// The skin you picked in the menu (Dec 2026). Whether you still have it
    /// is Skin.equipped's business - this is only what was chosen.
    static var skin: Skin {
        get { Skin(rawValue: store.string(forKey: Key.skin) ?? "") ?? .classic }
        set { store.set(newValue.rawValue, forKey: Key.skin) }
    }

    static var playerName: String {
        get { PlayerNames.clean(store.string(forKey: Key.playerName) ?? "") }
        set { store.set(PlayerNames.clean(newValue), forKey: Key.playerName) }
    }

    /// The difficulty last picked in Settings, before ranks replaced that row
    /// (Dec 2026). Read once, to start an existing player at the rank that
    /// plays like it - see rankPoints. Nothing sets it any more.
    private static var pickedDifficulty: Difficulty? {
        guard store.object(forKey: Key.difficulty) != nil else { return nil }
        return Difficulty(rawValue: store.integer(forKey: Key.difficulty))
    }

    /// How hard the bots play - your rank's difficulty now. See Rank. Easy in
    /// dev mode.
    /// With ranks off (Dec 2026, see Rank.enabled), the one picked in
    /// Settings again: Hard, the game as tuned, until somebody picks another.
    static var difficulty: Difficulty {
        get {
            if devMode { return .easy }
            guard !Rank.enabled else { return rank.difficulty }
            return pickedDifficulty ?? .hard
        }
        set { store.set(newValue.rawValue, forKey: Key.difficulty) }
    }

    /// Your rank points: one running total, which alone says your rank - see
    /// Rank. Never below nought.
    ///
    /// A new player starts at Bronze, nought. Somebody who played before
    /// ranks starts at the bottom of the rank that plays like the difficulty
    /// they had picked - Hard was the default, so Gold for most. Worked out
    /// on the first read and saved there and then, so the match counter
    /// moving on afterwards cannot change the answer.
    static var rankPoints: Int {
        get {
            if store.object(forKey: Key.rankPoints) != nil {
                var points = max(0, store.integer(forKey: Key.rankPoints))
                // Saved when a rank was a different number of points wide
                // (250 before Dec 2026): rescaled so you stay the same share
                // of the way through the same rank.
                let scale = store.object(forKey: Key.rankScale) != nil
                    ? store.integer(forKey: Key.rankScale) : 250
                if scale > 0, scale != Rank.pointsPerRank {
                    let factor = Double(Rank.pointsPerRank) / Double(scale)
                    points = min(Rank.maxPoints, Int((Double(points) * factor).rounded()))
                    store.set(points, forKey: Key.rankPoints)
                    store.set(Rank.pointsPerRank, forKey: Key.rankScale)
                    // Your best moves with it.
                    if store.object(forKey: Key.rankBest) != nil {
                        let best = Int((Double(store.integer(forKey: Key.rankBest)) * factor).rounded())
                        store.set(min(Rank.maxPoints, best), forKey: Key.rankBest)
                    }
                }
                return min(Rank.maxPoints, points)
            }
            var start = Rank.bronze
            if Prefs.matchesStarted > 0 {
                switch pickedDifficulty ?? .hard {
                case .easy:     start = .bronze
                case .medium:   start = .silver
                case .hard:     start = .gold
                case .hardcore: start = .platinum
                }
            }
            store.set(start.floor, forKey: Key.rankPoints)
            store.set(Rank.pointsPerRank, forKey: Key.rankScale)
            return start.floor
        }
        set {
            store.set(max(0, newValue), forKey: Key.rankPoints)
            store.set(Rank.pointsPerRank, forKey: Key.rankScale)
        }
    }

    static var rank: Rank { Rank.rank(forPoints: rankPoints) }

    /// The most ELO you have ever had (Dec 2026), which sets the checkpoint you
    /// cannot drop below - see Rank.floor(forBest:). Starts at what you have
    /// now, and is rescaled along with rankPoints.
    static var rankBest: Int {
        get {
            let now = rankPoints   // first, so any rescale has happened
            guard store.object(forKey: Key.rankBest) != nil else { return now }
            return max(now, store.integer(forKey: Key.rankBest))
        }
        set { store.set(max(0, newValue), forKey: Key.rankBest) }
    }

    /// A match that has started and not yet been settled for your rank. Set
    /// as a match begins and cleared when it is settled, so a match walked out
    /// of - quit, or the app closed - still counts, as last place. See
    /// Progress.settleRank.
    static var rankMatchOpen: Bool {
        get { store.bool(forKey: Key.rankMatchOpen) }
        set { store.set(newValue, forKey: Key.rankMatchOpen) }
    }

    /// Tips on or off - the hints that teach building, raiding, selling and
    /// what your base earns. On until switched off. Switching them back on
    /// forgets which ones you have learned, so they all come round again.
    static var tipsOn: Bool {
        get { store.object(forKey: Key.tipsOn) as? Bool ?? true }
        set {
            store.set(newValue, forKey: Key.tipsOn)
            if newValue { forgetLessons() }
        }
    }

    // MARK: - Progression

    /// Every point of XP ever earned. The level is worked out from this - see
    /// Roadmap.level(forXP:) - so changing the curve never strands anybody.
    ///
    /// In dev mode, the top of the road - max level - and nothing is saved, so
    /// your real XP is exactly where it was when dev mode goes off.
    static var totalXP: Int {
        get { devMode ? Roadmap.maxXP : store.integer(forKey: Key.totalXP) }
        set {
            guard !devMode else { return }
            store.set(max(0, newValue), forKey: Key.totalXP)
        }
    }

    /// Dev mode (Dec 2026, back in Settings): max level, so everything is
    /// unlocked; the bots on Easy; and matches that leave your rank alone. Your
    /// real level, XP and rank are untouched and come back when it goes off.
    ///
    /// Remove the Settings row (SettingsSheetContent) before release.
    static var devMode: Bool {
        // Only the build switch now: the Settings row is gone (Dec 2026), and
        // anybody who had it on is back to their real level and rank.
        get { devModeForced }
        set { store.set(newValue, forKey: Key.devMode) }
    }

    /// Flip to true to play every match with everything unlocked. Must be false
    /// in anything shipped.
    static let devModeForced = false

    static func forgetLessons() {
        taughtSelling = false
        taughtHolding = false
        taughtDropping = false
    }
}
