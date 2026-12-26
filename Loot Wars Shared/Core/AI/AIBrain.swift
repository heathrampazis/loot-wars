//
//  AIBrain.swift
//  Loot Wars
//
//  Turns a bot's situation into Commands - the same Commands the joystick produces.
//
//  The brain is a pure function with no memory of its own: everything it remembers
//  lives in the actor's AIState. All randomness comes from world.rng, never from
//  Int.random, so the same seed always produces the same match.
//
//  It works in headings rather than waypoints, and that is the important bit.
//  Walking to a point means arriving, stopping, and standing there until the next
//  decision - which is exactly the stop-start shuffle that gives a bot away. Here a
//  bot always has a heading and is always moving along it; deciding only ever
//  changes where it WANTS to go, and the steering below eases it round.
//
//  Every goal answers in the same currency - a direction - so when fighting and
//  looting arrive, they steer through this same layer and inherit the same feel.
//

import Foundation

enum AIBrain {

    static func think(for actor: inout Actor, in world: World, dt: Double) -> [Command] {
        guard var state = actor.ai else { return [] }

        state.goalAge += dt
        state.lootCooldown = max(0, state.lootCooldown - dt)

        // Side to side, not round and round (Nov 2026): the strafe switches
        // every half second to a second, so a fighting bot dodges back and
        // forth instead of orbiting its target - see AI.strafeFlipEvery.
        state.strafeTimer -= dt
        if state.strafeTimer <= 0 {
            state.strafeDirection *= -1
            state.strafeTimer = Double.random(in: GameConfig.AI.strafeFlipEvery, using: &world.rng)
        }
        state.buildUrgeTimer = max(0, state.buildUrgeTimer - dt)
        // Faster while somebody else is running away with the match - see
        // GameConfig.AI.leaderRush. Both the urges that point at the leader.
        let rush = world.difficulty.pressesTheLeader
            ? 1 + (world.runaway(against: actor.team)?.lead ?? 0) * GameConfig.AI.leaderRush
            : 1
        state.raidUrgeTimer = max(0, state.raidUrgeTimer - dt * rush)
        state.huntUrgeTimer = max(0, state.huntUrgeTimer - dt * rush)
        state.stashCooldown = max(0, state.stashCooldown - dt)
        state.healTimer = max(0, state.healTimer - dt)
        state.placeTimer = max(0, state.placeTimer - dt)
        state.fightBombTimer = max(0, state.fightBombTimer - dt)
        state.raidThrowTimer = max(0, state.raidThrowTimer - dt)
        updateSuspicion(&state, actor: actor, in: world, dt: dt)

        // Noticing the base is finished, so a gap in it later can be told apart
        // from never having built it. Checked here rather than on the decision
        // timer: the moment of completion is brief and easy to walk past.
        if !world.baseIsBreached(actor.team) { state.baseWasComplete = true }
        state.reactionTimer = max(0, state.reactionTimer - dt)
        state.fightCooldown = max(0, state.fightCooldown - dt)
        state.decisionTimer -= dt

        let carryingPerk = actor.inventory.slots.contains { $0?.type.perk != nil }
        state.perkHeldFor = carryingPerk ? state.perkHeldFor + dt : 0

        // Being shot at cancels giving up. Walking away from somebody you cannot
        // reach is sensible; ignoring somebody who is hitting you is not.
        if actor.secondsSinceHit < GameConfig.AI.combatRecency {
            state.fightCooldown = 0
        }

        // A raid keeps its place in the queue while its owner is being fought off.
        //
        // The clock is PAUSED rather than merely generous, and the difference is
        // the whole point: a defender who turns up is the most likely reason a raid
        // takes a long time, so a hold that ran down during the fight would expire
        // precisely in the case it exists to cover. Dealing with somebody is part
        // of the raid, not an interruption to be charged for.
        if !state.goal.isCombat, actor.secondsSinceHit >= GameConfig.AI.combatRecency {
            state.raidHold = max(0, state.raidHold - dt)
        }

        if state.raidHold <= 0 { state.raidingBase = nil }


        if state.decisionTimer <= 0 {
            changeOfMind(&state, actor: actor, in: world)
            state.decisionTimer = Double.random(in: GameConfig.AI.decisionInterval,
                                                using: &world.rng)
        }

        // A supply drop has just landed (Nov 2026): every bot looks up at once,
        // rather than each noticing on its own decision clock up to three
        // seconds later. Heath: bots should "chase supply drops".
        if world.supplyDrops.contains(where: {
            $0.lockTimer > GameConfig.SupplyDrop.unlockTime - GameConfig.AI.dropNoticeWindow
        }) {
            state.decisionTimer = min(state.decisionTimer, 0.05)
        }

        // Danger runs on its own, much faster clock. Waiting up to three seconds for
        // the ordinary decision timer to notice somebody shooting at you is most of
        // the reason fights never started.
        state.threatScanTimer -= dt
        if state.threatScanTimer <= 0 {
            reactToThreats(&state, actor: actor, in: world)
            state.threatScanTimer = GameConfig.AI.threatScanInterval
        }

        // Steering runs every tick. Only committing to a direction twice a second
        // would let a bot sail straight past what it was walking to.
        state.steerTarget = nil
        steerTowardsGoal(&state, actor: actor, in: world)
        // Over the river by a bridge, not into the water (Dec 2026).
        crossRiver(&state, actor: actor, in: world)

        // Before the obstacle pass, so a weave never steers into a wall.
        dodgeWhileRaiding(&state, actor: actor, in: world)

        // Looking where you are going happens every tick, not on the decision timer.
        // Waiting up to three seconds to notice a tree is how a bot ends up grinding
        // into one in full view.
        //
        // No exemption here any more. It used to skip obstacle avoidance while a
        // bot was pressed against a chest breaking it open, because the chest WAS
        // the obstacle and steering round it cancelled the raid. A chest is shot
        // from a distance now, so a bot raiding one has no reason to be standing in
        // it and every reason to keep steering round the furniture.
        steerAroundObstacles(&state, actor: actor, in: world)

        // Gas is walked around, and LATE - see avoidGas. Still above the goal list,
        // because no errand is worth standing in a cloud for, but no longer above
        // running for your life, and no longer instant.
        avoidGas(&state, actor: actor, dt: dt, in: world)

        // The edge nudge is for roaming. Applying it in a fight fights the bot's
        // own attempt to hold its range near a border.
        if !state.goal.isFight {
            curveAwayFromEdges(&state, actor: actor, in: world)
        }

        // Last, and over the top of everything above: a bot that is not moving is a
        // bot that has to stop doing whatever it is doing.
        shoveOffIfStuck(&state, actor: actor, dt: dt, in: world)

        // Wedged so firmly that backing out has failed twice running: lifted
        // out to the nearest spot it fits (Nov 2026). Heath: bots were
        // "getting stuck in objects and wont snap out of it".
        if state.snapPending {
            state.snapPending = false
            state.stuckStrikes = 0
            if let spot = freeSpot(near: actor, in: world) {
                actor.position = spot
                state.lastPosition = spot
            }
        }

        // Turn towards the desired heading rather than snapping to it.
        state.heading = turn(state.heading,
                             towards: state.desiredHeading,
                             limit: GameConfig.AI.turnRate * dt)

        var commands: [Command] = [.move(state.heading)]

        if let wall = wallToLay(&state, actor: actor, in: world) {
            commands.append(.placeBlock(wall))
            actor.ai = state
        }

        if let stand = arcadeToPlace(actor: actor, in: world) {
            commands.append(.placeArcade(stand.origin, stand.kind))
        }

        if let origin = turretToPlace(actor: actor, in: world) {
            commands.append(.placeTurret(origin))
        }

        if let tile = chestToPlace(actor: actor, in: world) {
            commands.append(.placeChest(tile))
        }

        if let tile = spikesToPlace(actor: actor, in: world) {
            commands.append(.placeSpikes(tile))
        }

        // A beat between raid bombs (Dec 2026: "enemies are sometimes 1
        // shotting reenforced walls"): two bombs a tick apart went off as one
        // blast and took a two-bomb wall in what looked like one hit.
        if state.raidThrowTimer <= 0, let slot = bombToThrow(state: state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
            state.raidThrowTimer = GameConfig.AI.raidThrowGap
            actor.ai = state
        } else if let slot = fightPopper(&state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
            actor.ai = state
        } else if let slot = fightBomb(&state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
            actor.ai = state
        }

        if let slot = stinkToThrow(state: state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
        } else if let slot = foamToThrow(state: state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
        }

        if let purchase = purchaseToMake(actor: actor, in: world) {
            commands.append(.buyItem(purchase))
        } else if wantsBaseUpgrade(actor: actor, in: world) {
            commands.append(.upgradeBase)
        }

        // Anything in the bag that beats what it is wearing goes on at once. This
        // is how a bot re-arms itself after respawning bare-headed, from a spare it
        // picked up earlier - the same move a player makes from the hotbar.
        if let slot = (0..<Inventory.slotCount).first(where: {
            EquipSystem.canEquip(slot: $0, actor: actor)
        }) {
            commands.append(.useItem(slot: slot))
        }

        // Before reaching for a bandage, because that is the order a player uses
        // them in: the perk is what you spend when the fight is still on, the
        // bandage is what you spend when it is over.
        if let slot = perkToUse(state: state, actor: actor, in: world) {
            commands.append(.useItem(slot: slot))
        }

        // Bolted on whenever it is stood by its own wall.
        if let slot = ReinforceSystem.slotToUse(by: actor, in: world) {
            commands.append(.useItem(slot: slot))
        }

        if let slot = healToUse(&state, actor: actor) {
            commands.append(.useItem(slot: slot))
            actor.ai = state
        }

        // Worked out entirely separately from where the bot is walking, so it can
        // back off, circle or run for home without ever taking the blaster off its
        // target. That one separation is what stops fights collapsing into two bots
        // walking into each other.
        // Worked out once and used twice: line of sight is a raycast against every
        // tree and crate on the map, and this is the most expensive thing a brain
        // does. Asking again for the staleness check below would double it.
        let shot = shotToTake(state: state, actor: actor, in: world)

        if let aim = shot {
            commands.append(.shoot(aim))
        }

        // A fight with no shot in it is going nowhere. This is the bot hanging
        // outside a base trying to reach somebody stood behind their own wall,
        // which it can neither shoot through nor walk through - so it counts the
        // time it has spent achieving nothing and eventually goes back to the
        // match. Any shot at all resets it, so a real firefight never trips it.
        if state.goal.isFight, shot == nil {
            state.fightStale += dt

            if state.fightStale > GameConfig.AI.fightPatience {
                state.fightStale = 0
                state.fightCooldown = GameConfig.AI.fightCooldown
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
            }
        } else {
            state.fightStale = 0
        }

        actor.ai = state

        // Open whatever is within reach, whatever the bot was busy doing. Walking
        // past an open-able crate and ignoring it is the sort of thing that gives
        // a bot away.
        // Somebody else's chest in reach is opened like a crate (Dec 2026: "enemy
        // chests shouldnt be shot, they should be opened and looted like regular
        // items") - ChestSystem.openRaided answers the same .openLootbox.
        if world.reachableRaidChest(for: actor) != nil {
            commands.append(.openLootbox)
            state.decisionTimer = 0
            actor.ai = state
        }

        // Standing at its OWN chest under-equipped: take the gear back out.
        //
        // Bots only ever emptied chests belonging to somebody else, which was fine
        // while dying cost a rung or two. It takes everything now, so a bot with a
        // stocked chest ten tiles away and nothing on its head has to be able to do
        // the obvious thing - and it is the same obvious thing the player has to
        // learn to do, demonstrated seven times a match.
        if let chest = world.reachableChest(for: actor), chest.owner == actor.team,
           let slot = gearWorthTaking(from: chest, actor: actor) {
            commands.append(.takeItem(chest: chest.id, slot: slot))
        }

        if world.reachableLootbox(for: actor) != nil {
            commands.append(.openLootbox)

            // Whatever falls out is right there. Re-decide on the next tick so the
            // bot turns for it immediately, instead of wandering off and only
            // noticing seconds later when the timer happens to come round.
            state.decisionTimer = 0
            actor.ai = state
        }

        return commands
    }

    // MARK: - Deciding

    private static func changeOfMind(_ state: inout AIState, actor: Actor, in world: World) {
        // Been walking at the same crate for a while and still not there? Something
        // is in the way that steering cannot solve. Give up and look elsewhere.
        switch state.goal {
        case .loot(let id) where world.lootboxes[id]?.supply == true:
            // No patience at a supply drop. Standing at a locked crate for twenty
            // seconds is not a bot that is stuck, it is a bot that is waiting -
            // which is the whole idea of one.
            break
        case .loot, .collect:
            if state.goalAge > GameConfig.AI.lootPatience {
                state.lootCooldown = GameConfig.AI.lootCooldown
            }
        case .robChest:
            // Same clock as a crate. A bot that cannot get to a chest has usually
            // found a base that is not as open as its wall plan suggested.
            if state.goalAge > GameConfig.AI.lootPatience {
                state.lootCooldown = GameConfig.AI.lootCooldown
            }
        case .farm(let id):
            // Arrived, or given up trying to. Either way take the cooldown, so a
            // bot sweeps a machine and moves on rather than orbiting an empty one -
            // which is the camping the payout cap exists to prevent, and it would
            // be a poor look to have the bots do it.
            //
            // The tokens themselves are picked up by .collect on the way in, so by
            // the time it is standing here there is nothing left to wait for.
            let arrived = world.arcade(id).map {
                $0.hitbox.expanded(by: GameConfig.AI.arcadeReach).contains(actor.position)
            } ?? true

            if arrived || state.goalAge > GameConfig.AI.lootPatience {
                state.lootCooldown = GameConfig.AI.lootCooldown
            }
        case .defend:
            // No patience at all, deliberately. Every other errand here can be
            // given up on; this one ends when the intruder leaves or dies, and
            // steerTowardsGoal drops it the moment either happens. A defender that
            // times out is a defender somebody can outwait.
            break
        case .wreck, .silence:
            // The same clock a crate gets. A machine that cannot be got at is
            // usually one behind a wall the bot has no way through.
            if state.goalAge > GameConfig.AI.lootPatience {
                state.lootCooldown = GameConfig.AI.lootCooldown
            }
        case .rearm:
            // The same clock a crate gets. A bot that cannot reach its own chest
            // has usually had its base taken apart around it, and standing in the
            // rubble is not the answer.
            if state.goalAge > GameConfig.AI.lootPatience {
                state.lootCooldown = GameConfig.AI.lootCooldown
            }
        case .stash:
            // Backs off exactly as a build trip does when something is in the way.
            if state.goalAge > GameConfig.Build.patience {
                state.stashCooldown = GameConfig.Build.patience
            }
        case .build:
            if state.goalAge > GameConfig.Build.patience {
                // Clearing the allowance is what releases the commitment above -
                // otherwise a bot that cannot reach its wall would hold onto the
                // trip forever.
                state.blocksLeftToLay = 0
                state.buildUrgeTimer = Double.random(in: GameConfig.Build.urgeInterval,
                                                     using: &world.rng)
            }
        case .hunt:
            // A hunt gives up. It is the only errand here that can be walked all
            // the way to the end of and still have found nothing, because the thing
            // it is looking for moves - and a bot thirty seconds into an empty
            // search is a bot that has left its own match to go for a walk.
            //
            // Giving up costs it a fresh urge, so it does not simply re-pick the
            // same quarry on the next tick and walk the same empty line again.
            // Not in the endgame, where the hunt knows where they are.
            if state.goalAge > GameConfig.AI.huntPatience, !world.inEndgame {
                state.huntUrgeTimer = Double.random(in: GameConfig.AI.huntUrgeInterval,
                                                    using: &world.rng)
                    * world.difficulty.urgeScale
                state.huntMark = nil
            }
        case .wander, .fight, .retreat, .raid, .mend, .capture:
            // Raiding needs no patience of its own: it ends the moment the wall
            // falls or the last bomb is spent, and raidTarget stops offering it.
            break
        }

        // A base with nothing left standing in it is a base this bot has finished
        // with, and it stops being remembered the moment it is picked clean rather
        // than when the hold runs out.
        //
        // Gated on being THERE, which is the whole care needed here: out of range,
        // remaining() would be answering about a base the bot cannot see, and a
        // raid abandoned under fire would be forgotten at exactly the moment the
        // memory exists to survive. And gated on nothing else - see remaining(),
        // which deliberately has no opinion about the bot's own condition.
        if let victim = state.raidingBase,
           nearEnoughToReturn(to: victim, from: actor, in: world),
           remaining(at: victim, for: actor, in: world) == nil {
            state.raidingBase = nil
            state.raidHold = 0
        }

        var wanted = chooseGoal(for: actor, state: state, in: world)

        // Re-point at the current next wall rather than the one chosen minutes ago,
        // which may well have been laid by now.
        if case .build = wanted, case .build = state.goal,
           let current = world.nextBuildTile(for: actor.team) {
            wanted = .build(current)
        }

        if case .build = wanted, !state.goal.isBuild {
            // Three sizes of armful, in order of urgency. A hole in a finished
            // base is the urgent one: it has to be enough to actually close the
            // breach, or the bot walks off with its base still open and gets
            // robbed again by the next person past. Behind on the wall is the
            // slow-burn one - see GameConfig.Build.blocksWhenBehind for why the
            // armful, and not the priority bump, is what closes that gap.
            let armful: ClosedRange<Int>

            if !state.baseWasComplete {
                armful = GameConfig.Build.blocksWhenUnsealed
            } else if world.baseIsBreached(actor.team) {
                armful = GameConfig.Build.blocksWhenBreached
            } else if world.isFallingBehind(actor.team) {
                armful = GameConfig.Build.blocksWhenBehind
            } else {
                armful = GameConfig.Build.blocksPerVisit
            }

            state.blocksLeftToLay = Int.random(in: armful, using: &world.rng)
        }

        // A raid has been taken on: the urge is spent, whether or not it ends in
        // a chest being emptied. Resetting on the ATTEMPT rather than on success is
        // what stops a bot that cannot reach anybody from trying every single tick
        // for the rest of the match.
        if wanted.isRaiding, !state.goal.isRaiding {
            state.raidUrgeTimer = Double.random(in: GameConfig.AI.raidUrgeInterval,
                                                using: &world.rng)
                * world.difficulty.urgeScale
        }

        // And it remembers WHOSE, which is the thing none of the raiding goals
        // could say on their own - see AIState.raidingBase.
        //
        // Refreshed on every raiding goal rather than only on the first, so a bot
        // that opens a wall, takes the chest and starts on the machine is holding a
        // hold that reaches to the end of the job rather than one that started
        // running down at the wall.
        if wanted.isRaiding, let victim = base(of: wanted, in: world) {
            state.raidingBase = victim
            state.raidHold = GameConfig.AI.raidHold
        }

        // Same bargain for a hunt, and for the same reason: spent on setting off
        // rather than on catching anybody, so a bot that never finds its quarry
        // does not re-ask for the rest of the match. A fresh hunt also starts with
        // no mark, so it walks at the quarry's base until it sees them - see
        // AIState.huntMark.
        if case .hunt(let id) = wanted, !isHunt(state.goal) {
            state.huntUrgeTimer = Double.random(in: GameConfig.AI.huntUrgeInterval,
                                                using: &world.rng)
                * world.difficulty.urgeScale
            state.huntMark = nil

            // Joining a fight already going on: it heard the shooting, so it heads
            // for the shooting rather than for their base - see pileOn.
            if let quarry = world.actors[id],
               gang(on: quarry, except: actor.id, in: world).fighting > 0 {
                state.huntMark = quarry.position
            }
        }

        if wanted != state.goal {
            // Only a NEW fight costs a reaction - a bot already shooting at someone
            // does not freeze up again every time it re-picks the same target.
            // Nor does coming back from a grab it made mid-fight.
            let fromAGrab = state.grabbedMidFight
            if wanted.isCombat, !state.goal.isCombat, !fromAGrab {
                state.reactionTimer = reactionDelay(for: actor, in: world)
            }
            var grabbing = false
            if case .collect = wanted { grabbing = state.goal.isCombat || fromAGrab }
            state.grabbedMidFight = grabbing
            state.goal = wanted
            state.goalAge = 0
        }

        // Rolled as a unit value and turned into an angle at the moment of firing,
        // where the range is known. See GameConfig.AI.aimSpread.
        state.aimNoise = Double.random(in: -1...1, using: &world.rng)

        if Double.random(in: 0..<1, using: &world.rng) < GameConfig.AI.strafeFlipChance {
            state.strafeDirection *= -1
        }

        if case .wander = state.goal {
            // Swing off the CURRENT heading rather than picking a fresh direction
            // out of the air, so a change of mind is a course correction and not a
            // pirouette.
            let swing = Double.random(in: -GameConfig.AI.wanderTurn...GameConfig.AI.wanderTurn,
                                      using: &world.rng)
            state.desiredHeading = Vec2.fromAngle(state.heading.angle + swing)
        }
    }

    /// Spotting an enemy interrupts whatever the bot was doing.
    ///
    /// Only picking a NEW fight - a bot already fighting or already running is left
    /// alone, so this cannot re-trigger the reaction delay every tenth of a second.
    private static func reactToThreats(_ state: inout AIState, actor: Actor, in world: World) {
        // Already running - nothing to reconsider.
        if state.goal.isRetreat { return }

        // Mid-fight and hurt: break off NOW. Waiting for the ordinary decision
        // timer means up to three more seconds of standing there being shot, which
        // is most of why a bot on its last legs looks like it is loitering.
        if case .fight(let id) = state.goal {
            let healthLeft = Double(actor.health) / Double(actor.maxHealth)
            if healthLeft < retreatLine(for: actor, against: world.actors[id], state: state, in: world) {
                state.goal = .retreat(from: id)
                state.goalAge = 0
            }
            return
        }

        // A grab at its feet is finished first - see itemAtItsFeet. It is a
        // second's walk, and the gun keeps firing on the way.
        if case .collect(let id) = state.goal, let item = world.groundItems[id],
           (item.position - actor.position).length <= GameConfig.AI.fightGrabReach + 1 {
            return
        }

        guard state.fightCooldown <= 0 else { return }

        // An open supply drop within reach is grabbed, not fought over: nothing
        // seen - not even being shot - turns a bot away from the best item in the
        // game when it is a few steps from it. See grabbableSupply.
        //
        // Unless somebody else is going to get there first. Then the drop is lost
        // to the run, and the only way to win it is to shoot them - which the case
        // below lets happen, because this bot is at the drop.
        if case .loot(let id) = state.goal,
           let drop = world.lootboxes[id], drop.supply, !drop.isLocked,
           (drop.position - actor.position).length <= GameConfig.SupplyDrop.botGrabRange,
           firstInLine(for: drop, actor: actor, in: world) {
            return
        }

        switch state.goal {
        case .fight, .retreat:
            return

        case .loot(let id) where world.lootboxes[id]?.supply == true:
            // On the way to a drop, the same rule as a raid: seeing somebody is
            // not a reason to stop, being hit is.
            //
            // AT the drop it is the opposite. Everybody there is waiting for the
            // same crate, and standing politely in a crowd until it opens is not a
            // plan - the crate goes to whoever is still alive. So near it, any
            // enemy in sight is reason enough. See contestedDrop.
            guard contestedDrop(near: actor, in: world) != nil
                    || actor.secondsSinceHit < GameConfig.AI.combatRecency else { return }

        case .raid, .capture:
            // Committed (Nov 2026, flags): at the wall or going for the flag,
            // nothing turns it round - not even being shot. Heath: raiders
            // "need to try finish it... FOCUS on taking the flag".
            return

        case .robChest, .wreck, .silence:
            // Mid-raid, and this is the one thing worth NOT reacting to.
            //
            // A raider has spent a bomb, crossed the map and is standing in
            // somebody's base with their chest in front of it. Turning to fight the
            // owner there is how a raid ends with nothing taken: the bomb is gone,
            // the hole is made, and the bot spends the next twenty seconds circling
            // a person instead of the two it needed for the chest. Seeing somebody
            // is not a reason to stop. Being HIT by them is, and that is the test.
            //
            // And it is what makes a defender's shots matter: a raider that refuses
            // to be distracted is one who has to actually be shot off the chest
            // rather than merely walked up to.
            guard actor.secondsSinceHit < GameConfig.AI.combatRecency else { return }

        case .mend:
            // Going home to mend: seeing somebody is no reason to turn round and
            // pick a fight on a sliver of health. Being hit is - then it fights
            // or runs on the health it has, like anybody would.
            guard actor.secondsSinceHit < GameConfig.AI.combatRecency else { return }

        case .build where !state.baseWasComplete:
            // Laying its first wall (Nov 2026): somebody merely in sight is no
            // reason to stop. Being hit is - see the opening build in chooseGoal.
            guard actor.secondsSinceHit < GameConfig.AI.combatRecency else { return }

        case .wander, .loot, .collect, .build, .farm, .stash, .rearm, .defend, .hunt:
            // All interruptible, and the hunt MOST of all: getting close enough to
            // be interrupted is the entire job it was given. This is the line
            // where a hunt turns into a fight.
            //
            // All interruptible. A bot laying bricks - or lining up a throw, or
            // waiting on a payout - while somebody shoots at it is not a bot
            // anyone believes in.
            break
        }

        guard let enemy = nearestVisibleEnemy(to: actor, in: world) else { return }

        let healthLeft = Double(actor.health) / Double(actor.maxHealth)

        if healthLeft < retreatLine(for: actor, against: enemy, state: state, in: world) {
            state.goal = .retreat(from: enemy.id)
        } else {
            // Spotting somebody is no longer a reason to drop everything. It has to
            // be a fight worth interrupting a trip home for - or a rival for a drop
            // this bot is standing at.
            guard shouldEngage(enemy, actor: actor, in: world)
                    || isRivalForDrop(enemy, actor: actor, in: world) else { return }
            state.goal = .fight(enemy.id)
        }

        state.goalAge = 0
        // Straight back from a grab it made mid-fight: it never took its eyes
        // off them - see AIState.grabbedMidFight.
        if !state.grabbedMidFight {
            state.reactionTimer = reactionDelay(for: actor, in: world)
        }
        state.grabbedMidFight = false
    }

