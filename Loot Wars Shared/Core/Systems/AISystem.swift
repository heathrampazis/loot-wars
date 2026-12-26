//
//  AISystem.swift
//  Loot Wars
//
//  Runs every brain and folds what they produce into the tick's commands.
//
//  It runs INSIDE World.step rather than in the scene, which matters: a networked
//  host would then run exactly these bots the same way, from the same seed, without
//  the client having to send anything about them.
//
//  External commands always win. If something is already driving an actor - a
//  joystick today, a remote player later - its brain stays quiet.
//

enum AISystem {

    static func contribute(to commands: inout [ActorID: [Command]], in world: World, dt: Double) {
        guard GameConfig.AI.enabled else { return }

        // Note each player's first bomb - see World.raidable.
        for id in world.people {
            guard let person = world.actors[id], world.playerFirstBombAt[person.team] == nil,
                  person.inventory.count(of: .bomb) > 0 else { continue }
            world.playerFirstBombAt[person.team] = world.elapsed
        }

        // Fixed order. Brains draw from world.rng, so the order they run in decides
        // which numbers each one gets - dictionary order would make the same seed
        // play out differently every run.
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard commands[id] == nil else { continue }

            guard var actor = world.actors[id],
                  actor.ai != nil,
                  actor.isAlive else { continue }

            resupply(&actor, dt: dt, in: world)

            let produced = AIBrain.think(for: &actor, in: world, dt: dt)
            world.actors[id] = actor

            if !produced.isEmpty {
                commands[id] = produced
            }
        }
    }

    /// Hands a bot with nothing to raid with a single bomb, now and then.
    ///
    /// A deliberate cheat, and worth naming as one. Bots get bombs from crates like
    /// everyone else; this tops up ONLY an empty pocket, ONLY to one, and only every
    /// forty seconds. One crate in seven carries a bomb, which is fine on average
    /// and useless in particular - a bot that draws badly for two minutes simply
    /// cannot raid, and raiding is most of what makes a base worth building. So this
    /// is a floor under the supply rather than a supply.
    private static func resupply(_ actor: inout Actor, dt: Double, in world: World) {
        buildSupply(&actor, dt: dt, in: world)
        // Bots wait out the grace period like everybody else. A floor under the
        // bomb supply that ignored it would simply move the raiding it was meant to
        // hold back onto the bots.
        // From the end of the opening since Nov 2026 (flags): raids are the
        // game now, and waiting for full supply held them back for most of it.
        guard world.bombsAllowed, world.elapsed >= GameConfig.AI.bombSupplyFrom else { return }
        guard var state = actor.ai else { return }

        state.bombSupplyTimer -= dt

        // Quicker and deeper in the endgame (Dec 2026), so a bot laying siege
        // to a flag is never long without the bombs to open the wall - see
        // AI.endgameBombSupplyInterval.
        let endgame = world.inEndgame || world.finalBattle

        if state.bombSupplyTimer <= 0 {
            state.bombSupplyTimer = bombSupplyInterval(in: world)

            // Up to one, or two later on - see AI.bombSupplyCapLate - and three
            // in the endgame.
            let cap = endgame ? GameConfig.AI.endgameBombSupplyCap
                : world.matchProgress >= GameConfig.AI.bombSupplyCapLateFrom
                ? GameConfig.AI.bombSupplyCapLate : GameConfig.AI.bombSupplyCap
            if actor.inventory.count(of: .bomb) < cap {
                _ = actor.inventory.add(.bomb)
            }
        }

        actor.ai = state
    }

    /// Wall blocks and reinforcements for the bots (Dec 2026). Walls: a floor
    /// under the crates while their base still wants blocks. Reinforcements:
    /// one every Reinforce.botEvery once the base is built and the build
    /// phase is over, so by the end of a match their walls are mostly done -
    /// slowly, and quicker in the endgame.
    private static func buildSupply(_ actor: inout Actor, dt: Double, in world: World) {
        guard var state = actor.ai else { return }
        defer { actor.ai = state }

        // Walls: the same trickle as everybody's now - see BuildSystem.supply.

        // A power-up now and then, one held at a time, from what this match
        // has unlocked (Dec 2026).
        state.perkSupplyTimer -= dt
        if state.perkSupplyTimer <= 0 {
            state.perkSupplyTimer = Double.random(in: GameConfig.AI.perkSupplyInterval, using: &world.rng)
            let held = actor.inventory.slots.contains { $0?.type.perk != nil }
            let choices: [Perk] = [.strength, .speed, .regeneration, .resistance, .invisibility]
                .filter { world.unlocks.allows(.perk($0)) }
            if world.difficulty.botsGetPerks, !held, actor.perk == nil, !choices.isEmpty {
                let pick = choices[Int.random(in: 0..<choices.count, using: &world.rng)]
                _ = actor.inventory.add(.perk(pick))
            }
        }

        guard !world.inGrace, world.unlocks.allows(.reinforce), world.baseBuilt(actor.team) else { return }
        state.reinforceSupplyTimer -= dt
        guard state.reinforceSupplyTimer <= 0 else { return }
        let endgame = world.inEndgame || world.finalBattle
        let late = world.reinforceLate
        let every = GameConfig.Reinforce.botEvery
            + (GameConfig.Reinforce.botEveryLate - GameConfig.Reinforce.botEvery) * late
        state.reinforceSupplyTimer = endgame ? min(every, GameConfig.Reinforce.botEveryEndgame) : every
        if actor.inventory.count(of: .reinforce) < GameConfig.Reinforce.botCap,
           ReinforceSystem.hasWork(for: actor.team, in: world) {
            _ = actor.inventory.add(.reinforce)
        }
    }

    /// Seconds between one free bomb and the next, at this point in the match.
    /// Quicker in the endgame, and there slowed by the difficulty no more than
    /// AI.endgameBombScaleCap (Dec 2026).
    static func bombSupplyInterval(in world: World) -> Double {
        let scale = world.difficulty.bombSupplyScale
        if world.inEndgame || world.finalBattle {
            return GameConfig.AI.endgameBombSupplyInterval * min(scale, GameConfig.AI.endgameBombScaleCap)
        }
        return GameConfig.AI.bombSupplyInterval * scale
    }
}
