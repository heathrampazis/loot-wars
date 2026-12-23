//
//  WorldEvent.swift
//  Loot Wars
//
//  Things that HAPPENED, as opposed to things that are true.
//
//  The world is otherwise a description of the present - where everybody is, what
//  they are holding, how much of the wall is standing - and a renderer can work
//  almost entirely from that. It notices a health bar going down and flashes the
//  figure; it notices a chest that has stopped existing and breaks it open. Nothing
//  has to be announced, because the difference between two frames says it all.
//
//  This is for the handful of things that difference CANNOT say. A kill is the
//  clearest: the victim falling over is plainly visible in the state, but who did
//  it, and what it paid, exist only for the instant CombatSystem works them out. A
//  purchase is the same - buying a helmet you then wear changes the state, buying
//  one you never see does not. And a blast leaves a hole that is indistinguishable
//  from a hole somebody dug.
//
//  One list rather than one list per kind, because the alternative was already
//  happening: blasts had a pair of methods, purchases had another pair, and kills
//  would have been a third. They are drained in one place - the scene - and handed
//  to whoever draws them.
//
//  Note what is NOT in here. Damage, healing, walking, opening a crate: every one
//  of those is written on the actor a frame later, so the renderer can see it for
//  itself. Adding them would be paying for a message that is already in the post.
//

enum WorldEvent: Codable {
    /// A bomb went off here.
    case blast(at: Vec2)

    /// A confetti popper went off here (Nov 2026).
    case confetti(at: Vec2)

    /// Fireworks went off here (Nov 2026).
    case fireworks(at: Vec2)

    /// A spike trap bit somebody (Nov 2026): where, and whose base it is.
    case spiked(at: Vec2, by: TeamID)

    /// A stink bomb went off here, and there is now gas standing in it.
    ///
    /// Announced rather than noticed, unlike the cloud itself: the cloud IS state
    /// and the renderer draws it from the world every frame. What cannot be seen in
    /// the state is the moment it arrived, and a cloud that fades up out of nothing
    /// looks like fog rolling in where one that bursts looks like something landed.
    case gas(at: Vec2)

    /// A machine on the map has started paying out properly.
    ///
    /// Announced because the START is the interesting instant, and the state only
    /// says that a jackpot is happening: by the time anybody looks, the difference
    /// between "this began a moment ago" and "this has six seconds left" is gone,
    /// and only one of those is worth interrupting somebody for.
    case jackpot(at: Vec2)
    /// A supply drop has just been opened. Whoever opened it is already paid;
    /// this is for the fanfare, which the crate simply vanishing cannot give.
    case supplyDropOpened(at: Vec2)

    /// Somebody switched a power-up on.
    ///
    /// The RUNNING perk is state and the renderer reads it every frame - that is
    /// what the particles come off. This is only the moment it started, which state
    /// cannot show a second later, and which deserves something louder than the
    /// steady effect that follows it.
    case perkStarted(Perk, by: ActorID)

    /// A base paid out for still standing.
    ///
    /// Carries where, because the number belongs over the base that earned it
    /// rather than over the player - who is usually somewhere else entirely, which
    /// is the whole point of owning a base that earns without you.
    /// A base just closed for the first time, and what it was furnished with.
    ///
    /// State cannot show this. A finished wall is a fact the renderers can read any
    /// frame they like; the INSTANT it became finished is gone by the next one, and
    /// that instant is the only moment worth celebrating - it is the payoff for the
    /// thing this game has the hardest time getting anybody to do.
    case sealed(TeamID, chests: Int)

    /// A machine taking a bullet and surviving it.
    case machineHit(ArcadeID, at: Vec2)

    /// A machine broken apart, by a bullet or a bomb. Its tokens are already on
    /// the ground by the time this is read - see ArcadeSystem.destroy.
    case machineDestroyed(ArcadeID, at: Vec2)

    /// A chest taking a hit and surviving it. The machine's event, for a chest,
    /// because it is the same event - see ChestRenderer.hit.
    case chestHit(ChestID, at: Vec2)

    /// A turret taking a hit and surviving it. The machine's event, for a turret.
    case turretHit(TurretID, at: Vec2)

    /// The player's own arcade or turret, shot loose to be moved (Dec 2026) -
    /// it is the item on the ground now. See ProjectileSystem.packUp.
    case packedUp(at: Vec2)
    /// A player has shot their own wall without breaking it yet - see WallSystem.
    case wallHit(GridPoint, at: Vec2)