    /// Priority order: staying alive, then fighting, then loot, then roaming.
    /// What a bot with empty hands does (Dec 2026) - see
    /// Blaster.startsEmptyHanded: gets away from whoever is shooting it, and
    /// otherwise goes for a blaster - on the ground, in its own chest, or in
    /// the nearest crate. Nil leaves it to the usual list, which is building
    /// its base while no crate is close by.
    private static func unarmedGoal(for actor: Actor, state: AIState, in world: World) -> AIGoal? {
        if actor.secondsSinceHit < GameConfig.AI.combatRecency {
            var nearest: Actor?
            var shortest = GameConfig.AI.engageRange
            for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
                guard let other = world.actors[id], other.team != actor.team, other.isAlive,
                      !other.isHidden, world.isArmed(other) else { continue }
                let distance = (other.position - actor.position).length
                guard distance < shortest else { continue }
                shortest = distance
                nearest = other
            }
            if let nearest { return .retreat(from: nearest.id) }
        }

        var gun: GroundItem?
        var reach = GameConfig.Blaster.unarmedGrabReach
        for id in world.groundItems.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let item = world.groundItems[id], case .item(.blaster) = item.pickup,
                  !world.leftForLocal(item.position) else { continue }
            let distance = (item.position - actor.position).length
            guard distance < reach else { continue }
            reach = distance
            gun = item
        }
        if state.lootCooldown <= 0, let gun { return .collect(gun.id) }
        if let chest = reArmWanted(for: actor, in: world) { return .rearm(chest.id) }

        guard state.lootCooldown <= 0, let crate = nearestCrate(to: actor, in: world) else { return nil }
        let building = !state.baseWasComplete && world.nextBuildTile(for: actor.team) != nil
        if building, world.elapsed < GameConfig.Blaster.unarmedCrateFrom
            || (crate.position - actor.position).length > GameConfig.Blaster.unarmedCrateReach { return nil }
        return .loot(crate.id)
    }

    private static func chooseGoal(for actor: Actor, state: AIState, in world: World) -> AIGoal {
        if !world.isArmed(actor), let goal = unarmedGoal(for: actor, state: state, in: world) { return goal }

        // The base first, from the moment it spawns (Nov 2026). Bots' bases
        // used to stand finished from the first second; Heath: "enemies should
        // still have to walk around the perimeter of the base to build them,
        // but they should prioritise doing this when spawning". So until its
        // base has closed once, a bot builds ahead of everything - crates,
        // supply drops, raids, picking fights - with no urge-timer breaks
        // between armfuls. Only being shot stops it; then the fight and flee
        // branches below take over, and it comes back once that is over.
        if !state.baseWasComplete,
           actor.secondsSinceHit >= GameConfig.AI.combatRecency,
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        // An OPEN supply drop close by beats everything, fighting included. It is
        // the hottest thing on the map, it goes to whoever touches it first, and a
        // bot trading shots beside an open one is handing it to the player.
        //
        // Unless somebody is going to beat it there. Then the run is lost and the
        // only way to the crate is through them, so it shoots whoever is nearest
        // the crate instead.
        if let drop = grabbableSupply(for: actor, in: world) {
            if firstInLine(for: drop, actor: actor, in: world) {
                return .loot(drop.id)
            }
            if let rival = nearestRival(to: drop, for: actor, in: world) {
                return .fight(rival.id)
            }
        }

        // A raid that has got through - the wall is open and the flag still
        // stands - is not given up for a fight or a scare (Nov 2026, flags). It
        // only bails out at AI.raidBailAt health.
        //
        // So is a bot at somebody's wall with a bomb (Nov 2026): the owner
        // shooting at it from inside is exactly what it came to get past, and
        // stopping to trade shots with somebody behind a wall is how raids on a
        // player who was at home used to fizzle out.
        var committed = state.raidingBase.map {
            $0 != actor.team && world.baseIsBreached($0) && world.hasFlag($0)
        } ?? false
        if case .raid(let wall) = state.goal, world.map[wall].blockOwner != nil,
           canBreach(wall, actor: actor, in: world) {
            committed = true
        }

        // Something worth having right at its feet, mid-fight or not (Nov 2026):
        // a better helmet or blaster, a perk, fireworks, or healing while hurt.
        // A step or two sideways is worth it even under fire - the gun keeps
        // shooting on the way (see shotToTake) - and walking past a Blaster 5
        // lying between you and the bot you are trading shots with is what gives
        // a bot away. Not while committed to a raid.
        if !committed, state.lootCooldown <= 0,
           let item = itemAtItsFeet(for: actor, in: world) {
            return .collect(item.id)
        }

        if state.fightCooldown <= 0, let enemy = nearestVisibleEnemy(to: actor, in: world) {
            let healthLeft = Double(actor.health) / Double(actor.maxHealth)

            // Hurt and in danger: get out. Note this only holds while an enemy is
            // actually near - once it is safe, or once it has drunk its way back to
            // health, the bot turns round and fights rather than hiding at home for
            // the rest of the match.
            //
            // Running is judged on seeing ANYBODY, unlike fighting. You flee from
            // whoever is there; you do not pick who to flee from.
            // Earlier against somebody much better kitted - see retreatLine.
            let bailAt = committed ? GameConfig.AI.raidBailAt
                : retreatLine(for: actor, against: enemy, state: state, in: world)
            if healthLeft < bailAt {
                return .retreat(from: enemy.id)
            }

            // A fight it does not want simply falls through to the rest of the list,
            // and the bot gets on with looting, building or raiding instead.
            //
            // And it does not want one at all while it is mid-raid unless somebody
            // is actually hitting it - the same rule reactToThreats applies, applied
            // here too, or the decision timer would undo on its own clock what the
            // threat scan had just declined to do.
            // A supply run counts as a raid here: it is an errand worth not being
            // distracted from.
            //
            // Only on the WAY to one, though. Once it is there, the people around
            // the drop are the competition and are fought - see contestedDrop.
            let atDrop = contestedDrop(near: actor, in: world) != nil
            let raiding = state.goal.isRaiding
                || (isSupplyRun(state.goal, in: world) && !atDrop)
            let underFire = actor.secondsSinceHit < GameConfig.AI.combatRecency
            let rival = isRivalForDrop(enemy, actor: actor, in: world)

            if !(raiding && !underFire), !committed,
               rival || shouldEngage(enemy, actor: actor, in: world) {
                // Shut in their own base, and this bot is carrying the way in:
                // blow the wall and go for the flag, rather than trade shots
                // with somebody behind a wall (Dec 2026). Heath: "enemies are
                // hovering the base and not raiding, they can raid me and they
                // should!"
                if holedUp(enemy, in: world), world.raidable(enemy.team),
                   roomToRaid(enemy.team, cap: GameConfig.AI.raiders(on: enemy.team, in: world),
                              except: actor.id, in: world),
                   let wall = breachTile(into: enemy.team, for: actor, in: world),
                   canBreach(wall, actor: actor, in: world) {
                    return .raid(wall)
                }
                return .fight(enemy.id)
            }
        }

        // Somebody is standing in your base.
        //
        // Above the repair, above the raid, above the loot - above everything
        // except not dying, which is the branch immediately overhead. This is the
        // system that was simply missing: there was no concept of defending a base
        // anywhere in this file, so a raid was a five-second errand run against an
        // absent owner. The only reaction to being broken into was to walk home and
        // REPAIR, and canBuild refuses for the twelve seconds of raid grace, so the
        // owner arrived and stood in the doorway doing nothing at all while their
        // chest was emptied in front of them.
        //
        // It answers on the claim rather than the wall, so it fires while the
        // raider is still climbing through the hole. It is not gated on seeing
        // them: your base being entered is not something you have to spot, and a
        // defender who needed line of sight would be told about it after the raid.
        if let intruder = world.intruder(in: actor.team) {
            return .defend(intruder)
        }

        // Hurt, and not carrying enough to patch itself up: home, and stay there
        // until the base has healed it. Under defending, because a bot at home
        // with an intruder in its base is exactly where it should be anyway; over
        // everything voluntary, because walking out to raid or hunt on a sliver
        // of health with nothing in the bag is just handing somebody a kill.
        if needsToMend(actor, state: state, in: world) {
            return .mend
        }

        // RAIDING, high up (Nov 2026, flags). Heath: "raiding should be a very
        // high priority". Under fleeing, fighting what it sees, defending its
        // own base and mending; over everything else, so a raid in progress is
        // not hijacked by a crate or a hunt halfway through - which is how
        // raids kept failing: the bot blew the wall, its urge timer had just
        // reset, and it wandered off to something else instead of going in.
        //
        // Its own wall open comes first even so: a flag behind a hole is a flag
        // about to be taken.
        if state.baseWasComplete, world.baseIsBreached(actor.team),
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }
        // Mid-breach: keep at the wall while it stands and there is a bomb -
        // or, laying siege to a flag in the endgame, while the next bomb is on
        // its way (Dec 2026, see endgameFlagRaid).
        if case .raid(let wall) = state.goal, world.map[wall].blockOwner != nil,
           canBreach(wall, actor: actor, in: world) || siege(wall, actor: actor, in: world) {
            return .raid(wall)
        }
        // Through the hole: the flag, then whatever is left.
        if let unfinished = unfinishedRaid(for: actor, state: state, in: world) {
            return unfinished
        }
        if let next = unfinishedBusiness(for: actor, in: world) {
            return next
        }
        // The endgame's flags (Dec 2026), ahead of supply drops, loot, stashing
        // and everything else voluntary. Heath: "The enemies really needs to be
        // targetting raids of players with flags left, especially at the end of
        // the game, regardless of whether the player is camped in the base. they
        // shouldnt be hiding in their base". The hunt half of the push stays
        // where it was, further down.
        if let raid = endgameFlagRaid(for: actor, in: world) {
            return raid
        }
        // A supply drop within reach. This high on purpose: it is the one thing
        // on the map built to start a fight, and bots that let it go would simply
        // hand the best gear in the game to whoever turned up - see
        // SupplyDropSystem. Below defending, because your own base comes first.
        // Above starting a new raid since Nov 2026: Heath, "enemies should be
        // going for supply drops too, it feels like sometimes these are
        // basically free, they should feel contested". A raid already under
        // way is finished first (just above).
        let drop = supplyWorthContesting(for: actor, in: world)

        // Loot on the grass worth the detour (Nov 2026, bot looting). Above the
        // endgame push, new raids and hunts, which is the whole fix: collecting
        // lived at the very bottom of this list, so a bot walked past a bomb two
        // tiles off its route, and in the endgame - where the push answers every
        // time - it picked up nothing at all, not even what fell out of the bot
        // it had just beaten. Under the supply drop's claim only when the drop
        // is open; a locked one leaves time for what is right beside the route.
        if state.lootCooldown <= 0,
           let item = itemWorthGrabbing(for: actor, in: world, onTheWayTo: drop) {
            return .collect(item.id)
        }

        if let drop {
            return .loot(drop.id)
        }

        // A machine or turret in the bag (Nov 2026): home to stand it up, ahead
        // of new raids, hunts and the endgame push. Bots' defences used to
        // appear in their bases out of nowhere; now they are handed over and
        // put down by hand - see World.addBotDefences. A short errand, and the
        // stash rule further down sits under the endgame push, which answers
        // almost every time late on, so without this a turret handed over late
        // would ride round in the bag for the rest of the match.
        if state.stashCooldown <= 0, carriesDefence(actor),
           let spot = chestSpotWanted(for: actor, in: world) {
            return .stash(spot)
        }
        // Somebody else's raid nearby: a base standing open with its flag up.
        // Get in on it - take the flag yourself, and fight whoever is there
        // (Nov 2026, flags). Heath: "nearby players should notice raids and
        // try and 3rd party the raid". See AI.thirdPartyRange.
        if !world.isOpening, let joined = thirdParty(for: actor, in: world) {
            return joined
        }
        // The endgame (Nov 2026): playing to win - flags that still stand get
        // raided, and everybody left gets hunted down. See endgamePush.
        if let push = endgamePush(for: actor, in: world) {
            return push
        }

        // And a new raid whenever the urge is up.
        if state.raidUrgeTimer <= 0, !world.isOpening, fitForRisk(actor),
           world.matchProgress >= world.difficulty.raidsFrom,
           let raid = raidGoal(for: actor, in: world) {
            return raid
        }

        // Ganging up on whoever is running away with the match: joining a fight
        // another bot has started with them, or a raid on their base. What turns
        // one bot at a time - which a good player never noticed - into two or
        // three at once.
        if let joined = pileOn(for: actor, in: world) {
            return joined
        }

        if let joined = raidParty(for: actor, in: world) {
            return joined
        }

        // A rare crate on a machine's spot (Nov 2026). Right under a supply
        // drop: they are the two things on the map worth crossing it for, and
        // the bots should be there when you are - see AI.rareCrateRange.
        if let crate = rareCrateWorthTheTrip(for: actor, in: world) {
            return .loot(crate.id)
        }

        // Somebody has put a hole in a finished base. Everything else waits.
        //
        // Above the build commitment rather than folded into it, because this is
        // not the slow business of building - it is a door standing open, and the
        // chest behind it is being emptied while the bot thinks about it.
        if state.baseWasComplete, world.baseIsBreached(actor.team),
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        // The FIRST wall, before anything but a fight.
        //
        // Walls cost nothing. There is no material to fetch, nothing spent, no
        // reason on earth for a bot to have an unfinished base four minutes in -
        // and every version of "make them build faster" so far has been a rate,
        // when the thing actually holding them up was the queue. Below this line
        // sit gear detours, raiding, errands and shopping, and each of them fires
        // readily enough that the build urge underneath rarely got its turn.
        //
        // Only until the base has closed ONCE. After that building goes back to
        // its usual place on the urge timer, and a hole in a finished base is
        // handled above this anyway. So it is not a rule that turns bots into
        // bricklayers - it is a rule that says the opening two minutes are for
        // getting the thing up, which is what the opening two minutes are for.
        //
        // Still on the urge timer, so a bot lays an armful, goes and does
        // something else for three or four seconds, and comes back. It builds fast
        // without going deaf to the rest of the match.
        //
        // And after it has closed too (Nov 2026): a missing corner, or a hole
        // with a turret just inside it, leaves no way in, so the base counts as
        // sealed and nothing above sends anybody to fix it. Heath: corners
        // "get missed once a base is built and cant be fixed".
        if state.buildUrgeTimer <= 0,
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        // Somebody is running away with the match, and this bot has decided to go
        // and do something about it in person.
        //
        // Placed here on purpose: under defending your own base and under getting
        // the first wall up, because those are yours and this is somebody else's
        // problem - but over every errand below, because an errand is exactly what
        // a hunt has always lost to. Everything down there fires readily, and a
        // thing that is always eighth in line never happens.
        //
        // It is the only goal in this list that goes looking for a PERSON. Fights
        // were acquired at twelve tiles by line of sight and dropped again at
        // sixteen, so nothing ever followed anybody: a player who kept moving chose
        // every fight they were in, and choosing your fights is most of what
        // dominating a match consists of.
        if state.huntUrgeTimer <= 0, fitForRisk(actor),
           let quarry = worthHunting(for: actor, in: world),
           let goal = chase(quarry, for: actor, in: world) {
            return goal
        }

        // Gear on the grass that beats what it is holding used to be asked for
        // here. It moved up the list in Nov 2026 - see itemWorthGrabbing, under
        // the supply drop.

        // The raid urge, and this is the highest anything voluntary sits.
        //
        // Above the build commitment on purpose - see AIState.raidUrgeTimer. Every
        // previous attempt at "more raiding" made the targets richer or the bots
        // keener and changed almost nothing, because the problem was never that a
        // bot did not want to rob somebody. It was that by the time the question
        // was asked it had already committed to an armful of walls, and finishing
        // that set another timer, and the cycle closed over the top of raiding.
        //
        // Only when it has what a raid needs, which chestWorthRobbing already
        // knows: supplies to travel on, a way in, and something at the far end
        // worth taking. When it does, it goes now rather than after the wall.
        //
        // FINISH THE JOB FIRST. Standing in a base that is already open, with
        // anything left in it, beats setting out for a different one - and it beats
        // the urge timer, because the timer is there to stop a bot re-deciding to
        // BREAK IN every tick, and this bot is already in. Without it a raider
        // cracked one chest and wandered off past the second one and the machine,
        // which is how a base that had been broken into stayed worth breaking into.
        //
        // Behind the loot cooldown, which is the escape hatch. changeOfMind sets it
        // when a rob or a wreck has run past its patience, and without it a bot
        // that could see the last chest but not get to it would re-pick the same
        // unreachable target every tick for the rest of the match, standing in
        // somebody's base doing nothing at all.
        if state.lootCooldown <= 0,
           let next = unfinishedBusiness(for: actor, in: world) {
            return next
        }

        // The urge picks a BASE, not a chest: an empty chest is no reason to leave a player alone.
        // Not in the opening: those seconds are for looting and building, and a
        // match that starts at full volume has nowhere to build to.
        if state.raidUrgeTimer <= 0, !world.isOpening, fitForRisk(actor),
           world.matchProgress >= world.difficulty.raidsFrom,
           let raid = raidGoal(for: actor, in: world) {
            return raid
        }

        // A machine standing in a base somebody has already opened.
        //
        // Below the chests, because loot you can carry beats loot you can only
        // deny - but above everything else here, because an open base is a clock:
        // the owner is on their way home to shut it, and after that the machine is
        // behind a wall again.
        if state.raidUrgeTimer <= 0, !world.isOpening, fitForRisk(actor),
           world.matchProgress >= world.difficulty.raidsFrom,
           let machine = machineWorthWrecking(for: actor, in: world) {
            return .wreck(machine.id)
        }

        // A trip home is a commitment.
        //
        // Without this a bot re-weighs building against every crate it walks past,
        // and since there is nearly always a crate worth a detour it oscillates
        // between the two - drifting a little way towards each and arriving at
        // neither. Fighting still interrupts, because that is checked above.
        if case .build = state.goal,
           state.blocksLeftToLay > 0,
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        // Nothing on its head and a chest at home that has something. Above every
        // other errand and all of the aggression, because a bot that has just
        // respawned bare is not going to win the fight it is walking into, and the
        // whole reason this game asks anybody to keep a base is that it is the
        // thing you come back to.
        //
        // It ends the moment the gear is out of the chest - reArmWanted stops
        // answering once the bot is carrying better than the chest holds - so it
        // cannot become a bot that lives at home.
        //
        // The cooldown gate is not decoration. changeOfMind has always set a loot
        // cooldown when a re-arm runs past its patience, and for two commits nothing
        // read it on this path: a bot that could SEE gear in its own chest and not
        // reach it - wedged between the chest and the wall of a small base, which is
        // where chests get put - re-picked the same errand every tick and spent the
        // rest of the match walking into its own furniture. Exactly the failure the
        // comment above unfinishedBusiness describes, in the one goal that had no
        // gate. Patience that nothing checks is not patience.
        if state.lootCooldown <= 0,
           let chest = reArmWanted(for: actor, in: world) {
            return .rearm(chest.id)
        }

        // A chest in the bag and a base to put it in. Above the aggression list
        // because it is a short errand with a large payoff - a base with no chest in
        // it is a base nobody has any reason to break into, including the bot's own
        // reason to have built it. It ends the moment the chest is out of the bag,
        // so it cannot hold anyone up.
        //
        // No longer waits for a build urge. The urge timer is there to stop bots
        // commuting home constantly, and this is not a commute - the base is already
        // shut, the thing is already in the bag, and the errand ends when it is out
        // of it. All the gate ever did was leave a finished base standing empty for
        // up to eight seconds at a time while its owner carried the reason to raid
        // it around the map.
        if state.stashCooldown <= 0,
           let spot = chestSpotWanted(for: actor, in: world) {
            return .stash(spot)
        }

        // Behind on the wall. Building comes before any of the aggression below,
        // because a bot that never closes its base is a bot that never has a chest
        // worth anyone raiding - including its own reason to exist on this map.
        if world.isFallingBehind(actor.team),
           let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        // FINISH THE RAID YOU STARTED, whatever happened in the middle of it.
        //
        // This replaces a narrower version that only held onto one chest, and only
        // while the goal was already .robChest. Everything it missed is what the
        // bots were doing wrong: a wall bombed open and then walked away from, a
        // machine left standing beside an emptied chest, and above all a raid that
        // a fight had been declared on top of - because a fight REPLACES the goal,
        // so the errand underneath it was simply gone by the time the shooting
        // stopped.
        //
        // It asks a different question from the search below, deliberately. That
        // one prices a base against every other base on the map and against the
        // walk, which is the right question when choosing where to go and the wrong
        // one when you are already standing in the wreckage of somebody's wall: the
        // walk is nothing, the bomb is spent, and raidWorth has just been knocked
        // down by the raid itself. So this asks only whether anything is LEFT.
        if let unfinished = unfinishedRaid(for: actor, state: state, in: world) {
            return unfinished
        }

        // Somebody's chest, and a way to it. This is the top of the aggression
        // list on purpose: raiding is the point of bases existing, and it used to
        // sit below the supply check where it almost never came up.
        if let chest = chestWorthRobbing(for: actor, in: world) {
            return .robChest(chest.id)
        }

        // Standing next to somebody's wall with a bomb in the bag, and no chest
        // worth the trip. Opportunistic vandalism - it opens a base up for later,
        // and for everybody else.
        if let wall = raidTarget(for: actor, in: world) {
            return .raid(wall)
        }

        // Almost out of supplies: go shopping, base or no base. Healing only - a
        // token is no use to a bot that is about to die.
        //
        // Below robbing now, which is safe rather than lucky: chestWorthRobbing
        // refuses to set out on an empty bag, so whenever this branch is true that
        // one was false. The two cannot both want the bot at once.
        if actor.inventory.totalHealing(of: actor.maxHealth) < GameConfig.AI.emergencyHealingStock,
           state.lootCooldown <= 0 {
            if let item = nearestItem(to: actor, in: world, include: { isHealing($0) }) {
                return .collect(item.id)
            }
            if let crate = nearestCrate(to: actor, in: world) { return .loot(crate.id) }
        }

        // Otherwise the base gets its turn whenever the urge is up. The urge timer
        // is what balances building against looting, not a running comparison
        // against whatever happens to be lying nearby.
        if state.buildUrgeTimer <= 0, let wall = world.nextBuildTile(for: actor.team) {
            return .build(wall)
        }

        if state.lootCooldown <= 0 {
            // Something already on the ground beats walking to a crate: it is
            // closer, and it is usually the thing this bot just opened.
            if let item = nearestItem(to: actor, in: world) {
                return .collect(item.id)
            }

            // Crate or machine, whichever is actually nearer.
            //
            // Compared by distance rather than ranked, and that is not fussiness.
            // Rank machines above crates and a bot stops opening crates; rank them
            // below and it never visits a machine at all, because with forty-two
            // crates on the map there is always one in range - the fall-through
            // would be unreachable code that reads like a feature. That exact
            // mistake is what stopped bots building their bases a few weeks ago.
            let crate = nearestCrate(to: actor, in: world)
            let machine = nearestArcade(to: actor, in: world)

            switch (crate, machine) {
            case let (crate?, machine?):
                let toCrate = (crate.position - actor.position).length
                let toMachine = (machine.centre - actor.position).length
                return toMachine < toCrate ? .farm(machine.id) : .loot(crate.id)
            case let (crate?, nil):
                return .loot(crate.id)
            case let (nil, machine?):
                return .farm(machine.id)
            case (nil, nil):
                break
            }
        }

        return .wander
    }

    // MARK: - Ground items (Nov 2026)
    //
    // Heath: "enemies need to be a bit smarter with like ground items like they
    // should try pick them up". Two questions, at two places in chooseGoal: what
    // is at its feet worth a step even mid-fight (itemAtItsFeet, above fighting),
    // and what is worth a short detour from any errand short of a raid
    // (itemWorthGrabbing, under the supply drop). Both ask Actor.wants, the same
    // test the pickup code uses, so a bot never sets off for something it would
    // then decline. Both walk the items in id order, so a seed replays the same.

    /// A better helmet or blaster, a perk, fireworks, or healing while hurt,
    /// within AI.fightGrabReach.
    private static func itemAtItsFeet(for actor: Actor, in world: World) -> GroundItem? {
        let hurt = Double(actor.health) / Double(max(1, actor.maxHealth))
            < GameConfig.AI.fightGrabHurtAt
        var best: GroundItem?
        var shortest = GameConfig.AI.fightGrabReach

        for id in world.groundItems.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let item = world.groundItems[id], actor.wants(item.pickup),
                  !world.leftForLocal(item.position),
                  case .item(let type) = item.pickup else { continue }
            let prized = groundWorth(item.pickup, for: actor, healingShort: false)
                >= GameConfig.AI.prizedWorth
            guard prized || (hurt && type.isHealing) else { continue }
            let distance = (item.position - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            best = item
        }

        return best
    }

    /// The thing on the ground most worth a detour right now, or nil.
    ///
    /// Anything wanted within AI.grabReach. Further out, how far depends on what
    /// it is - see groundWorth: prized things reach AI.upgradeSearchRange, useful
    /// ones AI.usefulItemReach. Ranked by worth over distance, so a Blaster 5 six
    /// tiles away beats a token at its feet, and skipped when it would vanish
    /// before the bot got there.
    ///
    /// - Parameter drop: the supply drop the bot is about to set off for. An open
    ///   one is a race and nothing is worth stopping for. A locked one leaves time
    ///   for what is right beside the route, and no more.
    private static func itemWorthGrabbing(for actor: Actor, in world: World,
                                          onTheWayTo drop: Lootbox?) -> GroundItem? {
        if let drop, !drop.isLocked { return nil }

        let short = actor.inventory.totalHealing(of: actor.maxHealth)
            < GameConfig.AI.comfortableHealingStock
        let pace = GameConfig.Player.moveSpeed * actor.speedMultiplier
        var best: GroundItem?
        var bestScore = 0.0

        for id in world.groundItems.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let item = world.groundItems[id], actor.wants(item.pickup),
                  !world.leftForLocal(item.position) else { continue }
            let distance = (item.position - actor.position).length
            let worth = groundWorth(item.pickup, for: actor, healingShort: short)

            var reach = GameConfig.AI.grabReach
            // No detours for loot in the final battle (Nov 2026) - only what is
            // right underfoot.
            if drop == nil, !world.finalBattle {
                if worth >= GameConfig.AI.prizedWorth {
                    reach = max(reach, GameConfig.AI.upgradeSearchRange)
                } else if worth >= GameConfig.AI.usefulWorth {
                    reach = max(reach, GameConfig.AI.usefulItemReach)
                }
            }
            guard distance <= reach, item.timeRemaining * pace > distance else { continue }

            let score = worth / (distance + GameConfig.AI.grabDistanceBias)
            guard score > bestScore else { continue }
            bestScore = score
            best = item
        }

        return best
    }

    /// What something on the grass is worth to this bot, roughly in the order a
    /// good player would pick things up. Prized (AI.prizedWorth and up): a rung
    /// of gear, a perk, fireworks. Useful (AI.usefulWorth and up): anything
    /// thrown, and healing while it is short.
    private static func groundWorth(_ pickup: Pickup, for actor: Actor,
                                    healingShort: Bool) -> Double {
        switch pickup {
        case .token(let amount):
            return 1 + Double(amount) / 5
        case .item(let type):
            switch type {
            case .helmet(let tier):  return tier > actor.helmet ? 10 : 1
            case .blaster(let tier): return tier > actor.blaster ? 10 : 1
            case .perk:              return 8
            case .fireworks:         return 8
            case .bomb:              return 6
            case .medkit:            return healingShort ? 7 : 3
            case .bandage:           return healingShort ? 5 : 2
            case .popper, .foam, .stink, .spikes, .sticky: return 4
            case .turret, .chest, .arcade: return 3
            case .reinforce:         return 6
            case .wall:              return actor.inventory.count(of: .wall) < 5 ? 7 : 2
            }
        }
    }

    /// The nearest thing on the ground this bot would actually pick up.
    ///
    /// - Parameter include: narrows it to a kind of pickup. This is not decoration:
    ///   a bot down to its last bandage asks for healing specifically, and without
    ///   the filter the nearest wanted item might be a token - sending it to collect
    ///   currency in the exact moment it was about to die for want of a medkit.
    private static func nearestItem(to actor: Actor,
                                    in world: World,
                                    include: (Pickup) -> Bool = { _ in true }) -> GroundItem? {
        var closest: GroundItem?
        var shortest = Double.greatestFiniteMagnitude

        for item in world.groundItems.values {
            guard include(item.pickup) else { continue }

            // Asks the actor the same question the pickup code will, so a bot can
            // never set off for something it would then decline to take.
            guard actor.wants(item.pickup) else { continue }

            // A bandage is worth a few steps. A better helmet is worth a walk - it is
            // the difference between winning the next fight and losing it, so it
            // gets the same reach a crate does.
            let worthTravelling: Double
            switch item.pickup {
            // A perk travels as far as gear does. It is worth about half a health
            // bar in the fight it is spent in, which beats anything else that ends
            // up lying on the grass.
            case .item(.helmet), .item(.blaster), .item(.perk):
                worthTravelling = GameConfig.AI.lootSearchRange
            case .item:
                worthTravelling = GameConfig.AI.itemSearchRange
            case .token:
                worthTravelling = GameConfig.AI.tokenSearchRange
            }

            let distance = (item.position - actor.position).length
            guard distance < worthTravelling, distance < shortest else { continue }
            shortest = distance
            closest = item
        }

        return closest
    }

    /// The wall of the base most worth opening, at the point most worth opening it.
    ///
    /// Two questions, and they are answered in that order. WHICH base is worth what
    /// is inside it less the walk - see World.lootValue, which prices a base once so
    /// this and chestWorthRobbing cannot disagree about which one is rich. WHERE is
    /// then the tile nearest the loot itself, so the hole comes out somewhere
    /// useful: blowing the far side open and walking round is the sort of thing
    /// that makes a bot look like it is following a rule rather than robbing
    /// somebody.
    ///
    /// A machine counts as loot here, which is what puts a base with nothing but an
    /// arcade in it back on the map. The blast that opens a wall beside one usually
    /// takes the machine with it, so the twenty-five tokens come out of the same
    /// bomb as the hole.
    private static func wallGuarding(theLootOf actor: Actor, in world: World) -> GridPoint? {
        var bestTile: GridPoint?
        var bestScore = Double(GameConfig.AI.raidWorthOpening)

        for (team, claim) in world.claims.sorted(by: { $0.key.raw < $1.key.raw })
        where team != actor.team && world.raidable(team) {
            // The whole price, standing and neglect included - see World.raidWorth.
            // This used to ask lootValue, which is only what is in the chests, and
            // then refuse outright on a base worth nothing. That is the line that
            // made the player unraidable: their chest is theirs to fill, so an
            // unbanked or already-cracked base priced at zero and was skipped
            // before any of the reasons to go there were even considered.
            let toBase = (claim.centreTile.center - actor.position).length
            let score = world.raidWorth(of: team) - toBase * GameConfig.AI.raidDistanceCost
                - Double(world.baseLevel(of: team)) * GameConfig.AI.raidLevelCost
            guard score > bestScore else { continue }

            guard let tile = breachTile(into: team, for: actor, in: world),
                  canBreach(tile, actor: actor, in: world) else { continue }
            bestScore = score
            bestTile = tile
        }

        return bestTile
    }

    /// Who is worth crossing the map for.
    ///
    /// The leader, if there is one worth the name - World.lead measures that the
    /// same way for all eight teams, so this points at a runaway bot exactly as
    /// readily as at a runaway player, and the bots do not need to know which they
    /// are looking at.
    ///
    /// Gated on carrying some healing, like the raiding pickers are and for the
    /// same reason: arriving at the best player in the match with an empty pocket
    /// is a donation. That gate is also why a hunt cannot dogpile even when every
    /// bot's urge happens to come round together - the ones that have been losing
    /// fights are out of bandages and stay home.
    ///
    /// Sorted by id, because two teams on the same lead would otherwise resolve out
    /// of dictionary order and two runs of one seed would diverge.
    private static func worthHunting(for actor: Actor, in world: World) -> Actor? {
        // Nobody goes looking for a fight in the opening - see Match.opening -
        // and nobody goes looking for one hurt or without heals.
        guard !world.isOpening, !world.sparesLocal, fitToPickFight(actor) else { return nil }

        // You, when you are near enough and not already being chased by a
        // couple of others (Dec 2026) - see AI.playerHuntRange.
        // In a party match, whichever player is nearest.
        let near = world.people.compactMap { world.actors[$0] }
            .filter { $0.isAlive && !$0.isHidden && $0.team != actor.team
                && ($0.position - actor.position).length <= GameConfig.AI.playerHuntRange }
            .sorted { a, b in
                let toA = (a.position - actor.position).length, toB = (b.position - actor.position).length
                return toA != toB ? toA < toB : a.id.raw < b.id.raw
            }
        for me in near {
            let chasing = world.actors.values.filter { other in
                guard other.id != actor.id, let goal = other.ai?.goal else { return false }
                if case .hunt(let id) = goal { return id == me.id }
                return false
            }.count
            if chasing < world.difficulty.huntersOnPeople { return me }
        }

        guard world.difficulty.pressesTheLeader else {
            return bountyWorthHunting(for: actor, in: world)
                ?? nearbyWorthHunting(for: actor, in: world)
        }

        var best: Actor?
        var bestLead = GameConfig.AI.huntsLeaderAt

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let candidate = world.actors[id],
                  candidate.isAlive, !candidate.isHidden,
                  candidate.team != actor.team else { continue }

            let ahead = world.lead(of: candidate.team)
            guard ahead > bestLead else { continue }

            bestLead = ahead
            best = candidate
        }

        return best ?? bountyWorthHunting(for: actor, in: world)
            ?? nearbyWorthHunting(for: actor, in: world)
    }

    /// THE ENDGAME (Nov 2026). Once the field is down to the last few, or the
    /// match is running late (World.inEndgame), a bot stops minding its own
    /// business and plays to win. Heath: enemies "should be smarter about
    /// winning the game... targeting players that still have their flag end
    /// game, going harder at PvP when a player doesn't have their flag
    /// anymore... they should be coming at you... Should need to protect the
    /// base at the end if you still have your flag".
    ///
    /// First, any base whose flag still stands - that team keeps respawning
    /// until it falls, so it is the thing standing between this bot and the
    /// win. Bombs on the wall if it is shut, straight for the flag if it is
    /// open. Any distance up to AI.endgameFlagRaidReach, and the player's base
    /// counts for more, so a player who still has a flag has to defend it.
    ///
    /// Otherwise it hunts. The nearest enemy, with the player and anybody
    /// whose flag is already gone counting as nearer than they are - so the
    /// last players are come for rather than waited for, and somebody on their
    /// last life gets finished. No more than AI.endgameGang on one person.
    private static func endgamePush(for actor: Actor, in world: World) -> AIGoal? {
        guard world.inEndgame || world.finalBattle, !world.isOpening else { return nil }
        let final = world.finalBattle
        let health = Double(actor.health) / Double(max(1, actor.maxHealth))
        guard health >= GameConfig.AI.endgameFightFitAt else { return nil }

        // Flags first - normally already answered higher up the list, see
        // endgameFlagRaid.
        if let raid = endgameFlagRaid(for: actor, in: world) { return raid }

        var quarry: (goal: AIGoal, felt: Double)?
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let other = world.actors[id], other.isAlive, other.team != actor.team else { continue }
            var felt = (other.position - actor.position).length
            if world.flagLost(other.team) { felt *= GameConfig.AI.endgameFlaglessPull }
            if world.isPerson(other.id) {
                felt *= final ? GameConfig.AI.finalPlayerPull : GameConfig.AI.endgamePlayerPull
            }
            let crowd = gang(on: other, except: actor.id, in: world)
            guard crowd.fighting + crowd.coming
                    < (final ? GameConfig.AI.finalGang : GameConfig.AI.endgameGang) else { continue }
            guard felt < (quarry?.felt ?? .greatestFiniteMagnitude),
                  let goal = chase(other, for: actor, in: world) else { continue }
            quarry = (goal, felt)
        }
        return quarry?.goal
    }

    /// The endgame's flag raid (Dec 2026): the best base whose flag still
    /// stands, scored by walk (AI.endgameFlagRaidReach) with the player's own
    /// well ahead (AI.endgamePlayerBaseBonus). Open: go for the flag, up to the
    /// endgame's gang size at once rather than the usual two - a player
    /// standing guard over their flag is exactly who this is for. Shut: the
    /// wall nearest a clear walk to the flag. A bot short of bombs goes and
    /// waits at that wall for the next one (see AI.endgameBombSupplyInterval)
    /// - but only if it will have them soon after it gets there (Dec 2026, see
    /// secondsToBreach). Otherwise this base is not for it right now, and it
    /// tries the next, or moves on.
    private static func endgameFlagRaid(for actor: Actor, in world: World) -> AIGoal? {
        guard world.inEndgame || world.finalBattle, !world.isOpening else { return nil }
        let health = Double(actor.health) / Double(max(1, actor.maxHealth))
        guard health >= GameConfig.AI.endgameFightFitAt else { return nil }
        let crowd = world.finalBattle ? GameConfig.AI.finalGang : GameConfig.AI.endgameGang

        var best: (goal: AIGoal, score: Double)?
        for (team, claim) in world.claims.sorted(by: { $0.key.raw < $1.key.raw })
        where team != actor.team && world.raidable(team) && world.hasFlag(team)
            && !world.isKnockedOut(team) {
            let distance = (claim.centreTile.center - actor.position).length
            var score = GameConfig.AI.endgameFlagRaidReach - distance
            if world.isPersonsBase(team) { score += GameConfig.AI.endgamePlayerBaseBonus }
            guard score > 0, score > (best?.score ?? 0) else { continue }

            let goal: AIGoal?
            let room = roomToRaid(team, cap: crowd, except: actor.id, in: world)
            if world.baseIsBreached(team) {
                goal = room ? .capture(team) : nil
            } else if world.isPersonsBase(team), !room {
                // The player's base already has its raiders (Dec 2026).
                goal = nil
            } else if let wall = breachTile(into: team, for: actor, in: world),
                      breachInReach(wall, actor: actor, in: world) {
                goal = .raid(wall)
            } else {
                goal = nil
            }
            if let goal { best = (goal, score) }
        }
        return best?.goal
    }

    /// Whether a raid on this wall is an endgame siege on a standing flag -
    /// kept up while the bot waits for its next bomb (Dec 2026).
    private static func siege(_ wall: GridPoint, actor: Actor, in world: World) -> Bool {
        guard world.inEndgame || world.finalBattle,
              let owner = world.map[wall].blockOwner, owner != actor.team else { return false }
        return world.hasFlag(owner) && !world.isKnockedOut(owner)
            && Double(actor.health) / Double(max(1, actor.maxHealth)) >= GameConfig.AI.endgameFightFitAt
            && secondsToBreach(wall, actor: actor, in: world) <= GameConfig.AI.siegePatience
    }

    /// Seconds until this bot carries enough to open this wall (Dec 2026):
    /// nought if it already does, else when its free top-up will have made up
    /// the difference - or infinity if that will never be enough.
    ///
    /// What stops a bot short of bombs hovering outside a wall it cannot
    /// open. Heath: "enemies are hovering around my base without bombs and
    /// just staying there. they need to be smarter, either move on or go for
    /// the raid." So it waits only when the next bomb is close - see
    /// AI.siegePatience - and otherwise goes and does something else.
    private static func secondsToBreach(_ tile: GridPoint, actor: Actor, in world: World) -> Double {
        if canBreach(tile, actor: actor, in: world) { return 0 }
        guard let state = actor.ai, world.bombsAllowed,
              world.elapsed >= GameConfig.AI.bombSupplyFrom else { return .infinity }
        let needed = bombsToBreach(tile, in: world)
        let cap = world.inEndgame || world.finalBattle ? GameConfig.AI.endgameBombSupplyCap
            : world.matchProgress >= GameConfig.AI.bombSupplyCapLateFrom ? GameConfig.AI.bombSupplyCapLate
            : GameConfig.AI.bombSupplyCap
        guard needed <= cap else { return .infinity }
        let short = needed - actor.inventory.count(of: .bomb)
        return max(0, state.bombSupplyTimer)
            + Double(max(0, short - 1)) * AISystem.bombSupplyInterval(in: world)
    }

    /// Whether it is worth heading for this wall now: the bombs to open it
    /// will be in hand by the time the bot has walked there, give or take
    /// AI.siegePatience.
    private static func breachInReach(_ tile: GridPoint, actor: Actor, in world: World) -> Bool {
        let walk = (tile.center - actor.position).length / GameConfig.Player.moveSpeed
        return secondsToBreach(tile, actor: actor, in: world) <= walk + GameConfig.AI.siegePatience
    }

    /// Whether somebody is shut in their own base, behind a wall that stands.
    private static func holedUp(_ person: Actor, in world: World) -> Bool {
        guard !world.baseIsBreached(person.team) else { return false }
        return world.enclosure(of: person.team).room.contains(GridPoint(containing: person.feet))
    }

    /// How to go after a person (Dec 2026). Out in the open: hunt them. Shut
    /// in their base: the way in is the wall, so raid it - if the bombs to
    /// open it are close (see breachInReach). If not, nil: there is no point
    /// walking over to stand outside their wall, which is what every hunt
    /// used to do to a player sat at home, and the bot gets on with
    /// something else instead.
    private static func chase(_ quarry: Actor, for actor: Actor, in world: World) -> AIGoal? {
        guard holedUp(quarry, in: world) else { return .hunt(quarry.id) }
        guard world.raidable(quarry.team),
              roomToRaid(quarry.team, cap: GameConfig.AI.endgameGang, except: actor.id, in: world),
              let wall = breachTile(into: quarry.team, for: actor, in: world),
              breachInReach(wall, actor: actor, in: world) else { return nil }
        return .raid(wall)
    }

    /// Whether any enemy flag this bot could raid still stands.
    private static func anyFlagToRaid(for actor: Actor, in world: World) -> Bool {
        world.claims.keys.contains { team in
            team != actor.team && world.raidable(team) && world.hasFlag(team) && !world.isKnockedOut(team)
        }
    }

    /// Anybody close by who is a fair fight (Nov 2026): the nearest enemy
    /// within AI.nearbyHuntRange who does not outgear this bot and is not
    /// already being chased by AI.nearbyHuntGang others. What makes a match
    /// feel like PvP rather than everybody minding their own base - Heath,
    /// "it should feel a bit more pvp". In id order on a tie.
    private static func nearbyWorthHunting(for actor: Actor, in world: World) -> Actor? {
        var best: Actor?
        var shortest = GameConfig.AI.nearbyHuntRange

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let candidate = world.actors[id],
                  candidate.isAlive, !candidate.isHidden,
                  candidate.team != actor.team,
                  !outgeared(actor, by: candidate) else { continue }
            let distance = (candidate.position - actor.position).length
            guard distance < shortest else { continue }
            let chasing = gang(on: candidate, except: actor.id, in: world)
            guard chasing.fighting + chasing.coming < GameConfig.AI.nearbyHuntGang else { continue }
            shortest = distance
            best = candidate
        }

        return best
    }

    /// Somebody nearby on a streak, with a bounty worth the walk.
    ///
    /// On every difficulty, unlike the leader hunt: a bounty is the game saying
    /// "this one is worth stopping", and bots should hear it the way a person
    /// does. Nearest first, so it goes for the one it can actually reach; then
    /// the bigger bounty, then id, so a seed always picks the same.
    private static func bountyWorthHunting(for actor: Actor, in world: World) -> Actor? {
        var best: (actor: Actor, distance: Double)?

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let candidate = world.actors[id],
                  candidate.isAlive, !candidate.isHidden,
                  candidate.team != actor.team,
                  candidate.bounty >= GameConfig.AI.bountyHuntsAt,
                  !outgeared(actor, by: candidate) else { continue }

            let distance = (candidate.position - actor.position).length
            guard distance <= GameConfig.AI.bountyHuntRange else { continue }

            if let current = best {
                if distance < current.distance - 0.001
                    || (abs(distance - current.distance) <= 0.001
                        && candidate.bounty > current.actor.bounty) {
                    best = (candidate, distance)
                }
            } else {
                best = (candidate, distance)
            }
        }

        return best?.actor
    }

    // MARK: - Ganging up

    /// The one actor on a team, alive. Sorted, because this picks a target.
    private static func leader(of team: TeamID, in world: World) -> Actor? {
        world.actors.keys.sorted(by: { $0.raw < $1.raw })
            .compactMap { world.actors[$0] }
            .first { $0.team == team && $0.isAlive }
    }

    /// How many OTHER bots are already after this actor: shooting at them, or on
    /// their way to.
    private static func gang(on quarry: Actor,
                             except me: ActorID,
                             in world: World) -> (fighting: Int, coming: Int) {
        var fighting = 0
        var coming = 0

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) where id != me {
            guard let other = world.actors[id], other.isAlive,
                  let goal = other.ai?.goal else { continue }

            switch goal {
            case .fight(let target) where target == quarry.id,
                 .defend(let target) where target == quarry.id:
                fighting += 1
            case .hunt(let target) where target == quarry.id:
                coming += 1
            default:
                break
            }
        }

        return (fighting, coming)
    }

    /// Whether this bot is in a state to go looking for trouble with somebody
    /// else's: healthy, and carrying something to patch up with afterwards.
    private static func fitToGangUp(_ actor: Actor) -> Bool {
        Double(actor.health) / Double(actor.maxHealth) >= 0.5
            && actor.inventory.totalHealing(of: actor.maxHealth)
                >= GameConfig.AI.emergencyHealingStock
    }

    /// Joining a fight another bot has started with the runaway.
    ///
    /// Only within earshot, only while there is room in the gang, and only as a
    /// hunt - it walks to the fight, and the moment it can see them reactToThreats
    /// turns it into a fight of its own (shouldEngage always agrees to the leader).
    private static func pileOn(for actor: Actor, in world: World) -> AIGoal? {
        guard world.difficulty.pressesTheLeader, fitToGangUp(actor),
              let runaway = world.runaway(against: actor.team),
              let quarry = leader(of: runaway.team, in: world),
              canTarget(quarry, by: actor, in: world),
              (quarry.position - actor.position).length <= GameConfig.AI.pileOnRange
        else { return nil }

        let crowd = gang(on: quarry, except: actor.id, in: world)
        guard crowd.fighting > 0,
              crowd.fighting + crowd.coming < world.difficulty.gangSize else { return nil }

        return chase(quarry, for: actor, in: world)
    }

    /// Joining a raid another bot has started on the runaway's base.
    ///
    /// The raid that the player could always see off - one bot, one bomb, shoot it
    /// on the doorstep - becomes two or three arriving together. A joiner with a
    /// bomb opens a second hole; one without walks over (a hunt with no mark goes
    /// to their base) and goes in through the first once it is open.
    private static func raidParty(for actor: Actor, in world: World) -> AIGoal? {
        guard world.difficulty.pressesTheLeader, fitToGangUp(actor),
              let runaway = world.runaway(against: actor.team)?.team,
              let claim = world.claim(for: runaway),
              (claim.centreTile.center - actor.position).length
                <= GameConfig.AI.raidPartyRange else { return nil }

        var raiders = 0
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) where id != actor.id {
            guard let other = world.actors[id], other.isAlive,
                  other.ai?.raidingBase == runaway else { continue }
            raiders += 1
        }

        guard raiders > 0, raiders < world.difficulty.gangSize,
              // On the player's base, no more than AI.playerBaseRaiders (Dec 2026).
              roomToRaid(runaway, cap: world.difficulty.gangSize, except: actor.id, in: world)
        else { return nil }

        if world.baseIsBreached(runaway) {
            return remaining(at: runaway, for: actor, in: world)
        }

        if let wall = breachTile(into: runaway, for: actor, in: world),
           canBreach(wall, actor: actor, in: world) {
            return .raid(wall)
        }

        return leader(of: runaway, in: world).flatMap { chase($0, for: actor, in: world) }
    }

    /// An enemy chest worth going for.
    ///
    /// Two ways in, and adding the second is most of why raids were so rare. A
    /// base already breached can simply be walked into. A base still sealed can be
    /// OPENED - and a bot carrying a bomb is carrying the way in. Requiring
    /// somebody else to have made the hole first meant that once bases were built
    /// fast and repaired properly, almost nothing was ever open, so almost nothing
    /// was ever robbed.
    ///
    /// The supply check is what lets this sit above the emergency branch. A bot
    /// will not set out on a raid with an empty bag, so whenever this returns
    /// something, that branch was not going to fire anyway - they can never both
    /// want the bot at the same moment.
    /// Anything left to take or break in a base this bot is already inside.
    ///
    /// The difference between a raid and a shoplifting trip. A break-in costs a
    /// bomb, a walk and the owner's attention, and all of that is paid before the
    /// first chest is opened - so leaving with one armful while a second chest and
    /// a machine stand untouched is the worst possible use of the price already
    /// paid. This is what makes a raid an EVENT for the victim: they come home to a
    /// base that has been gone through, not to one drawer left open.
    ///
    /// Only while standing in it. The test is the claim, not the wall, so it holds
    /// while a bot is in the doorway and stops the moment it leaves - which is what
    /// keeps this from being a rule that drags bots back to bases they had given up
    /// on. Whoever left is finished; whoever is still there is not.
    ///
    /// Chests before the machine: loot you can carry beats loot you can only deny.
    private static func unfinishedBusiness(for actor: Actor, in world: World) -> AIGoal? {
        let standing = GridPoint(containing: actor.feet)

        guard let team = world.claims.first(where: { team, claim in
            team != actor.team && claim.contains(standing)
        })?.key else { return nil }

        // And only somewhere that is actually open. A bot that walks into a claim
        // whose wall is shut has not broken in, it is trespassing on the lawn.
        guard world.baseIsBreached(team), world.raidable(team) else { return nil }

        // The flag first, then its turret - see remaining(at:). The base is
        // already open here.
        if world.flagsCapturable, world.hasFlag(team) { return .capture(team) }

        if let turret = turretStanding(at: team, nearest: actor.position, in: world) {
            return .silence(turret.id)
        }

        if let chest = chestToBreak(at: team, for: actor, in: world) {
            return .robChest(chest.id)
        }

        // Sorted, because this picks a target and targets decide outcomes - even
        // though one machine to a base makes the answer unique today.
        if let machine = world.arcades.keys.sorted(by: { $0.raw < $1.raw })
            .compactMap({ world.arcades[$0] })
            .first(where: { $0.owner == team }) {
            return .wreck(machine.id)
        }

        return nil
    }

    /// Somebody's machine, standing in a base that is already open.
    ///
    /// No bomb needed and none checked, which is the point of it: a base with a
    /// hole in it is an invitation, and a bot that walks past one because it is not
    /// carrying a key is a bot that cannot see. The wall being down is the only
    /// permission required.
    ///
    /// Sorted, because this picks a target and targets decide outcomes.
    /// Whose base a raiding goal is against.
    ///
    /// The wall case is the one that matters: a bombed wall is usually the FIRST
    /// thing a bot does to a base, so it is where the memory has to start. Without
    /// it the raid would only be remembered from the chest onwards, which is the
    /// half that was already working.
    private static func base(of goal: AIGoal, in world: World) -> TeamID? {
        switch goal {
        case .robChest(let id):
            return world.chests[id]?.owner
        case .wreck(let id):
            return world.arcade(id)?.owner
        case .silence(let id):
            return world.turrets[id]?.owner
        case .raid(let tile):
            return world.map[tile].blockOwner
        case .capture(let team):
            return team
        case .wander, .loot, .collect, .fight, .retreat, .build, .farm, .stash,
             .rearm, .defend, .hunt, .mend:
            return nil
        }
    }

    /// What is left to do at the base this bot is already raiding, or nil.
    ///
    /// The chest first and the machine second, and it is worth saying why rather
    /// than leaving it to look arbitrary. Both are worth taking; the chest is the
    /// one that can be defended, restocked and emptied by somebody else while you
    /// are busy, so it is the one that stops being available. A machine standing in
    /// a breached base will still be standing in thirty seconds.
    ///
    /// No scoring, no distance cost, no comparison against other bases - see the
    /// call site. This is the question "is there anything still here", and the only
    /// gates on it are the ones about whether the bot can act at all.
    private static func unfinishedRaid(for actor: Actor,
                                       state: AIState,
                                       in world: World) -> AIGoal? {
        guard let victim = state.raidingBase, victim != actor.team,
              nearEnoughToReturn(to: victim, from: actor, in: world) else { return nil }

        // The same supply floor the ordinary search uses. A bot on its last legs
        // should be patching up rather than going back in, and this branch sits
        // ABOVE the emergency supply run exactly as that one does.
        guard !GameConfig.AI.raidNeedsHeals
                || actor.inventory.totalHealing(of: actor.maxHealth)
                    >= GameConfig.AI.emergencyHealingStock else { return nil }

        return remaining(at: victim, for: actor, in: world)
    }

    /// Whether the bot is close enough to a base for the raid on it to still be a
    /// raid rather than a walk.
    private static func nearEnoughToReturn(to victim: TeamID,
                                           from actor: Actor,
                                           in world: World) -> Bool {
        guard let claim = world.claim(for: victim) else { return false }
        return (claim.centreTile.center - actor.position).length
            <= GameConfig.AI.raidReturnRange
    }

    /// What is still standing at a base, with no opinion about whether this bot is
    /// in any condition to take it.
    ///
    /// Split from the gates above it so that "there is nothing left here" and "I
    /// cannot do anything about it right now" are two different answers. They were
    /// one for a moment, and the bug that shape produces is precise: a bot driven
    /// off with no bandages would have read its own empty pockets as the base being
    /// stripped, forgotten the raid, and left.
    private static func remaining(at victim: TeamID,
                                  for actor: Actor,
                                  in world: World) -> AIGoal? {
        // The turret before anything else. Every second spent at a chest or a
        // machine with one still standing is a second spent being shot, and a
        // raid that ignores it ends with the raider carried out.
        // With the flag up for grabs, nothing here until the wall is open -
        // raidGoal picks the wall. Then its turret, then the flag (Nov 2026,
        // flags). Heath: "infiltrate the base, take out turrets and FOCUS on
        // taking the flag".
        //
        // The flag FIRST now, turret or no turret (Dec 2026): Heath, "enemies
        // need to go for the flag when raiding, not just blow the wall and
        // attack a turret?? thats not the goal". The gun still goes to the
        // turret on the way in and while the flag comes down - see
        // shotToTake - but the feet go to the flag. The turret is dealt with
        // after, with the chests and machines.
        if world.flagsCapturable, world.hasFlag(victim) {
            guard world.baseIsBreached(victim) else { return nil }
            return .capture(victim)
        }

        if let turret = turretStanding(at: victim, nearest: actor.position, in: world) {
            return .silence(turret.id)
        }

        // Their chests, every one of them - see chestToBreak.
        if let chest = chestToBreak(at: victim, for: actor, in: world) {
            return .robChest(chest.id)
        }

        // Then anything they were making money with.
        var machine: Arcade?
        var shortest = Double.greatestFiniteMagnitude

        for id in world.arcades.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let candidate = world.arcades[id], candidate.owner == victim else { continue }
            let distance = (candidate.centre - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            machine = candidate
        }

        if let machine { return .wreck(machine.id) }

        return nil
    }

    /// The chest a raider should break next at this base, if any are left.
    ///
    /// The nearest one with something in it first, and then the nearest one
    /// whatever it holds. Empty ones used to be skipped altogether, and that let
    /// the player off every raid: a player's chests are theirs to fill, so they are
    /// often empty, and a raider who broke the wall, found nothing in the chests
    /// and walked out had cost the base a few blocks and nothing else. Breaking
    /// the chest is the raid - the owner loses it, and has to reseal to get it
    /// back.
    ///
    /// Sorted by id before the distance test, so two chests the same distance
    /// away are never split by dictionary order.
    private static func chestToBreak(at victim: TeamID,
                                     for actor: Actor,
                                     in world: World) -> Chest? {
        // Never one already opened (Dec 2026) - it is empty until the owner
        // seals the base again, and going back for it is a bot stuck in a loop.
        let theirs = world.chests(notOwnedBy: actor.team)
            .filter { $0.owner == victim && !$0.looted }
            .sorted { $0.id.raw < $1.id.raw }

        func nearest(_ chests: [Chest]) -> Chest? {
            var best: Chest?
            var shortest = Double.greatestFiniteMagnitude
            for chest in chests {
                let distance = (chest.position - actor.position).length
                guard distance < shortest else { continue }
                shortest = distance
                best = chest
            }
            return best
        }

        let stocked = theirs.filter { $0.contents.slots.contains { $0 != nil } }
        return nearest(stocked) ?? nearest(theirs)
    }

    /// The nearest turret a base still has standing. Sorted, because this picks a
    /// target and two at the same distance must not be split by dictionary order.
    private static func turretStanding(at team: TeamID,
                                       nearest point: Vec2,
                                       in world: World) -> Turret? {
        var best: Turret?
        var shortest = Double.greatestFiniteMagnitude

        for id in world.turrets.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let turret = world.turrets[id], turret.owner == team else { continue }
            let distance = (turret.centre - point).length
            guard distance < shortest else { continue }
            shortest = distance
            best = turret
        }

        return best
    }

    // The best enemy base to raid right now, priced by World.raidWorth (machines, an intact wall,
    // neglect, the lead, and whether a person owns it), and the first job there.
    private static func raidGoal(for actor: Actor, in world: World) -> AIGoal? {
        // Heals are no longer needed to set out on a raid (Nov 2026, flags):
        // with fewer crates most bots carried none, so almost nobody raided.
        guard !GameConfig.AI.raidNeedsHeals
                || actor.inventory.totalHealing(of: actor.maxHealth)
                    >= GameConfig.AI.emergencyHealingStock else { return nil }

        let hasBomb = actor.inventory.count(of: .bomb) > 0
            || actor.inventory.count(of: .fireworks) > 0
        let runaway = world.runaway(against: actor.team)?.team

        var best: AIGoal?
        var bestScore = Double(GameConfig.AI.raidWorthOpening)

        for (team, claim) in world.claims.sorted(by: { $0.key.raw < $1.key.raw })
        where team != actor.team && world.raidable(team) {
            let distance = (claim.centreTile.center - actor.position).length
            guard distance < GameConfig.AI.robRange || team == runaway else { continue }

            // An upgraded base is a harder nut (Nov 2026): priced down by its
            // level, so a soft base nearby is the better raid.
            // And a reinforced one too (Dec 2026: "raids should be a bit more
            // infrequent when your base is reenforced") - it costs more bombs,
            // so a raid there waits for more pressure to build, and a softer
            // base nearby goes first. Never ruled out.
            let score = world.raidWorth(of: team) - distance * GameConfig.AI.raidDistanceCost
                - Double(world.baseLevel(of: team)) * GameConfig.AI.raidLevelCost
                - world.reinforcedShare(of: team) * GameConfig.AI.raidReinforcedCost
            guard score > bestScore else { continue }

            // Already open: straight to its turret, chests or machines. Shut: bomb the wall.
            let goal: AIGoal?
            // An open base that already has its share of raiders is left to
            // them (Nov 2026) - see AI.maxRaidersPerBase.
            if world.baseIsBreached(team),
               !roomToRaid(team, cap: GameConfig.AI.raiders(on: team, in: world), except: actor.id, in: world) {
                goal = nil
            } else if world.isPersonsBase(team),
                      !roomToRaid(team, cap: GameConfig.AI.raiders(on: team, in: world), except: actor.id, in: world) {
                // The player's base already has its raiders (Dec 2026).
                goal = nil
            } else if world.baseIsBreached(team) {
                goal = remaining(at: team, for: actor, in: world)
            } else if hasBomb, let wall = breachTile(into: team, for: actor, in: world),
                      canBreach(wall, actor: actor, in: world) {
                // Only with enough bombs to get through (Nov 2026): an upgraded
                // wall takes two, and one bomb into it is a bomb wasted - see
                // bombsToBreach. Short, and the bot goes and finds more.
                goal = .raid(wall)
            } else {
                goal = nil
            }

            guard let goal else { continue }
            bestScore = score
            best = goal
        }

        return best
    }

    private static func machineWorthWrecking(for actor: Actor, in world: World) -> Arcade? {
        guard actor.inventory.totalHealing(of: actor.maxHealth)
                >= GameConfig.AI.emergencyHealingStock else { return nil }

        // A runaway's machines at any distance - see chestWorthRobbing.
        let runaway = world.runaway(against: actor.team)?.team

        var best: Arcade?
        var shortest = Double.greatestFiniteMagnitude

        for id in world.arcades.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let machine = world.arcades[id],
                  let owner = machine.owner,
                  owner != actor.team,
                  world.raidable(owner),
                  world.baseIsBreached(owner) else { continue }

            let distance = (machine.centre - actor.position).length
            guard distance < GameConfig.AI.robRange || owner == runaway,
                  distance < shortest else { continue }
            shortest = distance
            best = machine
        }

        return best
    }

    private static func chestWorthRobbing(for actor: Actor, in world: World) -> Chest? {
        // The healing gate stays exactly where it is, and it is not a raiding dial.
        // It is what lets this branch sit ABOVE the emergency supply run: a bot
        // that would fail this test wanted supplies anyway, so the two can never
        // both be trying to move it at once. Lower it and a bot on its last legs
        // sets out to rob somebody instead of patching up, and never arrives.
        guard actor.inventory.totalHealing(of: actor.maxHealth)
                >= GameConfig.AI.emergencyHealingStock else { return nil }

        let bombs = actor.inventory.count(of: .bomb)

        // A runaway's base is worth any walk. robRange keeps an ordinary raid
        // local; somebody doubling the field's score is not an ordinary target, and
        // a leader whose base happened to be on the far side of the map from every
        // bot was a leader nobody ever visited.
        let runaway = world.runaway(against: actor.team)?.team

        var best: Chest?
        var bestScore = 0.0

        for chest in world.chests(notOwnedBy: actor.team) where !chest.looted {
            guard world.raidable(chest.owner),
                  world.baseIsBreached(chest.owner)
                    || bombs >= bombsToBreach(team: chest.owner, in: world)
                    || actor.inventory.count(of: .fireworks) > 0 else { continue }

            let distance = (chest.position - actor.position).length
            guard distance < GameConfig.AI.robRange || chest.owner == runaway else { continue }

            // What the BASE is worth, not what this chest holds.
            //
            // The contents used to be a hard gate - an empty chest disqualified the
            // whole base - and that quietly made the player unraidable. Their chests
            // are not stocked for them, because a player's chest is theirs to fill,
            // so a player who banks nothing owns a base that scored zero and was
            // never visited. Bots stock and restock their own, so bots spent every
            // match raiding each other.
            //
            // Three things make a base worth the trip, and any of them will do it:
            // what is in the chests, whether there is a machine to wreck, and how
            // long its owner has been left alone. The third is the one that finds a
            // turtle - see GameConfig.AI.raidPressurePerSecond.
            // Less the walk, which is what keeps a raider robbing the rich base
            // rather than merely the near one. The base is priced in one place -
            // World.raidWorth - so this and the wall-opening search above cannot
            // come to different conclusions about who is worth robbing.
            let score = world.raidWorth(of: chest.owner)
                - distance * GameConfig.AI.raidDistanceCost

            guard score > bestScore else { continue }
            bestScore = score
            best = chest
        }

        return best
    }

    /// The wall standing between this bot and the chest it came for.
    ///
    /// Nearest to the bot rather than nearest to the chest: by the time this is
    /// asked the bot has walked up to the base and is facing whatever is in front
    /// of it, and that is the tile whose removal lets it in.
    private static func wallInTheWay(of chestID: ChestID,
                                     for actor: Actor,
                                     in world: World) -> GridPoint? {
        guard let chest = world.chests[chestID] else { return nil }

        // The wall as BUILT, not the plan. A base is whatever encloses ground now,
        // so a player who walled their own shape has a plan full of empty tiles and
        // a real wall the raider has to get through - and the plan was what this
        // aimed at.
        let ring = world.enclosure(of: chest.owner).wall
        let candidates = ring.isEmpty
            ? Set(world.baseLayouts[chest.owner]?.tiles ?? [])
            : ring

        func isWall(_ point: GridPoint) -> Bool {
            world.map[point].blockOwner == chest.owner
        }

        var straight: GridPoint?
        var straightAway = GameConfig.Bomb.throwRange
        var anyTile: GridPoint?
        var anyAway = GameConfig.Bomb.throwRange

        // Sorted, because this picks where a bomb goes.
        for tile in candidates.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            guard isWall(tile) else { continue }

            let distance = (tile.center - actor.position).length
            guard distance < GameConfig.Bomb.throwRange else { continue }

            if distance < anyAway {
                anyAway = distance
                anyTile = tile
            }

            // A tile in the MIDDLE of a straight run, which is the only kind of
            // hole worth making.
            //
            // Bots were bombing corners, because a corner is what is nearest when
            // you walk up to a base diagonally and nearest was the whole test. A
            // corner is the one place on a wall where a blast does not make a
            // doorway: it takes out the turn and leaves an opening facing two ways
            // at once, with the standing wall of both arms pinching the diagonal
            // the raider then has to walk. They would spend the bomb, fail to get
            // in, and stand outside the hole they had paid for.
            //
            // Neighbours on exactly one axis is the whole test. Both axes is a
            // junction, one of each is a corner, neither is a stub - and none of
            // the three is a run.
            let horizontal = isWall(GridPoint(col: tile.col - 1, row: tile.row))
                && isWall(GridPoint(col: tile.col + 1, row: tile.row))
            let vertical = isWall(GridPoint(col: tile.col, row: tile.row - 1))
                && isWall(GridPoint(col: tile.col, row: tile.row + 1))

            guard horizontal != vertical else { continue }

            if distance < straightAway {
                straightAway = distance
                straight = tile
            }
        }

        // A straight run if there is one in range, and the nearest wall otherwise -
        // because refusing to raid at all is worse than an awkward hole, and a base
        // small enough to be all corners is a base worth getting into anyway.
        return straight ?? anyTile
    }

    /// Whether this fight is worth having.
    ///
    /// Seeing somebody was the whole test before, which is why every bot on the map
    /// converged on you the moment you came into view - eight actors who could see
    /// each other were eight actors fighting, every time, regardless of whether it
    /// made any sense.
    ///
    /// Now a bot fights when it MUST, or when the fight is worth crossing ground
    /// for. Must covers the three cases where declining would look stupid: somebody
    /// shooting at it, somebody at arm's length, and somebody standing in its base.
    /// Past that it weighs the target, and the weighing is already done for it -
    /// a kill is priced by what the victim was carrying, so a well-equipped bot
    /// hunting a fresh spawn is spending a minute on 50 points when a chest is
    /// worth more. The AI is just agreeing with the scoreboard.
    /// Whether somebody's gear is far enough ahead of this bot's that it will
    /// not pick a fight with them - see GameConfig.AI.outgearedBy.
    /// Playing its last life, so playing carefully. With one life each that is
    /// the whole match. Tried switching it off for one-life matches (Nov 2026):
    /// bots raided and hunted more, but wiped each other out and left a 1v1
    /// for the last minute, and Heath preferred it on.
    /// Off again later the same day (Lives.carefulLastLife): Heath wanted
    /// bots going hard at everyone from the start.
    private static func wary(_ actor: Actor) -> Bool {
        GameConfig.Lives.carefulLastLife && actor.onLastLife
    }

    /// Warier on its last life: a smaller gap is enough to keep away.
    private static func outgeared(_ actor: Actor, by enemy: Actor) -> Bool {
        let gap = wary(actor) ? GameConfig.Lives.lastLifeOutgearedBy : GameConfig.AI.outgearedBy
        return enemy.gearWorth - actor.gearWorth >= gap
    }

    /// Whether this bot will set out on something dangerous: a hunt, a raid, a
    /// wreck. Always, while it has a life to spare. On its last one only when
    /// it is fit to pick a fight - healthy and carrying heals - so a bot down to
    /// one life stays home, builds and loots until it is ready.
    ///
    /// The bar is the NORMAL fight bar (AI.fightFitAt), not the stricter
    /// last-life one: with one life every bot is on its last, and holding raids
    /// to the stricter bar meant bots barely raided at all (Nov 2026).
    private static func fitForRisk(_ actor: Actor) -> Bool {
        guard wary(actor) else { return true }
        return Double(actor.health) / Double(max(1, actor.maxHealth)) >= GameConfig.AI.fightFitAt
            && actor.inventory.totalHealing(of: actor.maxHealth)
                >= GameConfig.AI.emergencyHealingStock
    }

    /// Healthy and carrying heals: fit to START a fight. On its last life it
    /// wants to be nearer full first - see GameConfig.Lives.
    private static func fitToPickFight(_ actor: Actor) -> Bool {
        let fitAt = wary(actor) ? GameConfig.Lives.lastLifeFightFitAt : GameConfig.AI.fightFitAt
        let healthy = Double(actor.health) / Double(max(1, actor.maxHealth)) >= fitAt
        // Heals only asked of a careful bot (Nov 2026). Nobody carries any in
        // the first minute, so asking everyone meant nobody started a fight
        // until well into the match.
        guard wary(actor) else { return healthy }
        return healthy
            && actor.inventory.totalHealing(of: actor.maxHealth)
                >= GameConfig.AI.emergencyHealingStock
    }

    /// The share of health at which this bot breaks off from this enemy. Higher
    /// against somebody much better kitted: a fight you are losing on gear is
    /// one to leave early.
    private static func retreatLine(for actor: Actor, against enemy: Actor?,
                                    state: AIState, in world: World) -> Double {
        // The endgame (Nov 2026): it fights on much longer - running home to
        // heal is how the last few never meet.
        if world.inEndgame {
            return min(GameConfig.AI.retreatHealthFraction * state.caution, GameConfig.AI.endgameRetreatAt)
        }
        var usual = GameConfig.AI.retreatHealthFraction * state.caution
        // One life left: break off at half, not at a third. Losing the fight
        // now loses the match.
        if wary(actor) { usual = max(usual, GameConfig.Lives.lastLifeRetreatAt) }
        guard let enemy, outgeared(actor, by: enemy) else { return usual }
        return max(usual, GameConfig.AI.outgearedRetreat)
    }

    /// Whether this bot should be at home mending rather than out in the match.
    ///
    /// Goes when it is below mendBelow and what it is carrying would not get it
    /// back to mendUntil - a bot with heals uses them instead, see healToUse.
    /// Once it has gone, it stays until it is back to mendUntil, whatever it
    /// picks up on the way: going home for two seconds and straight back out
    /// would be the same mistake as not going at all.
    private static func needsToMend(_ actor: Actor, state: AIState, in world: World) -> Bool {
        guard world.claim(for: actor.team) != nil else { return false }
        let share = Double(actor.health) / Double(max(1, actor.maxHealth))

        // Shorter trips home in the endgame (Dec 2026): Heath, bots "shouldnt be
        // hiding in their base". Only when nearly gone, and only back to a fair
        // fighting share rather than to full - see AI.endgameMendBelow.
        let endgame = world.inEndgame || world.finalBattle
        let mendUntil = endgame ? GameConfig.AI.endgameMendUntil : GameConfig.AI.mendUntil

        if case .mend = state.goal {
            return share < mendUntil
        }

        let mendBelow = endgame ? GameConfig.AI.endgameMendBelow
            : wary(actor) ? GameConfig.Lives.lastLifeMendBelow : GameConfig.AI.mendBelow
        guard share < mendBelow else { return false }
        let healing = Double(actor.inventory.totalHealing(of: actor.maxHealth))
        let reachable = (Double(actor.health) + healing) / Double(max(1, actor.maxHealth))
        return reachable < mendUntil
    }

    static func shouldEngage(_ enemy: Actor, actor: Actor, in world: World) -> Bool {
        // Shot at. Nothing else matters.
        if actor.secondsSinceHit < GameConfig.AI.combatRecency { return true }

        let distance = (enemy.position - actor.position).length
        if distance <= fightRanges(for: actor, in: world).pressing { return true }

        // In its base. Whatever they came for, they are not getting it.
        if world.claim(for: actor.team)?
            .contains(GridPoint(containing: enemy.feet)) == true { return true }

        // The endgame (Nov 2026): anybody whose flag is gone is one kill from
        // out, and gets taken on by anybody fit enough - heals or none, gear or
        // none. Heath: "going harder at PvP when a player doesn't have their
        // flag anymore".
        if world.inEndgame, world.flagLost(enemy.team),
           Double(actor.health) / Double(max(1, actor.maxHealth)) >= GameConfig.AI.endgameFightFitAt {
            return true
        }

        // Everything below is a fight this bot would be CHOOSING, and it does
        // not choose one hurt or empty-handed - see GameConfig.AI.fightFitAt.
        guard fitToPickFight(actor) else { return false }

        // Nor one against somebody with far better gear. If they come to it, the
        // lines above have it fight back; it just will not go looking. Unless
        // another bot is already in a fight with them: safety in numbers, and it
        // keeps a player in top gear from being left alone entirely.
        if outgeared(actor, by: enemy),
           gang(on: enemy, except: actor.id, in: world).fighting == 0 { return false }

        // Whoever is winning is worth stopping, wherever they are and whatever they
        // happen to be wearing. A slope rather than the cliff this used to be:
        // "level with the best score" made the leader worth chasing and the team
        // one point behind them worth ignoring, which on a scoreboard that moves in
        // fifties is a coin toss rather than a judgement.
        if world.difficulty.pressesTheLeader,
           world.lead(of: enemy.team) >= GameConfig.AI.leaderChaseAt { return true }

        // A bounty in sight is worth taking a swing at - see Score.bountyPerKill.
        if enemy.bounty >= GameConfig.AI.bountyHuntsAt { return true }

        // Otherwise the target has to be worth the ground between them, and the
        // further away they are the more they have to be worth. Somebody a step
        // outside arm's length is worth going for; the same person at the edge of
        // vision is somebody else's problem.
        let ranges = fightRanges(for: actor, in: world)
        let band = max(0.001, ranges.engage - ranges.pressing)
        let reach = min(1, (distance - ranges.pressing) / band)

        let wanted = Double(GameConfig.AI.worthChasingGear)
            + reach * Double(GameConfig.AI.worthChasingAtRange)

        guard Double(enemy.gearWorth) >= wanted else { return false }

        // And one reason to decline anyway: far weaker, so there is little to win.
        // Punching down pays 50 points and 8 tokens where the same minute spent on
        // a chest pays more, so a bot in a Cosmic has better uses for its time.
        return enemy.gearWorth + GameConfig.AI.punchDownSlack >= actor.gearWorth
    }

    /// How far away a target FEELS, given how well they are doing.
    ///
    /// The leader reads as closer than they are. Scaling the distance rather than
    /// replacing it is what keeps this sane: a bot never ignores somebody standing
    /// next to it in order to cross the map, it just breaks ties towards the player
    /// worth stopping.
    private static func weightedDistance(from actor: Actor,
                                         to target: Actor,
                                         in world: World) -> Double {
        let distance = (target.position - actor.position).length
        guard world.difficulty.pressesTheLeader else { return distance }
        return distance * (1 - GameConfig.AI.leaderPull * world.lead(of: target.team))
    }

    private static func nearestArcade(to actor: Actor, in world: World) -> Arcade? {
        var closest: Arcade?
        var shortest = GameConfig.AI.arcadeSearchRange

        for machine in world.arcades.values {
            let distance = (machine.centre - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            closest = machine
        }

        return closest
    }

    /// Where to stand to work a machine: the nearest tile of the ring it pays out
    /// onto. Walking at the machine itself only presses a bot into three tiles of
    /// solid cabinet.
    private static func approachSpot(for arcade: Arcade, from actor: Actor, in world: World) -> Vec2 {
        var best = arcade.centre
        var shortest = Double.greatestFiniteMagnitude

        for tile in arcade.surroundingTiles where world.isClearForDrop(tile.center) {
            let distance = (tile.center - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            best = tile.center
        }

        return best
    }

    private static func isHealing(_ pickup: Pickup) -> Bool {
        guard case .item(let type) = pickup else { return false }
        return type.isHealing
    }

    /// The supply drop worth going for, or nil.
    ///
    /// A hot commodity: an OPEN one pulls every bot on the map whatever it is
    /// carrying, because it will not be there for long. A locked one pulls any bot
    /// within GameConfig.SupplyDrop.botInterest - they are walking into the fight
    /// the countdown was built to start.
    private static func supplyWorthContesting(for actor: Actor, in world: World) -> Lootbox? {
        // Healing no longer required to go (Nov 2026): most bots carry little,
        // so most stayed home and the drop went to whoever wandered over.
        var best: Lootbox?
        var shortest = Double.greatestFiniteMagnitude

        for drop in world.supplyDrops {
            let distance = (drop.position - actor.position).length
            if drop.isLocked {
                guard distance < GameConfig.SupplyDrop.botInterest else { continue }
                // In the final battle a bot does not go and wait at a locked
                // drop - it comes for you (Nov 2026). An open one is still
                // grabbed on the way.
                guard !world.finalBattle else { continue }
            }
            guard distance < shortest else { continue }
            shortest = distance
            best = drop
        }

        return best
    }

    /// An open supply drop close enough to simply run in and take.
    private static func grabbableSupply(for actor: Actor, in world: World) -> Lootbox? {
        world.supplyDrops.first {
            !$0.isLocked
                && ($0.position - actor.position).length <= GameConfig.SupplyDrop.botGrabRange
        }
    }

    /// Whether no enemy will reach this drop clearly before this bot does.
    ///
    /// Any living enemy, seen or not: this is a race to a point both of them know
    /// about, not a question of who has spotted whom. "Clearly" is
    /// SupplyDrop.botBeatenBy, so two bots a step apart both still run for it.
    private static func firstInLine(for drop: Lootbox, actor: Actor, in world: World) -> Bool {
        let mine = (drop.position - actor.position).length
        return !world.actors.values.contains {
            $0.team != actor.team && $0.isAlive
                && ($0.position - drop.position).length
                    + GameConfig.SupplyDrop.botBeatenBy < mine
        }
    }

    /// The enemy nearest a drop - the one about to take it. Sorted by id first, so
    /// two the same distance away are never split by dictionary order.
    private static func nearestRival(to drop: Lootbox, for actor: Actor, in world: World) -> Actor? {
        var best: Actor?
        var shortest = Double.greatestFiniteMagnitude

        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let other = world.actors[id], other.team != actor.team, other.isAlive,
                  other.invulnerability <= 0 else { continue }
            let distance = (other.position - drop.position).length
            guard distance < shortest else { continue }
            shortest = distance
            best = other
        }

        return best
    }

    /// The supply drop this bot is standing at, if it is standing at one.
    private static func contestedDrop(near actor: Actor, in world: World) -> Lootbox? {
        world.supplyDrops.first {
            ($0.position - actor.position).length <= GameConfig.SupplyDrop.botContestRadius
        }
    }

    /// Whether this enemy is competing with this bot for the drop it is at.
    private static func isRivalForDrop(_ enemy: Actor, actor: Actor, in world: World) -> Bool {
        guard let drop = contestedDrop(near: actor, in: world) else { return false }
        return (enemy.position - drop.position).length <= GameConfig.SupplyDrop.botContestRadius
    }

    private static func isSupplyRun(_ goal: AIGoal, in world: World) -> Bool {
        guard case .loot(let id) = goal else { return false }
        return world.lootboxes[id]?.supply == true
    }

    /// An open enemy base nearby with its flag still up - somebody's raid in
    /// progress, or a base left open - and what to do there. Nearest first,
    /// then by team, so a seed replays the same.
    private static func thirdParty(for actor: Actor, in world: World) -> AIGoal? {
        guard world.flagsCapturable else { return nil }
        var best: (team: TeamID, distance: Double)?

        for team in TeamID.all where team != actor.team && world.raidable(team) {
            guard world.hasFlag(team), world.baseIsBreached(team),
                  let flag = world.flagPosition(of: team) else { continue }
            let distance = (flag - actor.position).length
            // Only a bot already in the area, and only while the raid is not
            // already crowded (Nov 2026): "not every player should swarm a
            // base in a raid".
            // The player's base, only while nobody else is at it (Dec 2026) -
            // see AI.playerThirdPartyRaiders.
            let cap = world.isPersonsBase(team) ? GameConfig.AI.playerThirdPartyRaiders
                                                      : GameConfig.AI.raidersPerBase
            guard distance <= GameConfig.AI.thirdPartyRange,
                  roomToRaid(team, cap: cap, except: actor.id, in: world),
                  distance < (best?.distance ?? .greatestFiniteMagnitude) else { continue }
            best = (team, distance)
        }

        guard let team = best?.team else { return nil }
        return remaining(at: team, for: actor, in: world)
    }

    /// Whether one more bot may raid this base: fewer than `cap` already at
    /// it - and for the PLAYER's base, never more than AI.playerBaseRaiders
    /// (three in the final battle) by any route (Dec 2026).
    private static func roomToRaid(_ team: TeamID, cap: Int, except id: ActorID,
                                   in world: World) -> Bool {
        var limit = cap
        if world.isPersonsBase(team) {
            limit = min(cap, world.finalBattle ? GameConfig.AI.finalPlayerBaseRaiders
                                               : GameConfig.AI.playerBaseRaiders)
        }
        return raiders(on: team, except: id, in: world) < limit
    }

    /// How many other bots are raiding this base right now - see
    /// AI.maxRaidersPerBase.
    ///
    /// Right NOW: a bot whose current goal is a raid on it - its wall, its
    /// flag, its turret, a chest or a machine in it (Dec 2026). It used to be
    /// any bot that still REMEMBERED raiding it (AIState.raidingBase, held for
    /// AI.raidHold seconds), so a raider that had backed off, gone to mend or
    /// started a fight outside still filled a place - and with the player's
    /// base capped at two, raids on the player stalled while bots hovered
    /// round it. Heath: "enemies are hovering the base and not raiding".
    private static func raiders(on team: TeamID, except id: ActorID, in world: World) -> Int {
        world.actors.keys.sorted(by: { $0.raw < $1.raw }).filter { other in
            guard other != id, let bot = world.actors[other], bot.isAlive, bot.team != team,
                  let goal = bot.ai?.goal, goal.isRaiding else { return false }
            return base(of: goal, in: world) == team
        }.count
    }

    /// The nearest rare crate within AI.rareCrateRange. In id order on a tie,
    /// so a seed replays the same.
    private static func rareCrateWorthTheTrip(for actor: Actor, in world: World) -> Lootbox? {
        var best: Lootbox?
        var shortest = GameConfig.AI.rareCrateRange

        for id in world.lootboxes.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let crate = world.lootboxes[id], crate.rare, !crate.supply else { continue }
            let distance = (crate.position - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            best = crate
        }

        return best
    }

    private static func nearestCrate(to actor: Actor, in world: World) -> Lootbox? {
        var closest: Lootbox?
        var shortest = GameConfig.AI.lootSearchRange

        // Ordinary crates only. A supply drop is chosen on purpose, above, and a
        // locked one found by accident would be walked at and waited on by a bot
        // that only wanted a bandage.
        for crate in world.lootboxes.values where !crate.supply && !world.leftForLocal(crate.position) {
            let distance = (crate.position - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            closest = crate
        }

        return closest
    }

    // MARK: - Aiming at a target

    private static func steerTowardsGoal(_ state: inout AIState, actor: Actor, in world: World) {
        switch state.goal {
        case .wander:
            return

        case .mend:
            // Mended, or with no home to mend in: back to the rest of the match.
            guard let home = world.claim(for: actor.team)?.centreTile.center,
                  needsToMend(actor, state: state, in: world) else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            // Walk home, then pace slowly round the middle of the base rather
            // than standing on one spot - still inside the walls, so it heals.
            let fromHome = actor.position - home
            if fromHome.length > GameConfig.AI.mendPaceRadius + 1 {
                steer(&state, actor: actor, to: home)
            } else if fromHome.length < 0.01 {
                state.desiredHeading = Vec2(x: state.strafeDirection, y: 0)
            } else {
                let outward = fromHome.normalized()
                state.desiredHeading = Vec2(x: -outward.y, y: outward.x) * state.strafeDirection
            }

        case .loot(let id):
            if let drop = world.lootboxes[id], drop.supply,
               drop.lockTimer > GameConfig.SupplyDrop.botMoveInAt {
                holdNear(drop, state: &state, actor: actor)
                return
            }
            steer(&state, actor: actor, to: world.lootboxes[id]?.position)

        case .collect(let id):
            // Picked up, or gone: straight on to the next thing (Nov 2026, bot
            // looting). A pile somebody dropped is swept up, not taken one item
            // per decision clock with a wander in between.
            guard let item = world.groundItems[id] else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            steer(&state, actor: actor, to: item.position)

        case .farm(let id):
            steer(&state, actor: actor,
                  to: world.arcade(id).map { approachSpot(for: $0, from: actor, in: world) })

        case .capture(let team):
            // Taken, or never there: re-decide straight away.
            guard world.hasFlag(team), let flag = world.flagPosition(of: team) else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            // Walk to it, then circle tight round it - a bot cannot stand
            // still (see .stash), and circling inside the capture radius keeps
            // the capture going.
            let fromFlag = actor.position - flag
            if fromFlag.length > GameConfig.Flag.captureRadius * 0.5 {
                steer(&state, actor: actor, to: flag)
            } else if fromFlag.length < 0.01 {
                state.desiredHeading = Vec2(x: state.strafeDirection, y: 0)
            } else {
                let outward = fromFlag.normalized()
                state.desiredHeading = Vec2(x: -outward.y, y: outward.x) * state.strafeDirection
            }

        case .robChest(let id):
            // Emptied, or gone. Re-decide on the very next tick rather than waiting
            // out the timer: the bot is standing INSIDE a base it paid a bomb to
            // open, and there may well be another chest a few tiles away. Wandering
            // off for three seconds first is how a raid ended up half done.
            // Cracked, or gone. Re-decide on the very next tick rather than
            // waiting out the timer: the bot is standing INSIDE a base it paid a
            // bomb to open, with the contents lying on the grass around it, and
            // wandering off for three seconds first is how a raid ended up half
            // done.
            // Opened now counts as done (Dec 2026): a looted chest stands
            // empty until its owner seals the base.
            guard let chest = world.chests[id], !chest.looted else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            steer(&state, actor: actor, to: chest.position)

        case .stash(let tile):
            // Walks at the spot, and the spot is guaranteed not to be under its own
            // feet - see World.nextChestTile, which is where this was fixed. There
            // is no stopping here because there is no stopping anywhere: a bot's
            // command is always .move(heading) at full speed, so "stand still" is
            // not a thing this brain can express.
            steer(&state, actor: actor, to: tile.center)

        case .defend(let id):
            // Gone, dead, or driven off - and the claim is the test, not the
            // distance, so chasing somebody out of your base ends at the fence
            // rather than halfway across the map.
            guard let enemy = world.actors[id], enemy.isAlive,
                  world.intruder(in: actor.team) != nil else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            steer(&state, actor: actor, to: enemy.position)

        case .wreck(let id):
            // Gone already, or somebody else got it. Re-decide immediately: the
            // bot is standing in a base it broke into and there is usually still
            // something in there worth its time.
            guard let machine = world.arcade(id) else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }

            // Walk at it until there is a shot. shotToTake does the firing, the
            // same way it does for a person - so a bot wrecking a machine still
            // breaks off to deal with anybody who turns up, because the fight
            // check sits above this.
            steer(&state, actor: actor, to: machine.centre)

        case .silence(let id):
            // Knocked out already, by this bot or anybody. Re-decide at once:
            // whatever it was guarding is now open for business.
            guard let turret = world.turrets[id] else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }

            // Straight at it. Standing off at range is what the turret wants -
            // it out-damages a bot in a long exchange - and closing the distance
            // makes its slow barrel the thing that loses.
            steer(&state, actor: actor, to: turret.centre)

        case .rearm(let id):
            // Emptied, or taken while the bot was walking. Re-decide immediately
            // rather than standing at a bare chest waiting out a timer.
            guard let chest = world.chests[id],
                  gearWorthTaking(from: chest, actor: actor) != nil else {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            steer(&state, actor: actor, to: chest.position)

        case .build(let tile):
            // Walk the wall rather than stand at it (Nov 2026). Heath: "they
            // should walk around their base perimeter not dance around it in
            // circles". A bot cannot stand still, so heading for one tile's
            // spot and laying it had it jiggling on that spot every block.
            // Once the tile it is laying is in reach it heads on for the spot
            // a couple of tiles further round instead, and lays as it passes.
            let ahead = world.upcomingBuildTiles(for: actor.team, count: 3)
            let next = ahead.first ?? tile

            // Patching a base that has been finished: straight to the hole,
            // over its own wall if need be (you walk through your own walls).
            // A turret or chest inside can leave the wall itself as the only
            // way to a corner (Nov 2026).
            if state.baseWasComplete {
                steer(&state, actor: actor, to: next.center)
                break
            }

            var aimAt = next
            if ahead.count > 1,
               (next.center - actor.position).length <= GameConfig.Build.reach * 0.8 {
                aimAt = ahead[ahead.count - 1]
            }
            steer(&state, actor: actor,
                  to: standingSpot(for: aimAt, team: actor.team, in: world))

        case .raid(let tile):
            // Walk at the wall until close enough to throw, then stop closing -
            // standing on top of a bomb you threw is a poor raid.
            guard world.map[tile].blockOwner != nil else {
                // The wall is down: decide again THIS tick - go in - rather than
                // wandering for a second first, which looked like throwing the
                // bomb and running away.
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                return
            }
            // Close in, face the wall square on, and throw - see
            // AI.raidThrowRange. Straight at it rather than along a path: in
            // range there is nothing between the bot and the wall to path round.
            let towards = tile.center - actor.position
            if towards.length <= GameConfig.AI.raidThrowRange + 0.5, towards.length > 0.01 {
                state.desiredHeading = towards.normalized()
            } else {
                steer(&state, actor: actor, to: tile.center)
            }

        case .retreat(let id):
            steer(&state, actor: actor,
                  to: breakOffPoint(for: actor, awayFrom: world.actors[id], in: world))

        case .fight(let id):
            steerForFight(&state, actor: actor, enemy: id, in: world)

        case .hunt(let id):
            guard let quarry = world.actors[id], quarry.isAlive else {
                // Dead, or gone. Somebody else got there first and the reason for
                // the walk went with them.
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                state.huntMark = nil
                return
            }

            // Shut in behind their own wall (Dec 2026): a hunt cannot get to
            // them, only a raid can. Decide again now - chase() turns it into
            // one if the bombs are close, or sends the bot elsewhere - rather
            // than walking over to stand outside the wall.
            if holedUp(quarry, in: world) {
                state.goal = .wander
                state.goalAge = 0
                state.decisionTimer = 0
                state.huntMark = nil
                return
            }

            // The mark refreshes only on a clear VIEW, and only from inside
            // huntSight. This is the whole honesty of the mechanic: without the
            // sight test a hunt would track a live position through walls and
            // across the map, which is not a bot hunting you, it is a bot that
            // knows where you are. With it, breaking line of sight works - the bot
            // keeps coming to where you were, arrives, and has to find you again.
            let away = quarry.position - actor.position
            if away.length <= GameConfig.AI.huntSight,
               hasLineOfSight(from: actor.position, to: quarry.position, in: world) {
                state.huntMark = quarry.position
            }
            // In the endgame the last few always know roughly where each other
            // are, so they close in rather than wandering past (Nov 2026) - the
            // player should not have to search the map for the last bot.
            if world.inEndgame {
                state.huntMark = quarry.position
            }

            // No mark yet means it has never laid eyes on them, so it walks at
            // their base instead. That is the one place somebody turns up sooner or
            // later, and it puts the bot somewhere useful even if they never do.
            let mark = state.huntMark ?? world.claims[quarry.team]?.centreTile.center

            // Stood on the spot with nobody here: the trail is cold. Dropping the
            // mark sends it to their base on the next tick rather than leaving it
            // milling about on an empty patch of grass.
            if let mark, (mark - actor.position).length < GameConfig.AI.huntArrival {
                state.huntMark = nil
            }

            steer(&state, actor: actor, to: mark)
        }
    }

    /// Whether this goal is a hunt. AIGoal has no isHunt of its own because
    /// nothing else needs to ask, and one more near-identical one-line predicate on
    /// that enum earns less than it costs - isRob is already sitting there unread.
    private static func isHunt(_ goal: AIGoal) -> Bool {
        if case .hunt = goal { return true }
        return false
    }

    /// Weave, rather than walk a straight line, while raiding under fire.
    ///
    /// See GameConfig.AI.dodgeSwing. Only the FEET: where the blaster points is
    /// shotToTake's business, so a raider can zig-zag at a chest and keep shooting
    /// it. Each bot weaves on its own beat, offset by its id, so two raiders side
    /// by side do not swing in step - and it is built off the match clock rather
    /// than the generator, so it costs no random draws and cannot knock a seed out
    /// of step.
    private static func dodgeWhileRaiding(_ state: inout AIState, actor: Actor, in world: World) {
        guard state.goal.isRaiding, underThreat(actor, in: world) else { return }

        let beat = world.elapsed * 2 * Double.pi / GameConfig.AI.dodgePeriod
        let swing = GameConfig.AI.dodgeSwing * sin(beat + Double(actor.id.raw) * 1.7)
        state.desiredHeading = Vec2.fromAngle(state.desiredHeading.angle + swing)
    }

    /// Whether anything is shooting at this bot, or about to.
    private static func underThreat(_ actor: Actor, in world: World) -> Bool {
        if actor.secondsSinceHit < GameConfig.AI.dodgeMemory { return true }

        if world.turrets.values.contains(where: { $0.target == actor.id }) { return true }

        return world.actors.values.contains { other in
            other.isAlive && other.team != actor.team
                && (other.position - actor.position).length <= GameConfig.AI.dodgeRange
        }
    }

    /// Waits out a locked supply drop at a distance instead of on top of it.
    ///
    /// Walks in to SupplyDrop.botHoldRadius and then circles there, the way a bot
    /// circles in a fight - moving, so it is hard to hit, and spread round the
    /// crate so the bots waiting can see and shoot each other. Moves in for the
    /// crate itself only in the last seconds of the lock.
    private static func holdNear(_ drop: Lootbox, state: inout AIState, actor: Actor) {
        let fromDrop = actor.position - drop.position
        let gap = fromDrop.length
        let hold = GameConfig.SupplyDrop.botHoldRadius

        guard gap > 0.01 else {
            state.desiredHeading = Vec2(x: state.strafeDirection, y: 0)
            return
        }

        let outward = fromDrop.normalized()

        if gap > hold + 1 {
            state.desiredHeading = outward * -1
        } else if gap < hold - 1 {
            state.desiredHeading = outward
        } else {
            state.desiredHeading = Vec2(x: -outward.y, y: outward.x) * state.strafeDirection
        }
    }

    private static func steer(_ state: inout AIState, actor: Actor, to target: Vec2?) {
        // Whatever it was walking to is gone - somebody else got there first, or it
        // died. Drop back to roaming rather than walking to a place with nothing in it.
        guard let target else {
            state.goal = .wander
            state.goalAge = 0
            return
        }

        let towards = target - actor.position
        if towards.length > 0.01 {
            state.desiredHeading = towards.normalized()
        }
        state.steerTarget = target
    }

    /// The river is crossed by a bridge (Dec 2026). When the way to where the
    /// bot is walking runs into the water, it heads for the end of the bridge
    /// that makes the shortest trip, crosses it, and carries on.
    private static func crossRiver(_ state: inout AIState, actor: Actor, in world: World) {
        guard let river = world.river, let target = state.steerTarget else { return }
        // On a deck: straight over to the end nearer the target.
        if let bridge = river.bridge(at: actor.position) {
            let (a, b) = bridge.ends
            let far = (a - target).length < (b - target).length ? a : b
            if (far - actor.position).length > 0.3 {
                state.desiredHeading = (far - actor.position).normalized()
            }
            return
        }
        guard river.crosses(from: actor.position, to: target) else { return }
        let here = river.bank(at: actor.position)
        // The same side as the target, with a bend of the river or the lake in
        // the way (Dec 2026): no bridge helps, so lean off the water and walk
        // round.
        if let here, river.bank(at: target) == here {
            let round = (target - actor.position).normalized() + river.awayFromWater(at: actor.position) * 0.9
            if round.length > 0.05 { state.desiredHeading = round.normalized() }
            return
        }
        var best: (cost: Double, entry: Vec2)?
        for bridge in river.bridges {
            let (a, b) = bridge.ends
            // In at the end on this side, out at the other.
            let near: Vec2
            if let here, let sideA = river.bank(at: a) {
                near = sideA == here ? a : b
            } else {
                near = river.crosses(from: actor.position, to: a) ? b : a
            }
            let away = near == a ? b : a
            let cost = (near - actor.position).length + bridge.length + (target - away).length
            if best == nil || cost < best!.cost { best = (cost, near) }
        }
        guard let entry = best?.entry else { return }
        let towards = entry - actor.position
        // At the end already: onto the deck.
        if towards.length < 0.5, let bridge = river.bridges.min(by: {
            ($0.centre - actor.position).length < ($1.centre - actor.position).length }) {
            state.desiredHeading = (bridge.centre - actor.position).normalized()
        } else if towards.length > 0.01 {
            state.desiredHeading = towards.normalized()
        }
    }

    /// Where to put your FEET in a fight. Where to point the blaster is a separate
    /// question, answered in shotToTake, and keeping the two apart is what lets a
    /// bot fight like somebody who has done this before.
    private static func steerForFight(_ state: inout AIState,
                                      actor: Actor,
                                      enemy id: ActorID,
                                      in world: World) {
        // Deliberately no line-of-sight test. Acquiring a target needs a clear view;
        // STAYING on one does not, or a tree passing between two bots would end the
        // fight and they would both wander off.
        guard let enemy = world.actors[id], enemy.isAlive,
              (enemy.position - actor.position).length
                <= fightRanges(for: actor, in: world).disengage else {
            // Beaten them: re-decide now rather than up to three seconds from
            // now (Nov 2026, bot looting), so the winner turns straight to what
            // fell out of them - see itemWorthGrabbing.
            if world.actors[id]?.isAlive != true { state.decisionTimer = 0 }
            state.goal = .wander
            state.goalAge = 0
            return
        }

        let towards = enemy.position - actor.position
        let gap = towards.length
        guard gap > 0.01 else { return }

        let direct = towards.normalized()

        // Too close, or nothing loaded: give ground. Backing off no longer costs a
        // bot its shot, so this is a reposition rather than a surrender.
        let ranges = fightRanges(for: actor, in: world)

        if gap < ranges.minimum || actor.ammo <= 0 {
            let escape = breakOffPoint(for: actor, awayFrom: enemy, in: world) - actor.position
            state.desiredHeading = escape.length > 0.01
                ? escape.normalized()
                : direct * -1
            return
        }

        // Too far to be shooting from: close the distance.
        if gap > ranges.preferred {
            state.desiredHeading = direct
            return
        }

        // At a range worth fighting at: circle, rather than stand still or walk in.
        // A bot that holds its ground is a stationary target, and one that keeps
        // closing ends up in the enemy's face - which is every circling, nose-to-
        // nose fight we have been chasing. Strafing keeps the blaster on target
        // while making the bot hard to hit, which is simply what good players do.
        //
        // Side to side now rather than round (Nov 2026): the strafe flips every
        // second or so (AI.strafeFlipEvery), and it leans in or out to hold the
        // middle of the fighting range, so the bot dodges about one spot
        // instead of orbiting its target - Heath, "enemies are circling often".
        let middle = (ranges.minimum + ranges.preferred) / 2
        let band = max(0.5, (ranges.preferred - ranges.minimum) / 2)
        let lean = max(-1, min(1, (gap - middle) / band)) * GameConfig.AI.strafeRangeLean
        let sideways = Vec2(x: -direct.y, y: direct.x) * state.strafeDirection
        let blended = sideways + direct * lean
        state.desiredHeading = blended.length > 0.01 ? blended.normalized() : sideways
    }

    // MARK: - Building

    /// Where to stand to lay a given wall tile.
    ///
    /// Pulled a little towards the middle of the claim rather than aiming at the
    /// tile itself: a bot standing exactly on a bottom-edge wall line has its FEET
    /// outside the claim, and BuildSystem quite rightly refuses the placement.
    private static func standingSpot(for tile: GridPoint, team: TeamID, in world: World) -> Vec2 {
        guard let claim = world.claim(for: team) else { return tile.center }

        let inward = claim.centreTile.center - tile.center
        guard inward.length > 0.01 else { return tile.center }

        return tile.center + inward.normalized() * GameConfig.Build.standIn
    }

    /// The wall to lay this tick, if any.
    ///
    /// Spaced out by a timer so walls go up one after another, and capped per trip
    /// so a bot lays a couple and gets back to the match rather than camping its
    /// claim until the base is finished.
    // MARK: - How far a fight reaches

    /// The distances a fight is actually fought at on THIS screen.
    ///
    /// Derived rather than configured, and that is the whole point. These were
    /// three fixed tile counts chosen with no reference to the camera, and on a
    /// phone held in landscape the camera shows under five tiles above and below
    /// the player while bots were opening fire at twelve. You were being shot by
    /// things two and a half screens away - correctly, by rules that had simply
    /// never been asked whether you could see them.
    ///
    /// The vertical half-extent is what binds, because landscape is much wider than
    /// it is tall and a bot approaching from above or below is the one that
    /// disappears. Capped by engageRange as well, so a huge screen does not turn
    /// bots into snipers.
    struct FightRanges {
        let engage: Double
        let preferred: Double
        let minimum: Double
        let disengage: Double
        /// Close enough that a fight is not a decision.
        let pressing: Double
    }

    /// Takes no target any more. It used to, so that the local player could be
    /// given a shorter engage range than a bot - see canOpenFire, which is where
    /// that protection went and why it is better off there.
    ///
    /// It still takes the actor and the world, and at the moment uses neither: the
    /// engage range is one number for everybody. They are kept because the NEXT
    /// question anybody asks of this is "should somebody holding a Blaster 6 pick
    /// fights from further away", and that wants an actor. Deleting two parameters
    /// to add them back is a worse trade than a pair that are briefly unread.
    static func fightRanges(for actor: Actor, in world: World) -> FightRanges {
        let engage = GameConfig.AI.engageRange

        return FightRanges(engage: engage,
                           preferred: engage * GameConfig.AI.preferredFraction,
                           minimum: engage * GameConfig.AI.minimumFraction,
                           disengage: engage * GameConfig.AI.disengageFraction,
                           pressing: engage * GameConfig.AI.pressingFraction)
    }

    /// Whether a shot at this target is one the target could see coming.
    ///
    /// THE CAP MOVED. It used to sit on the engage RANGE, capping how far off a bot
    /// could take an interest in the local player at all - and that conflated two
    /// different things. Not shooting somebody from off screen is fair. Not being
    /// allowed to WALK TOWARDS them from off screen is not a fairness rule, it is a
    /// blind spot, and on a landscape phone it was an enormous one.
    ///
    /// The arithmetic: tiles are 36 points, so a landscape screen is about eleven
    /// tiles wide either side of the player and under six tall. Bots engaged each
    /// other at a flat twelve and engaged the player at whatever the screen edge
    /// allowed along the line between them - eleven sideways, five and a bit
    /// vertically. By area that is a shade over forty per cent of the region a bot
    /// gets. Move vertically and almost nothing noticed you. That is a large part
    /// of "the player can roam all game without much threat", and it was invisible
    /// because it reads as a courtesy.
    ///
    /// So noticing is symmetric now - twelve tiles, everybody - and this is what
    /// is left of the courtesy: a bot may come for you from anywhere, and may not
    /// shoot until you could see it. Asked as a rectangle, because the screen is
    /// one and the camera is centred on the player, so it is simply whether the
    /// bot is inside the box.
    ///
    /// Only the local player is protected. Nobody is watching one bot shoot
    /// another.
    private static func canOpenFire(on target: Actor,
                                    from actor: Actor,
                                    in world: World) -> Bool {
        guard world.isPerson(target.id) else { return true }

        let away = actor.position - target.position
        let half = world.screen(of: target.id)

        return abs(away.x) <= half.x * GameConfig.AI.visibleMargin
            && abs(away.y) <= half.y * GameConfig.AI.visibleMargin
    }

    // MARK: - Spending

    /// What this bot should buy, if anything.
    ///
    /// Bots shop from the same counter the player does, at the same prices, with
    /// tokens earned the same three ways - so the top of the ladder stops being a
    /// thing only you can reach. Without this the crates cap every bot at Rare and
    /// Blaster 3 for the whole match while you climb past them, which is exactly the
    /// too-easy feeling: you are not outplaying seven opponents, you are outspending
    /// them in a shop they cannot use.
    ///
    /// The CHEAPER of the two offers wins, so both ladders climb together rather
    /// than one bot hoarding for a Cosmic while carrying a starter blaster. Modelled
    /// against a bot's income, that lands it around Legendary and Blaster 5 by the
    /// whistle, with the buying happening in the second half - late enough to be a
    /// difficulty curve rather than a head start.
    private static func purchaseToMake(actor: Actor, in world: World) -> ItemType? {
        // Healing before gear, and only when the cupboard is bare.
        //
        // It goes first because it is the cheaper decision by an order of magnitude
        // - a bandage is six tokens against forty for the next helmet - and because
        // being out of bandages is what stops a bot raiding at all.
        // emergencyHealingStock gates chestWorthRobbing and machineWorthWrecking
        // both, so a bot with nothing to patch up with does not go and take
        // anybody's chest; it wanders off to find a crate. Six tokens buys that
        // walk back.
        if let healing = healingToBuy(actor: actor, in: world) { return healing }

        // What used to stand here was a guard on GameConfig.AI.investsUntil whose
        // two branches were the same line, left behind when the shop stopped
        // selling furniture. Bots once bought a chest the moment their wall shut
        // and a machine when they could afford one; neither is on the shelf any
        // more - see GameConfig.Shop.tabs, which is gear and healing - so the only
        // thing tokens have gone on for some time is the ladder. The constant and
        // its several paragraphs of reasoning have gone with the branch.
        return upgradeToBuy(actor: actor, in: world)
    }

    /// The cheapest thing on the healing shelf a bot can afford, when it has run
    /// out of healing.
    ///
    /// Reads everythingOffered rather than a tab index, because which tab the
    /// bandages sit on is a lookup detail and nothing out here should have to know
    /// it. worthBuying does the "has it actually run out" half, so both kinds of
    /// purchase are decided in the same place.
    private static func healingToBuy(actor: Actor, in world: World) -> ItemType? {
        ShopSystem.everythingOffered(to: actor, in: world)
            .filter { offer in
                switch offer.type {
                case .bandage, .medkit: return true
                default:                return false
                }
            }
            .filter { worthBuying($0.type, for: actor, in: world)
                      && ShopSystem.canBuy($0.type, actor: actor, in: world) }
            .min { $0.price < $1.price }?
            .type
    }

    /// Whether to take the base up a level, once there is nothing in the bag
    /// to buy first (Nov 2026) - see BaseUpgrade. Never past
    /// Difficulty.botUpgradeCap, and always leaving Upgrades.botReserve
    /// tokens for healing.
    private static func wantsBaseUpgrade(actor: Actor, in world: World) -> Bool {
        guard world.matchProgress >= GameConfig.Upgrades.botsFrom,
              world.claim(for: actor.team) != nil,
              world.baseLevel(of: actor.team) < min(world.difficulty.botUpgradeCap,
                                                    GameConfig.Upgrades.botLevelCap(at: world.matchProgress)),
              ShopSystem.canUpgradeBase(actor: actor, in: world),
              let price = ShopSystem.basePrice(for: actor.team, in: world) else { return false }
        return actor.tokens - price >= GameConfig.Upgrades.botReserve
    }

    private static func upgradeToBuy(actor: Actor, in world: World) -> ItemType? {
        ShopSystem.upgradeOffers(for: actor, unlocks: world.unlocks)
            .filter { worthBuying($0.type, for: actor, in: world)
                      && ShopSystem.canBuy($0.type, actor: actor, in: world) }
            .min { $0.price < $1.price }?
            .type
    }

    /// Whether this is worth tokens rather than worth waiting for.
    ///
    /// THREE ways to clear the bar for gear, and only the first of them used to
    /// exist. Either the rung is one crates never hand out, so the shop is the only
    /// way up; or the match has run past buysAnythingAfter and waiting has stopped
    /// being a plan; or the bot is being left behind badly enough that a gun now
    /// beats a better gun later.
    ///
    /// The first alone could never be cleared from below, because the shop offers
    /// the rung ABOVE what you are wearing and that rung is always one short of the
    /// line until a crate has already carried you past it. See
    /// GameConfig.AI.buysHelmetsAbove for the whole of that - it is the reason
    /// seven bots finished every match with a full purse and a starting blaster.
    ///
    /// Healing is a different question and gets a different test: not whether this
    /// is good value, but whether the bot has any.
    private static func worthBuying(_ type: ItemType, for actor: Actor, in world: World) -> Bool {
        let impatient = world.behind(actor.team) >= GameConfig.AI.pressureBuysAt
        let waited = world.matchProgress >= world.difficulty.buysAnythingAfter

        switch type {
        case .helmet(let tier):
            return tier.rawValue > GameConfig.AI.buysHelmetsAbove.rawValue
                || waited || impatient
        case .blaster(let tier):
            return tier.rawValue > GameConfig.AI.buysBlastersAbove.rawValue
                || waited || impatient
        case .bandage, .medkit:
            return actor.inventory.totalHealing(of: actor.maxHealth)
                 < GameConfig.AI.buysHealingBelow
        case .wall:
            return world.wallsCostItems && actor.inventory.count(of: .wall) < 3
        case .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .arcade, .turret, .reinforce, .perk:
            return false
        }
    }

    // MARK: - Keeping house

    /// Where a carried chest wants to go, ignoring how far away the bot is.
    ///
    /// This exists because the reach-checked version below was unreachable in
    /// practice. Placing needs a FINISHED base; every goal that took a bot home
    /// needed an UNFINISHED one, because they all hang off nextBuildTile. The two
    /// conditions are mutually exclusive, so a bot could only ever put a chest down
    /// in the single moment it laid its last wall while already carrying one -
    /// which is why bases kept ending up with nothing in them to raid.
    private static func chestSpotWanted(for actor: Actor, in world: World) -> GridPoint? {
        guard !world.baseIsBreached(actor.team) else { return nil }

        // A machine before a chest when carrying both, because it starts earning the
        // moment it is down and a chest only holds what you put in it. Either size
        // will do - a mini earns less but earns immediately, and a bot holding one
        // of each stands the first one it finds up and comes back for the other.
        //
        // Each only while the base has room for another - see
        // GameConfig.Base.maxChests - or a bot carries it home forever.
        if let kind = carriedArcade(of: actor),
           !PlacementSystem.baseIsFull(for: .arcade(kind), team: actor.team, in: world),
           let origin = world.nextArcadeOrigin(for: actor.team,
                                               kind: kind,
                                               near: actor.position) {
            return origin
        }

        // Then a turret, ahead of the chest it will be guarding: a chest stood up
        // in a base with nothing watching it is the cheapest thing on the map.
        if actor.inventory.firstSlot(holding: .turret) != nil,
           !PlacementSystem.baseIsFull(for: .turret, team: actor.team, in: world),
           let origin = world.nextTurretOrigin(for: actor.team, near: actor.position) {
            return origin
        }

        guard actor.inventory.firstSlot(holding: .chest) != nil,
              !PlacementSystem.baseIsFull(for: .chest, team: actor.team, in: world) else { return nil }
        return world.nextChestTile(for: actor.team, near: actor.position)
    }

    /// A tile to stand a carried chest on, right now, from where the bot stands.
    /// Where to set a carried spike trap (Nov 2026) - see SpikeSystem. Just
    /// inside the bot's own wall, within Spikes.botWallBand of it, where a
    /// raider coming through a hole will step; not beside another trap; the
    /// nearest such tile within reach. Tile order on a tie.
    private static func spikesToPlace(actor: Actor, in world: World) -> GridPoint? {
        guard actor.inventory.firstSlot(holding: .spikes) != nil,
              world.spikeCount(ownedBy: actor.team) < GameConfig.Spikes.maxPerBase else { return nil }
        let enclosure = world.enclosure(of: actor.team)
        guard !enclosure.wall.isEmpty else { return nil }

        let band = GameConfig.Spikes.botWallBand
        var best: GridPoint?
        var shortest = GameConfig.Build.reach
        for tile in enclosure.room.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            let nearWall = enclosure.wall.contains {
                abs($0.col - tile.col) <= band && abs($0.row - tile.row) <= band
            }
            guard nearWall else { continue }
            let crowded = world.spikes.keys.contains {
                abs($0.col - tile.col) <= SpikeTrap.size && abs($0.row - tile.row) <= SpikeTrap.size
            }
            guard !crowded else { continue }
            let distance = (SpikeTrap(tile: tile, owner: actor.team).centre - actor.position).length
            guard distance < shortest,
                  SpikeSystem.canPlace(at: tile, by: actor, in: world) else { continue }
            shortest = distance
            best = tile
        }
        return best
    }

    private static func chestToPlace(actor: Actor, in world: World) -> GridPoint? {
        // Not until the wall is shut, and this is now the ONLY place that rule
        // lives. ChestSystem will happily stand a chest up in an open base - it is
        // the player's base and their decision - but a bot doing it would be
        // leaving free loot for whoever wandered past, and a map where you can walk
        // into a half-built base and help yourself is a map with no reason to own
        // a bomb.
        //
        // A preference rather than a law is the right shape for it: the rule that
        // protects the raiding loop is about what the seven bots DO, not about what
        // the rules permit.
        guard !world.baseIsBreached(actor.team) else { return nil }
        guard let tile = world.nextChestTile(for: actor.team,
                                             near: actor.position) else { return nil }
        guard (tile.center - actor.position).length <= GameConfig.Build.reach else { return nil }
        guard ChestSystem.canPlace(at: tile, by: actor, in: world) else { return nil }
        return tile
    }

    /// Whether this bot has a machine or a turret in its bag.
    private static func carriesDefence(_ actor: Actor) -> Bool {
        carriedArcade(of: actor) != nil || actor.inventory.firstSlot(holding: .turret) != nil
    }

    /// Which size of machine this bot is carrying, if any.
    ///
    /// Sorted, so a bot holding one of each always reaches for the same one and two
    /// runs of a seed cannot diverge over which. The cabinet goes down first: it is
    /// worth more standing and worth more to whoever kills this bot on the way home.
    private static func carriedArcade(of actor: Actor) -> ArcadeKind? {
        for kind in [ArcadeKind.full, .mini]
        where actor.inventory.firstSlot(holding: .arcade(kind)) != nil {
            return kind
        }
        return nil
    }

    /// A spot to stand a carried machine up, from where the bot is now, and which
    /// machine goes there.
    private static func arcadeToPlace(actor: Actor,
                                      in world: World) -> (origin: GridPoint, kind: ArcadeKind)? {
        guard !world.baseIsBreached(actor.team) else { return nil }
        guard let kind = carriedArcade(of: actor) else { return nil }
        guard let origin = world.nextArcadeOrigin(for: actor.team,
                                                  kind: kind,
                                                  near: actor.position) else { return nil }

        let machine = Arcade(id: ArcadeID(-1), kind: kind, origin: origin,
                             owner: actor.team, emitTimer: 0)
        guard (machine.centre - actor.position).length <= GameConfig.Build.reach + 1.5 else {
            return nil
        }
        guard ArcadeSystem.canPlace(at: origin, kind: kind, by: actor, in: world) else {
            return nil
        }
        return (origin, kind)
    }

    /// A spot to stand a carried turret on, from where the bot is now.
    ///
    /// The same rules a machine follows, for the same reason: not in an open
    /// base, and only from arm's reach, so a bot stands it up on its way through
    /// rather than making a special trip.
    private static func turretToPlace(actor: Actor, in world: World) -> GridPoint? {
        guard !world.baseIsBreached(actor.team) else { return nil }
        guard actor.inventory.firstSlot(holding: .turret) != nil else { return nil }
        guard let origin = world.nextTurretOrigin(for: actor.team,
                                                  near: actor.position) else { return nil }

        let turret = Turret(id: TurretID(-1), origin: origin, owner: actor.team)
        guard (turret.centre - actor.position).length <= GameConfig.Build.reach + 1.5 else {
            return nil
        }
        guard TurretSystem.canPlace(at: origin, by: actor, in: world) else { return nil }
        return origin
    }

    /// The best thing in somebody else's chest that this bot could carry off.
    ///
    /// Takes the biggest heal it can hold first, then anything else - a raider
    /// with one trip's worth of pockets should leave with the good stuff.
    /// The slot in a chest holding gear this actor would rather be wearing.
    ///
    /// Gear only, and strictly an upgrade. A bot emptying its own chest of bandages
    /// would be a bot undoing the thing it built the chest for, and a bot swapping
    /// its Legendary for the Epic it stored last minute would be worse than useless.
    private static func gearWorthTaking(from chest: Chest, actor: Actor) -> Int? {
        var best: Int?
        var bestGain = 0

        for (index, slot) in chest.contents.slots.enumerated() {
            guard let stack = slot, actor.canAcquire(stack.type) else { continue }

            var gain = 0

            switch stack.type {
            case .helmet(let tier) where tier > actor.helmet:
                gain = tier.rawValue - actor.helmet.rawValue
            case .blaster(let tier) where tier > actor.blaster:
                gain = tier.rawValue - actor.blaster.rawValue
            default:
                continue
            }

            // The biggest jump first, so a bot standing at a chest holding both a
            // helmet and a gun reaches for whichever it is further behind on.
            guard gain > bestGain else { continue }
            bestGain = gain
            best = index
        }

        return best
    }

    /// Its own chest, if going home would put it back in the fight.
    ///
    /// Nearest first rather than best-stocked: a bot deciding between two of its own
    /// chests should walk to the near one, and by the time it gets there the far one
    /// is a second trip it can decide on separately.
    private static func reArmWanted(for actor: Actor, in world: World) -> Chest? {
        var best: Chest?
        var shortest = Double.greatestFiniteMagnitude

        for id in world.chests.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let chest = world.chests[id], chest.owner == actor.team else { continue }
            guard gearWorthTaking(from: chest, actor: actor) != nil else { continue }

            let distance = (chest.position - actor.position).length
            guard distance < shortest else { continue }
            shortest = distance
            best = chest
        }

        return best
    }


    private static func wallToLay(_ state: inout AIState, actor: Actor, in world: World) -> GridPoint? {
        guard case .build = state.goal else { return nil }
        guard state.placeTimer <= 0, state.blocksLeftToLay > 0 else { return nil }

        // Out of wall blocks (Dec 2026): off to find some - see AISystem's
        // drip and the crates - and back when the urge comes round again.
        if world.wallsCostItems, !BuildSystem.hasBlock(actor) {
            state.buildUrgeTimer = Double.random(in: GameConfig.Build.urgeInterval, using: &world.rng)
            state.goal = .wander
            state.goalAge = 0
            return nil
        }

        // Take whatever is next NOW - the tile picked when the trip started may
        // already have been laid, by this bot or by a teammate later on.
        guard let tile = world.nextBuildTile(for: actor.team) else {
            state.goal = .wander
            state.goalAge = 0
            return nil
        }

        guard (tile.center - actor.position).length <= GameConfig.Build.reach else { return nil }
        guard BuildSystem.canPlace(at: tile, by: actor, in: world) else { return nil }

        // Quicker while there is a hole in it. Patching is not building.
        state.placeTimer = world.baseIsBreached(actor.team)
            ? GameConfig.Build.repairInterval
            : GameConfig.Build.placeInterval
        state.blocksLeftToLay -= 1

        if state.blocksLeftToLay <= 0, !state.baseWasComplete {
            // The first build is one trip (Nov 2026): no stopping between
            // armfuls to wander about - see the opening build in chooseGoal.
            state.blocksLeftToLay = Int.random(in: GameConfig.Build.blocksWhenUnsealed,
                                               using: &world.rng)
        } else if state.blocksLeftToLay <= 0 {
            // Done for now. Back to the match.
            state.buildUrgeTimer = Double.random(in: GameConfig.Build.urgeInterval,
                                                 using: &world.rng)
            state.goal = .wander
            state.goalAge = 0
        }

        return tile
    }

    // MARK: - Raiding

    // The wall tile whose removal opens the way to this base's loot, as the wall is actually built.
    /// How many bombs it takes to open this wall tile (Nov 2026): its owner's
    /// wall health (Upgrades.wallHealth), less any crack already in it, over
    /// what a bomb landing against it does. One for a plain wall, two for an
    /// upgraded one, one again for an upgraded one already cracked.
    /// Whether this bot carries enough to open this wall tile (Nov 2026):
    /// enough bombs (bombsToBreach), or any fireworks, which open anything.
    private static func canBreach(_ tile: GridPoint, actor: Actor, in world: World) -> Bool {
        actor.inventory.count(of: .bomb) >= bombsToBreach(tile, in: world)
            || actor.inventory.count(of: .fireworks) > 0
    }

    /// What to throw at this wall: a bomb when there are enough of them,
    /// fireworks when there are not - they are saved for the walls bombs
    /// cannot do (Nov 2026).
    private static func breachSlot(for tile: GridPoint, actor: Actor, in world: World) -> Int? {
        if actor.inventory.count(of: .bomb) >= bombsToBreach(tile, in: world),
           let slot = BombSystem.loadedSlot(of: actor) {
            return slot
        }
        return actor.inventory.firstSlot(holding: .fireworks) ?? BombSystem.loadedSlot(of: actor)
    }

    private static func bombsToBreach(_ tile: GridPoint, in world: World) -> Int {
        guard let owner = world.map[tile].blockOwner else { return 1 }
        let left = world.wallHealth(at: tile, of: owner) - (world.wallCracks[tile]?.taken ?? 0)
        return max(1, Int((Double(left) / AIBrain.bombHitOnWall).rounded(.up)))
    }

    /// The same for a base as a whole, when the exact tile is not known yet.
    private static func bombsToBreach(team: TeamID, in world: World) -> Int {
        max(1, Int((Double(world.wallHealth(of: team)) / AIBrain.bombHitOnWall).rounded(.up)))
    }

    /// What a bomb does to the wall tile it goes off against - half a tile
    /// from its middle - see Upgrades.bombWallDamage.
    private static var bombHitOnWall: Double {
        let edge = GameConfig.Upgrades.bombWallEdgeShare
        let radius = max(GameConfig.Bomb.blastRadius, GameConfig.Bomb.wallRadius)
        return Double(GameConfig.Upgrades.bombWallDamage) * (1 - (1 - edge) * 0.5 / radius)
    }

    private static func breachTile(into team: TeamID, for actor: Actor, in world: World) -> GridPoint? {
        // The flag first (Nov 2026): it is what a raid is for now. The loot only
        // once it has gone.
        let spots: [Vec2]
        if world.hasFlag(team), let flag = world.flagPosition(of: team) {
            spots = [flag]
        } else {
            spots = world.lootSpots(of: team)
        }
        guard !spots.isEmpty else { return nil }
        let enclosure = world.enclosure(of: team)

        // How many steps from the flag every tile inside is, for a raider - a
        // flood out from the flag through the room, round anything solid
        // (Nov 2026, flags). The best hole is the one with the shortest CLEAR
        // walk to the flag behind it, not merely the nearest wall: a hole with
        // a machine or a chest between it and the flag is a hole the raider
        // has to walk round inside, under fire. Heath: "raid at an optimal spot
        // where they have a clear path to the flag".
        func neighbours(_ tile: GridPoint) -> [GridPoint] {
            [GridPoint(col: tile.col + 1, row: tile.row), GridPoint(col: tile.col - 1, row: tile.row),
             GridPoint(col: tile.col, row: tile.row + 1), GridPoint(col: tile.col, row: tile.row - 1)]
        }
        var steps: [GridPoint: Int] = [:]
        if world.hasFlag(team), let flag = world.flagPosition(of: team) {
            let start = GridPoint(containing: flag)
            steps[start] = 0
            var queue = [start]
            var head = 0
            while head < queue.count {
                let here = queue[head]
                head += 1
                let next = (steps[here] ?? 0) + 1
                for tile in neighbours(here) where steps[tile] == nil
                    && enclosure.room.contains(tile) && world.isPassable(tile, for: actor.team) {
                    steps[tile] = next
                    queue.append(tile)
                }
            }
        }

        var tile: GridPoint?
        var closest = Double.greatestFiniteMagnitude

        // The wall AS BUILT, not as planned.
        //
        // This read baseLayouts - the schematic the tutorial draws - and that
        // is a plan, not a fact. Bots follow it, so for seven bases the two
        // agreed and the bug was invisible. A player can build any shape they
        // like inside their claim, and when they do, every tile in this loop
        // comes back with no block on it, no candidate survives, and the base
        // is skipped entirely. Build off-plan and you were unbombable.
        //
        // wallInTheWay two functions down already asks the enclosure for
        // exactly this reason and says so in its own comment. This is the same
        // question and now gets the same authority.
        //
        // Sorted, because a Set has no order and the minimum below would
        // otherwise resolve differently between two runs of the same seed.
        for candidate in enclosure.wall
            .sorted(by: { ($0.col, $0.row) < ($1.col, $1.row) }) {
            guard world.map[candidate].blockOwner != nil else { continue }

            // A hole is only a way in if there is open ground on BOTH sides of
            // it (Nov 2026). Bots kept blowing walls with a machine, a chest or a
            // tree right behind them - or in front - and standing at a hole they
            // could not walk through.
            let around = neighbours(candidate)
            let insideOpen = around.contains {
                enclosure.room.contains($0) && world.isPassable($0, for: team)
            }
            let outsideOpen = around.contains {
                !enclosure.room.contains($0) && !enclosure.wall.contains($0)
                    && world.isPassable($0, for: actor.team)
            }
            guard insideOpen, outsideOpen else { continue }

            // With a flag: the clear walk from this hole to it, and no hole at
            // all where there is no clear walk. Without one: straight-line
            // distance to the loot, as before.
            let toTarget: Double
            if steps.isEmpty {
                toTarget = spots
                    .map { (candidate.center - $0).length }
                    .min() ?? Double.greatestFiniteMagnitude
            } else {
                guard let walk = around.compactMap({ steps[$0] }).min() else { continue }
                toTarget = Double(walk + 1)
            }
            let toBot = (candidate.center - actor.position).length

            // A short clear walk to the target, and near the bot.
            // A wall already cracked by an earlier bomb is half open - see
            // Upgrades.wallHealth - so finish that one (Nov 2026).
            let cracked = world.wallCracks[candidate] != nil ? GameConfig.AI.crackedWallPull : 0
            let placement = toTarget * 1.5 + toBot * 0.5 - cracked
            guard placement < closest else { continue }
            closest = placement
            tile = candidate
        }

        return tile
    }

    // A wall worth bombing when carrying a bomb: the best-priced base first, else the nearest wall.
    private static func raidTarget(for actor: Actor, in world: World) -> GridPoint? {
        guard actor.inventory.count(of: .bomb) > 0
                || actor.inventory.count(of: .fireworks) > 0 else { return nil }

        if let worthwhile = wallGuarding(theLootOf: actor, in: world) { return worthwhile }

        var closest: GridPoint?
        var shortest = GameConfig.AI.raidRange

        // Raidable bases only, and only a wall this bot has the bombs to get
        // through (Nov 2026) - see canBreach.
        for (team, claim) in world.claims where team != actor.team && world.raidable(team) {
            // Cheap test first: the claim's middle is a good enough stand-in for
            // whether it is worth looking at every tile in it.
            guard (claim.centreTile.center - actor.position).length
                    <= GameConfig.AI.raidRange + Double(claim.size) else { continue }

            for col in claim.origin.col..<(claim.origin.col + claim.size) {
                for row in claim.origin.row..<(claim.origin.row + claim.size) {
                    let tile = GridPoint(col: col, row: row)
                    guard world.map[tile].blockOwner != nil,
                          canBreach(tile, actor: actor, in: world) else { continue }

                    let distance = (tile.center - actor.position).length
                    guard distance < shortest else { continue }
                    shortest = distance
                    closest = tile
                }
            }
        }

        return closest
    }

    /// Which hotbar slot to lob, or nil for "not yet".
    ///
    /// Steers clear of any cloud the bot is standing in or about to walk into -
    /// eventually, imperfectly, and not while it is being shot at.
    ///
    /// A push directly away from the middle of it, blended into the heading rather
    /// than replacing it, so a bot skirts a cloud on its way somewhere instead of
    /// turning round and abandoning the trip.
    ///
    /// Three things here are deliberately WORSE than they were, and they are the
    /// reason a stink bomb is now worth throwing. See GameConfig.AI.gasReaction for
    /// the full account; briefly: this used to run with a look-ahead longer than a
    /// cloud's own radius, no reaction time at all, and a weight of 1.0 that threw
    /// the heading away for the exactly optimal vector out. Nobody was ever in the
    /// gas, so no amount of damage on the cloud could make the item matter.
    private static func avoidGas(_ state: inout AIState, actor: Actor, dt: Double,
                                 in world: World) {
        let ahead = actor.feet + state.desiredHeading * GameConfig.AI.gasLookAhead

        for id in world.gasClouds.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let cloud = world.gasClouds[id], cloud.kind == .stink,
                  cloud.density >= GameConfig.Stink.bitingDensity else { continue }

            let inIt = cloud.contains(actor.feet)
            guard inIt || cloud.contains(ahead) else { continue }

            // Noticing it comes first, and takes a moment. Divided by caution
            // rather than multiplied, so a nervy bot (caution above one) reacts
            // SOONER - and seven bots do not all flinch on the same tick.
            state.gasNoticed += dt
            let needed = GameConfig.AI.gasReaction / max(0.01, state.caution)
            guard state.gasNoticed >= needed else { return }

            let away = actor.feet - cloud.centre
            let escape = away.length > 0.01 ? away.normalized() : Vec2(x: 1, y: 0)

            // Standing in one outranks whatever errand it was on; seeing one ahead
            // is a nudge.
            var weight = inIt ? GameConfig.AI.gasFlee : GameConfig.AI.gasSwerve

            // Except when it is running for its life, where a cloud is the lesser
            // problem. This is what makes gas across somebody's escape route work:
            // it used to be rerouted around for free.
            if state.goal.isRetreat { weight *= GameConfig.AI.gasPanic }

            let steer = state.desiredHeading * (1 - weight) + escape * weight

            // A blend can cancel itself out - walking straight at the middle of a
            // cloud puts escape opposite the heading - and normalized() answers
            // .zero for that, which would leave the bot with no heading at all.
            // Falling back on the escape is right either way: it is the direction
            // this function exists to produce.
            state.desiredHeading = steer.length > 0.01 ? steer.normalized() : escape
            return
        }

        // Clear of all of them, so the next cloud gets to surprise it again.
        state.gasNoticed = 0
    }

    /// A bomb flies along the aim, which for a raiding bot is wherever it is
    /// walking - so it has to be close enough AND actually pointed at the wall
    /// before throwing. Without the second test it would fling bombs sideways while
    /// rounding the corner of somebody's base.
    private static func bombToThrow(state: AIState, actor: Actor, in world: World) -> Int? {
        // Thrown on either raiding goal. Vandalism has a target handed to it;
        // robbing works out what is in the way, which is what turns "walk at the
        // chest and hope" into "open the wall and walk in".
        let target: GridPoint?

        switch state.goal {
        case .raid(let tile):
            target = tile
        case .robChest(let id):
            target = wallInTheWay(of: id, for: actor, in: world)
        case .wander, .loot, .collect, .fight, .retreat, .build, .farm, .stash,
             .rearm, .wreck, .silence, .defend, .hunt, .mend, .capture:
            target = nil
        }

        guard let tile = target else { return nil }
        guard world.map[tile].blockOwner != nil else { return nil }

        guard let slot = breachSlot(for: tile, actor: actor, in: world),
              BombSystem.canThrow(actor, from: slot) else { return nil }

        let towards = tile.center - actor.position
        guard towards.length <= GameConfig.AI.raidThrowRange else { return nil }
        guard abs(shortestAngle(from: actor.aim.angle, to: towards.angle))
                <= GameConfig.AI.raidThrowTolerance else { return nil }

        return slot
    }

    /// A blast bomb thrown at the person this bot is fighting, or nil.
    ///
    /// Bombs go off on contact with an enemy now, so one is a weapon as well as
    /// a key. The whole of the care here is not spending the key: raids are what
    /// make a base worth building, and a bot that threw its only bomb at somebody
    /// in the open would have nothing to open a wall with. So it throws spares
    /// freely, and its last one only when that costs nothing - a replacement is
    /// moments away, or it is about to die and lose it anyway.
    ///
    /// Not at somebody stood by the bot's own wall: the blast takes walls with it,
    /// and a bot blowing a hole in its own base to hit a raider is a bot helping
    /// the raid.
    /// A confetti popper at whoever this bot is fighting (Nov 2026) - see
    /// ItemType.popper. Freely, unlike a bomb, which is kept for walls: one
    /// every AI.popperInterval while the enemy is in throwing range and the
    /// aim is on them.
    private static func fightPopper(_ state: inout AIState, actor: Actor, in world: World) -> Int? {
        let enemyID: ActorID
        switch state.goal {
        case .fight(let id), .defend(let id), .retreat(let id): enemyID = id
        default: return nil
        }

        guard state.fightBombTimer <= 0,
              let enemy = world.actors[enemyID], enemy.isAlive,
              canTarget(enemy, by: actor, in: world),
              let slot = actor.inventory.firstSlot(holding: .popper),
              BombSystem.canThrow(actor, from: slot) else { return nil }

        // Not through or beside its own wall (Dec 2026) - see nearOwnWall.
        let towards = enemy.position - actor.position
        guard towards.length <= GameConfig.Bomb.throwRange,
              abs(shortestAngle(from: actor.aim.angle, to: towards.angle))
                <= GameConfig.AI.throwTolerance,
              hasLineOfSight(from: actor.position, to: enemy.position, in: world),
              !nearOwnWall(enemy.position, team: actor.team, in: world,
                           radius: max(GameConfig.Popper.blastRadius, GameConfig.Popper.wallRadius) + 0.6)
        else { return nil }

        state.fightBombTimer = GameConfig.AI.popperInterval
        return slot
    }

    private static func fightBomb(_ state: inout AIState, actor: Actor, in world: World) -> Int? {
        let enemyID: ActorID
        switch state.goal {
        case .fight(let id), .defend(let id): enemyID = id
        default: return nil
        }

        guard state.fightBombTimer <= 0,
              let enemy = world.actors[enemyID], enemy.isAlive,
              canTarget(enemy, by: actor, in: world) else { return nil }

        guard let slot = BombSystem.loadedSlot(of: actor),
              BombSystem.canThrow(actor, from: slot) else { return nil }

        // A spare, or a last bomb that costs no raid. In the endgame, while a
        // flag it could go for still stands, it keeps enough back to open an
        // upgraded wall (Dec 2026) - a siege that has thrown its bombs at people
        // is a bot standing at a wall.
        let reserve = (world.inEndgame || world.finalBattle) && anyFlagToRaid(for: actor, in: world)
            ? GameConfig.AI.endgameBombReserve : GameConfig.AI.fightBombReserve
        let spare = actor.inventory.count(of: .bomb) > reserve
        let restocking = world.bombsAtFullSupply
            && state.bombSupplyTimer <= GameConfig.AI.fightBombRestockWithin
        let desperate = Double(actor.health)
            < Double(actor.maxHealth) * GameConfig.AI.fightBombDesperateBelow
        guard spare || restocking || desperate else { return nil }

        let towards = enemy.position - actor.position
        guard towards.length <= GameConfig.Bomb.throwRange * GameConfig.AI.fightBombReach,
              abs(shortestAngle(from: actor.aim.angle, to: towards.angle))
                <= GameConfig.AI.throwTolerance,
              hasLineOfSight(from: actor.position, to: enemy.position, in: world),
              !nearOwnWall(enemy.position, team: actor.team, in: world) else { return nil }

        state.fightBombTimer = GameConfig.AI.fightBombInterval
        return slot
    }

    /// Whether a blast here would take one of this team's own walls with it.
    /// Whether a blast here would reach this team's own wall. Measured to the
    /// wall reach, not just the blast's (Dec 2026: it used blastRadius, 1.4,
    /// while walls go at wallRadius, 2.0 - so a bot defending its base blew
    /// its own wall open).
    private static func nearOwnWall(_ point: Vec2, team: TeamID, in world: World,
                                    radius: Double = max(GameConfig.Bomb.blastRadius,
                                                         GameConfig.Bomb.wallRadius) + 0.6) -> Bool {
        let reach = Int(radius.rounded(.up))
        let centre = GridPoint(containing: point)

        for dCol in -reach...reach {
            for dRow in -reach...reach {
                let tile = GridPoint(col: centre.col + dCol, row: centre.row + dRow)
                guard world.map.contains(tile),
                      world.map[tile].blockOwner == team else { continue }
                if (tile.center - point).length <= radius { return true }
            }
        }
        return false
    }

    /// A stink bomb worth throwing, or nil.
    ///
    /// At a PERSON rather than at a wall, which is the whole difference between the
    /// two things a bot can throw: a blast opens a base and is aimed at masonry, a
    /// cloud takes the ground somebody is standing on and is aimed at them. Using
    /// one on a wall would waste it, and the bomb picker above only ever finds
    /// blast bombs, so the two can never be confused.
    ///
    /// It will not throw one into gas that is already there. Two clouds on the same
    /// spot are one cloud that cost twice as much, and a bot that cannot see that
    /// looks like a bot.
    /// A foam bomb to cover a getaway (Nov 2026) - see ItemType.foam. Thrown at
    /// whoever this bot is running from, or fighting while badly hurt, so the
    /// screen lands between them and the bot slips out of sight.
    private static func foamToThrow(state: AIState, actor: Actor, in world: World) -> Int? {
        let enemyID: ActorID
        switch state.goal {
        case .retreat(let id):
            enemyID = id
        case .fight(let id), .defend(let id):
            guard Double(actor.health) < Double(actor.maxHealth) * GameConfig.AI.foamBelow else {
                return nil
            }
            enemyID = id
        default:
            return nil
        }

        guard let enemy = world.actors[enemyID], enemy.isAlive,
              let slot = actor.inventory.firstSlot(holding: .foam),
              BombSystem.canThrow(actor, from: slot),
              !world.foamAt(actor.feet), !world.foamAt(enemy.feet) else { return nil }

        let towards = enemy.position - actor.position
        guard towards.length <= GameConfig.Bomb.throwRange,
              abs(shortestAngle(from: actor.aim.angle, to: towards.angle))
                <= GameConfig.AI.throwTolerance else { return nil }

        return slot
    }

    private static func stinkToThrow(state: AIState, actor: Actor, in world: World) -> Int? {
        guard case .fight(let id) = state.goal,
              let enemy = world.actors[id], enemy.isAlive else { return nil }

        guard let slot = actor.inventory.firstSlot(holding: .stink),
              BombSystem.canThrow(actor, from: slot) else { return nil }

        guard !world.gasAt(enemy.feet) else { return nil }

        let towards = enemy.position - actor.position
        guard towards.length <= GameConfig.Bomb.throwRange else { return nil }

        // Aimed, like a bomb: a bot lobbing one sideways while rounding a corner
        // gasses the ground it is about to walk over.
        guard abs(shortestAngle(from: actor.aim.angle, to: towards.angle))
                <= GameConfig.AI.throwTolerance else { return nil }

        return slot
    }

    // MARK: - Patching up

    /// Which supply to reach for, if any.
    ///
    /// The whole point of this function is WHEN, not what. A bot that patches up
    /// the instant its health dips is a bot that stops to wind a bandage mid-burst,
    /// in the open, while somebody empties a magazine into it - and reads as a
    /// machine reacting to a number. So the habits are:
    ///
    ///   - about to die: patch up now, under fire, whatever is to hand
    ///   - otherwise, finish the fight first
    ///   - then wait a beat after the shooting stops
    ///   - top up only if enough is missing to be worth it
    ///   - and never spend a medkit on a scratch
    ///
    /// Each bot's thresholds are scaled by its own nerve, so seven of them do not
    /// all reach for a bandage on the same frame.
    /// The power-up worth switching on, if there is one and now is the moment.
    ///
    /// Bots get these on exactly the same terms as the player - found in a crate,
    /// one at a time, refused by Actor.canUse while one is running - so all this
    /// has to decide is WHEN, and being in a fight is now the whole answer.
    ///
    /// It used to hold regeneration back until the bot was actually hurt, which was
    /// right when regeneration was a bottle of healing and nothing else: fifteen
    /// seconds of it at full health is fifteen seconds of nothing. The perk carries
    /// three other powers now, and every one of them is worth as much in the first
    /// second of a fight as in the last, so waiting to be hurt before drinking it
    /// is waiting to be behind.
    ///
    /// No cooldown timer of its own. Holding two perks at once is already rare, and
    /// Actor.canUse refuses the second while the first runs.
    ///
    /// Fighting was the whole answer, and it was too narrow: a bot only drank once
    /// it was already being shot, so most perks were either drunk too late to
    /// matter or carried until the bot died. Each perk now has its own moments, the
    /// ones a player would pick:
    ///
    ///   - any of them, in a fight or with an enemy close enough to start one
    ///   - Strength, Resistance and the disco ball on the way into a raid, once
    ///     the target base is close
    ///   - Resistance when defending its own base or contesting a supply drop
    ///   - Speed on a supply run, in retreat, or heading off on a raid
    ///   - Regeneration whenever it is hurt enough to want healing
    ///   - and anything carried longer than AI.perkPatience, whatever is going on
    private static func perkToUse(state: AIState, actor: Actor, in world: World) -> Int? {
        let held = actor.inventory.slots.enumerated().compactMap { index, slot -> (Int, Perk)? in
            guard let perk = slot?.type.perk, actor.canUse(slot: index) else { return nil }
            return (index, perk)
        }
        guard !held.isEmpty else { return nil }

        let fighting = state.goal.isFight
            || actor.secondsSinceHit < GameConfig.AI.combatRecency
        let enemyClose = nearestVisibleEnemy(to: actor, in: world).map {
            ($0.position - actor.position).length <= GameConfig.AI.perkEnemyRange
        } ?? false
        let hurt = Double(actor.health)
            < Double(actor.maxHealth) * GameConfig.AI.perkRegenBelow

        // Close to the base it is raiding: inside its claim, or nearly.
        let atRaid: Bool = {
            guard state.goal.isRaiding, let victim = base(of: state.goal, in: world),
                  let claim = world.claim(for: victim) else { return false }
            return (claim.centreTile.center - actor.position).length
                <= Double(claim.size) * 0.9
        }()
        let raidingFar = state.goal.isRaiding && !atRaid

        let supplyRun = isSupplyRun(state.goal, in: world)
        let retreating = state.goal.isRetreat
        let defending: Bool = {
            if case .defend = state.goal { return true }
            return false
        }()

        func wanted(_ perk: Perk) -> Bool {
            switch perk {
            case .overdrive, .ultimate:
                return fighting || enemyClose || atRaid || supplyRun
            case .strength:
                return fighting || enemyClose || atRaid
            case .resistance:
                return fighting || enemyClose || atRaid || defending || supplyRun
            case .speed:
                return fighting || supplyRun || retreating || raidingFar
            case .regeneration:
                return hurt || (fighting && actor.health < actor.maxHealth)
            case .invisibility:
                // Sneaking in, or slipping away.
                return raidingFar || atRaid || retreating || supplyRun
            }
        }

        if let pick = held.first(where: { wanted($0.1) }) { return pick.0 }

        // Carried too long without a moment for it: use it now.
        if state.perkHeldFor >= GameConfig.AI.perkPatience { return held[0].0 }

        return nil
    }

    private static func healToUse(_ state: inout AIState, actor: Actor) -> Int? {
        guard state.healTimer <= 0 else { return nil }
        guard actor.health < actor.maxHealth else { return nil }

        let maxHealth = Double(actor.maxHealth)
        let healthLeft = Double(actor.health) / maxHealth
        let missing = actor.maxHealth - actor.health

        let desperate = healthLeft < GameConfig.AI.criticalHealthFraction * state.caution

        if !desperate {
            // Still in it: keep shooting. A moment spent bandaging mid-fight is
            // usually a moment spent instead of the shot that would have won it.
            let stillFighting = state.goal.isFight
                || actor.secondsSinceHit < GameConfig.AI.combatRecency
            if stillFighting { return nil }

            // And a moment to breathe once it is over.
            guard actor.secondsSinceHit >= GameConfig.AI.settleDelay else { return nil }

            // Barely scratched - not worth an item.
            guard healthLeft <= GameConfig.AI.topUpHealthFraction * state.caution else {
                return nil
            }
        }

        var smallestThatFills: Int?
        var smallestAmount = Int.max
        var biggest: Int?
        var biggestAmount = 0

        for (index, slot) in actor.inventory.slots.enumerated() {
            guard let stack = slot, stack.type.isHealing,
                  ConsumableSystem.canUse(slot: index, actor: actor) else { continue }

            let amount = stack.type.healAmount(of: actor.maxHealth)

            if amount >= missing, amount < smallestAmount {
                smallestAmount = amount
                smallestThatFills = index
            }
            if amount > biggestAmount {
                biggestAmount = amount
                biggest = index
            }
        }

        guard let chosen = smallestThatFills ?? biggest else { return nil }

        // Check what that actually spends. "Smallest that fills" is not enough on
        // its own: with only medkits in the bag, a forty point wound still costs
        // the whole hundred. Spending it on a graze is how a bot arrives at its
        // next fight with an empty bar and nothing left, so hold out for something
        // smaller unless properly hurt.
        let spent = actor.inventory.slots[chosen]?.type.healAmount(of: actor.maxHealth) ?? 0
        if !desperate,
           Double(spent) > Double(missing) * GameConfig.AI.maximumOverheal,
           healthLeft > GameConfig.AI.overhealBelowFraction {
            return nil
        }

        state.healTimer = GameConfig.AI.healInterval
        return chosen
    }

    /// Where to go when breaking off - whether that is backing out of somebody's
    /// face mid-fight or running for your life.
    ///
    /// Blended: right on top of them, getting away is all that matters; with
    /// daylight between you, home is what matters, because that is where your own
    /// walls let you through and theirs do not.
    private static func breakOffPoint(for actor: Actor,
                                      awayFrom threat: Actor?,
                                      in world: World) -> Vec2 {
        let home = world.claim(for: actor.team)?.centreTile.center ?? actor.position

        guard let threat else { return home }

        let away = actor.position - threat.position
        guard away.length > 0.01 else { return home }

        let escape = actor.position + away.normalized() * GameConfig.AI.breakOffDistance
        let urgency = max(0, min(1, 1 - away.length / fightRanges(for: actor, in: world).engage))

        return escape * urgency + home * (1 - urgency)
    }

    // MARK: - Fighting

    /// Whether this bot may shoot at somebody right now: not while they are
    /// spawn protected. (Bot on bot in the opening seconds is softened in
    /// CombatSystem.damage rather than refused here - see AI.botTruce.)
    private static func canTarget(_ enemy: Actor, by actor: Actor, in world: World) -> Bool {
        if world.sparesLocal { return false }
        // No fighting while the build phase lasts (Dec 2026).
        if world.inGrace { return false }
        // Nor with empty hands - see Blaster.startsEmptyHanded.
        guard world.isArmed(actor) else { return false }
        return enemy.invulnerability <= 0 && (!enemy.isHidden || nearEnoughToSpot(enemy, by: actor))
    }

    // MARK: - Somebody unseen (Nov 2026)
    //
    // An invisible player gives off a glint now and then, and foam is a cloud
    // anybody can see somebody walk into. So a bot near either may come to
    // SUSPECT who is there - a roll each tick, likelier the closer it is and
    // likelier for foam - or simply know, when the person it was fighting
    // vanished in front of it. It then fires at a guess: the real position
    // off by up to suspectError, re-made every suspectRetarget, so a burst
    // lands round about them and sometimes on them. A hit is the bot's hit
    // marker - CombatSystem.damage tightens its error and puts its guess on
    // the spot - so it closes in on somebody it keeps finding. Seeing them
    // again (an invisible player's outline shows for a moment when hit) hands
    // back to the ordinary targeting; nothing new for suspectMemory seconds
    // and it lets it go.

    private static func updateSuspicion(_ state: inout AIState, actor: Actor,
                                        in world: World, dt: Double) {
        state.suspectTimer = max(0, state.suspectTimer - dt)
        state.suspectRetarget -= dt

        // Gone, back in sight, or forgotten.
        if let id = state.suspectID {
            let enemy = world.actors[id]
            if enemy?.isAlive != true || enemy?.isHidden != true || state.suspectTimer <= 0 {
                state.suspectID = nil
                state.suspectGuess = nil
            }
        }

        // The one it was fighting vanished in front of it: it knows roughly
        // where they went.
        if case .fight(let id) = state.goal, state.suspectID != id,
           let enemy = world.actors[id], enemy.isAlive, enemy.isHidden {
            suspect(enemy, &state, in: world)
        }

        if let id = state.suspectID, let enemy = world.actors[id] {
            // Still in view of where they are: foam stays plain to see, a
            // glint has to be caught again.
            let distance = (enemy.position - actor.position).length
            if distance <= GameConfig.AI.suspectRange,
               enemy.inFoam || Double.random(in: 0..<1, using: &world.rng)
                    < GameConfig.AI.invisibleNoticeRate * dt,
               hasLineOfSight(from: actor.position, to: enemy.position, in: world) {
                state.suspectTimer = GameConfig.AI.suspectMemory
            }
            // A fresh guess now and then, not a lock-on.
            if state.suspectRetarget <= 0 {
                state.suspectGuess = guess(at: enemy.position, within: state.suspectError, in: world)
                state.suspectRetarget = GameConfig.AI.suspectRetarget
            }
            return
        }

        // Catching a glint, or seeing somebody go into the foam.
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let enemy = world.actors[id], enemy.team != actor.team,
                  enemy.isAlive, enemy.isHidden else { continue }
            let distance = (enemy.position - actor.position).length
            guard distance <= GameConfig.AI.suspectRange else { continue }
            let rate = enemy.inFoam ? GameConfig.AI.foamNoticeRate : GameConfig.AI.invisibleNoticeRate
            let near = 1 - 0.5 * distance / GameConfig.AI.suspectRange
            guard Double.random(in: 0..<1, using: &world.rng) < rate * near * dt,
                  hasLineOfSight(from: actor.position, to: enemy.position, in: world) else { continue }
            suspect(enemy, &state, in: world)
            break
        }
    }

    private static func suspect(_ enemy: Actor, _ state: inout AIState, in world: World) {
        state.suspectID = enemy.id
        state.suspectError = enemy.inFoam ? GameConfig.AI.suspectErrorFoam
                                          : GameConfig.AI.suspectErrorInvisible
        state.suspectTimer = GameConfig.AI.suspectMemory
        state.suspectRetarget = GameConfig.AI.suspectRetarget
        state.suspectGuess = guess(at: enemy.position, within: state.suspectError, in: world)
    }

    /// Somewhere within `error` of the truth.
    private static func guess(at truth: Vec2, within error: Double, in world: World) -> Vec2 {
        let angle = Double.random(in: 0..<(2 * Double.pi), using: &world.rng)
        let reach = Double.random(in: 0...max(0.01, error), using: &world.rng)
        return truth + Vec2(x: cos(angle) * reach, y: sin(angle) * reach)
    }

    /// Where to fire at the one it suspects, or nil.
    private static func shotAtSuspect(state: AIState, actor: Actor, in world: World) -> Vec2? {
        guard let id = state.suspectID, let guess = state.suspectGuess, state.suspectTimer > 0,
              let enemy = world.actors[id], enemy.isAlive, enemy.isHidden,
              enemy.invulnerability <= 0 else { return nil }
        return aimAtTarget(guess, halfSpan: 0.3, from: actor, in: world)
    }

    /// Whether this bot is close enough to an invisible enemy to notice it
    /// anyway - right beside it. See Perks.spotRange.
    private static func nearEnoughToSpot(_ enemy: Actor, by actor: Actor) -> Bool {
        (enemy.position - actor.position).length <= GameConfig.Perks.spotRange
    }

    private static func nearestVisibleEnemy(to actor: Actor, in world: World) -> Actor? {
        // Cheap tests first. Line of sight is a raycast against every tree and
        // crate on the map, and this runs ten times a second per bot - so it is
        // only ever paid for candidates that already passed everything else, in
        // order, until one is visible.
        let candidates = world.actors.values
            .filter {
                $0.team != actor.team
                    && $0.isAlive
                    && canTarget($0, by: actor, in: world)
                    && ($0.position - actor.position).length
                        < fightRanges(for: actor, in: world).engage
            }
            // Nearest first - but weighted by standing, so a bot will walk past
            // somebody nearer to go after whoever is winning. Ties broken by id, so
            // a seed always replays the same.
            .sorted {
                let a = weightedDistance(from: actor, to: $0, in: world)
                let b = weightedDistance(from: actor, to: $1, in: world)
                return a == b ? $0.id.raw < $1.id.raw : a < b
            }

        return candidates.first {
            hasLineOfSight(from: actor.position, to: $0.position, in: world)
        }
    }

    /// Whether to keep walking, or plant your feet and shoot.
    ///
    /// This is the single most important decision in a fight. Moving is how a bot
    /// aims, so a bot that keeps walking once it already HAS the shot never stops
    /// chasing - and two of them doing that to each other is exactly the pair of
    /// circling enemies you end up watching. Two actors at identical speed can
    /// never catch one another, so a fight has to be settled by shooting, not by
    /// closing the distance.
    /// Where to point the blaster, or nil for "hold your fire".
    ///
    /// Note this fires while RETREATING as well as while fighting. Running away
    /// with the blaster holstered is exactly what made bots look terrified; now a
    /// withdrawal is a fighting withdrawal.
    /// The nearest enemy this bot could shoot at right now, within `range`:
    /// one it can target and see. In id order on a tie, so a seed replays
    /// the same. See AI.raidShootRange.
    private static func nearestFoe(of actor: Actor, within range: Double,
                                   in world: World) -> ActorID? {
        var best: ActorID?
        var shortest = range
        for id in world.actors.keys.sorted(by: { $0.raw < $1.raw }) {
            guard let other = world.actors[id], other.isAlive,
                  other.team != actor.team,
                  canTarget(other, by: actor, in: world) else { continue }
            let distance = (other.position - actor.position).length
            guard distance <= shortest,
                  hasLineOfSight(from: actor.position, to: other.position, in: world) else { continue }
            shortest = distance
            best = id
        }
        return best
    }

    private static func shotToTake(state: AIState, actor: Actor, in world: World) -> Vec2? {
        guard state.reactionTimer <= 0, actor.ammo > 0 else { return nil }

        // A raiding bot fights back WHILE it raids (Nov 2026): somebody close
        // enough to matter gets shot at, and the raid goes on - the bot keeps
        // walking to the flag or the chest, only the gun turns. See
        // AI.raidShootRange.
        // Picking something up too (Nov 2026, bot looting): a bot that steps
        // out of a fight for the blaster at its feet keeps shooting while it
        // goes - see itemAtItsFeet.
        let raiding: Bool
        switch state.goal {
        case .capture, .raid, .robChest, .wreck, .silence, .collect: raiding = true
        default: raiding = false
        }
        let defender = raiding ? nearestFoe(of: actor, within: GameConfig.AI.raidShootRange,
                                            in: world) : nil

        // A machine is shot at exactly the way a person is, and this is the only
        // branch that leaves before the lead calculation below - because furniture
        // does not move, so aiming ahead of it would miss on purpose.
        if defender == nil, case .wreck(let id) = state.goal, let machine = world.arcade(id) {
            return aimAtTarget(machine.centre, halfSpan: AIBrain.machineFaceInset,
                               from: actor, in: world)
        }

        // A turret is furniture that shoots back, and aimed at the same way: at
        // the box, with no lead, because it does not move.
        if defender == nil, case .silence(let id) = state.goal, let turret = world.turrets[id] {
            return aimAtTarget(turret.centre, halfSpan: AIBrain.turretFaceInset,
                               from: actor, in: world)
        }

        // Going for the flag, nobody to shoot: the base's turret, if it is in
        // range, so it is not free to pick the raider off while the flag comes
        // down (Dec 2026). The feet stay on the flag.
        if defender == nil, case .capture(let team) = state.goal,
           let turret = turretStanding(at: team, nearest: actor.position, in: world),
           (turret.centre - actor.position).length <= GameConfig.Blaster.range {
            return aimAtTarget(turret.centre, halfSpan: AIBrain.turretFaceInset,
                               from: actor, in: world)
        }

        // Chests are opened, not shot (Dec 2026) - see ChestSystem.openRaided.
        // A bot robbing one walks up to it; there is nothing here to aim at.

        let targetID: ActorID?
        switch state.goal {
        case .fight(let id):   targetID = id
        case .retreat(let id): targetID = id
        case .defend(let id):  targetID = id
        // A hunt is deliberately not here. It walks; it does not shoot. The
        // moment there is anything worth shooting at, reactToThreats has already
        // turned it into a .fight - see AIGoal.hunt.
        // .defend used to appear here as well as three lines up, where it binds.
        // The second one was unreachable and the compiler said so on every build.
        case .wander, .loot, .collect, .build, .raid, .farm, .robChest, .stash,
             .rearm, .wreck, .silence, .hunt, .mend, .capture:
            targetID = nil
        }

        // Nobody it can see to shoot at - but somebody it suspects is there,
        // invisible or in foam (Nov 2026): it fires at its guess. See
        // updateSuspicion.
        let preferred = (targetID ?? defender).flatMap { world.actors[$0] }
        if preferred.map({ !$0.isAlive || !canTarget($0, by: actor, in: world) }) ?? true,
           let guessed = shotAtSuspect(state: state, actor: actor, in: world) {
            return guessed
        }

        guard let id = targetID ?? defender,
              let enemy = world.actors[id],
              enemy.isAlive,
              canTarget(enemy, by: actor, in: world) else { return nil }

        let towards = enemy.position - actor.position
        guard towards.length <= GameConfig.Blaster.range else { return nil }

        // And they have to be able to SEE it coming. The blaster reaches ten
        // tiles and a landscape screen shows under six of them vertically, so
        // without this a bot would open fire from above or below the camera - which
        // is the one thing the old engage cap was genuinely there to prevent.
        guard canOpenFire(on: enemy, from: actor, in: world) else { return nil }

        // Do not fire into the back of a tree. Same rules a bullet obeys, so a bot
        // never takes a shot the simulation would swallow.
        guard hasLineOfSight(from: actor.position, to: enemy.position, in: world) else {
            return nil
        }

        // Aim where they will BE, not where they are. A shot takes over half a
        // second to cross eight tiles and an actor covers two and a half in that
        // time, so against anything that is moving, aiming at its current position
        // misses almost every shot.
        //
        // This was tried once before and made fights markedly worse - but that was
        // when aiming and walking were the same thing, and the lead point wandering
        // about stopped a bot ever settling long enough to plant and shoot. Nothing
        // plants any more, so the objection died with the button. Simulated over 48
        // duels the difference is 28% of shots landing versus 51%, and a fight
        // resolving in five seconds rather than sixty.
        let flightTime = towards.length / GameConfig.Blaster.projectileSpeed
        let drift = enemy.moveInput.clampedToUnit()
            * (GameConfig.Player.moveSpeed * flightTime)
        let leadPoint = enemy.position + drift

        // The wobble is the only reason a bot misses now that aiming is its own
        // input rather than a side effect of which way it happens to be walking.
        //
        // Converted from a sideways distance into an angle HERE, because only here
        // is the range known. A fixed angle would make a bot deadlier the closer it
        // got, which is not how missing works and would have made bringing fights
        // into view a straight buff to the people shooting at you.
        // Tighter the further behind this bot is - see GameConfig.AI.pressureAim.
        // Deliberately a small share of the spread rather than a march towards
        // perfect: a bot that cannot miss is the least enjoyable opponent there is,
        // and the point of this is to be competitive rather than to be a wall.
        let spread = GameConfig.AI.aimSpread * world.difficulty.aimSpreadScale
            * (1 - world.behind(actor.team) * GameConfig.AI.pressureAim)
            * (1 - world.lateEdge * GameConfig.AI.lateAimTighten)

        let wobble = atan(spread / max(towards.length, 0.5))
        return Vec2.fromAngle((leadPoint - actor.position).angle + state.aimNoise * wobble)
    }

    /// Samples along the line. Uses the same rules a bullet does - including that
    /// walls stop shots even when they are your own - so a bot never takes a shot
    /// the simulation would swallow.
    /// The direction to fire at a machine, or nil if there is no shot yet.
    ///
    /// Line of sight is checked to a point short of the machine rather than to the
    /// machine itself, and that is not a fudge - it is the only way to ask the
    /// question correctly. blocksShot counts structures, and a machine IS a
    /// structure, so a ray drawn to its middle is stopped by the thing it is aimed
    /// at and every shot would be judged blocked. Backing off by more than its
    /// largest half-extent puts the test point at or outside the face the bullet
    /// will hit, which is exactly what needs to be clear.
    /// Where to point at a solid thing the bot wants to break: a machine, or a
    /// chest.
    ///
    /// Line of sight is checked to the FACE rather than the centre, because the
    /// thing's own body sits between the two and would report itself as cover.
    /// halfSpan is how far back that face can be from the centre at any angle.
    private static func aimAtTarget(_ centre: Vec2,
                                    halfSpan: Double,
                                    from actor: Actor,
                                    in world: World) -> Vec2? {
        let towards = centre - actor.position
        let distance = towards.length

        guard distance > 0.01, distance <= GameConfig.Blaster.range else { return nil }

        let direction = towards * (1 / distance)
        let face = centre - direction * halfSpan

        guard hasLineOfSight(from: actor.position, to: face, in: world) else { return nil }
        return direction
    }

    /// How far back from a machine's centre its nearest face can be, in tiles.
    ///
    /// Its footprint is three by two, so the largest half-extent is 1.5 and this
    /// clears it from any angle.
    private static let machineFaceInset: Double = 1.6

    /// The same for a chest, which is under a tile across - so this is barely off
    /// its centre, and a bot shooting one is aiming at the box itself.
    private static let chestFaceInset: Double = 0.55

    /// The same for a turret, whose footprint is two by two - a half-extent of
    /// one tile, cleared from any angle.
    private static let turretFaceInset: Double = 1.1

    /// Whether a shot from one point would reach the other. Also used by easy
    /// controls' aim help - see AssistSystem - so it never locks on to somebody
    /// behind a wall.
    static func hasLineOfSight(from start: Vec2, to end: Vec2, in world: World) -> Bool {
        let delta = end - start
        let distance = delta.length
        guard distance > 0.01 else { return true }

        let direction = delta * (1 / distance)
        var travelled = GameConfig.Blaster.holdDistance

        while travelled < distance {
            if blocksShot(start + direction * travelled, in: world) { return false }
            travelled += 0.4
        }

        return true
    }

    private static func blocksShot(_ point: Vec2, in world: World) -> Bool {
        if world.map.stopsShots(GridPoint(containing: point)) { return true }
        if world.isInTree(point) { return true }
        if world.structureBlocks(point) { return true }
        return false
    }

    // MARK: - Steering

    /// If the way ahead is blocked, aim at the gentlest open direction instead.
    ///
    /// Because this only nudges the DESIRED heading, the bot still eases round at
    /// its normal turn rate. It reads as somebody seeing a tree and going around it,
    /// not as a bump followed by a rethink.
    private static func steerAroundObstacles(_ state: inout AIState,
                                             actor: Actor,
                                             in world: World) {
        guard !isClear(state.desiredHeading, from: actor, in: world) else { return }

        let base = state.desiredHeading.angle

        for offset in GameConfig.AI.avoidanceAngles {
            // Preferred side first, so a cornered bot commits rather than dithering.
            for side in [state.turnPreference, -state.turnPreference] {
                let candidate = Vec2.fromAngle(base + offset * side)
                if isClear(candidate, from: actor, in: world) {
                    state.desiredHeading = candidate
                    return
                }
            }
        }

        // Boxed in on every side: turn around and try again next tick.
        state.desiredHeading = Vec2.fromAngle(base + .pi)
    }

    /// Backs out of somewhere the bot has got itself wedged.
    ///
    /// The safety net under isClear, and it is worth having both. A wider probe
    /// stops a bot choosing a gap it cannot fit through; nothing stops the gap
    /// closing after it is already in there - a teammate lays a wall behind it, a
    /// chest is stood down beside it, a machine appears where it was standing. And
    /// MovementSystem.push deliberately leaves a genuinely wedged actor where it is
    /// rather than pinning it between two solids, on the reasoning that they can
    /// walk out. A person can. A bot walks back into it, sixty times a second,
    /// because full speed at its goal is the only thing it knows how to do.
    ///
    /// So: measure. Distance covered over a window rather than speed on one tick,
    /// because a bot squeezing along a wall genuinely does crawl and should not be
    /// mistaken for a stuck one. Then turn most of the way round and hold it long
    /// enough to actually get out - the turn rate means a reversal takes half a
    /// second before the bot has even started moving the other way.
    ///
    /// It drops the goal too. Backing out of a corner and then aiming straight back
    /// into it is the same bot stuck twice.
    private static func shoveOffIfStuck(_ state: inout AIState,
                                        actor: Actor,
                                        dt: Double,
                                        in world: World) {
        if state.shoveFor > 0 {
            state.shoveFor -= dt
            state.desiredHeading = state.shoveHeading
            return
        }

        let moved = state.lastPosition.map { (actor.position - $0).length } ?? 0
        state.lastPosition = actor.position

        // Going round in circles (Nov 2026): plenty of walking, nowhere got.
        // Not for the goals that circle on purpose - fighting, standing on a
        // flag, pacing at home, waiting at a drop, defending.
        if circlesOnPurpose(state.goal, in: world) {
            state.orbitClock = 0
            state.orbitPath = 0
            state.orbitFrom = actor.position
        } else {
            if state.orbitFrom == nil { state.orbitFrom = actor.position }
            state.orbitClock += dt
            state.orbitPath += moved
            if state.orbitClock >= GameConfig.AI.orbitWindow {
                let net = state.orbitFrom.map { (actor.position - $0).length } ?? 0
                let circling = state.orbitPath >= GameConfig.AI.orbitPath && net < GameConfig.AI.orbitNet
                state.orbitClock = 0
                state.orbitPath = 0
                state.orbitFrom = actor.position
                if circling {
                    // Round the other side this time, and a fresh decision.
                    state.turnPreference *= -1
                    backOff(&state)
                    return
                }
            }
        }

        state.stuckFor += dt
        state.stuckDistance += moved

        guard state.stuckFor >= GameConfig.AI.stuckWindow else { return }

        let wentNowhere = state.stuckDistance < GameConfig.AI.stuckDistance
        state.stuckFor = 0
        state.stuckDistance = 0

        guard wentNowhere else {
            state.stuckStrikes = 0
            return
        }

        // Stuck again straight after backing out: it is wedged, and gets lifted
        // out (see think). Each strike also tries the other way round.
        state.stuckStrikes += 1
        state.turnPreference *= -1
        if state.stuckStrikes >= GameConfig.AI.snapAfterStrikes {
            state.snapPending = true
        }
        backOff(&state)
    }

    /// Turns most of the way round, holds it long enough to get clear, and
    /// drops the goal - backing out of a corner and aiming straight back into
    /// it is the same bot stuck twice.
    private static func backOff(_ state: inout AIState) {
        state.shoveFor = GameConfig.AI.shoveDuration
        state.shoveHeading = Vec2.fromAngle(state.heading.angle
                                            + .pi * 0.8 * state.turnPreference)
        state.goal = .wander
        state.goalAge = 0
        state.decisionTimer = GameConfig.AI.shoveDuration
    }

    /// The goals whose walking is meant to go round in small circles.
    private static func circlesOnPurpose(_ goal: AIGoal, in world: World) -> Bool {
        switch goal {
        case .fight, .retreat, .capture, .mend, .defend, .wander, .raid:
            // Raiding dodges about at the wall while it throws.
            return true
        case .loot(let id):
            // Waiting at a supply drop circles it on purpose.
            return world.lootboxes[id]?.supply == true
        case .collect, .build, .farm, .stash, .rearm, .hunt,
             .robChest, .wreck, .silence:
            return false
        }
    }

    /// The nearest place this actor fits, within AI.snapReach tiles, reached
    /// without crossing a wall - so a lift out of a wedge never puts anybody
    /// through a base wall. Nil when there is nowhere.
    private static func freeSpot(near actor: Actor, in world: World) -> Vec2? {
        let size = Vec2(x: GameConfig.Player.halfWidth * 2, y: GameConfig.Player.halfDepth * 2)

        func fits(_ centre: Vec2) -> Bool {
            let box = Box(centre: centre, size: size)
            let lowCol = Int(floor(box.lower.x)), highCol = Int(floor(box.upper.x))
            let lowRow = Int(floor(box.lower.y)), highRow = Int(floor(box.upper.y))
            for col in lowCol...highCol {
                for row in lowRow...highRow {
                    let tile = GridPoint(col: col, row: row)
                    guard world.map.contains(tile),
                          !world.map.blocksMovement(at: tile, for: actor.team) else { return false }
                }
            }
            let corners = [centre, box.lower, box.upper,
                           Vec2(x: box.lower.x, y: box.upper.y), Vec2(x: box.upper.x, y: box.lower.y)]
            guard !corners.contains(where: { world.isInTree($0) }) else { return false }
            return !world.structureIntersects(box)
        }

        func clearLine(to end: Vec2) -> Bool {
            let span = end - actor.position
            let steps = max(1, Int((span.length / 0.25).rounded(.up)))
            for step in 1...steps {
                let point = actor.position + span * (Double(step) / Double(steps))
                if world.map.blocksMovement(at: GridPoint(containing: point), for: actor.team) { return false }
            }
            return true
        }

        for reach in GameConfig.AI.snapReach {
            for index in 0..<12 {
                let spot = actor.position + Vec2.fromAngle(Double(index) / 12 * 2 * .pi) * reach
                if fits(spot), clearLine(to: spot) { return spot }
            }
        }
        return nil
    }

    /// A soft nudge back towards the middle when a bot gets close to the map edge.
    ///
    /// Plain obstacle avoidance turns a bot to run PARALLEL to a wall, which is why
    /// they end up patrolling the border. This blends the heading towards the centre
    /// the closer they get, so they peel away instead of tracking along it.
    private static func curveAwayFromEdges(_ state: inout AIState, actor: Actor, in world: World) {
        let margin = GameConfig.AI.edgeMargin
        let width = Double(world.map.width)
        let height = Double(world.map.height)

        // 0 while comfortably inside, rising to 1 at the very edge - the mist
        // or the mountain on a round map (Dec 2026).
        let closeness = world.map.rim.map { (margin - $0.room(at: actor.position)) / margin } ?? max(
            max(margin - actor.position.x, actor.position.x - (width - margin)),
            max(margin - actor.position.y, actor.position.y - (height - margin))
        ) / margin

        guard closeness > 0 else { return }

        let inward = Vec2(x: width / 2, y: height / 2) - actor.position
        guard inward.length > 0.01 else { return }

        let strength = min(1, closeness) * GameConfig.AI.edgeBias
        let blended = state.desiredHeading * (1 - strength) + inward.normalized() * strength

        if blended.length > 0.01 {
            state.desiredHeading = blended.normalized()
        }
    }

    /// Whether the bot could actually walk this way - at its own WIDTH, not down a
    /// line drawn through the middle of it.
    ///
    /// A single line of probe points calls a gap clear when the gap is narrower
    /// than the bot. The figure is nine tenths of a tile across and one and three
    /// quarters deep, which is most of a tile and nearly two, so there are a great
    /// many holes its centre fits through and it does not: between a chest and the
    /// wall behind it, past the corner of a machine, through a doorway a teammate
    /// half filled.
    ///
    /// It walks in and wedges, and MovementSystem.push then declines to shove it
    /// anywhere at all - by design, see the reasoning there - so a person walks out
    /// under their own steam and a bot, whose heading is still pointed at whatever
    /// it was going to, does not. That is the bot standing motionless by its own
    /// chest until somebody bumps into it, and it was never really about chests.
    ///
    /// Three points across rather than one, offset along the direction's own
    /// perpendicular by how far the figure reaches that way.
    private static func isClear(_ direction: Vec2, from actor: Actor, in world: World) -> Bool {
        let side = Vec2(x: -direction.y, y: direction.x)

        // How far the box reaches along that perpendicular - its support in that
        // direction. Sideways travel is checked against the figure's width and
        // up-and-down travel against its depth, which is the axis that actually
        // catches: it is nearly twice the other one.
        let reach = (abs(side.x) * GameConfig.Player.halfWidth
                     + abs(side.y) * GameConfig.Player.halfDepth)
            * GameConfig.AI.probeWidthShare

        for distance in GameConfig.AI.probeDistances {
            let ahead = actor.position + direction * distance

            if !isOpen(ahead, for: actor.team, in: world) { return false }

            // Only close in. The far probes are about which way to head, and asking
            // for a body's worth of clearance three tiles out has a bot refusing
            // directions it would have been fine in by the time it got there - so
            // it stands turning on the spot in its own base, which is the failure
            // this is meant to end rather than a second flavour of it. Wedging
            // happens where the bot already is, so that is where the width matters.
            guard distance <= GameConfig.AI.probeWidthRange else { continue }

            for offset in [reach, -reach] {
                if !isOpen(ahead + side * offset, for: actor.team, in: world) {
                    return false
                }
            }
        }

        return true
    }

    private static func isOpen(_ point: Vec2, for team: TeamID, in world: World) -> Bool {
        let tile = GridPoint(containing: point)

        guard world.map.contains(tile) else { return false }
        guard !world.map.blocksMovement(at: tile, for: team) else { return false }
        guard !world.isInTree(point) else { return false }
        guard !world.structureBlocks(point) else { return false }

        return true
    }

    /// How long this bot takes to notice somebody, given how the match is going.
    ///
    /// Nobody reacts instantly and a bot that does feels like a machine, so the
    /// floor stays: even a bot being thrashed takes a fraction of a second. What
    /// changes is how much of the top of the range it draws from - a bot that is
    /// losing is paying attention.
    private static func reactionDelay(for actor: Actor, in world: World) -> Double {
        let range = GameConfig.AI.reactionDelay
        let keen = world.behind(actor.team) * GameConfig.AI.pressureReaction
        let upper = range.upperBound - (range.upperBound - range.lowerBound) * keen

        return Double.random(in: range.lowerBound...max(range.lowerBound, upper),
                             using: &world.rng)
            * world.difficulty.reactionScale
            * (1 - world.lateEdge * GameConfig.AI.lateReactionQuicken)
    }

    /// Rotates one heading towards another by at most `limit` radians.
    private static func turn(_ heading: Vec2, towards desired: Vec2, limit: Double) -> Vec2 {
        let delta = shortestAngle(from: heading.angle, to: desired.angle)
        let step = max(-limit, min(limit, delta))
        return Vec2.fromAngle(heading.angle + step)
    }

    /// The short way round, so 170° to -170° is a 20° nudge rather than a 340° spin.
    private static func shortestAngle(from: Double, to: Double) -> Double {
        var delta = to - from
        while delta > .pi { delta -= 2 * .pi }
        while delta < -.pi { delta += 2 * .pi }
        return delta
    }
}
