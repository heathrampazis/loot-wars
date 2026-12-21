//
//  ItemSlotNode.swift
//  Loot Wars
//
//  One square holding one stack: the panel, the item, and the count badge.
//
//  Extracted when the chest panel arrived and turned out to need exactly what the
//  hotbar already drew. Two copies of this would have looked identical on the day
//  they were written and drifted apart by the second time either was touched -
//  and a chest whose slots do not look like your own slots is a chest nobody
//  believes they can move things into.
//
//  Every measurement is a fraction of the slot's side, so a big slot in a chest
//  panel and a small one in the hotbar are the same drawing at two sizes. At the
//  hotbar's 66pt these reproduce the numbers originally taken off the reference
//  art - a 10pt inset, an 11.5pt badge radius, a 3pt outline.
//

import SpriteKit

final class ItemSlotNode: SKNode {

    /// How much bigger a picked-out slot sits than its neighbours, and how far a
    /// held one is squeezed. Both are scales on the whole slot rather than badges
    /// added to it, so they compose: a selected slot being held squeezes from its
    /// larger size and springs back to it.
    private static let selectedScale: CGFloat = 1.14
    private static let heldScale: CGFloat = 0.8

    private let side: CGFloat
    private var selected = false

    private let panel: SKShapeNode

    /// A red wash over the whole slot, for a tap that was refused.
    ///
    /// Its own node rather than a colour on the panel, which is the lesson the
    /// shop's card learned: the panel is redrawn whenever the slot's contents
    /// change, and a fill being animated on it would be overwritten mid-fade.
    private let flash: SKShapeNode

    /// A pool of the item's rarity colour, BEHIND the item.
    ///
    /// Behind, and not a coloured plate, which was the first attempt: filling the
    /// slot with the colour turned a row of four into a row of flat swatches, and
    /// the item - the thing you are actually reading - had to compete with its own
    /// label. A glow sits under the artwork the way it sits under a dropped item on
    /// the map, so the two read as the same language, and the slot stays a slot.
    private let glow = SKSpriteNode(texture: GlowArt.pool)

    private let icon = SKSpriteNode()
    /// Holds the picture and gently floats it, as the shop's cards do (Dec
    /// 2026) - see hover. The picture's own position stays the slot's to set.
    private let floater = SKNode()

    /// An item is flying in from the map and has not landed yet, so the slot
    /// keeps its picture back until it does (Nov 2026) - otherwise the item
    /// sat in the slot already while its copy was still in the air.
    private var awaitingArrival = false

    /// Sparkles, shown only on a power-up. Built once and hidden, rather than made
    /// and thrown away as the slot's contents change: a hotbar slot is rewritten
    /// every time anything at all happens to your inventory, and a node built that
    /// often would restart its own twinkle constantly and never finish one.
    private let enchant: EnchantNode

    /// Shown when tapping this slot will spend what is in it rather than pick it
    /// out - see GameScene.tapHotbar. A ring rather than a colour on the slot
    /// itself, because every other thing a slot can say about its contents is
    /// already said in colour: the rarity pool, the sell tab, the dimming.
    private let urgentRing: SKShapeNode

    // The slot's own background in the item's rarity colour, with a matching border.
    private let rarityPlate: SKShapeNode
    /// In 3D the slot is a little item card like the shop's and the roadmap's
    /// (Dec 2026: "the background of items in the hotbar to look like the shop
    /// items and roadmap"): the plate in the rarity's colour with a darker rim,
    /// faint stripes across its top, and a soft shadow under the picture.
    private let cardStripes = SKCropNode()
    private let cardShade = SKShapeNode()

    private let badge = SKNode()
    private let count = GameLabel(fontNamed: "AvenirNext-Bold")

    /// The SELL button, shown only while the shop is open.
    ///
    /// A green tab in the top-right corner - opposite the count badge - carrying a
    /// plus, a number and a token.
    ///
    /// Third attempt at this, and the two failures are worth keeping. A plain price
    /// in the corner said what a thing was worth without ever saying it could be
    /// sold, so it read as a caption. A green bar across the FOOT of the slot said
    /// it loudly and covered the bottom third of the item doing it - and an item
    /// you cannot see is a poor thing to be deciding about. The corner is the only
    /// place on a 66-point square that is both obvious and empty, and the badge
    /// already proves it works: nobody has ever failed to notice a stack count.
    private let sellButton = SKNode()
    private let price = GameLabel(fontNamed: "AvenirNext-Bold")

