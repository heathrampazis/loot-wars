//
//  EliminatedNode.swift
//  Loot Wars
//
//  The moment you go down (Nov 2026). Heath: "respawns should feel a bit
//  more dramatic like youve been eliminated to feel more impactful."
//
//  ELIMINATED settles onto the upper middle of the screen in the countdown's
//  lettering - white in a thick black outline - with NO LIVES LEFT under it
//  on your last life. It stays while you are down and eases away when you are back,
//  or as the results rise. GameScene does the rest: the red flash, the dark
//  edge and the dimmed controls. Nothing freezes or shakes.
//

import SpriteKit
import UIKit

final class EliminatedNode: SKNode {

    private let holder = SKNode()

    override init() {
        super.init()
        zPosition = 1150
        isHidden = true
        addChild(holder)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameters:
    ///   - killer: who did it, if anybody - a name, or nil for gas or a trap.
    ///   - height: how far up the screen it sits, in the HUD's units.
    ///   - final: your last life - it says so.
    func show(by killer: String?, at height: CGFloat, final: Bool) {
        removeAllActions()
        holder.removeAllActions()
        holder.removeAllChildren()
        isHidden = false
        alpha = 1
        holder.position = CGPoint(x: 0, y: height)

        // Settles on rather than slamming and jolting (Nov 2026): Heath,
        // "remember no stutter / slow motion for eliminations".
        let word = CountdownNode.outlined("ELIMINATED", size: 46, fill: .white)
        holder.addChild(word)
        word.setScale(1.5)
        word.alpha = 0
        word.run(.group([
            Motion.eased(.fadeIn(withDuration: 0.18), Motion.cubicOut),
            Motion.eased(.scale(to: 1, duration: 0.4)) { Motion.backOut($0, overshoot: 1.3) }
        ]))

        // Not who did it (Nov 2026): Heath, "when being eliminated it doesnt
        // need to say who by". Only your last life gets a line under it.
        _ = killer
        let line = final ? "NO LIVES LEFT" : ""
        if !line.isEmpty {
            let sub = SKLabelNode()
            sub.attributedText = MenuButtonNode.text(line, size: 17, weight: .heavy,
                                                     colour: SKColor(red: 1, green: 0.55, blue: 0.55, alpha: 1))
            sub.verticalAlignmentMode = .center
            sub.horizontalAlignmentMode = .center
            sub.position = CGPoint(x: 0, y: -40)
            sub.zPosition = 3
            holder.addChild(sub)
            Motion.slideIn(sub, delay: 0.22, from: CGVector(dx: 0, dy: -8), duration: 0.26)
        }

        // Up while you are down; GameScene eases it away when you are back,
        // or as the results rise when you are out.
    }

    /// - Parameter animated: eased up and away rather than gone at once.
    func dismiss(animated: Bool = false) {
        guard !isHidden else { return }
        removeAllActions()
        guard animated else {
            isHidden = true
            return
        }
        run(.sequence([
            .group([Motion.eased(.fadeOut(withDuration: 0.3), Motion.cubicIn),
                    Motion.eased(.moveBy(x: 0, y: 16, duration: 0.3), Motion.cubicIn)]),
            .hide(),
            .moveBy(x: 0, y: -16, duration: 0)
        ]))
    }
}
