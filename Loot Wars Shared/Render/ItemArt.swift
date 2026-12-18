//
//  ItemArt.swift
//  Loot Wars
//
//  The one place that knows what an item looks like.
//
//  Core deals in ItemType and nothing else; this is the translation into a texture,
//  shared by the items lying on the ground and the icons in the hotbar. Adding an
//  item means one new case here, not two.
//

import SpriteKit

enum ItemArt {

    private static var cache: [Pickup: SKTexture] = [:]

    /// The team whose eyes the items are being drawn for - the local player's.
    ///
    /// Only matters for the one item drawn in a team colour, the turret, which
    /// shows up in YOUR colour on the floor, in the hotbar and in the shop, so it
    /// already looks like part of your base. Set by GameScene when a match starts.
    static var viewer: TeamID?

    static func texture(for pickup: Pickup) -> SKTexture {
        // In a 3D match, the 3D items' own pictures - see ToonIcons.
        if Stage3D.shared.isActive || Stage3D.pictures > 0, let icon = ToonIcons.texture(for: pickup) { return icon }

        if let cached = cache[pickup] { return cached }

        // Drawn in code, in the viewer's colour - see TurretArt.icon. Not kept in
        // this cache, because it is one picture per team and TurretArt keeps those.
        if pickup == .item(.turret) {
            return TurretArt.icon(for: viewer)
        }

        let texture = SKTexture(imageNamed: assetName(for: pickup))
        texture.usesMipmaps = true
        cache[pickup] = texture
        return texture
    }

    static func texture(for type: ItemType) -> SKTexture {
        texture(for: .item(type))
    }

    /// The size to draw a texture at so it fits inside a square of `box`, whatever
    /// shape it is.
    ///
    /// Fitting rather than matching one axis. While every item happened to be
    /// roughly square this made no difference, and both the hotbar and the ground
    /// simply scaled by whichever axis was convenient - until one arrived that was
    /// half again wider than it was tall, and overflowed its hotbar slot. Fitting
    /// costs nothing and means art can be any shape.
    static func size(of texture: SKTexture, fittingInto box: CGFloat) -> CGSize {
        let art = texture.size()
        guard art.width > 0, art.height > 0 else {
            return CGSize(width: box, height: box)
        }

        let scale = min(box / art.width, box / art.height) * boost(for: texture)
        return CGSize(width: art.width * scale, height: art.height * scale)
    }

    /// Art drawn with more empty space round it than the rest, scaled up to sit
    /// at the same size as its neighbours. The disco ball fills about 60% of its
    /// canvas where the other power-ups fill over 80%, so on the ground, in the
    /// hotbar and in the shop it read as the smallest thing there - the opposite
    /// of what the best power-up should look like.
    ///
    /// Safe to go past 1: it is the PADDING that grows into the box, not the art
    /// past its edge.
    private static let artBoost: [Pickup: CGFloat] = [
        .item(.perk(.overdrive)): 1.35,
        // Drawn on the same canvas as the disco ball (Dec 2026).
        .item(.perk(.ultimate)): 1.35
    ]

    private static func boost(for texture: SKTexture) -> CGFloat {
        for (pickup, boost) in artBoost where cache[pickup] === texture {
            return boost
        }
        for (pickup, boost) in pictureBoost where ToonIcons.isPicture(texture, of: pickup) {
            return boost
        }
        return 1
    }

    /// The 3D pictures are cropped to the model, so they need no padding made
    /// up - but the disco ball is the best thing in the game and should look
    /// it (Dec 2026: "disco balls need to ... look more grand / bigger";
    /// then "they looks smaller than the candy power ups"). The ball is about
    /// 84% of its picture, sparkles round it, so 1.25 draws the ball a touch
    /// bigger than a power-up's, with the picture still inside the card.
    /// The kiosk, popper and turret pictures are spindly or spread out - a
    /// canopy and flying tickets, a leaning bottle and its string, a barrel -
    /// so fitted to the box they read smaller than the solid things beside
    /// them (Dec 2026: "kiosk, poppers and turrets should look bigger /
    /// proportionate to other items on the item card").
    private static let pictureBoost: [Pickup: CGFloat] = [
        .item(.perk(.overdrive)): 1.25,
        .item(.perk(.ultimate)): 1.25,
        .item(.arcade(.mini)): 1.22,
        .item(.popper): 1.18,
        .item(.turret): 1.18,
        // The bomb's fuse makes its picture taller than its ball, so fitted
        // to the box the ball came out smaller than a power-up's (Dec 2026:
        // "bomb item cards need to be increased in size to match power up
        // sizing"); the cans are tall and narrow for the same reason.
        .item(.bomb): 1.22,
        .item(.stink): 1.1,
        .item(.foam): 1.1
    ]

