//
//  RaidTagNode.swift
//  Loot Wars
//
//  "TAP TO RAID" (Dec 2026). Heath: "when a player has a bomb in their
//  inventory, when going near a base, an indicator to tap to raid the base
//  without having to press the bomb button should appear to help players who
//  dont know how to play raid. it should look beautiful on the map and make
//  sense."
//
//  A small dark tag with a purple rim, the bomb's own picture and the words,
//  with a little point under it, hanging over the enemy wall square a bomb
//  would open from where you stand. The target on the wall and the dotted
//  throw arc are drawn in the world - see Stage3D.raidMark. Tapping the tag or
//  the wall throws the bomb at it (Command.throwToward). GameScene places it -
//  see updateRaidMark.
//

import SpriteKit

final class RaidTagNode: SKNode {

    private let body = SKNode()
    private(set) var showing = false

    override init() {
        super.init()
        zPosition = 480
        isHidden = true
        alpha = 0
        addChild(body)

        let size = CGSize(width: 128, height: 36)
        let rim = SKColor(red: 0.6, green: 0.45, blue: 1, alpha: 1)
        let plate = SKShapeNode(path: CGPath(roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                                                  width: size.width, height: size.height),
                                             cornerWidth: size.height / 2, cornerHeight: size.height / 2,
                                             transform: nil))
        plate.fillColor = SKColor(red: 0.11, green: 0.09, blue: 0.19, alpha: 0.94)
        plate.strokeColor = rim
        plate.lineWidth = 2.5
        body.addChild(plate)

        // The point, down at the wall.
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

        let texture = ItemArt.texture(for: .item(.bomb))
        let icon = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 26))
        icon.position = CGPoint(x: -size.width / 2 + 20, y: 1)
        icon.zPosition = 1
        body.addChild(icon)

        let words = GameLabel(fontNamed: "AvenirNext-Heavy")
        words.text = "TAP TO RAID"
        words.fontSize = 14
        words.fontColor = .white
        words.verticalAlignmentMode = .center
        words.horizontalAlignmentMode = .center
        words.position = CGPoint(x: 13, y: 0)
        words.zPosition = 1
        body.addChild(words)

        // A gentle bob and breathe, so it reads as something to touch.
        body.run(.repeatForever(.sequence([
            .group([.moveBy(x: 0, y: 3, duration: 0.6), .scale(to: 1.04, duration: 0.6)]),
            .group([.moveBy(x: 0, y: -3, duration: 0.6), .scale(to: 1.0, duration: 0.6)])
        ])))
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func show() {
        guard !showing else { return }
        showing = true
        isHidden = false
        removeAction(forKey: "fade")
        setScale(0.6)
        run(.group([.fadeIn(withDuration: 0.18), .scale(to: 1, duration: 0.22)]), withKey: "fade")
    }

    func hide() {
        guard showing else { return }
        showing = false
        removeAction(forKey: "fade")
        run(.sequence([.group([.fadeOut(withDuration: 0.15), .scale(to: 0.7, duration: 0.15)]),
                       .run { [weak self] in if self?.showing == false { self?.isHidden = true } }]),
            withKey: "fade")
    }
}
