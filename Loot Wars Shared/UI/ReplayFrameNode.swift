//
//  ReplayFrameNode.swift
//  Loot Wars
//
//  The tag on the win replay (Nov 2026): a small dark pill at the top of the
//  screen with a blinking red dot, REPLAY, and what is being shown - FINAL
//  KILL - the way a game shows its own replays. Black film bars were here
//  first and went: Heath, "the replays shouldnt be so cinematic, it should
//  kind of feel like a game replay". The dream border round the edges is
//  GameScene's - see replayDream.
//

import SpriteKit
import UIKit

final class ReplayFrameNode: SKNode {

    private static let pillSize = CGSize(width: 196, height: 34)

    private let pill = SKShapeNode(rectOf: ReplayFrameNode.pillSize, cornerRadius: 17)
    private let dot = SKShapeNode(circleOfRadius: 5.5)
    private let words = SKLabelNode()

    override init() {
        super.init()
        zPosition = 1085
        isHidden = true

        pill.fillColor = RenderPalette.hudPanel
        pill.strokeColor = .clear
        addChild(pill)

        dot.fillColor = SKColor(red: 1, green: 0.27, blue: 0.3, alpha: 1)
        dot.strokeColor = .clear
        dot.zPosition = 1
        pill.addChild(dot)

        words.horizontalAlignmentMode = .left
        words.verticalAlignmentMode = .center
        words.zPosition = 1
        pill.addChild(words)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameters:
    ///   - extent: half the visible screen, in the HUD's units.
    ///   - inset: unused since the tag moved to the top middle; kept so the
    ///     call site reads the same.
    func show(extent: CGSize, inset: CGFloat, title text: String) {
        _ = inset
        removeAllActions()
        isHidden = false

        let line = NSMutableAttributedString(attributedString:
            MenuButtonNode.text("REPLAY", size: 14, weight: .heavy, colour: .white))
        line.append(MenuButtonNode.text("  \(text)", size: 14, weight: .heavy,
                                        colour: SKColor(white: 1, alpha: 0.6)))
        words.attributedText = line

        let width = words.frame.width + 44
        pill.path = CGPath(roundedRect: CGRect(x: -width / 2, y: -ReplayFrameNode.pillSize.height / 2,
                                               width: width, height: ReplayFrameNode.pillSize.height),
                           cornerWidth: ReplayFrameNode.pillSize.height / 2,
                           cornerHeight: ReplayFrameNode.pillSize.height / 2, transform: nil)
        dot.position = CGPoint(x: -width / 2 + 17, y: 0)
        words.position = CGPoint(x: -width / 2 + 29, y: 0)

        dot.removeAllActions()
        dot.alpha = 1
        dot.run(.repeatForever(.sequence([.wait(forDuration: 0.45), .fadeAlpha(to: 0.15, duration: 0.08),
                                          .wait(forDuration: 0.35), .fadeAlpha(to: 1, duration: 0.08)])))

        let rest = CGPoint(x: 0, y: extent.height - 34)
        position = CGPoint(x: rest.x, y: rest.y + 50)
        alpha = 0
        run(.group([Motion.eased(.move(to: rest, duration: 0.3)) { Motion.backOut($0, overshoot: 1.4) },
                    .fadeIn(withDuration: 0.2)]))
    }

    func hide() {
        guard !isHidden else { return }
        removeAllActions()
        run(.sequence([
            .group([Motion.eased(.moveBy(x: 0, y: 40, duration: 0.22), Motion.cubicIn),
                    Motion.eased(.fadeOut(withDuration: 0.22), Motion.cubicIn)]),
            .hide()
        ]))
    }
}
