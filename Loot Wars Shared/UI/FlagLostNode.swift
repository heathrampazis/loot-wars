//
//  FlagLostNode.swift
//  Loot Wars
//
//  Your flag being taken (Nov 2026). Heath: "The banner when your flag gets
//  stolen needs to be more impactful. This is a serious moment in the game,
//  it should slomo and feel more impactful."
//
//  The old banner's dark ribbon wipes open across the upper middle, FLAG LOST
//  lands on it in white in the countdown's thick black outline, from big down
//  to size with a heavy settle, and NO MORE RESPAWNS slides up under it. It
//  holds, then folds away. GameScene slows the world under it and flashes a
//  red edge - see GameScene.flagLostMoment.
//
//  It takes the spot ELIMINATED uses, upper middle, and GameScene clears
//  ELIMINATED out of the way when you are down as it happens, so the two
//  never sit on top of each other - see GameScene.flagLostMoment.
//

import SpriteKit
import UIKit

final class FlagLostNode: SKNode {

    /// How long it stays up, in seconds.
    static let hold: TimeInterval = 2.6

    private let holder = SKNode()

    override init() {
        super.init()
        zPosition = 1160
        isHidden = true
        addChild(holder)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameter height: how far up the screen, in the HUD's units.
    func show(at height: CGFloat) {
        removeAllActions()
        holder.removeAllActions()
        holder.removeAllChildren()
        isHidden = false
        alpha = 1
        holder.position = CGPoint(x: 0, y: height)

        // The dark ribbon the old banner had, wider and deeper, wiping open
        // from the middle (Nov 2026): Heath, "i still liked the banner
        // background look we had before... definitely needs the background".
        let ribbon = SKSpriteNode(texture: FlagLostNode.ribbonTexture)
        ribbon.size = FlagLostNode.ribbonSize
        ribbon.position = CGPoint(x: 0, y: -10)
        ribbon.xScale = 0.05
        holder.addChild(ribbon)
        ribbon.run(Motion.eased(.scaleX(to: 1, duration: 0.28), Motion.cubicOut))

        // White, not red (Nov 2026): Heath, "the red font is a bit funky,
        // maybe keep it white".
        let word = CountdownNode.outlined("FLAG LOST", size: 50, fill: .white)
        word.zPosition = 1
        holder.addChild(word)
        word.setScale(2.2)
        word.alpha = 0
        word.run(.sequence([
            .wait(forDuration: 0.06),
            .group([Motion.eased(.fadeIn(withDuration: 0.12), Motion.cubicOut),
                    Motion.eased(.scale(to: 1, duration: 0.45)) { Motion.backOut($0, overshoot: 1.4) }])
        ]))

        let line = SKLabelNode()
        line.attributedText = MenuButtonNode.text("NO MORE RESPAWNS", size: 15, weight: .heavy,
                                                  colour: SKColor(white: 1, alpha: 0.9))
        line.verticalAlignmentMode = .center
        line.horizontalAlignmentMode = .center
        line.position = CGPoint(x: 0, y: -40)
        line.zPosition = 2
        holder.addChild(line)
        Motion.slideIn(line, delay: 0.3, from: CGVector(dx: 0, dy: -8), duration: 0.3)

        // Holds, then folds away the way the old banner did.
        let out: TimeInterval = 0.3
        run(.sequence([
            .wait(forDuration: FlagLostNode.hold),
            .run {
                for node in [word, line] as [SKNode] {
                    node.run(.group([Motion.eased(.fadeOut(withDuration: out), Motion.cubicIn),
                                     Motion.eased(.scale(to: 0.88, duration: out), Motion.cubicIn)]))
                }
                ribbon.run(.sequence([
                    .wait(forDuration: 0.08),
                    .group([Motion.eased(.scaleX(to: 0.05, duration: out), Motion.cubicIn),
                            Motion.eased(.fadeOut(withDuration: out), Motion.cubicIn)])
                ]))
            },
            .wait(forDuration: out + 0.1),
            .hide()
        ]), withKey: "life")
    }

    private static let ribbonSize = CGSize(width: 560, height: 108)

    /// Dark through the middle, clear at both ends - the old announcement's
    /// ribbon, a touch darker for the bigger moment.
    private static let ribbonTexture: SKTexture = {
        let size = CGSize(width: 128, height: 8)
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let dark = UIColor(white: 0, alpha: 0.62).cgColor
            let clear = UIColor(white: 0, alpha: 0).cgColor
            let colours = [clear, dark, dark, clear] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colours, locations: [0, 0.22, 0.78, 1]) else { return }
            context.cgContext.drawLinearGradient(gradient, start: .zero,
                                                 end: CGPoint(x: size.width, y: 0), options: [])
        }
        return SKTexture(image: image)
    }()

    /// Whether it is up right now.
    var isShowing: Bool { !isHidden && action(forKey: "life") != nil }

    func dismiss() {
        removeAllActions()
        isHidden = true
    }
}