    /// Local origin is the centre of the slot.
    /// - Parameter glass: frosted map behind the slot - see GlassNode. Off by
    ///   default; the hotbar is plain see-through.
    init(side: CGFloat, glass: Bool = false) {
        self.side = side
        enchant = EnchantArt.overlay(box: side * 0.85)

        // Built before super.init, because it is a constant stored property and
        // Swift wants every one of those settled before the superclass runs. It is
        // only decorated and parented afterwards, where self exists.
        panel = SKShapeNode(rect: CGRect(x: -side / 2, y: -side / 2,
                                         width: side, height: side),
                            cornerRadius: side * 0.182)

        rarityPlate = SKShapeNode(rect: CGRect(x: -side / 2, y: -side / 2,
                                               width: side, height: side),
                                  cornerRadius: side * 0.182)

        urgentRing = SKShapeNode(rect: CGRect(x: -side / 2 - 2, y: -side / 2 - 2,
                                              width: side + 4, height: side + 4),
                                 cornerRadius: side * 0.2)

        flash = SKShapeNode(rect: CGRect(x: -side / 2, y: -side / 2,
                                         width: side, height: side),
                            cornerRadius: side * 0.182)
        super.init()

        panel.fillColor = RenderPalette.hotbarSlot
        panel.strokeColor = RenderPalette.glassRim
        panel.lineWidth = RenderPalette.glassRimWidth
        if glass, let path = panel.path { panel.addChild(GlassNode(path: path)) }
        addChild(panel)

        // Over everything, including the count badge and the urgent ring: a refusal
        // is about the slot as a whole and should not be drawn underneath half of
        // what is in it.
        // Colourless until something happens to it: refuse and confirm each set
        // their own, so the plate is not secretly red between answers.
        flash.alpha = 0
        flash.zPosition = 5
        addChild(flash)

        rarityPlate.lineWidth = 3
        rarityPlate.zPosition = 0.2
        rarityPlate.isHidden = true
        addChild(rarityPlate)

        let window = SKShapeNode(rect: CGRect(x: -side / 2 + 1.5, y: -side / 2 + 1.5,
                                              width: side - 3, height: side - 3),
                                 cornerRadius: side * 0.182 - 1.5)
        window.fillColor = .white
        cardStripes.maskNode = window
        let stripes = SKSpriteNode(texture: RoadmapSheetContent.stripes)
        stripes.size = CGSize(width: side + 24, height: side * 0.8)
        stripes.anchorPoint = CGPoint(x: 0.5, y: 1)
        stripes.position = CGPoint(x: 0, y: side / 2)
        stripes.alpha = 0.4
        cardStripes.addChild(stripes)
        cardStripes.zPosition = 0.3
        cardStripes.isHidden = true
        addChild(cardStripes)

        cardShade.path = CGPath(ellipseIn: CGRect(x: -side * 0.3, y: -side * 0.065, width: side * 0.6, height: side * 0.13),
                                transform: nil)
        cardShade.fillColor = SKColor(white: 0, alpha: 0.18)
        cardShade.strokeColor = .clear
        cardShade.position = CGPoint(x: 0, y: -side * 0.31)
        cardShade.zPosition = 0.6
        cardShade.isHidden = true
        addChild(cardShade)

        glow.size = CGSize(width: side * 1.05, height: side * 1.05)
        glow.colorBlendFactor = 1
        glow.zPosition = 0.5
        glow.isHidden = true
        addChild(glow)

        urgentRing.fillColor = .clear
        urgentRing.strokeColor = RenderPalette.placementValid
        urgentRing.lineWidth = 3
        urgentRing.zPosition = 4
        urgentRing.isHidden = true
        addChild(urgentRing)

        icon.zPosition = 1
        icon.isHidden = true
        floater.zPosition = 0
        floater.addChild(icon)
        addChild(floater)
        ItemSlotNode.hover(floater)

        enchant.zPosition = 1.5
        enchant.isHidden = true
        addChild(enchant)

        let radius = side * 0.174
        let inset = side * 0.076

        badge.position = CGPoint(x: -side / 2 + inset, y: side / 2 - inset)
        badge.zPosition = 2
        badge.isHidden = true
        addChild(badge)

        let circle = SKShapeNode(circleOfRadius: radius)
        circle.fillColor = RenderPalette.countBadge
        circle.strokeColor = .black
        circle.lineWidth = side * 0.045
        badge.addChild(circle)

        count.fontSize = radius * 1.22
        count.fontColor = .white
        count.horizontalAlignmentMode = .center
        count.verticalAlignmentMode = .center
        count.zPosition = 1
        badge.addChild(count)

        // Overhangs its corner slightly, which is what stops it reading as part of
        // the artwork underneath.
        let tabHeight = side * 0.28
        let tabWidth = side * 0.66

        sellButton.position = CGPoint(
            x: side / 2 - tabWidth / 2 + side * 0.04,
            y: side / 2 - tabHeight / 2 + side * 0.04
        )

        sellButton.zPosition = 3
        sellButton.isHidden = true
        addChild(sellButton)

        let pill = SKShapeNode(
            path: CGPath(
                roundedRect: CGRect(
                    x: -tabWidth / 2,
                    y: -tabHeight / 2,
                    width: tabWidth,
                    height: tabHeight
                ),
                cornerWidth: tabHeight / 2,
                cornerHeight: tabHeight / 2,
                transform: nil
            )
        )

        // No outline. A stroke round something this small is most of its width, and
        // four of them in a row read as a fence rather than as four buttons - the
        // green is doing the work and does not need help.
        pill.fillColor = RenderPalette.sellButton
        pill.strokeColor = .clear
        sellButton.addChild(pill)

        price.fontSize = tabHeight * 0.66
        price.fontColor = .white
        price.horizontalAlignmentMode = .center
        price.verticalAlignmentMode = .center
        price.position = CGPoint(x: -tabWidth * 0.16, y: 0)
        price.zPosition = 1
        sellButton.addChild(price)

        let token = SKSpriteNode(texture: ItemArt.texture(for: .token(1)))
        token.size = ItemArt.size(
            of: ItemArt.texture(for: .token(1)),
            fittingInto: tabHeight * 0.8
        )
        token.position = CGPoint(x: tabWidth * 0.26, y: 0)
        token.zPosition = 1
        sellButton.addChild(token)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// Where the slot rests: bigger while it is the one picked out.
    private var restingScale: CGFloat {
        selected ? ItemSlotNode.selectedScale : 1
    }

    /// Squeezes over the length of a hold, so the press has somewhere to go while
    /// the finger is down.
    ///
    /// Not decoration. Four tenths of a second with no response at all reads as a
    /// tap that failed to register, and the player lifts off just before the thing
    /// they were waiting for would have happened.
    func beginHold(duration: TimeInterval) {
        removeAction(forKey: "scale")
        run(.scale(to: restingScale * ItemSlotNode.heldScale, duration: duration),
            withKey: "hold")
    }

    func endHold() {
        removeAction(forKey: "hold")
        settle()
    }

    /// The picked-out slot simply sits larger than the others.
    ///
    /// It used to wear a ring. Growing it says the same thing without adding a
    /// second colour to a bar that is already carrying item art and count badges -
    /// and it reads at a glance on a screen held at arm's length, which an outline
    /// four points wide does not.
    func setSelected(_ selected: Bool) {
        guard selected != self.selected else { return }
        self.selected = selected
        removeAction(forKey: "hold")
        settle()
    }

    /// The top two rungs breathe. Nothing else does.
    ///
    /// A hotbar where every slot pulses is a hotbar nobody can read, and this game
    /// has already been through one round of too much animation. But a Mythical
    /// turning up is the best thing that happens to anybody in a match, and a
    /// still gold glow says exactly as much as a still grey one. So the movement is
    /// reserved for the two rarities that have earned it, and it is slow - nearly
    /// three seconds a cycle - so it reads as something alight rather than as a
    /// notification asking to be dismissed.
    ///
    /// Mythical rather than Legendary, and it is the same two rungs it always was.
    /// The ladder lost its two middle rungs and the gear names slid up to meet the
    /// colours, so the top pair is now called Mythical and Cosmic. Left at
    /// Legendary this would have been three rungs plus the stink bomb - which is
    /// the "every slot pulses" failure it exists to prevent.
    private func breathe(for rarity: Rarity) {
        glow.removeAction(forKey: "rare")
        guard rarity >= .mythical else { return }

        glow.run(.repeatForever(.sequence([
            .group([.fadeAlpha(to: 1.0, duration: 1.4), .scale(to: 1.12, duration: 1.4)]),
            .group([.fadeAlpha(to: 0.8, duration: 1.4), .scale(to: 1.0, duration: 1.4)])
        ])), withKey: "rare")
    }

    /// Rings the slot green while what is in it is worth tapping.
    ///
    /// It breathes, which is the same signal the menu's button and the build ghost
    /// use: on a screen where everything else is still, the thing that moves is the
    /// thing to press.
    ///
    /// An INVITATION now rather than a warning. It used to say "a tap here is no
    /// longer free", which was the important half while most taps merely selected;
    /// every tap spends something now, so what is worth saying is which one is
    /// worth spending - see HotbarNode.update.
    func setUrgent(_ urgent: Bool) {
        guard urgent != !urgentRing.isHidden else { return }

        urgentRing.removeAllActions()
        urgentRing.isHidden = !urgent

        guard urgent else { return }

        urgentRing.alpha = 0.35
        urgentRing.run(.repeatForever(.sequence([
            .fadeAlpha(to: 0.95, duration: 0.45),
            .fadeAlpha(to: 0.35, duration: 0.55)
        ])))
    }

    /// A quick squeeze that ends back at this slot's own resting size.
    ///
    /// Not a plain scale action from outside: a selected slot rests at 1.14 and a
    /// held one is on its way to 0.8, and anything that ends at a flat 1 would
    /// quietly resize whichever slot you had picked out. It also takes the same
    /// key, so a squeeze and a settle cannot both be running.
    /// Something just landed in it (Nov 2026): a swell and a springy settle,
    /// from wherever it rests - see flinch for why it is not a plain scale.
    func receive() {
        awaitingArrival = false
        removeAction(forKey: "arrival")
        icon.alpha = 1
        removeAction(forKey: "scale")
        zRotation = 0
        run(.sequence([
            Motion.eased(.scale(to: restingScale * 1.22, duration: 0.08), Motion.cubicOut),
            Motion.pop(to: restingScale, duration: 0.32, overshoot: 2.6)
        ]), withKey: "scale")
    }

    /// Holds the picture back until receive - with a safety net, so it can
    /// never stay hidden if the flight is cut short.
    func awaitArrival() {
        awaitingArrival = true
        icon.alpha = 0
        run(.sequence([.wait(forDuration: 0.8),
                       .run { [weak self] in
                           guard let self, self.awaitingArrival else { return }
                           self.awaitingArrival = false
                           self.icon.alpha = 1
                       }]), withKey: "arrival")
    }

    /// Stops waiting without the swell: what was coming never arrived.
    func cancelArrival() {
        guard awaitingArrival else { return }
        awaitingArrival = false
        removeAction(forKey: "arrival")
        icon.alpha = 1
    }

    func flinch() {
        removeAction(forKey: "scale")
        zRotation = 0
        run(.sequence([
            .scale(to: restingScale * 0.86, duration: 0.07),
            .scale(to: restingScale, duration: 0.14)
        ]), withKey: "scale")
    }

    /// The tap was refused: wobble, and wash the slot red.
    ///
    /// The same pair the shop answers a card with, and deliberately the same pair
    /// rather than a second language - somebody who has learned that a red shake
    /// means "no" in one place has learned it everywhere.
    ///
    /// A wobble rather than a slide, for the reason the shop's version records: the
    /// bar owns slot POSITION, so a moveBy interrupted by a relayout could leave a
    /// slot parked where it used to be. Rotation and scale are nobody else's.
    ///
    /// It takes the "scale" key, which is what settle, flinch and a hold all use,
    /// so a refusal and a settle can never run together. The zRotation reset in
    /// each of those is what straightens a wobble that one of them cut short.
    func refuse() {
        wobble(washedIn: RenderPalette.placementBlocked, strength: 0.55)
    }

    /// The tap went through: the same wobble, washed green.
    ///
    /// ONE MOVEMENT FOR BOTH ANSWERS and the colour is what tells them apart, which
    /// is the rule the shop's cards already follow and is worth restating here
    /// because it looks like laziness and is not. What the wobble says is "your tap
    /// landed on THIS slot", which is equally true of a yes and a no; the eye reads
    /// a wash of green or red far faster than it reads any difference between two
    /// wobbles, and two motions would mean learning two motions.
    ///
    /// Stronger than the refusal. Taking something out of a chest is the thing you
    /// opened it to do, and the good answer should not be the quieter one - the
    /// same correction the shop's confirm records.
    func confirm() {
        wobble(washedIn: RenderPalette.placementValid, strength: 0.7)
    }

    /// The shake both answers share.
    ///
    /// A wobble rather than a slide, for the reason the shop's version records: the
    /// bar and the chest panel own slot POSITION, so a moveBy interrupted by a
    /// relayout could leave a slot parked where it used to be. Rotation and scale
    /// are nobody else's.
    ///
    /// It takes the "scale" key, which is what settle, flinch and a hold all use,
    /// so an answer and a settle can never run together. The zRotation reset in
    /// each of those is what straightens a wobble that one of them cut short.
    private func wobble(washedIn colour: SKColor, strength: CGFloat) {
        removeAction(forKey: "scale")
        removeAction(forKey: "hold")
        zRotation = 0

        run(.sequence([
            .group([.rotate(toAngle: -0.085, duration: 0.05),
                    .scale(to: restingScale * 0.94, duration: 0.05)]),
            .rotate(toAngle: 0.085, duration: 0.09),
            .rotate(toAngle: -0.05, duration: 0.07),
            .group([.rotate(toAngle: 0, duration: 0.06),
                    .scale(to: restingScale, duration: 0.06)])
        ]), withKey: "scale")

        flash.removeAllActions()
        flash.fillColor = colour
        flash.strokeColor = colour
        flash.alpha = strength
        flash.run(.fadeAlpha(to: 0, duration: 0.42))
    }

    /// What is drawn in this slot right now, so a panel can fly a copy of it
    /// somewhere. Nil for an empty slot.
    var artwork: (texture: SKTexture, size: CGSize)? {
        guard !icon.isHidden, let texture = icon.texture else { return nil }
        return (texture, icon.size)
    }

    private func settle() {
        removeAction(forKey: "scale")
        zRotation = 0
        run(.scale(to: restingScale, duration: 0.12), withKey: "scale")
    }

    /// Shows or hides the sell button, and what it would pay.
    func setPrice(_ tokens: Int?) {
        guard let tokens, tokens > 0 else {
            sellButton.isHidden = true
            return
        }

        sellButton.isHidden = false
        price.text = "+\(tokens)"
    }

    /// Draws what is in the slot, or empties it.
    ///
    /// No dimming, here or anywhere else. A slot you cannot use right now looks
    /// exactly like one you can, and says so when it is tapped - see
    /// Actor.canUse for what a tap is allowed to do, and refuse() above for what a
    /// tap it will not allow gets.
    /// A gentle idle float for an item's picture in a 3D match (Dec 2026:
    /// "items in hotbar should animate a bit ... dont overdo it"): a slow bob
    /// of a point and a half and a slight rock, each picture on its own beat.
    /// A picture drifting on a card (Dec 2026: "Make hotbar items move around
    /// a bit like they do in shop. Make this apply to the roadmap as well.
    /// (dont make all in sync, and make it subtle)"): a slow rise of a couple
    /// of points and the faintest sway, each card on its own clock - its own
    /// start and slightly different speeds - so no two move together.
    static func hover(_ node: SKNode) {
        guard node.action(forKey: "hover") == nil else { return }
        let rise = SKAction.moveBy(x: 0, y: 2.2, duration: Double.random(in: 1.25...1.7))
        rise.timingMode = .easeInEaseOut
        let lean = Double.random(in: 1.9...2.6)
        let swayLeft = SKAction.rotate(toAngle: 0.035, duration: lean)
        swayLeft.timingMode = .easeInEaseOut
        let swayRight = SKAction.rotate(toAngle: -0.035, duration: lean)
        swayRight.timingMode = .easeInEaseOut
        node.run(.sequence([.wait(forDuration: Double.random(in: 0...1.6)), .group([
            .repeatForever(.sequence([rise, rise.reversed()])),
            .repeatForever(.sequence([swayLeft, swayRight]))
        ])]), withKey: "hover")
    }

    static func float(_ node: SKNode, phase: Double) {
        guard node.action(forKey: "float") == nil else { return }
        let up = SKAction.moveBy(x: 0, y: 1.6, duration: 1.15)
        up.timingMode = .easeInEaseOut
        let rockLeft = SKAction.rotate(toAngle: 0.045, duration: 1.7)
        rockLeft.timingMode = .easeInEaseOut
        let rockRight = SKAction.rotate(toAngle: -0.045, duration: 1.7)
        rockRight.timingMode = .easeInEaseOut
        let bob = SKAction.repeatForever(.sequence([up, up.reversed()]))
        let rock = SKAction.repeatForever(.sequence([rockLeft, rockRight]))
        node.run(.sequence([.wait(forDuration: phase), .group([bob, rock])]), withKey: "float")
    }

    /// Turns a disco ball's picture round like a real one (Dec 2026: "disco
    /// balls should rotate around like a real disco ball in the item card"),
    /// or stops a picture that is no longer one. True while it is turning -
    /// the caller then leaves the picture's texture alone. 3D only.
    @discardableResult
    static func spinDisco(_ sprite: SKSpriteNode, showing type: ItemType?) -> Bool {
        if let type, Stage3D.wanted, ToonIcons.turns(type) {
            let name = "\(type)"
            if sprite.userData?["spin"] as? String == name, sprite.action(forKey: "spin") != nil { return true }
            if sprite.userData == nil { sprite.userData = [:] }
            sprite.userData?["spin"] = name
            sprite.removeAction(forKey: "spin")
            // Every frame, the ball as it stands now - see ToonIcons.discoFrame.
            // Nothing is drawn for a picture nobody can see.
            sprite.run(.repeatForever(.customAction(withDuration: 1) { node, _ in
                guard let picture = node as? SKSpriteNode, picture.scene != nil else { return }
                var shown: SKNode? = picture
                while let next = shown {
                    if next.isHidden || next.alpha <= 0.01 { return }
                    shown = next.parent
                }
                if let frame = ToonIcons.discoFrame(type, at: CACurrentMediaTime()) { picture.texture = frame }
            }), withKey: "spin")
            return true
        }
        if sprite.action(forKey: "spin") != nil {
            sprite.removeAction(forKey: "spin")
            sprite.userData?["spin"] = nil
        }
        return false
    }

    /// The helmet whose eyes are glancing about, if any.
    private var lookingTier: HelmetTier?

    /// Now and then: a look left, a look right, and back.
    private static func lookAround(_ frames: [SKTexture]) -> SKAction {
        let glance = SKAction.sequence([
            .wait(forDuration: 3.4, withRange: 2.4),
            .setTexture(frames[0]), .wait(forDuration: 0.55),
            .setTexture(frames[1]), .wait(forDuration: 0.18),
            .setTexture(frames[2]), .wait(forDuration: 0.55),
            .setTexture(frames[1])
        ])
        return .repeatForever(glance)
    }

    /// `rarity` colours the card in place of the item's own - the roadmap's
    /// picks (Dec 2026, see RoadmapSheetContent.cardRarity).
    func show(_ stack: ItemStack?, rarity shown: Rarity? = nil) {
        guard let stack else {
            ItemSlotNode.spinDisco(icon, showing: nil)
            if lookingTier != nil {
                lookingTier = nil
                icon.removeAction(forKey: "look")
            }
            icon.isHidden = true
            enchant.isHidden = true
            badge.isHidden = true
            sellButton.isHidden = true

            // An empty slot is a hole in the bar, not an item of no value.
            rarityPlate.isHidden = true
            glow.isHidden = true
            glow.removeAllActions()
            cardStripes.isHidden = true
            cardShade.isHidden = true
            return
        }

        // The plate in the interface's dark slate for a common item, the glow in
        // the rarity's own colour - a smoked tile with a soft light in it, rather
        // than a light grey tile or a dark smudge. See RenderPalette.interfaceColour.
        let card = Stage3D.shared.isActive
        rarityPlate.isHidden = false
        cardStripes.isHidden = !card
        cardShade.isHidden = !card
        if card {
            // The shop's card: the rarity's colour, a darker rim, no glow.
            let colour = RenderPalette.colour(of: shown ?? stack.type.rarity)
            rarityPlate.fillColor = colour
            rarityPlate.strokeColor = ItemSlotNode.mix(colour, with: .black, by: 0.45)
            rarityPlate.lineWidth = 2.5
            glow.isHidden = true
            glow.removeAction(forKey: "rare")
        } else {
            let plate = RenderPalette.interfaceColour(of: shown ?? stack.type.rarity)
            rarityPlate.fillColor = plate.withAlphaComponent(0.5)
            rarityPlate.strokeColor = plate
            rarityPlate.lineWidth = 3

            glow.isHidden = false
            glow.color = RenderPalette.colour(of: shown ?? stack.type.rarity)
            glow.alpha = 0.95 * RenderPalette.glowStrength(of: shown ?? stack.type.rarity)
            breathe(for: shown ?? stack.type.rarity)
        }

        let texture = ItemArt.texture(for: stack.type)
        // In a 3D match a helmet's eyes glance about now and then - the only
        // thing that moves in the bar (Dec 2026).
        var glances: [SKTexture]?
        var glancing: HelmetTier?
        if Stage3D.shared.isActive, case .helmet(let tier) = stack.type {
            glances = ToonIcons.helmetLooks(tier)
            glancing = tier
        }
        if let glances, let glancing {
            if lookingTier != glancing {
                lookingTier = glancing
                icon.removeAction(forKey: "look")
                icon.texture = texture
                icon.run(ItemSlotNode.lookAround(glances), withKey: "look")
            }
        } else {
            if lookingTier != nil {
                lookingTier = nil
                icon.removeAction(forKey: "look")
            }
            if !ItemSlotNode.spinDisco(icon, showing: stack.type) { icon.texture = texture }
        }
        // A little smaller on a card, and lifted off its shadow - only by the
        // room it has spare, so a picture as tall as the box (a bandage, a
        // bomb) sits dead centre rather than crowding the top edge (Dec 2026:
        // "bandage needs to be more centered").
        let fit = card ? side * 0.8 : side - side * 0.152
        icon.size = ItemArt.size(of: texture, fittingInto: fit)
        let lift = card ? min(side * 0.04, max(0, (fit - icon.size.height) / 2)) : 0
        icon.position = CGPoint(x: 0, y: lift)
        icon.isHidden = false
        icon.alpha = awaitingArrival ? 0 : 1.0

        // A perk shows its sparkles whether or not one is already running. It used
        // to fade them, back when the slot faded with them; a power-up in the bar
        // is a power-up in the bar, and what has changed when you cannot use it is
        // not the item, it is that you are busy being powerful.
        enchant.isHidden = !stack.type.isEnchanted
        enchant.alpha = 1.0

        if stack.type.isEnchanted { enchant.tint(for: stack.type) }

        // A badge on a single item is noise - it only earns its place once there
        // is more than one.
        badge.isHidden = stack.count <= 1
        count.text = "\(stack.count)"
    }

    private static func mix(_ a: SKColor, with b: SKColor, by t: CGFloat) -> SKColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return SKColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }
}
