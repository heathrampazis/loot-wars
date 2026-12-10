//
//  Skin.swift
//  Loot Wars
//
//  What your figure wears (Dec 2026). Heath: "I want to add skins to the game,
//  that can be selected by the player from the menu. At this stage, they
//  should be unlocked by level up, and later through a shop."
//
//  Purely a look. A skin changes the body's paint and adds a little something
//  on the head - ears, antennae, a stem - and nothing else: the figure is the
//  same size, the hitbox is the same, and the team still shows in the ring under
//  the feet (see TeamRing), never in the body. So none of this is Core's: the
//  simulation never learns what anybody is wearing.
//
//  Green ones only (Dec 2026). Fourteen went in first, and every one that was
//  not green looked wrong under the helmets, which are coloured to sit on the
//  classic green body - Heath: "the helmets make all the skins look weird tbh,
//  except the green ones". Camo and Night Sky went later too.
//
//  No rarities (Heath: "the skins dont need a rarity either, they can just be
//  all regular grey"). They unlock on a road of their own beside the
//  roadmap's features. The artwork is in the asset catalog as Skin<Name> (the
//  body), Skin<Name>Back (anything behind the head) and Skin<Name>Front
//  (anything in front of it); see PlayerArt for how they are hung together.
//  Classic is the figure as it always was, drawn in code.
//
//  Bots wear them too, picked at random each match - see ActorRenderer.
//

import Foundation

enum Skin: String, CaseIterable {
    case classic
    case pickle
    case cactus
    case frog
    case punk
    case melon
    case alien
    case dragon

    /// What it is called on screen.
    var title: String {
        switch self {
        case .classic:  return "Classic"
        case .pickle:   return "Pickle"
        case .cactus:   return "Cactus"
        case .frog:     return "Frog"
        case .punk:     return "Punk"
        case .melon:    return "Melon"
        case .alien:    return "Alien"
        case .dragon:   return "Dragon"
        }
    }

    /// The level it unlocks at, threaded between the roadmap's features (3, 4,
    /// 6, 7, 10, 13, 16, 20, 23, 26, 29, 32, 36, 40, 44, 47, 50 since Dec 2026)
    /// so that no level hands out two things at once.
    var level: Int {
        switch self {
        case .classic:  return 1
        case .pickle:   return 5
        case .cactus:   return 12
        case .frog:     return 15
        case .punk:     return 19
        case .melon:    return 27   // 26 -> 27 (Dec 2026): the Arcade moved onto 26
        case .alien:    return 30
        case .dragon:   return 46
        }
    }

    /// The asset catalog name, without Back or Front. Nil for Classic, which
    /// is drawn in code.
    var assetName: String? {
        switch self {
        case .classic:  return nil
        case .pickle:   return "SkinPickle"
        case .cactus:   return "SkinCactus"
        case .frog:     return "SkinFrog"
        case .punk:     return "SkinPunk"
        case .melon:    return "SkinMelon"
        case .alien:    return "SkinAlien"
        case .dragon:   return "SkinDragon"
        }
    }

    /// Whether it has something behind the head (an antenna, horns, a stem)
    /// and in front of it (the cactus flower).
    ///
    /// The frog's ears and Punk's spikes are both (Dec 2026): the outlined
    /// shape behind, and the same shape again in front with no outline, laid
    /// over the body's own outline where they meet. That melts them into the
    /// head as one silhouette rather than parts stuck on top of it - Heath
    /// picked that look ("part of the head") over add-ons with seams.
    var hasBack: Bool {
        switch self {
        case .frog, .punk, .melon, .alien, .dragon: return true
        default: return false
        }
    }

    var hasFront: Bool { self == .cactus || self == .frog || self == .punk }

    /// Lids drawn down over the eyes, in the body's own colour - Punk's scowl
    /// (Heath: "give the dino angry eyes"; it was the Dino until it became
    /// Punk). See PlayerArt.angryLid.
    var angryEyes: Bool { self == .punk }

    // MARK: - Yours

    /// Skins are switched off for now (Dec 2026: Heath, "disable skins for
    /// now"): everybody wears Classic, there is no Skins button on the menu,
    /// and none unlock or show as coming. Flip to bring them all back.
    static let enabled = false

    /// The skins there are to unlock and wear - none while they are off.
    static var offered: [Skin] { enabled ? allCases : [] }

    /// Unlocked at a level - or everything, in dev mode.
    func isUnlocked(atLevel level: Int) -> Bool {
        Prefs.devMode || self.level <= level
    }

    var isUnlocked: Bool { isUnlocked(atLevel: Progress.level) }

    /// The skin you wear into a match: the one you picked, as long as you still
    /// have it - a reshuffle of the levels could take one away - else Classic.
    static var equipped: Skin {
        guard enabled else { return .classic }
        let picked = Prefs.skin
        return picked.isUnlocked ? picked : .classic
    }

    /// The skins a level-up from one level to another unlocks, in order.
    static func unlocked(after old: Int, upTo new: Int) -> [Skin] {
        offered.filter { $0.level > old && $0.level <= new }
    }
}
