//
//  SkinsSheetContent.swift
//  Loot Wars
//
//  The skins picker behind the menu's Skins button (Dec 2026): every skin in
//  a row you can scroll, the way the roadmap shows its unlocks.
//
//  Every card is the same plain grey - skins have no rarity (Heath: "they can
//  just be all regular grey"). Tap one you have and you are wearing it; the ones still to come are greyed with the
//  level they unlock at. The row opens on whatever you are wearing.
//

import SpriteKit
import UIKit

final class SkinsSheetContent: MenuSheetContent {

    let node = SKNode()

    private static let cardSize = CGSize(width: 112, height: 172)
    private static let gap: CGFloat = 12
    private static let headerHeight: CGFloat = 34

    private var width: CGFloat = 0
    private let crop = SKCropNode()
    private let strip = SKNode()

    /// Each card's centre along the row, for working out which one was tapped.
    private var cardCentres: [(x: CGFloat, skin: Skin)] = []
    private var cardRowY: CGFloat = 0

    /// Where the row was when a card was picked, so the redraw keeps it there.
    private var keepScroll: CGFloat?

    private var dragStart: CGPoint?
    private var dragDistance: CGFloat = 0
    private var stripStart: CGFloat = 0
    private var stripMin: CGFloat = 0
    private var stripMax: CGFloat = 0
    private var velocity: CGFloat = 0
    private var lastDragX: CGFloat = 0
    private var lastDragTime: TimeInterval = 0

    func preferredCardWidth(for screen: CGSize) -> CGFloat? {
        min(screen.width * 0.9, 720)
    }

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        self.width = width
        node.removeAllChildren()
        crop.removeAllChildren()
        strip.removeAllChildren()
        strip.removeAllActions()

        let level = Progress.level
        let wearing = Skin.equipped
        let skins = Skin.allCases
        let owned = skins.filter { $0.isUnlocked(atLevel: level) }.count

        // MARK: Header

        let count = SKLabelNode()
        count.attributedText = MenuButtonNode.text("\(owned) / \(skins.count) UNLOCKED", size: 14,
                                                   weight: .heavy, colour: RenderPalette.menuInk)
        count.horizontalAlignmentMode = .left
        count.verticalAlignmentMode = .center
        count.position = CGPoint(x: -width / 2 + 4, y: -12)
        node.addChild(count)

        let hint = SKLabelNode()
        hint.attributedText = MenuButtonNode.text(owned < skins.count ? "MORE AS YOU LEVEL UP" : "ALL UNLOCKED",
                                                  size: 11, weight: .bold,
                                                  colour: SKColor(white: 0, alpha: 0.45))
        hint.horizontalAlignmentMode = .right
        hint.verticalAlignmentMode = .center
        hint.position = CGPoint(x: width / 2 - 4, y: -12)
        node.addChild(hint)

        // MARK: The cards

        let card = SkinsSheetContent.cardSize
        let gap = SkinsSheetContent.gap
        let top = -SkinsSheetContent.headerHeight - 4
        let stripHeight = card.height + 10

        let window = SKSpriteNode(color: .white, size: CGSize(width: width, height: stripHeight))
        window.position = CGPoint(x: 0, y: top - stripHeight / 2)
        crop.maskNode = window
        crop.addChild(strip)

        // Drawn once into a single texture that the row slides - see
        // RoadmapSheetContent, which found that out first.
        let flat = SKEffectNode()
        flat.shouldRasterize = true
        strip.addChild(flat)
        node.addChild(crop)

        cardCentres = []
        cardRowY = top - stripHeight / 2

        for (index, skin) in skins.enumerated() {
            let built = makeCard(skin, unlocked: skin.isUnlocked(atLevel: level),
                                 wearing: skin == wearing)
            built.position = CGPoint(x: -width / 2 + card.width / 2 + CGFloat(index) * (card.width + gap),
                                     y: cardRowY)
            flat.addChild(built)
            cardCentres.append((built.position.x, skin))
        }

        // Scroll limits, and open on what you are wearing.
        let total = CGFloat(skins.count) * (card.width + gap) - gap
        stripMax = 0
        stripMin = min(0, width - total)
        let focus = skins.firstIndex(of: wearing) ?? 0
        let wanted = -(CGFloat(focus) * (card.width + gap)) + (width - card.width) / 2
        strip.position.x = clamp(keepScroll ?? wanted)
        keepScroll = nil

