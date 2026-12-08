//
//  QuickShopNode.swift
//  Loot Wars
//
//  The shop as a row of cards along the top left (Dec 2026, 3D only).
//
//  Heath: "Instead of having a shop, I want (along the top left of the screen)
//  square quick buy shop cards ... 3d, show the item, be in the colour of the
//  item rarity and have the token price on them. simple and engaging and
//  beautiful."
//
//  One card for everything the shop has for you right now - ShopSystem's own
//  catalogue, so the healing, the next helmet and blaster rung and the bomb -
//  each a little raised slab in its rarity's colour (ButtonArt, so the same 3D
//  shading as every other button), the item's 3D icon on it and its price on a
//  dark strip along the bottom. Tap to buy. What you cannot afford yet waits
//  dimmed; the moment you can, it hops. Every few seconds the cards you can
//  buy ripple, so the row never goes quiet.
//

import SpriteKit

final class QuickShopNode: SKNode {

    static let side: CGFloat = 56
    static let gap: CGFloat = 14
    /// Never more cards than this.
    static let most = 3

    /// The card a press went to, waiting for the purchase to come back.
    private(set) var awaiting: ItemType?

    private var cards: [Card] = []
    private var signature = ""
    private var rippleClock: TimeInterval = 4

    override init() {
        super.init()
        zPosition = 1050
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// The bottom of the row, below its origin (the top-left corner).
    var depth: CGFloat { QuickShopNode.side + ButtonArt.depth(for: QuickShopNode.side) }

    /// The offers, in the shop's own order, and which you can buy now.
    func update(with offers: [(item: GameConfig.Shop.Item, affordable: Bool)], dt: TimeInterval) {
        let key = offers.map { "\($0.item.type)-\($0.item.price)" }.joined(separator: "|")
        if key != signature {
            signature = key
            rebuild(offers)
        }
        for (card, offer) in zip(cards, offers) { card.setAffordable(offer.affordable) }

        rippleClock -= dt
        if rippleClock <= 0 {
            rippleClock = 6
            var delay = 0.0
            for card in cards where card.affordable {
                card.hop(after: delay, height: 4)
                delay += 0.08
            }
        }
    }

    private func rebuild(_ offers: [(item: GameConfig.Shop.Item, affordable: Bool)]) {
        for card in cards { card.removeFromParent() }
        cards = offers.enumerated().map { index, offer in
            let card = Card(offer.item, affordable: offer.affordable)
            card.position = CGPoint(x: QuickShopNode.side / 2 + CGFloat(index) * (QuickShopNode.side + QuickShopNode.gap),
                                    y: -QuickShopNode.side / 2)
            addChild(card)
            // Tipped a little, alternately, like cards dealt on a table - so the
            // row reads as offers, not as a second hotbar.
            card.zRotation = index % 2 == 0 ? -0.07 : 0.06
            card.appear(after: Double(index) * 0.05)
            return card
        }
    }

    /// The card under a point in this node's space, if any.
    func card(atLocalPoint point: CGPoint) -> ItemType? {
        let half = QuickShopNode.side / 2 + 3
        let reach = ButtonArt.depth(for: QuickShopNode.side)
        return cards.first { card in
            abs(point.x - card.position.x) <= half
                && point.y <= card.position.y + half && point.y >= card.position.y - half - reach
        }?.type
    }

    func press(_ type: ItemType) {
        awaiting = type
        cards.first { $0.type == type }?.press()
    }

    func refuse(_ type: ItemType) {
        cards.first { $0.type == type }?.refuse()
    }

    /// The purchase came back: the card that asked celebrates.
    func confirm() {
        guard let type = awaiting else { return }
        awaiting = nil
        cards.first { $0.type == type }?.celebrate()
    }

    // MARK: - A card

    private final class Card: SKNode {
        let type: ItemType
        private let top = SKNode()
        private let lip: SKSpriteNode
        private let sink: CGFloat
        private(set) var affordable = true

        init(_ item: GameConfig.Shop.Item, affordable: Bool) {
            type = item.type
            self.affordable = affordable
            let side = QuickShopNode.side
            let rarity = RenderPalette.colour(of: item.type.rarity)
            let tone = RenderPalette.MenuTone(face: rarity, edge: ButtonArt.shade(rarity, by: 0.8))
            let parts = ButtonArt.parts(size: CGSize(width: side, height: side), corner: 14, tone: tone)
            lip = parts.lip
            sink = parts.depth
            super.init()

            addChild(lip)
            addChild(top)
            top.addChild(parts.face)

            let texture = ItemArt.texture(for: item.type)
            let icon = SKSpriteNode(texture: texture)
            icon.size = ItemArt.size(of: texture, fittingInto: side * 0.66)
            icon.position = CGPoint(x: 0, y: side * 0.05)
            icon.zPosition = 1
            top.addChild(icon)

            // The price on a gold tag hanging off the bottom edge: token, then
            // number - a price tag, which nothing in the hotbar has.
            let tag = SKShapeNode(rect: CGRect(x: -side * 0.36, y: -side / 2 - 9, width: side * 0.72, height: 20),
                                  cornerRadius: 10)
            tag.fillColor = SKColor(red: 1, green: 0.82, blue: 0.33, alpha: 1)
            tag.strokeColor = SKColor(red: 0.78, green: 0.55, blue: 0.12, alpha: 1)
            tag.lineWidth = 2
            tag.zPosition = 2
            top.addChild(tag)

            // A green + in the corner: this is something to buy.
            let badge = SKShapeNode(circleOfRadius: 9)
            badge.fillColor = SKColor(red: 0.3, green: 0.82, blue: 0.42, alpha: 1)
            badge.strokeColor = SKColor(red: 0.16, green: 0.55, blue: 0.26, alpha: 1)
            badge.lineWidth = 2
            badge.position = CGPoint(x: side / 2 - 4, y: side / 2 - 4)
            badge.zPosition = 4
            top.addChild(badge)
            let plus = GameLabel(fontNamed: "AvenirNext-Heavy")
            plus.text = "+"
            plus.fontSize = 16
            plus.fontColor = .white
            plus.verticalAlignmentMode = .center
            plus.horizontalAlignmentMode = .center
            plus.position = CGPoint(x: 0, y: 1)
            badge.addChild(plus)

            let price = GameLabel(fontNamed: "AvenirNext-Bold")
            price.text = "\(item.price)"
            price.fontSize = 13
            price.fontColor = SKColor(red: 0.36, green: 0.24, blue: 0.05, alpha: 1)
            price.horizontalAlignmentMode = .left
            price.verticalAlignmentMode = .center
            price.zPosition = 3
            let coin = SKSpriteNode(texture: ItemArt.texture(for: .token(1)))
            coin.size = ItemArt.size(of: ItemArt.texture(for: .token(1)), fittingInto: 13)
            coin.zPosition = 3
            let width = coin.size.width + 3 + price.frame.width
            coin.position = CGPoint(x: -width / 2 + coin.size.width / 2, y: -side / 2 + 1)
            price.position = CGPoint(x: -width / 2 + coin.size.width + 3, y: -side / 2 + 0.5)
            top.addChild(coin)
            top.addChild(price)
        }

        required init?(coder aDecoder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func setAffordable(_ now: Bool) {
            guard now != affordable else { return }
            affordable = now
            removeAction(forKey: "dim")
            run(.fadeAlpha(to: now ? 1 : 0.5, duration: 0.2), withKey: "dim")
            if now { hop(after: 0, height: 7) }
        }

        func appear(after delay: TimeInterval) {
            setScale(0.6)
            alpha = 0
            run(.sequence([.wait(forDuration: delay),
                           .group([.fadeAlpha(to: affordable ? 1 : 0.5, duration: 0.14),
                                   Motion.eased(.scale(to: 1, duration: 0.22), Motion.backOut)])]))
        }

        /// A little jump: up, a squash on landing, settled.
        func hop(after delay: TimeInterval, height: CGFloat) {
            top.removeAction(forKey: "hop")
            top.run(.sequence([
                .wait(forDuration: delay),
                Motion.eased(.moveTo(y: height, duration: 0.12), Motion.cubicOut),
                Motion.eased(.moveTo(y: 0, duration: 0.12), Motion.cubicIn),
                .scaleX(to: 1.06, y: 0.92, duration: 0.06),
                .scale(to: 1, duration: 0.1)
            ]), withKey: "hop")
        }

        /// Pushed down onto its lip.
        func press() {
            top.removeAllActions()
            top.run(.moveTo(y: -sink, duration: 0.05))
        }

        func celebrate() {
            top.removeAllActions()
            top.position = CGPoint(x: 0, y: -sink)
            top.run(.sequence([
                Motion.eased(.moveTo(y: 6, duration: 0.14), Motion.cubicOut),
                Motion.eased(.moveTo(y: 0, duration: 0.14), Motion.cubicIn)
            ]))
            run(.sequence([.scale(to: 1.12, duration: 0.1),
                           Motion.eased(.scale(to: 1, duration: 0.2), Motion.backOut)]))
        }

        func refuse() {
            top.removeAllActions()
            top.run(.moveTo(y: 0, duration: 0.08))
            removeAction(forKey: "shake")
            run(.sequence([
                .rotate(toAngle: -0.08, duration: 0.05),
                .rotate(toAngle: 0.08, duration: 0.08),
                .rotate(toAngle: -0.04, duration: 0.06),
                .rotate(toAngle: 0, duration: 0.05)
            ]), withKey: "shake")
        }
    }
}
