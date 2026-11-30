//
//  CountdownNode.swift
//  Loot Wars
//
//  3, 2, 1, GO! at the start of a match (Nov 2026). Heath: "When the game
//  begins, it should have a big count down from 3 or something before the
//  game starts just to elevate the beginning of the game. at the moment it
//  kind of just gets straight into it."
//
//  Big white numbers in the game's thick black outline slam onto the middle
//  of the screen one a beat, each shrinking away as the next lands, and GO!
//  bursts on in gold and flies apart. The scene holds the match still until
//  GO - see GameScene.startCountdown.
//

import SpriteKit
import UIKit

final class CountdownNode: SKNode {

    /// Seconds between numbers.
    static let beat: TimeInterval = 0.72

    override init() {
        super.init()
        zPosition = 1088
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Counts down from `from`, then says GO and calls `go` the moment it
    /// lands.
    func start(from: Int = 3, go: @escaping () -> Void) {
        removeAllActions()
        removeAllChildren()

        var steps: [SKAction] = []
        for number in stride(from: from, through: 1, by: -1) {
            steps.append(.run { [weak self] in self?.show(number: number) })
            steps.append(.wait(forDuration: CountdownNode.beat))
        }
        steps.append(.run { [weak self] in
            self?.showGo()
            go()
        })
        run(.sequence(steps), withKey: "count")
    }

    // MARK: - The numbers

    private func show(number: Int) {
        SoundPlayer.shared.play(.tick)
        Haptics.shared.play(.build)

        let mark = CountdownNode.outlined("\(number)", size: 110, fill: .white)
        mark.setScale(2.4)
        mark.alpha = 0
        addChild(mark)
        mark.run(.sequence([
            .group([.fadeIn(withDuration: 0.06),
                    Motion.eased(.scale(to: 1, duration: 0.32)) { Motion.backOut($0, overshoot: 2.2) }]),
            .wait(forDuration: CountdownNode.beat - 0.32 - 0.16),
            .group([Motion.eased(.scale(to: 0.6, duration: 0.16), Motion.cubicIn),
                    Motion.eased(.fadeOut(withDuration: 0.16), Motion.cubicIn)]),
            .removeFromParent()
        ]))
    }

    private func showGo() {
        SoundPlayer.shared.play(.play)
        Haptics.shared.play(.success)

        let gold = SKColor(red: 1, green: 0.79, blue: 0.2, alpha: 1)
        let mark = CountdownNode.outlined("GO!", size: 120, fill: gold)
        mark.setScale(0.3)
        mark.alpha = 0
        addChild(mark)
        mark.run(.sequence([
            .group([.fadeIn(withDuration: 0.05),
                    Motion.eased(.scale(to: 1, duration: 0.3)) { Motion.backOut($0, overshoot: 2.6) }]),
            .wait(forDuration: 0.3),
            .group([Motion.eased(.scale(to: 1.7, duration: 0.24), Motion.cubicIn),
                    Motion.eased(.fadeOut(withDuration: 0.24), Motion.cubicIn)]),
            .removeFromParent()
        ]))

        // A ring of stars thrown out from behind it.
        let colours: [SKColor] = [gold, .white, SKColor(red: 1, green: 0.48, blue: 0.85, alpha: 1),
                                  SKColor(red: 0.66, green: 0.48, blue: 1, alpha: 1)]
        let count = 12
        for index in 0..<count {
            let star = SKSpriteNode(texture: ImpactArt.star)
            let side: CGFloat = 26 + CGFloat(index % 3) * 8
            star.size = CGSize(width: side, height: side)
            star.color = colours[index % colours.count]
            star.colorBlendFactor = 1
            star.zPosition = -1
            star.setScale(0.3)
            addChild(star)
            let angle = CGFloat(index) / CGFloat(count) * 2 * .pi
            let reach: CGFloat = 120 + CGFloat(index % 3) * 30
            star.run(.sequence([
                .group([Motion.pop(to: 1, duration: 0.24, overshoot: 2),
                        Motion.eased(.moveBy(x: cos(angle) * reach, y: sin(angle) * reach, duration: 0.55),
                                     Motion.cubicOut),
                        .rotate(byAngle: 1.6, duration: 0.6),
                        .sequence([.wait(forDuration: 0.35),
                                   Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn)])]),
                .removeFromParent()
            ]))
        }
    }

    /// Words in the game's thick black outline: eight black copies nudged
    /// round in a ring and a drop shade, under the fill.
    static func outlined(_ text: String, size: CGFloat, fill: SKColor) -> SKNode {
        let holder = SKNode()
        let font = GameFont.of(size: size, weight: .black)
        let black = NSAttributedString(string: text, attributes: [.font: font,
                                                                  .foregroundColor: UIColor.black])
        let edge = size * 0.06

        let shade = SKLabelNode()
        shade.attributedText = black
        shade.position = CGPoint(x: 0, y: -edge * 1.8)
        holder.addChild(shade)

        for index in 0..<8 {
            let angle = CGFloat(index) * .pi / 4
            let copy = SKLabelNode()
            copy.attributedText = black
            copy.position = CGPoint(x: cos(angle) * edge, y: sin(angle) * edge)
            copy.zPosition = 1
            holder.addChild(copy)
        }

        let face = SKLabelNode()
        face.attributedText = NSAttributedString(string: text, attributes: [.font: font,
                                                                           .foregroundColor: fill])
        face.zPosition = 2
        holder.addChild(face)

        for case let label as SKLabelNode in holder.children {
            label.verticalAlignmentMode = .center
            label.horizontalAlignmentMode = .center
        }
        return holder
    }
}