    /// What to call it on screen.
    ///
    /// Here rather than on the panels because there are two of them now - the shop
    /// and the quick-buy prompt - and a second copy of this switch is a second
    /// place to forget an item when one is added.
    ///
    /// Gear is named by the SLOT - Helmet, Blaster - and not by the tier.
    ///
    /// The other way round was tried and reads badly on a shop card: "Common" and
    /// "Blaster 1" are the names of RUNGS, and a card headed Common tells somebody
    /// scanning the shelf what quality they are being offered while leaving them to
    /// work out what the thing actually is. The tier is already said twice over by
    /// the artwork and the rarity glow behind it, both of which are read faster
    /// than a word. What the card was missing was the noun.
    static func name(for type: ItemType) -> String {
        switch type {
        case .bandage: return "Bandage"
        case .medkit:  return "Medkit"
        case .bomb:    return "Bomb"
        case .stink:   return "Stink Bomb"
        case .foam:    return "Foam Bomb"
        case .popper:  return "Popper"
        case .spikes:  return "Spikes"
        case .sticky:  return "Sticky Trap"
        case .fireworks: return "Fireworks"
        case .chest:   return "Chest"
        case .arcade(let kind):
            // A kiosk in 3D (Dec 2026): one to a base, a shop that earns tickets.
            return kind == .mini ? (Stage3D.wanted ? "Kiosk" : "Mini Arcade") : "Arcade"
        case .turret: return "Turret"
        // Both just "Walls" (Dec 2026); the colour tells them apart.
        case .reinforce: return "Walls"
        case .wall: return "Walls"
        case .perk(let which):
            switch which {
            // "Power-Up" rather than "Overdrive", which is what the code calls
            // it. It is the one that does everything, so the noun a player needs
            // is the category - its own name would be a proper noun to learn
            // before it meant anything.
            //
            // The three singles get plain names instead, because a single IS its
            // effect and the word is the whole explanation. Nobody has to be told
            // what Speed does.
            case .overdrive:    return "Power-Up"
            // The best thing in the game, by its proper name (Dec 2026).
            case .ultimate:     return "Mythical Disco"
            case .strength:     return "Strength"
            case .speed:        return "Swiftness"
            case .regeneration: return "Regeneration"
            case .resistance:   return "Resistance"
            case .invisibility: return "Invisibility"
            }
        case .helmet:  return "Helmet"
        case .blaster: return "Blaster"
        }
    }

    private static func assetName(for pickup: Pickup) -> String {
        switch pickup {
        case .item(.bandage):    return "Bandage"
        case .item(.medkit):     return "Medkit"
        case .item(.bomb):       return "Bomb"
        case .item(.stink):      return "StinkBomb"
        case .item(.foam):       return "FoamBomb"
        case .item(.popper):     return "ConfettiPopper"
        case .item(.spikes), .item(.sticky): return "Spikes"
        case .item(.fireworks):  return "Fireworks"
        case .item(.chest):      return "Chest"
        case .item(.arcade(.full)): return "Arcade"
        case .item(.arcade(.mini)): return "Mini Arcade"
        case .item(.turret):        return "Turret"
        case .item(.reinforce), .item(.wall): return "Chest"   // 2D has no art; 3D draws its own
        case .item(.perk(.overdrive)):     return "Perk"
        // The purple disco ball (Dec 2026) - see Perk.ultimate.
        case .item(.perk(.ultimate)):      return "MythicalPerk"
        case .item(.perk(.strength)):      return "StrengthPerk"
        case .item(.perk(.speed)):         return "SpeedPerk"
        case .item(.perk(.regeneration)):  return "RegenerationPerk"
        case .item(.perk(.resistance)):    return "ResistancePerk"
        case .item(.perk(.invisibility)):  return "InvisibilityPerk"
        case .item(.helmet(let tier)):  return tier.name
        case .item(.blaster(let tier)): return tier.assetName
        // A golden token is the same pickup carrying a bigger number - Core has no
        // second kind of token and does not need one, because the VALUE is the
        // whole difference. This is the one place that difference has to be
        // visible, and it is a picture, which is exactly what this file is for.
        case .token(let value):
            return value >= GameConfig.Arcade.goldenValue ? "GoldenToken" : "Token"
        }
    }
}
