//
//  FeatureDetailContent.swift
//  Loot Wars
//
//  One roadmap unlock, up close. Opened by tapping a card on the roadmap; Back
//  returns to the roadmap where you left it.
//
//  Uplifted (Dec 2026: "Info on items from the roadmap needs to be uplifted"):
//  the item on its own big card - the same card as the shop and the hotbar,
//  picture drifting on it - with a padlock while it is still to come. Beside it
//  what kind of thing it is, its name in the logo's lettering, the one-line
//  pitch and then the detail. Underneath, where it stands: a green UNLOCKED
//  pill, or a bar that fills to show how close the level is and how much XP is
//  left to get there.
//

import SpriteKit
import UIKit

final class FeatureDetailContent: MenuSheetContent {

    let node = SKNode()

    /// Called when Back is tapped.
    var onBack: (() -> Void)?

    /// The feature on show, and the level it unlocks at.
    var feature: Feature = .strength
    var level: Int = 5

    private static let backHeight: CGFloat = 44
    private static let cardSide: CGFloat = 112
    private var width: CGFloat = 0
    private var backTop: CGFloat = 0

    func preferredCardWidth(for screen: CGSize) -> CGFloat? {
        min(screen.width * 0.72, 500)
    }

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        self.width = width
        node.removeAllChildren()

        let current = Progress.level
        let unlocked = Prefs.devMode || current >= level
        let rarity = RoadmapSheetContent.cardRarity(of: feature)
        let colour = RenderPalette.colour(of: rarity)

        // The card, on the left: the shop's and the hotbar's own.
        let side = FeatureDetailContent.cardSide
        let card = ItemSlotNode(side: side)
        card.show(ItemStack(type: feature.item, count: 1))
        card.position = CGPoint(x: -width / 2 + side / 2 + 6, y: -side / 2 - 8)
        node.addChild(card)
        if !unlocked {
            card.alpha = 0.6
            let lock = RoadmapSheetContent.padlock()
            lock.setScale(1.25)
            lock.position = CGPoint(x: card.position.x + side / 2 - 10, y: card.position.y + side / 2 - 10)
            lock.zPosition = 5
            node.addChild(lock)
        }
        Motion.popIn(card, from: 0.8, to: 1)

        // The words, on the right.
        let left = card.position.x + side / 2 + 20
        let textWidth = width / 2 - left - 6
        var y: CGFloat = -4

        // What kind of thing it is, on a pill of its rarity's colour.
        let kind = FeatureDetailContent.pill(feature.kind.uppercased(), fill: colour,
                                             ink: ColourMix.mix(colour, .black, 0.45))
        kind.position = CGPoint(x: left + kind.frame.width / 2, y: y - 11)
        node.addChild(kind)
        y -= 30

        // Its name, in the title's lettering.
        let name = LogoArt.make(feature.title, size: 30, bounce: false)
        let title = SKSpriteNode(texture: name.texture, size: name.size)
        let fit = min(1, textWidth / name.size.width)
        title.setScale(fit)
        title.anchorPoint = CGPoint(x: 0, y: 1)
        title.position = CGPoint(x: left - 3, y: y)
        node.addChild(title)
        y -= name.size.height * fit + 4

        let blurb = FeatureDetailContent.label(feature.blurb, size: 15, weight: .heavy,
                                               colour: RenderPalette.menuInk, width: textWidth)
        blurb.position = CGPoint(x: left, y: y)
        node.addChild(blurb)
        y -= blurb.frame.height + 6

        let body = FeatureDetailContent.label(feature.detail, size: 13.5, weight: .medium,
                                              colour: RenderPalette.menuInk.withAlphaComponent(0.62),
                                              width: textWidth)
        body.position = CGPoint(x: left, y: y)
        node.addChild(body)
        y -= body.frame.height + 14

