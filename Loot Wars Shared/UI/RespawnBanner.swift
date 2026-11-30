//
//  RespawnBanner.swift
//  Loot Wars
//
//  Shown only while the local player is dead.
//
//  Without it, dying is just your sprite vanishing with no explanation - the one
//  moment in the game where the player most needs telling what is happening.
//
//  A small dark card again (Nov 2026), after a spell without one. Heath:
//  "there should just be a card around the YOUR OUT or respawning etc to just
//  be a bit more readable". Smoked and see-through with a hairline edge, so
//  it still sits in the darkened scene rather than on top of it, holding a
//  small RESPAWNING and a big number in the countdown's lettering.
//

import SpriteKit
import UIKit

final class RespawnBanner: SKNode {

    /// A soft dark pool behind the card, with no edge.
    private let shade = SKSpriteNode(texture: RespawnBanner.pool)

    /// The card itself: smoked, see-through, a hairline edge.
    private let plate = SKShapeNode(path: CGPath(
        roundedRect: CGRect(x: -112, y: -42, width: 224, height: 92),
        cornerWidth: 22, cornerHeight: 22, transform: nil))

    private let title = SKLabelNode()
    /// The big number (or place), rebuilt when it changes - see CountdownNode.
    private let numberHolder = SKNode()

    override init() {
        super.init()
        zPosition = 1200
        isHidden = true

        shade.size = CGSize(width: 340, height: 150)
        shade.alpha = 0.6
        addChild(shade)

        plate.fillColor = SKColor(red: 0.04, green: 0.03, blue: 0.08, alpha: 0.66)
        plate.strokeColor = SKColor(white: 1, alpha: 0.12)
        plate.lineWidth = 1.5
        plate.zPosition = 0.5
        addChild(plate)

        title.verticalAlignmentMode = .center
        title.horizontalAlignmentMode = .center
        title.position = CGPoint(x: 0, y: 24)
        title.zPosition = 1
        addChild(title)

        numberHolder.position = CGPoint(x: 0, y: -14)
        numberHolder.zPosition = 1
        addChild(numberHolder)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private var titleText: String?

    private func setTitle(_ text: String) {
        guard text != titleText else { return }
        titleText = text
        title.attributedText = MenuButtonNode.text(text, size: 15, weight: .heavy,
                                                   colour: SKColor(white: 1, alpha: 0.8))
    }

    private func setNumber(_ text: String) {
        numberHolder.removeAllChildren()
        numberHolder.addChild(CountdownNode.outlined(text, size: 44, fill: .white))
    }

    /// Dark in the middle, gone well before its edge.
    private static let pool: SKTexture = {
        let side: CGFloat = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        format.scale = 1
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let centre = CGPoint(x: side / 2, y: side / 2)
            let colours = [UIColor(white: 0, alpha: 0.55).cgColor,
                           UIColor(white: 0, alpha: 0.3).cgColor,
                           UIColor(white: 0, alpha: 0).cgColor] as CFArray
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                                            colors: colours, locations: [0, 0.5, 1]) else { return }
            context.cgContext.drawRadialGradient(gradient, startCenter: centre, startRadius: 0,
                                                 endCenter: centre, endRadius: side / 2, options: [])
        }
        let texture = SKTexture(image: image)
        texture.filteringMode = .linear
        return texture
    }()

    /// Whether it is meant to be up, so it eases in and out once each way
    /// rather than snapping (Nov 2026). Heath: "the respawn / game over
    /// screen when getting killed needs to be more seamless".
    private var shown = false
    private var lastNumber: String?

    func update(with world: World) {
        guard let player = world.localPlayer, let remaining = player.respawnTimer else {
            if shown { disappear() }
            return
        }

        if !shown { appear() }

        // Out of lives: no countdown, just where you finished. Final already -
        // everyone still in is ahead of you, everyone out before you is behind.
        if player.isOut {
            setTitle("YOU'RE OUT")
            let place = world.standings.firstIndex { $0.team == player.team } ?? 0
            let text = ResultsNode.ordinal(place + 1)
            if text != lastNumber {
                setNumber(text)
                lastNumber = text
            }
            return
        }

        // Coming back for the last time. Said here, while there is time to
        // read it, rather than once you are back and busy.
        setTitle(player.onLastLife ? "LAST LIFE" : "RESPAWNING")
        let number = "\(max(1, Int(remaining.rounded(.up))))"
        // Each second ticking over gets a small pop.
        if number != lastNumber {
            setNumber(number)
            if lastNumber != nil { Motion.punch(numberHolder, by: 0.22, rest: 1) }
            lastNumber = number
        }
    }

    /// Eases in a beat after you go down, under the ELIMINATED words.
    private func appear() {
        shown = true
        lastNumber = nil
        removeAction(forKey: "fade")
        isHidden = false
        alpha = 0
        setScale(0.92)
        run(.sequence([
            .wait(forDuration: 0.35),
            .group([Motion.eased(.fadeIn(withDuration: 0.3), Motion.cubicOut),
                    Motion.eased(.scale(to: 1, duration: 0.35)) { Motion.backOut($0, overshoot: 1.6) }])
        ]), withKey: "fade")
    }

    private func disappear() {
        shown = false
        removeAction(forKey: "fade")
        run(.sequence([
            .group([Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn),
                    Motion.eased(.scale(to: 0.94, duration: 0.25), Motion.cubicIn)]),
            .hide()
        ]), withKey: "fade")
    }

    /// Eases away - the results coming up over it.
    func dismiss() {
        guard !isHidden else { return }
        disappear()
    }
}
