//
//  LoadoutNode.swift
//  Loot Wars
//
//  What you are wearing and holding (Dec 2026). Heath: "an item card (small)
//  for the currently equipped blaster and helmet in game ... it should make
//  sense and appear to the user that this is their loadout without being
//  overwhelming on the screen" - top left, no card for the starter blaster,
//  and then, after a panel, a player card and floating gear: "i still like the
//  item card look, similar to the hotbar, it just looks a bit static / random
//  in the top left".
//
//  So: the hotbar's own cards (ItemSlotNode, smaller), one per piece of gear
//  you actually have - nothing at all until you have some - and they behave
//  like part of you rather than stickers on the glass:
//    - each card hovers on its own slow clock;
//    - a new piece is dealt in from above and springs into its place, and the
//      row shuffles over to make room;
//    - an upgrade flips the card over to the new one;
//    - either way the card gives a little shake when it settles (no pulse or
//      ring - Heath: "happy for the card itself to shake a little");
//    - the blaster card kicks when you get a kill (the helmet stays still
//      when you are hit - Heath: it "doesnt need to animate");
//    - gear you lose drops off and fades.
//  Not tappable.
//

import SpriteKit

final class LoadoutNode: SKNode {

    static let side: CGFloat = 46
    static let gap: CGFloat = 10
    /// The room the row takes when both cards are out, with a little under it
    /// for the hover.
    static var size: CGSize { CGSize(width: side * 2 + gap, height: side + 8) }

    private enum Kind { case helmet, blaster }

    /// One card: `holder` is placed and hovers, `flipper` turns over, and the
    /// slot inside owns its own scale (selected / flinch / receive).
    private final class Card {
        let holder = SKNode()
        let flipper = SKNode()
        let slot = ItemSlotNode(side: LoadoutNode.side)
        var type: ItemType?
    }
    private var cards: [Kind: Card] = [:]
    private var shownHelmet: HelmetTier?
    private var shownBlaster: BlasterTier?
    private var first = true

    override init() {
        super.init()
        zPosition = 900
    }

    required init?(coder aDecoder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    /// Where the card in place `index` rests, its top edge on the corner.
    private func spot(_ index: Int) -> CGPoint {
        CGPoint(x: LoadoutNode.side / 2 + CGFloat(index) * (LoadoutNode.side + LoadoutNode.gap),
                y: -LoadoutNode.side / 2)
    }

    private func makeCard(_ type: ItemType, at index: Int, dealt: Bool) -> Card {
        let card = Card()
        card.type = type
        card.holder.position = spot(index)
        addChild(card.holder)

        card.flipper.addChild(card.slot)
        card.holder.addChild(card.flipper)
        card.slot.show(ItemStack(type: type, count: 1))
        ItemSlotNode.float(card.flipper, phase: Double.random(in: 0...1.4))

        if dealt {
            // Dropped in from above with a little spin, springing into place.
            card.flipper.position = CGPoint(x: 0, y: 34)
            card.flipper.zRotation = 0.35
            card.flipper.alpha = 0
            card.flipper.setScale(0.6)
            let land = Motion.eased(.move(to: .zero, duration: 0.34)) { Motion.backOut($0, overshoot: 1.6) }
            card.flipper.run(.group([
                land,
                .fadeIn(withDuration: 0.12),
                Motion.pop(to: 1, duration: 0.34),
                Motion.eased(.rotate(toAngle: 0, duration: 0.34)) { Motion.backOut($0, overshoot: 1.6) }
            ]))
            shake(card, delay: 0.34)
        }
        return card
    }

    /// A little shake to say the gear changed: a few quick tilts either way,
    /// dying out. On the holder, so it never fights the card's hover.
    private func shake(_ card: Card, delay: TimeInterval) {
        let tilt = { (angle: CGFloat) in SKAction.rotate(toAngle: angle, duration: 0.05) }
        card.holder.removeAction(forKey: "shake")
        card.holder.run(.sequence([
            .wait(forDuration: delay),
            tilt(0.14), tilt(-0.12), tilt(0.08), tilt(-0.05), tilt(0.02), tilt(0)
        ]), withKey: "shake")
    }

    /// Turns a card over to show `type` on its other side.
    private func flip(_ card: Card, to type: ItemType) {
        card.type = type
        card.flipper.removeAction(forKey: "flip")
        card.flipper.run(.sequence([
            Motion.eased(.scaleX(to: 0, duration: 0.11), Motion.cubicOut),
            .run { card.slot.show(ItemStack(type: type, count: 1)) },
            Motion.eased(.scaleX(to: 1, duration: 0.3)) { Motion.backOut($0, overshoot: 2.2) }
        ]), withKey: "flip")
        shake(card, delay: 0.4)
    }

    /// A card for gear that is gone: it drops off and fades.
    private func drop(_ card: Card) {
        card.flipper.removeAllActions()
        card.holder.run(.sequence([
            .group([Motion.eased(.moveBy(x: 0, y: -18, duration: 0.25), Motion.cubicOut),
                    .rotate(byAngle: -0.25, duration: 0.25),
                    .fadeOut(withDuration: 0.25)]),
            .removeFromParent()
        ]))
    }

    /// You got a kill: the blaster card kicks.
    func scored() { cards[.blaster]?.slot.receive() }

    func update(with world: World) {
        guard let player = world.localPlayer else { return }
        let helmet: HelmetTier? = player.helmet == .none ? nil : player.helmet
        let blaster: BlasterTier? = player.blaster == .starting ? nil : player.blaster
        guard first || helmet != shownHelmet || blaster != shownBlaster else { return }
        // The cards already in place on the first look are just there, not dealt.
        let dealt = !first
        first = false
        shownHelmet = helmet
        shownBlaster = blaster

        let wanted: [(Kind, ItemType?)] = [(.helmet, helmet.map { .helmet($0) }),
                                           (.blaster, blaster.map { .blaster($0) })]
        var index = 0
        for (kind, type) in wanted {
            guard let type else {
                if let card = cards.removeValue(forKey: kind) { drop(card) }
                continue
            }
            if let card = cards[kind] {
                // Shuffled over if its place changed, flipped if the gear did.
                let target = spot(index)
                if card.holder.position != target {
                    card.holder.removeAction(forKey: "slide")
                    card.holder.run(Motion.eased(.move(to: target, duration: 0.3)) {
                        Motion.backOut($0, overshoot: 1.4)
                    }, withKey: "slide")
                }
                if card.type != type { flip(card, to: type) }
            } else {
                cards[kind] = makeCard(type, at: index, dealt: dealt)
            }
            index += 1
        }
    }
}
