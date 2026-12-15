//
//  RaidTagNode.swift
//  Loot Wars
//
//  Tags that hang over something on the map you can tap (Dec 2026).
//
//  First the raid tag: "when a player has a bomb in their inventory, when
//  going near a base, an indicator to tap to raid the base without having to
//  press the bomb button should appear ... it should look beautiful on the map
//  and make sense." Then "Make the Raid banner to be just a picture of the bomb
//  on a base" and "Add a token for the (shop) banner on kiosks when moving
//  close to them (similar to what appears for raids)".
//
//  So one look for both, pictures and no words: a small dark tag with a
//  coloured rim and a point down at the thing, bobbing and breathing gently.
//  The raid tag (purple) shows the bomb sitting on a base, over the enemy wall
//  a bomb would open (see Stage3D.raidMark for the target and the throw arc);
//  the shop tag (gold) shows a token, over the kiosk in reach. GameScene places
//  and taps them - see updateRaidMark and updateShopTag.
//

import SpriteKit

final class MapTagNode: SKNode {

    private let body = SKNode()
    private(set) var showing = false
    /// How big it stands when shown (Dec 2026: "these banners could be a tad
    /// smaller, mainly on shops they feel a bit in the way").
    var restScale: CGFloat = 1

    /// A tag holding `picture`, `size` across, rimmed in `rim`.
    init(picture: SKNode, size: CGSize, rim: SKColor) {
        super.init()
        zPosition = 480
        isHidden = true
        alpha = 0
        addChild(body)

        let plate = SKShapeNode(path: CGPath(roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                                                  width: size.width, height: size.height),
                                             cornerWidth: size.height / 2, cornerHeight: size.height / 2, transform: nil))
        plate.fillColor = SKColor(red: 0.11, green: 0.09, blue: 0.19, alpha: 0.94)
        plate.strokeColor = rim
        plate.lineWidth = 2.5
        body.addChild(plate)

        // The point, down at the thing.
        let point = CGMutablePath()
        point.move(to: CGPoint(x: -7, y: -size.height / 2 + 1))
        point.addLine(to: CGPoint(x: 0, y: -size.height / 2 - 8))
        point.addLine(to: CGPoint(x: 7, y: -size.height / 2 + 1))
        let tip = SKShapeNode(path: point)
        tip.fillColor = plate.fillColor
        tip.strokeColor = rim
        tip.lineWidth = 2.5
        tip.zPosition = -0.1
        body.addChild(tip)

        picture.zPosition = 1
        body.addChild(picture)

        body.run(.repeatForever(.sequence([
            .group([.moveBy(x: 0, y: 3, duration: 0.6), .scale(to: 1.04, duration: 0.6)]),
            .group([.moveBy(x: 0, y: -3, duration: 0.6), .scale(to: 1.0, duration: 0.6)])
        ])))
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// A tag holding a picture and a word beside it (Dec 2026: "go back to
    /// the text and icon banners that say Shop and Raid").
    private static func banner(_ texture: SKTexture?, word: String, rim: SKColor) -> MapTagNode {
        let picture = SKNode()
        let label = GameLabel(fontNamed: "AvenirNext-Heavy")
        label.fontSize = 15
        label.fontColor = .white
        label.text = word
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .left
        let textWidth = max(36, label.frame.width)
        // The word alone, centred, when there is no picture (the chest's).
        let iconSpace: CGFloat = texture == nil ? 0 : 24 + 7
        let width = 14 + iconSpace + textWidth + 14
        if let texture {
            let icon = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 24))
            icon.position = CGPoint(x: -width / 2 + 14 + 12, y: 1)
            picture.addChild(icon)
        }
        label.position = CGPoint(x: -width / 2 + 14 + iconSpace, y: 0)
        picture.addChild(label)
        return MapTagNode(picture: picture, size: CGSize(width: width, height: 36), rim: rim)
    }

    /// The raid tag: the bomb and RAID, rimmed purple.
    static func raid() -> MapTagNode {
        let tag = banner(ItemArt.texture(for: .item(.bomb)), word: "RAID",
                         rim: SKColor(red: 0.6, green: 0.45, blue: 1, alpha: 1))
        tag.restScale = 0.85
        return tag
    }

    /// The shop tag: a token and SHOP, rimmed gold.
    static func shop() -> MapTagNode {
        // A white rim (Dec 2026: "chests and shops can have a white border").
        let tag = banner(ItemArt.texture(for: Pickup.token(1)), word: "SHOP", rim: .white)
        tag.restScale = 0.72
        return tag
    }

    /// The stink bomb tag: the can and STINK, rimmed green - over where one
    /// is worth throwing (Dec 2026).
    static func stink() -> MapTagNode {
        canTag(.stink, rim: SKColor(red: 0.5, green: 0.85, blue: 0.42, alpha: 1))
    }

    /// The foam bomb tag: the can and FOAM, rimmed pink.
    static func foam() -> MapTagNode {
        canTag(.foam, rim: SKColor(red: 1, green: 0.55, blue: 0.82, alpha: 1))
    }

    /// The can alone, no word (Dec 2026: "it should just be the foam can and
    /// stink can images on the button, not the text").
    private static func canTag(_ type: ItemType, rim: SKColor) -> MapTagNode {
        let texture = ItemArt.texture(for: .item(type))
        let can = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 30))
        let tag = MapTagNode(picture: can, size: CGSize(width: 46, height: 44), rim: rim)
        tag.restScale = 0.85
        return tag
    }

    /// The placing tag (Dec 2026): the item and PLACE, rimmed white - over the
    /// best spot in your base for a trap, turret or kiosk you are carrying.
    static func place(_ type: ItemType) -> MapTagNode {
        let tag = banner(ItemArt.texture(for: .item(type)), word: "PLACE", rim: .white)
        tag.restScale = 0.8
        return tag
    }

    /// The chest tag (Dec 2026: "chests should have a similar open banner as
    /// well"): a chest and OPEN, rimmed blue - over your own chest in reach.
    static func chest() -> MapTagNode {
        // The word alone, rimmed white ("the chests dont need a chest icon").
        let tag = banner(nil, word: "OPEN", rim: .white)
        tag.restScale = 0.72
        return tag
    }

    func show() {
        guard !showing else { return }
        showing = true
        isHidden = false
        removeAction(forKey: "fade")
        setScale(0.6 * restScale)
        run(.group([.fadeIn(withDuration: 0.18), .scale(to: restScale, duration: 0.22)]), withKey: "fade")
    }

    func hide() {
        guard showing else { return }
        showing = false
        removeAction(forKey: "fade")
        run(.sequence([.group([.fadeOut(withDuration: 0.15), .scale(to: 0.7 * restScale, duration: 0.15)]),
                       .run { [weak self] in if self?.showing == false { self?.isHidden = true } }]),
            withKey: "fade")
    }
}