        // Where you stand, along the bottom of both.
        let rowTop = min(y, card.position.y - side / 2 - 16)
        let rowLeft = -width / 2 + 6
        let rowWidth = width - 12
        if unlocked {
            let done = FeatureDetailContent.pill("UNLOCKED  ·  LEVEL \(level)",
                                                 fill: RenderPalette.menuPlay.face,
                                                 ink: RenderPalette.menuPlay.edge, size: 13)
            done.position = CGPoint(x: rowLeft + done.frame.width / 2, y: rowTop - 13)
            node.addChild(done)
            backTop = rowTop - 26 - 10
        } else {
            let (fraction, toGo) = FeatureDetailContent.progress(to: level)
            let caption = FeatureDetailContent.label(
                "LEVEL \(level)", size: 12, weight: .heavy, colour: RenderPalette.menuInk, width: rowWidth)
            caption.position = CGPoint(x: rowLeft, y: rowTop)
            node.addChild(caption)
            let remaining = FeatureDetailContent.label(
                "\(toGo) XP to go", size: 12, weight: .bold,
                colour: RenderPalette.menuInk.withAlphaComponent(0.5), width: rowWidth)
            remaining.horizontalAlignmentMode = .right
            remaining.position = CGPoint(x: rowLeft + rowWidth, y: rowTop)
            node.addChild(remaining)

            let barY = rowTop - caption.frame.height - 12
            let track = SKShapeNode(rect: CGRect(x: 0, y: -7, width: rowWidth, height: 14), cornerRadius: 7)
            track.fillColor = SKColor(white: 0, alpha: 0.08)
            track.strokeColor = .clear
            track.position = CGPoint(x: rowLeft, y: barY)
            node.addChild(track)

            // The fill grows in from nothing, so the page has something to say.
            let fillWidth = max(14, rowWidth * fraction)
            let fill = SKShapeNode(rect: CGRect(x: 0, y: -7, width: fillWidth, height: 14), cornerRadius: 7)
            fill.fillColor = colour
            fill.strokeColor = ColourMix.mix(colour, .black, 0.3)
            fill.lineWidth = 2
            fill.position = track.position
            fill.xScale = 0.001
            node.addChild(fill)
            fill.run(.sequence([.wait(forDuration: 0.15),
                                Motion.eased(.scaleX(to: 1, duration: 0.55), Motion.cubicOut)]))
            backTop = barY - 7 - 12
        }

        let back = SKLabelNode()
        back.attributedText = MenuButtonNode.text("‹  Back", size: 14, weight: .bold,
                                                  colour: RenderPalette.menuInfo.edge)
        back.verticalAlignmentMode = .center
        back.position = CGPoint(x: 0, y: backTop - FeatureDetailContent.backHeight / 2)
        node.addChild(back)

        return -backTop + FeatureDetailContent.backHeight
    }

    func tap(at point: CGPoint) {
        guard abs(point.x) <= width / 2,
              point.y <= backTop, point.y >= backTop - FeatureDetailContent.backHeight else { return }
        SoundPlayer.shared.play(.exit)
        onBack?()
    }

    // MARK: - Parts

    /// Left-aligned, top-anchored, wrapping text.
    private static func label(_ text: String, size: CGFloat, weight: UIFont.Weight,
                              colour: SKColor, width: CGFloat) -> SKLabelNode {
        let label = SKLabelNode()
        label.attributedText = MenuButtonNode.text(text, size: size, weight: weight, colour: colour)
        label.numberOfLines = 0
        label.preferredMaxLayoutWidth = width
        label.horizontalAlignmentMode = .left
        label.verticalAlignmentMode = .top
        return label
    }

    /// A rounded pill of colour with white words, a darker rim.
    private static func pill(_ text: String, fill: SKColor, ink: SKColor, size: CGFloat = 11) -> SKNode {
        let words = SKLabelNode()
        words.attributedText = MenuButtonNode.text(text, size: size, weight: .heavy, colour: .white)
        words.verticalAlignmentMode = .center
        let w = words.frame.width + 20, h = size + 11
        let shape = SKShapeNode(rect: CGRect(x: -w / 2, y: -h / 2, width: w, height: h), cornerRadius: h / 2)
        shape.fillColor = fill
        shape.strokeColor = ink
        shape.lineWidth = 2
        shape.addChild(words)
        return shape
    }

    /// How far along the road to `level` you are - from the unlock before it,
    /// so the bar means something - and the XP still to earn.
    private static func progress(to level: Int) -> (CGFloat, Int) {
        func xp(at level: Int) -> Int {
            level <= 1 ? 0 : (1..<level).reduce(0) { $0 + Roadmap.xpToNext(from: $1) }
        }
        let total = Prefs.totalXP
        let before = Roadmap.shown.map(\.level).filter { $0 < level }.max() ?? 1
        let start = xp(at: before), end = xp(at: level)
        let fraction = end > start ? CGFloat(total - start) / CGFloat(end - start) : 0
        return (min(1, max(0, fraction)), max(0, end - total))
    }
}

/// Mixes two colours, for the detail page's rims.
enum ColourMix {
    static func mix(_ a: SKColor, _ b: SKColor, _ t: CGFloat) -> SKColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return SKColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t,
                       blue: b1 + (b2 - b1) * t, alpha: a1 + (a2 - a1) * t)
    }
}

private extension Feature {
    /// What kind of thing it is, for the pill over its name.
    var kind: String {
        switch self {
        case .strength, .speed, .regeneration, .resistance, .invisibility,
             .discoBall, .mythicalDiscoBall:
            return "Power-up"
        case .stinkBombs, .foamBombs, .confettiPoppers, .fireworks:
            return "Throwable"
        case .turrets, .spikes, .reinforcedWalls:
            return "Base defence"
        case .miniArcade, .fullArcade:
            return "Base"
        case .cosmicHelmet, .cosmicBlaster:
            return "Gear"
        }
    }
}
