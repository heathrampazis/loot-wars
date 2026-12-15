//
//  Lettering.swift
//  Loot Wars
//
//  The title's lettering - rounded heavy letters, white with a black outline,
//  see LogoArt - written onto an ordinary label (Dec 2026: "on the road map and
//  shop i want the nice title font with outline if possible").
//
//  The label keeps its place, alignment, scale and alpha, so the layout code
//  around it does not change: its own text goes clear and the lettering is
//  drawn as a picture on it. Pictures are made once per word and size.
//

import SpriteKit
import UIKit

enum Lettering {

    private static var made: [String: (texture: SKTexture, size: CGSize)] = [:]
    private static let tag = "lettering"

    /// `text` at `size` in the title's lettering, made once.
    static func art(_ text: String, size: CGFloat) -> (texture: SKTexture, size: CGSize) {
        let key = "\(size)|\(text)"
        if let found = made[key] { return found }
        // Counters roll through a lot of numbers; never let that pile up.
        if made.count > 400 { made.removeAll() }
        let art = LogoArt.make(text, size: size, bounce: false)
        made[key] = art
        return art
    }

    /// Writes `text` on `label` in the lettering, no wider than `maxWidth`.
    /// The label should be centred both ways.
    static func write(_ text: String, on label: SKLabelNode, size: CGFloat, maxWidth: CGFloat) {
        // Clear words the lettering's size, so the label still measures right.
        label.attributedText = NSAttributedString(string: text, attributes: [
            .font: GameFont.of(size: size, weight: .heavy),
            .foregroundColor: UIColor.clear
        ])
        stamp(text, on: label, size: size, maxWidth: maxWidth,
              left: label.horizontalAlignmentMode == .left)
    }

    /// Puts `text` in the lettering on `node` as a picture, centred on it or -
    /// `left` - starting at it. For a label whose own words are hidden some
    /// other way (a counter's are drawn in clear).
    static func stamp(_ text: String, on node: SKNode, size: CGFloat, maxWidth: CGFloat,
                      left: Bool = false) {
        let sprite: SKSpriteNode
        if let found = node.childNode(withName: tag) as? SKSpriteNode {
            sprite = found
        } else {
            sprite = SKSpriteNode()
            sprite.name = tag
            node.addChild(sprite)
        }
        let art = art(text, size: size)
        sprite.texture = art.texture
        sprite.size = art.size
        sprite.anchorPoint = CGPoint(x: left ? 0 : 0.5, y: 0.5)
        sprite.setScale(min(1, maxWidth / max(1, art.size.width)))
        sprite.position = .zero
        sprite.isHidden = false
    }

    /// Back to the label's own words.
    static func clear(_ label: SKLabelNode) {
        label.childNode(withName: tag)?.isHidden = true
    }
}