        return SkinsSheetContent.headerHeight + stripHeight + 16
    }

    private func makeCard(_ skin: Skin, unlocked: Bool, wearing: Bool) -> SKNode {
        let size = SkinsSheetContent.cardSize
        let grey = SKColor(white: 0.78, alpha: 1)
        let root = SKNode()

        let plate = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                width: size.width, height: size.height),
            cornerWidth: 16, cornerHeight: 16, transform: nil))
        plate.fillColor = unlocked ? .white : SKColor(white: 0.94, alpha: 1)
        if wearing {
            plate.strokeColor = RenderPalette.menuPlay.face
            plate.lineWidth = 4.5
        } else {
            plate.strokeColor = unlocked ? grey : SKColor(white: 0.86, alpha: 1)
            plate.lineWidth = 3
        }
        root.addChild(plate)

        // A soft grey pool behind the figure, fainter until it is yours.
        let glow = SKSpriteNode(texture: GlowArt.pool)
        glow.size = CGSize(width: 104, height: 104)
        glow.position = CGPoint(x: 0, y: 22)
        glow.colorBlendFactor = 1
        glow.color = SKColor(white: 0.6, alpha: 1)
        glow.alpha = unlocked ? 0.4 : 0.25
        glow.zPosition = 0.5
        root.addChild(glow)

        let figure = PlayerArt.preview(of: skin, height: 84)
        figure.position = CGPoint(x: 0, y: 18)
        figure.zPosition = 1
        if !unlocked {
            // Seen but not yours yet: the shape, greyed.
            for case let sprite as SKSpriteNode in figure.children {
                sprite.color = SKColor(white: 0.55, alpha: 1)
                sprite.colorBlendFactor = 0.8
            }
            figure.alpha = 0.5
        }
        root.addChild(figure)

        let name = SKLabelNode()
        name.attributedText = MenuButtonNode.text(skin.title.uppercased(), size: 13, weight: .heavy,
                                                  colour: unlocked ? RenderPalette.menuInk
                                                                   : SKColor(white: 0, alpha: 0.5))
        name.verticalAlignmentMode = .center
        name.position = CGPoint(x: 0, y: -48)
        name.zPosition = 2
        root.addChild(name)

        // Under the name: WEARING on the one you have on, or the level a
        // locked one comes at. Nothing on the rest.
        let pillY: CGFloat = -69
        if wearing {
            let label = SKLabelNode()
            label.attributedText = MenuButtonNode.text("WEARING", size: 9.5, weight: .heavy,
                                                       colour: .white)
            label.verticalAlignmentMode = .center
            label.zPosition = 3
            let pillWidth = label.frame.width + 18
            let pill = SKShapeNode(path: CGPath(
                roundedRect: CGRect(x: -pillWidth / 2, y: -9, width: pillWidth, height: 18),
                cornerWidth: 9, cornerHeight: 9, transform: nil))
            pill.fillColor = RenderPalette.menuPlay.face
            pill.strokeColor = .clear
            pill.position = CGPoint(x: 0, y: pillY)
            pill.zPosition = 2
            pill.addChild(label)
            root.addChild(pill)
        } else if !unlocked {
            let label = SKLabelNode()
            label.attributedText = MenuButtonNode.text("LEVEL \(skin.level)", size: 11, weight: .heavy,
                                                       colour: SKColor(white: 0, alpha: 0.45))
            label.verticalAlignmentMode = .center
            label.position = CGPoint(x: 0, y: pillY)
            label.zPosition = 2
            root.addChild(label)
        }

        return root
    }

    // MARK: - Picking and scrolling

    func tap(at point: CGPoint) {}

    func dragBegan(at point: CGPoint) {
        strip.removeAction(forKey: "settle")
        dragStart = point
        stripStart = strip.position.x
        dragDistance = 0
        velocity = 0
        lastDragX = point.x
        lastDragTime = CACurrentMediaTime()
    }

    func dragMoved(to point: CGPoint) {
        guard let start = dragStart else { return }
        dragDistance = max(dragDistance, abs(point.x - start.x) + abs(point.y - start.y))

        let now = CACurrentMediaTime()
        let elapsed = now - lastDragTime
        if elapsed > 0.001 {
            let instant = (point.x - lastDragX) / CGFloat(elapsed)
            velocity = velocity * 0.15 + instant * 0.85
        }
        lastDragX = point.x
        lastDragTime = now
        let target = stripStart + (point.x - start.x)

        let clamped = clamp(target)
        strip.position.x = clamped + (target - clamped) * 0.3
    }

    func dragEnded(at point: CGPoint) {
        // Barely moved: a tap on a card. Decided on release so a swipe that
        // starts on a card scrolls rather than picking it.
        if dragStart != nil, dragDistance < 8, let skin = skin(at: point) {
            dragStart = nil
            pick(skin)
            return
        }
        dragStart = nil

        if CACurrentMediaTime() - lastDragTime > 0.08 { velocity = 0 }

        let carry: CGFloat = 0.35
        let speed = max(-4000, min(4000, velocity))
        let target = clamp(strip.position.x + speed * carry)
        let distance = abs(target - strip.position.x)
        let duration = TimeInterval(distance < 1 || abs(speed) < 50 ? 0.22 : carry * 2)

        let glide = SKAction.moveTo(x: target, duration: duration)
        glide.timingMode = .easeOut
        strip.run(glide, withKey: "settle")
    }

    /// Wears a skin you have; a locked one just gives a little shake.
    private func pick(_ skin: Skin) {
        guard skin.isUnlocked else {
            SoundPlayer.shared.play(.exit)
            let x = strip.position.x
            strip.run(.sequence([.moveTo(x: x + 5, duration: 0.04), .moveTo(x: x - 5, duration: 0.06),
                                 .moveTo(x: x + 3, duration: 0.05), .moveTo(x: x, duration: 0.04)]),
                      withKey: "settle")
            return
        }
        guard skin != Skin.equipped else { return }
        SoundPlayer.shared.play(.select)
        Prefs.skin = skin
        keepScroll = strip.position.x
        _ = layOut(width: width, maxHeight: .greatestFiniteMagnitude)
    }

    /// The card under a point in the content's space, if any.
    private func skin(at point: CGPoint) -> Skin? {
        let size = SkinsSheetContent.cardSize
        guard abs(point.y - cardRowY) <= size.height / 2,
              abs(point.x) <= width / 2 else { return nil }
        let x = point.x - strip.position.x
        return cardCentres.first { abs($0.x - x) <= size.width / 2 }?.skin
    }

    private func clamp(_ x: CGFloat) -> CGFloat {
        min(stripMax, max(stripMin, x))
    }
}
