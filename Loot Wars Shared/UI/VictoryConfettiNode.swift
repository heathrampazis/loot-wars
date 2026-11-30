//
//  VictoryConfettiNode.swift
//  Loot Wars
//
//  The win's confetti cannons (Nov 2026): one in each bottom corner of the
//  screen, firing up and in while you do the victory dance, the papers then
//  tumbling down across the screen. On the HUD, so they frame the moment
//  whatever the camera is doing. See GameScene.beginVictory.
//
//  This was VictoryBannerNode, with a gold VICTORY! ribbon over the top of
//  the screen as well. The ribbon went: Heath, "just remove the victory
//  banner, but that is all" - so the confetti stays.
//

import SpriteKit
import UIKit

final class VictoryConfettiNode: SKNode {

    override init() {
        super.init()
        zPosition = 1090
        isHidden = true
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Fires the cannons.
    ///
    /// - Parameter extent: half the visible screen, in this node's parent's
    ///   (the HUD's) units.
    func fire(extent: CGSize) {
        removeAllActions()
        isHidden = false
        alpha = 1
        fireCannons(extent: extent)
    }

    /// Two cannons, one in each bottom corner, firing up and in, then the
    /// papers tumble down across the screen.
    private func fireCannons(extent: CGSize) {
        SoundPlayer.shared.play(.pop)
        let colours = RenderPalette.confetti + [VictoryConfettiNode.gold, VictoryConfettiNode.gold]

        for side in [CGFloat(-1), 1] {
            let muzzle = CGPoint(x: side * (extent.width - 10), y: -extent.height - 10)
            for index in 0..<55 {
                let width = CGFloat.random(in: 7...12)
                let bit = SKSpriteNode(color: colours.randomElement() ?? .white,
                                       size: CGSize(width: width, height: width * 0.55))
                bit.position = muzzle
                bit.zRotation = CGFloat.random(in: 0...(2 * .pi))
                bit.zPosition = 8
                addChild(bit)

                // Up and in, fanned.
                let angle = CGFloat.pi / 2 + side * CGFloat.random(in: 0.25...0.75)
                let reach = extent.height * CGFloat.random(in: 1.1...1.75)
                let up = SKAction.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: 0.55)
                up.timingFunction = Motion.cubicOut
                let time = Double.random(in: 1.4...2.1)
                let down = SKAction.moveBy(x: side * -CGFloat.random(in: 10...60),
                                           y: -extent.height * CGFloat.random(in: 0.9...1.3),
                                           duration: time)
                down.timingFunction = Motion.cubicIn
                let sway = CGFloat.random(in: 8...18)
                let swing = SKAction.sequence([
                    Motion.eased(.moveBy(x: sway, y: 0, duration: 0.35), Motion.inOut),
                    Motion.eased(.moveBy(x: -sway, y: 0, duration: 0.35), Motion.inOut)
                ])

                bit.alpha = 0
                bit.run(.sequence([
                    .wait(forDuration: Double(index % 18) * 0.025 + (index >= 18 ? 0.18 : 0)),
                    .fadeIn(withDuration: 0.02),
                    .group([
                        .sequence([up, .group([down, .repeat(swing, count: Int(time / 0.7) + 1)])]),
                        .rotate(byAngle: CGFloat.random(in: -10...10), duration: 0.55 + time),
                        .sequence([.wait(forDuration: 0.55 + time - 0.35), .fadeOut(withDuration: 0.35)])
                    ]),
                    .removeFromParent()
                ]))
            }
        }
    }

    static let gold = SKColor(red: 1, green: 0.79, blue: 0.2, alpha: 1)
}