    /// A chest broken open by somebody who did not own it.
    case chestCracked(at: Vec2, items: Int)

    case vault(points: Int, for: TeamID, at: Vec2)

    /// Somebody sold something, out of which slot, and what it paid.
    ///
    /// All three of those are gone by the next frame - the slot is empty, the item
    /// no longer exists, and the tokens have been added to a total that says
    /// nothing about where they came from. A screen that wants to show a sale
    /// being rewarded cannot work any of it out by looking, which is exactly the
    /// test for whether something belongs in here.
    case sold(slot: Int, tokens: Int, by: ActorID)

    /// Somebody bought something.
    case purchase(ItemType, by: ActorID)

    /// Somebody upgraded their base, and the level it is now at.
    case baseUpgraded(level: Int, by: ActorID)

    /// Somebody patched themselves up with a supply.
    ///
    /// The twin of perkStarted, and it clears the same bar for the same reason.
    /// Health going up IS state and the bar shows it - but health also goes up from
    /// standing at home, and from a helmet that came with capacity attached, and
    /// nothing a renderer can see a frame later tells those three apart. The one
    /// that involved spending a bandage is the one worth a noise.
    ///
    /// Recorded by ConsumableSystem rather than by CombatSystem.heal, which is
    /// shared with the slow recovery at home - putting it there would announce a
    /// bandage every two seconds to anybody stood in their own base.
    case healed(by: ActorID)

    /// Somebody picked something up off the ground, and whether it went straight on.
    ///
    /// This one is close to the line the note at the top of this file draws, so it
    /// is worth saying why it clears it. WHAT was picked up does not survive: a
    /// bandage joins a stack that was already there and a helmet is simply worn,
    /// and a frame later the bag looks the same as a bag somebody bought from.
    /// Neither does WORN - acquire is what makes "this beats what you have" stop
    /// being true, by putting it on your head.
    ///
    /// Worn is carried rather than worked out by the listener for exactly that
    /// reason. By the time anybody reads this, comparing the item against what the
    /// actor is wearing would compare it against ITSELF.
    case pickedUp(ItemType, by: ActorID, worn: Bool)

    /// Somebody picked tokens up off the ground, and how many. Its own event
    /// because tokens never go in the bag, so pickedUp never hears about them.
    case tokensPickedUp(Int, by: ActorID)

    /// Somebody was killed, and what it was worth to whoever did it.
    ///
    /// Carries the position because by the time this is read the victim has been
    /// moved back to their own claim to respawn, and the mark belongs where they
    /// fell. Carries the reward because it is priced by what the victim was
    /// wearing, which has been stripped by then too - the whole point of this
    /// event is that the answers do not survive the frame they were worked out in.
    case kill(victim: ActorID, by: ActorID?, at: Vec2, points: Int, tokens: Int)

    /// Somebody took damage, how much, and from whom.
    ///
    /// The exception to the note at the top of this file, and the reason is the
    /// same one the kill gives. The hit itself shows in the state - health goes
    /// down - but WHO did it does not, and the damage numbers need it: they
    /// show only the hits you land and the ones you take, not every exchange
    /// between two bots on the far side of the screen.
    case hurt(ActorID, amount: Int, by: ActorID?, at: Vec2)

    /// The match moved into a new phase - see World.Phase.
    case phase(World.Phase)

    /// A streak was ended and its bounty paid to whoever ended it. Recorded
    /// alongside the kill, whose points already include it.
    case bounty(points: Int, on: ActorID, by: ActorID)

    /// A raider was taken out inside the killer's own walls. Alongside the kill,
    /// whose points already include the bonus.
    case defended(by: ActorID, at: Vec2)

    /// Points a team lost because one of them was eliminated.
    case pointsLost(Int, by: ActorID)

    /// Somebody came back from the dead wearing gear out of their own chest.
    case rearmed(ActorID, helmet: HelmetTier?, blaster: BlasterTier?)

    /// Somebody used their last life and is out of the match. Recorded just
    /// before the kill that did it, so the kill can be called a knockout.
    /// `left` is how many are still in.
    case knockedOut(ActorID, by: ActorID?, left: Int)

    /// A team's flag was taken - they respawn no more. See GameConfig.Flag.
    case flagCaptured(TeamID, by: ActorID)

    /// A team's flag went up - their base was sealed for the first time.
    case flagPlaced(TeamID)
}
