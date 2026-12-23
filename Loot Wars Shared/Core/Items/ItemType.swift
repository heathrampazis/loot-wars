//
//  ItemType.swift
//  Loot Wars
//
//  What an item IS. Deliberately says nothing about what it looks like - the art
//  for each type lives in Render/ItemArt, so Core never learns about textures.
//
//  Note what the two supplies trade, because it is not total healing: four
//  bandages and two medkits both come to twice your health bar, so a slot holds the
//  same either way. What you are choosing is how FAST - a medkit is one action
//  where a bandage is two, and mid-fight that is the whole difference.
//

enum ItemType: Hashable, Codable {
    case bandage
    case medkit
    case bomb

    /// The other thing you throw.
    ///
    /// A bomb takes a piece of the map; this leaves a cloud of gas standing in it.
    /// The difference is what each is FOR - a bomb opens a base, a stink bomb
    /// closes a doorway, a corridor, or the ground somebody is standing on - and it
    /// is why they are two items rather than one with a switch.
    case stink

    /// A smoke screen (Nov 2026): thrown like a stink bomb, it leaves a cloud of
    /// pink foam that hides anybody standing in it - from you, from the bots,
    /// from turrets - and hurts nobody. Heath: "This will act like a smoke
    /// screen and you will not be able to see players when they enter the pink
    /// smoke. Enemies will also not be able to see you." See GameConfig.Foam.
    case foam

    /// A confetti popper (Nov 2026): a small bomb built for fights. Less
    /// damage than a bomb, a smaller blast, barely scratches a wall - but
    /// they come two or three at a time and stack six to a slot. Heath:
    /// "like bombs but you can get more of them, they do less damage, and
    /// are more suited for PvP". See GameConfig.Popper.
    case popper

    /// Fireworks (Nov 2026): the ultimate raiding item. Thrown like a bomb, it
    /// goes off in a huge burst that opens any wall at any upgrade level and
    /// hurts a lot. Rare, and only ever found in raid chests and supply drops.
    /// Heath: "like the ultimate raiding item. They break through any wall
    /// level, deal a lot of damage and have a big radius." See
    /// GameConfig.Fireworks.
    case fireworks

    /// A spike trap (Nov 2026): set into your own base's floor, hidden from
    /// enemies until one steps on it - see SpikeSystem.
    case spikes

    /// A sticky trap (Dec 2026, 3D only): set into your base's floor like spikes,
    /// hidden from enemies; the first one to step on it is stuck fast for a
    /// couple of seconds - they can still shoot - and the trap is used up.
    case sticky

    case chest

    /// Gear you can carry rather than wear.
    ///
    /// Worn gear lives on the Actor - helmet and blaster - and always has. These
    /// are the SPARE: a tier sitting in a bag or a chest waiting to be put on.
    /// Making them item types rather than a second parallel system is what lets a
    /// chest hold one, a raider steal one, and the hotbar show one, all through
    /// code that already existed.
    case helmet(HelmetTier)
    case blaster(BlasterTier)

    /// A machine you carry home and stand up in your own base, where it pays out
    /// somewhere nobody can reach without breaking in.
    ///
    /// Carries its SIZE rather than there being a second case for the small one.
    /// Everything that differs between them is a number on ArcadeKind, so the
    /// switches through the rest of this file - stacking, healing, how it is used,
    /// whether it is gear - go on matching `case .arcade` and go on being right
    /// about both. A separate case would have made every one of them a place
    /// somebody could forget the mini.
    case arcade(ArcadeKind)

    /// A gun you carry home and stand up in your own base - see Turret.
    ///
    /// Its own case rather than a third ArcadeKind, and it is worth saying why when
    /// the mini machine went the other way. The mini is the same THING as the
    /// cabinet at a different size - same job, same payout, different numbers - so
    /// it is a kind. A turret shares the carrying and the placing and nothing else:
    /// it does not pay out, it shoots. Folding it into ArcadeKind would have put a
    /// "does this one shoot" question into every switch that asks about machines.
    case turret

    /// A plain wall block (Dec 2026): grey, and what a base is built from -
    /// every block laid takes one. Found by the handful, and cheap in the
    /// shop. See BuildSystem and GameConfig.Build.startingWalls.
    case wall

    /// Bolted onto one of your own walls (Dec 2026) - see ReinforceSystem.
    /// Blue. A reinforced block takes GameConfig.Reinforce.health (two bombs)
    /// bombing before it comes down.
    case reinforce

    /// Something you switch on for a while - see Perk.
    case perk(Perk)

    /// How many fit in one inventory slot.
    /// Smaller stacks (Dec 2026: "I want to reduce item stacks to promote
    /// using chests again, spikes, bandages etc"): a bag fills sooner, so a
    /// chest at home is where the spares go. Was bandage 4, medkit 3, bomb 3,
    /// popper 6, spikes and sticky 4, chest 2.
    var maxStack: Int {
        switch self {
        case .bandage: return 2
        // Three, up from two. A slot of bandages was two full health bars and a
        // slot of medkits was also two, so the expensive one bought you nothing
        // per pocket - and pockets, not tokens, are what you actually run out of
        // mid-raid. Three makes the medkit the thing you carry when you have one
        // slot left to give.
        case .medkit:  return 2
        case .bomb:    return 2
        // Two: they come out of a crate as a pair (see Loot.stinkBombsPerCrate),
        // so one crate fills one slot exactly.
        case .stink:   return 2
        case .foam:    return 2
        case .popper:  return 3
        case .spikes, .sticky: return 2
        case .fireworks: return 2
        // One apiece. You can only have one running, so a second in the same slot
        // would be a queue - and a queue of power-ups is a different game.
        case .perk:    return 1
        case .chest:   return 1
        // One apiece. Two tiers of the same gear are different item types anyway,
        // so a stack of them could never have meant anything.
        case .helmet, .blaster: return 1
        case .arcade: return 1
        case .turret: return 1
        // Plenty (Dec 2026: "stack to be quite a few") - see Reinforce.perCrate.
        case .reinforce: return 10
        // A good part of a base in one slot.
        case .wall: return 15   // 45 blocks
        }
    }

