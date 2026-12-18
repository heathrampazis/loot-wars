//
//  FlagSystem.swift
//  Loot Wars
//
//  Every base has a flag in its middle (Nov 2026). While it stands, its owner
//  respawns. An enemy standing by it for Flag.captureTime takes it, and from
//  then on the owner's next death is their last. See GameConfig.Flag.
//
//  Contested, it holds: while the owner is also standing by it, nobody's
//  capture moves. Left alone, a part-taken capture unwinds at Flag.decayRate.
//  Teams in id order and capturers in id order, so a seed replays the same.
//

enum FlagSystem {

    static func update(_ world: World, dt: Double) {
        guard !world.flags.isEmpty else { return }

        // No base, no respawns - from the very first second (Nov 2026).
        // Heath: "if the player never builds a base they can respawn
        // infinitely. it should not be forgiving, if the player doesnt build a
        // base with a flag theyre out if they get eliminated" - and then, of a
        // first version that only took effect at Flag.placeBy, "there should
        // be no respawns instantly when the game begins, it shouldnt have a
        // grace period". So every team without a sealed base is on its last
        // life, exactly as if its flag had been taken; sealing the base gives
        // the respawns back - see World.recordSealIfNeeded. Bots answer to the
        // same rule, which is one more reason they build first thing.
        for team in world.flags.keys.sorted(by: { $0.raw < $1.raw })
        where !world.isKnockedOut(team) && !world.baseBuilt(team) {
            world.loseRespawns(team)
        }

        // Any base not sealed by now gets its flag anyway - see Flag.placeBy.
        if GameConfig.Flag.placeWithoutBase, world.elapsed >= GameConfig.Flag.placeBy {
            for team in world.flags.keys.sorted(by: { $0.raw < $1.raw })
            where world.flags[team]?.placed == false && !world.isKnockedOut(team) {
                world.placeFlag(for: team)
            }
        }

        guard world.flagsCapturable else { return }
        let reach = GameConfig.Flag.captureRadius
        for team in world.flags.keys.sorted(by: { $0.raw < $1.raw }) {
            // Slower to take the player's own flag (Dec 2026) - see
            // Flag.playerCaptureTime.
            let full = team == world.localPlayer?.team ? GameConfig.Flag.playerCaptureTime
                                                        : GameConfig.Flag.captureTime
            guard var flag = world.flags[team], flag.placed, flag.standing,
                  let spot = world.flagPosition(of: team) else { continue }

            let near = world.actors.keys.sorted(by: { $0.raw < $1.raw })
                .compactMap { world.actors[$0] }
                .filter { $0.isAlive && ($0.position - spot).length <= reach }
            // A bot cannot take the PLAYER's flag before the player's base is
            // open to raids (Dec 2026) - see World.raidable and
            // AI.playerRaidBy. Before that, one chasing you home is just a
            // fight, not a flag lost.
            let raidable = world.raidable(team)
            let takers = near.filter { $0.team != team && ($0.ai == nil || raidable) }
            let defenders = near.filter { $0.team == team }.count
            let defended = defenders > 0

            if let taker = takers.first {
                // Held while the owner stands there too.
                if Bodies.solid {
                    // 3D (Dec 2026: "enemies need to be more effective at
                    // stealing flags in raids"): standing on your flag slows a
                    // bigger gang down rather than stopping it, and every extra
                    // taker speeds it up.
                    let rate: Double
                    if defended {
                        rate = takers.count > defenders ? GameConfig.Flag.contestedRate : 0
                    } else {
                        rate = min(GameConfig.Flag.mostTakersRate,
                                   1 + GameConfig.Flag.extraTakerRate * Double(takers.count - 1))
                    }
                    flag.progress += dt * rate
                } else if !defended {
                    flag.progress += dt
                }
                flag.capturer = taker.team
                if flag.progress >= full {
                    world.flags[team] = flag
                    world.captureFlag(of: team, by: taker.id)
                    continue
                }
            } else {
                let decay = Bodies.solid ? GameConfig.Flag.solidDecayRate : GameConfig.Flag.decayRate
                flag.progress = max(0, flag.progress - dt * full * decay)
                if flag.progress <= 0 { flag.capturer = nil }
            }

            world.flags[team] = flag
        }
    }
}