    /// Whether this is something you patch yourself up with. A bomb sits in the
    /// same four slots but is thrown at a wall - and without this the hotbar would
    /// happily let you dress a wound with one.
    var isHealing: Bool { healFraction > 0 }

    /// The perk inside this, if that is what it is.
    var perk: Perk? {
        if case .perk(let which) = self { return which }
        return nil
    }

    /// Whether this is drawn with an enchanted sheen and sparkles on it.
    ///
    /// Every power-up, and everything from Epic up.
    ///
    /// A property of the ITEM rather than a list kept in the renderer, so the
    /// hotbar, the chest, the ground and the shop all agree without being told -
    /// and so the next perk gets its shimmer by existing.
    ///
    /// The sparkles began as the mark of a PERK, which made them a mark of kind -
    /// and then a violet helmet and a violet potion sat side by side in a hotbar
    /// saying two different things in the same colour. Reading them as a mark of
    /// how good a thing is fixes that and costs nothing: a rarity glow tells you a
    /// helmet is Epic if you have already learned what six colours mean, while
    /// something that twinkles says it is one of the best things in the game before
    /// you have learned anything at all.
    ///
    /// Mythical and above precisely because most things are not. If a bandage
    /// twinkled, nothing would.
    ///
    /// It said Epic when the ladder had six rungs and the gear sat a rung below its
    /// own name, which worked out to the top three helmets. The ladder is five now
    /// and the names line up, so the same SET of things - Mythical and Cosmic gear,
    /// the machine, the power-up - needs the threshold one rung higher. Left at
    /// Epic it would have swept up the medkit, which moved onto that rung when the
    /// middle of the ladder was deleted, and a twinkling medkit is exactly the
    /// claim this property exists to avoid making.
    var isEnchanted: Bool {
        if perk != nil { return true }

        // Bombs and gas, whatever rung they sit on.
        //
        // The rule everywhere else is "one of the best things in the game", and
        // these two are the exception because of what they UNLOCK rather than what
        // they are worth. A bomb is the only key to somebody else's base, and the
        // whole second half of this game is behind that door - so a bomb lying in
        // the grass is worth crossing a map for in a way a Rare helmet is not, and
        // it should look it. They are also the two things a player is most likely
        // to walk past without knowing what they were.
        if case .bomb = self { return true }
        if case .stink = self { return true }
        if case .foam = self { return true }
        if case .popper = self { return true }

        return rarity >= .mythical
    }

    /// Share of maximum health restored when used.
    var healFraction: Double {
        switch self {
        case .bandage: return 0.50
        case .medkit:  return 1.00
        case .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .helmet, .blaster, .arcade, .turret, .reinforce, .wall, .perk: return 0
        }
    }

    /// What acts on this item once it has been picked out of the hotbar.
    ///
    /// Everything is now picked out first and acted on second, so this is the whole
    /// difference between the items: most want the button under the thumb already
    /// on the right of the screen, and a chest wants you to say WHERE.
    ///
    /// This replaced a boolean for "used the moment you tap it", which stopped
    /// being true of anything once the bomb moved to the button.
    /// What the player has to DO to spend this.
    ///
    /// Named after the item's own requirement rather than after a control, which is
    /// the correction. The cases used to be `actionButton` and `mapTap` - one of
    /// them named a button that no longer exists, and when it went every item on it
    /// became instant whether or not that suited it. A bomb is not instant; it is
    /// aimed. The enum could not say so because it was describing the interface
    /// instead of the item.
    enum Use {
        /// Nothing to decide. The tap on the hotbar spends it.
        case instant
        /// Needs a DIRECTION, so it is picked out and thrown along your aim with a
        /// button of its own - see GameScene.throwButton.
        case thrown
        /// Needs a TILE. Tap the map to say where.
        case mapTap
    }

    var use: Use {
        switch self {
        case .bandage, .medkit, .helmet, .blaster, .perk, .reinforce, .wall: return .instant
        case .bomb, .stink, .foam, .popper, .fireworks: return .thrown
        // Both want you to say WHERE.
        case .chest, .arcade, .turret, .spikes, .sticky: return .mapTap
        }
    }

    /// Whether this is something you put on rather than use up.
    var isGear: Bool {
        switch self {
        case .helmet, .blaster: return true
        case .bandage, .medkit, .bomb, .stink, .foam, .popper, .fireworks, .spikes, .sticky, .chest, .arcade, .turret, .reinforce, .wall, .perk: return false
        }
    }

    /// Health restored, in points, for an actor with this much health at full.
    ///
    /// A share rather than a fixed number, so a bandage is worth proportionally the
    /// same whether you are bare-headed or wearing a Cosmic.
    func healAmount(of maxHealth: Int) -> Int {
        Int((Double(maxHealth) * healFraction).rounded())
    }
}
