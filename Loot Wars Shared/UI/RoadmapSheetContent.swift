//
//  RoadmapSheetContent.swift
//  Loot Wars
//
//  The road ahead: your level, and every unlock on the way, in a row you can
//  scroll through.
//
//  One card per milestone, coloured like the shop's cards (Dec 2026: "a nice
//  colourful item card like the shop does"): the item's rarity colour, its
//  picture and its name, and nothing else - what it does is on the page a tap
//  opens. The level it unlocks at sits on a road above the cards rather than
//  on them ("The unlock level should be displayed differently not on the
//  card"): a pill per card on one line, green up to where you are. Locked
//  cards are dark, with a padlock. The row opens scrolled to the next one.
//

import SpriteKit
import UIKit

final class RoadmapSheetContent: MenuSheetContent {

    let node = SKNode()

    /// Called when a card is tapped, with what it unlocks and at which level.
    var onSelect: ((Feature, Int) -> Void)?

    /// Called when the RANK tab is tapped (Dec 2026) - see SheetTabs.
    var onTab: ((SheetTab) -> Void)?

    /// Where the row was scrolled to when a card was opened, so coming back from
    /// its page puts you where you were rather than back at the start.
    private var returnTo: CGFloat?

    /// Each card's centre along the row, for working out which one was tapped.
    private var cardCentres: [(x: CGFloat, feature: Feature, level: Int)] = []
    private var cardRowY: CGFloat = 0
    private var dragDistance: CGFloat = 0
    private static let cardSize = CGSize(width: 112, height: 140)
    /// The road of level pills above the cards.
    private static let roadHeight: CGFloat = 34
    private static let gap: CGFloat = 12
    private static let headerHeight: CGFloat = 46

    private var width: CGFloat = 0
    private let crop = SKCropNode()
    private let strip = SKNode()

    private var dragStart: CGPoint?
    private var stripStart: CGFloat = 0
    private var stripMin: CGFloat = 0
    private var stripMax: CGFloat = 0

    /// How fast the row was moving under the finger, in points a second, so a
    /// flick carries on after the finger lifts.
    private var velocity: CGFloat = 0
    private var lastDragX: CGFloat = 0
    private var lastDragTime: TimeInterval = 0

    func preferredCardWidth(for screen: CGSize) -> CGFloat? {
        min(screen.width * 0.9, 720)
    }

    /// How tall the page is - and the RANK page beside it, so changing tab
    /// does not resize the sheet (Dec 2026).
    static var pageHeight: CGFloat {
        tabsHeight + headerHeight + roadHeight + cardSize.height + 8 + 18
    }

    /// The ROADMAP | RANK tabs only while ranks are on (Dec 2026, see
    /// Rank.enabled): with them off, the profile sheet is just the roadmap.
    private static var tabsHeight: CGFloat { Rank.enabled ? SheetTabs.height : 0 }

    /// What the page was last drawn for. Drawn the same again - the usual case,
    /// flicking between ROADMAP and RANK - it is kept rather than rebuilt (Dec
    /// 2026): seventeen cards and their picture are the stutter otherwise.
    private var laidOutFor: (width: CGFloat, xp: Int, dev: Bool)?

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        if let last = laidOutFor, last.width == width, last.xp == Prefs.totalXP,
           last.dev == Prefs.devMode, returnTo == nil, !node.children.isEmpty {
            return RoadmapSheetContent.pageHeight
        }
        laidOutFor = (width, Prefs.totalXP, Prefs.devMode)

        self.width = width
        node.removeAllChildren()
        crop.removeAllChildren()
        strip.removeAllChildren()
        strip.removeAllActions()

        let level = Progress.level
        let progress = Roadmap.level(forXP: Prefs.totalXP)

        // ROADMAP | RANK across the top, and everything else under it.
        if Rank.enabled { node.addChild(SheetTabs.make(selected: .roadmap)) }
        let below = -RoadmapSheetContent.tabsHeight

        // MARK: Your level

        let title = SKLabelNode()
        title.attributedText = MenuButtonNode.text("LEVEL \(level)", size: 16, weight: .heavy,
                                          colour: RenderPalette.menuInk)
        title.horizontalAlignmentMode = .left
        title.verticalAlignmentMode = .center
        title.position = CGPoint(x: -width / 2 + 4, y: below - 14)
        node.addChild(title)

        let xp = SKLabelNode()
        let xpText = Roadmap.isMax(progress.level)
            ? "MAX LEVEL" : "\(progress.into) / \(progress.needed) XP"
        xp.attributedText = MenuButtonNode.text(xpText, size: 12,
                                       weight: .semibold, colour: SKColor(white: 0, alpha: 0.5))
        xp.horizontalAlignmentMode = .right
        xp.verticalAlignmentMode = .center
        xp.position = CGPoint(x: width / 2 - 4, y: below - 14)
        node.addChild(xp)

        // The bar runs between the title and the XP count, with a clear gap
        // either side - it used to be a fixed width and ran into the numbers.
        let barLeft = title.position.x + title.frame.width + 14
        let barRight = xp.position.x - xp.frame.width - 12
        let barWidth = max(40, barRight - barLeft)
        let track = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: barLeft, y: below - 20, width: barWidth, height: 12),
            cornerWidth: 6, cornerHeight: 6, transform: nil))
        track.fillColor = SKColor(white: 0.88, alpha: 1)
        track.strokeColor = .clear
        node.addChild(track)

        let share = CGFloat(progress.into) / CGFloat(max(1, progress.needed))
        let fill = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: barLeft, y: below - 20, width: max(12, barWidth * share), height: 12),
            cornerWidth: 6, cornerHeight: 6, transform: nil))
        fill.fillColor = RenderPalette.menuPlay.face
        fill.strokeColor = .clear
        fill.isHidden = share <= 0
        node.addChild(fill)
        node.addChild(BarArt.border(CGRect(x: barLeft, y: below - 20, width: barWidth, height: 12),
                                    corner: 6))

        if Prefs.devMode {
            let dev = SKLabelNode()
            dev.attributedText = MenuButtonNode.text("Dev mode: everything unlocked", size: 11,
                                            weight: .bold, colour: RenderPalette.menuSettings.edge)
            dev.verticalAlignmentMode = .center
            dev.position = CGPoint(x: 0, y: below - 38)
            node.addChild(dev)
        }

        // MARK: The cards

        let card = RoadmapSheetContent.cardSize
        let gap = RoadmapSheetContent.gap
        let top = below - RoadmapSheetContent.headerHeight - 6
        let road = RoadmapSheetContent.roadHeight
        let stripHeight = road + card.height + 8

        let window = SKSpriteNode(color: .white, size: CGSize(width: width, height: stripHeight))
        window.position = CGPoint(x: 0, y: top - stripHeight / 2)
        crop.maskNode = window
        crop.addChild(strip)

        // The cards never change while the sheet is up, so they are drawn once
        // into a single texture and the row just slides that - a few dozen shape
        // nodes and labels re-rendered every frame inside a crop node is what
        // made the scroll stutter.
        let flat = SKEffectNode()
        flat.shouldRasterize = true
        strip.addChild(flat)
        node.addChild(crop)

        let next = Roadmap.shown.firstIndex { $0.level > level }
        cardCentres = []
        let cardY = top - road - card.height / 2 - 2
        let roadY = top - road / 2
        cardRowY = cardY

        // The road: one line under every pill, green as far as you have got.
        let milestones = Roadmap.shown
        // In a little from the edge, so the next card's ring is not cut off.
        let firstX = -width / 2 + card.width / 2 + 6
        let lastX = firstX + CGFloat(max(0, milestones.count - 1)) * (card.width + gap)
        let line = SKShapeNode(rect: CGRect(x: firstX, y: roadY - 2.5, width: max(1, lastX - firstX), height: 5),
                               cornerRadius: 2.5)
        line.fillColor = SKColor(white: 0.86, alpha: 1)
        line.strokeColor = .clear
        flat.addChild(line)
        if let reached = milestones.lastIndex(where: { $0.level <= level }), reached > 0 {
            let doneX = firstX + CGFloat(reached) * (card.width + gap)
            let done = SKShapeNode(rect: CGRect(x: firstX, y: roadY - 2.5, width: doneX - firstX, height: 5),
                                   cornerRadius: 2.5)
            done.fillColor = RenderPalette.menuPlay.face
            done.strokeColor = .clear
            flat.addChild(done)
        }

        for (index, milestone) in milestones.enumerated() {
            let unlocked = milestone.level <= level
            let x = firstX + CGFloat(index) * (card.width + gap)
            let built = makeCard(milestone.feature, unlocked: unlocked, isNext: index == next)
            built.position = CGPoint(x: x, y: cardY)
            flat.addChild(built)
            let pill = makePill(level: milestone.level, unlocked: unlocked, isNext: index == next)
            pill.position = CGPoint(x: x, y: roadY)
            flat.addChild(pill)
            cardCentres.append((x, milestone.feature, milestone.level))
        }

        // Scroll limits, and open on the next unlock (or the end).
        let total = CGFloat(Roadmap.shown.count) * (card.width + gap) - gap + 12
        stripMax = 0
        stripMin = min(0, width - total)
        let focus = next ?? (Roadmap.shown.count - 1)
        let wanted = -(CGFloat(focus) * (card.width + gap)) + (width - card.width) / 2 - 6
        strip.position.x = clamp(returnTo ?? wanted)
        returnTo = nil

        return RoadmapSheetContent.pageHeight
    }

    /// The level a card unlocks at, on the road above it: green once yours,
    /// white ringed in green for the next, grey after that.
    private func makePill(level: Int, unlocked: Bool, isNext: Bool) -> SKNode {
        let label = SKLabelNode()
        let ink: SKColor = unlocked ? .white
            : (isNext ? RenderPalette.menuPlay.edge : SKColor(white: 0, alpha: 0.45))
        label.attributedText = MenuButtonNode.text("LV \(level)", size: 11, weight: .heavy, colour: ink)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.zPosition = 1
        let width = max(44, label.frame.width + 18)
        let pill = SKShapeNode(rect: CGRect(x: -width / 2, y: -12, width: width, height: 24), cornerRadius: 12)
        pill.fillColor = unlocked ? RenderPalette.menuPlay.face : (isNext ? .white : SKColor(white: 0.9, alpha: 1))
        pill.strokeColor = unlocked ? RenderPalette.menuPlay.edge
            : (isNext ? RenderPalette.menuPlay.face : SKColor(white: 0.8, alpha: 1))
        pill.lineWidth = isNext ? 2.5 : 1.5
        pill.addChild(label)
        return pill
    }

    /// The rung a roadmap card is coloured by: the item's own, except where
    /// Heath has picked another for the roadmap (Dec 2026: "kiosks should be
    /// purple rarity on the roadmap. Poppers should be green"). The items
    /// keep their rung everywhere else. Shared with the card's detail page.
    /// Poppers are back on their own blue ("Poppers should be blue rarity
    /// again, not green").
    static func cardRarity(of feature: Feature) -> Rarity {
        switch feature {
        case .miniArcade:      return .mythical   // purple
        default:               return feature.item.rarity
        }
    }

    /// A card in the shop's look: the rarity's colour with a darker rim,
    /// faint stripes, the item's picture over a soft shadow, and its name.
    /// Yours stands on a lip; not yet yours is dark, flat, its picture sunk
    /// and a padlock in the corner. The next one has a white ring round it.
    private func makeCard(_ feature: Feature, unlocked: Bool, isNext: Bool) -> SKNode {
        let size = RoadmapSheetContent.cardSize
        let root = SKNode()
        let rarity = RoadmapSheetContent.cardRarity(of: feature)
        let colour = RenderPalette.colour(of: rarity)
        let deep = RoadmapSheetContent.mix(colour, with: .black, by: 0.45)
        let dark = SKColor(red: 0.13, green: 0.13, blue: 0.17, alpha: 1)
        let r: CGFloat = 14
        let lift: CGFloat = unlocked ? 3 : 0
        let face = CGRect(x: -size.width / 2, y: -size.height / 2 + lift, width: size.width,
                          height: size.height - 5)

        if unlocked {
            let lip = SKShapeNode(path: CGPath(roundedRect: face.offsetBy(dx: 0, dy: -5),
                                               cornerWidth: r, cornerHeight: r, transform: nil))
            lip.fillColor = RoadmapSheetContent.mix(colour, with: .black, by: 0.55)
            lip.strokeColor = .clear
            root.addChild(lip)
        }
        if isNext {
            let ring = SKShapeNode(path: CGPath(roundedRect: face.insetBy(dx: -4, dy: -4),
                                                cornerWidth: r + 4, cornerHeight: r + 4, transform: nil))
            ring.fillColor = .clear
            ring.strokeColor = RenderPalette.menuPlay.face
            ring.lineWidth = 3
            root.addChild(ring)
        }

        let plate = SKShapeNode(path: CGPath(roundedRect: face, cornerWidth: r, cornerHeight: r, transform: nil))
        plate.fillColor = unlocked ? colour : RoadmapSheetContent.mix(colour, with: dark, by: 0.8)
        plate.strokeColor = unlocked ? deep : colour
        plate.lineWidth = unlocked ? 2.5 : 3
        plate.zPosition = 0.1
        root.addChild(plate)

        if unlocked {
            let crop = SKCropNode()
            let window = SKShapeNode(path: CGPath(roundedRect: face.insetBy(dx: 1.5, dy: 1.5),
                                                  cornerWidth: r - 1.5, cornerHeight: r - 1.5, transform: nil))
            window.fillColor = .white
            crop.maskNode = window
            let stripes = SKSpriteNode(texture: RoadmapSheetContent.stripes)
            stripes.size = CGSize(width: size.width + 40, height: 90)
            stripes.anchorPoint = CGPoint(x: 0.5, y: 1)
            stripes.position = CGPoint(x: 0, y: face.maxY)
            stripes.alpha = 0.4
            crop.addChild(stripes)
            crop.zPosition = 0.2
            root.addChild(crop)
        }

        let pictureY = face.midY + 12
        let shade = SKShapeNode(ellipseOf: CGSize(width: 52, height: 10))
        shade.fillColor = SKColor(white: 0, alpha: unlocked ? 0.18 : 0.3)
        shade.strokeColor = .clear
        shade.position = CGPoint(x: 0, y: pictureY - 31)
        shade.zPosition = 0.3
        root.addChild(shade)

        let texture = ItemArt.texture(for: feature.item)
        let art = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 65))
        art.position = CGPoint(x: 0, y: pictureY)
        art.zPosition = 1
        // Drifting gently, each card on its own clock (Dec 2026) - see
        // ItemSlotNode.hover.
        ItemSlotNode.hover(art)
        if !unlocked {
            art.color = .black
            art.colorBlendFactor = 0.7
            art.alpha = 0.7
        }
        root.addChild(art)

        let name = SKLabelNode()
        name.attributedText = RoadmapSheetContent.label(feature.title)
        name.verticalAlignmentMode = .center
        name.position = CGPoint(x: 0, y: face.minY + 20)
        name.setScale(min(1, (size.width - 14) / max(1, name.frame.width)))
        name.alpha = unlocked ? 1 : 0.6
        name.zPosition = 1
        root.addChild(name)

        if !unlocked {
            let lock = RoadmapSheetContent.padlock()
            lock.position = CGPoint(x: face.maxX - 16, y: face.maxY - 16)
            lock.zPosition = 1.2
            root.addChild(lock)
        }
        return root
    }

    /// The name in the game's own bold, white, with a soft drop - as the
    /// shop's cards write it.
    private static func label(_ text: String) -> NSAttributedString {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor(white: 0, alpha: 0.35)
        shadow.shadowOffset = CGSize(width: 0, height: -1.5)
        shadow.shadowBlurRadius = 1.5
        return NSAttributedString(string: text, attributes: [
            .font: GameFont.of(size: 14, weight: .bold),
            .foregroundColor: SKColor.white,
            .shadow: shadow
        ])
    }

    private static func mix(_ a: SKColor, with b: SKColor, by t: CGFloat) -> SKColor {
        var r1: CGFloat = 0, g1: CGFloat = 0, b1: CGFloat = 0, a1: CGFloat = 0
        var r2: CGFloat = 0, g2: CGFloat = 0, b2: CGFloat = 0, a2: CGFloat = 0
        a.getRed(&r1, green: &g1, blue: &b1, alpha: &a1)
        b.getRed(&r2, green: &g2, blue: &b2, alpha: &a2)
        return SKColor(red: r1 + (r2 - r1) * t, green: g1 + (g2 - g1) * t, blue: b1 + (b2 - b1) * t, alpha: 1)
    }

    /// A padlock on a dark disc, as on a shop card you can't afford.
    private static func padlock() -> SKNode {
        let lock = SKNode()
        let disc = SKShapeNode(circleOfRadius: 12)
        disc.fillColor = SKColor(red: 0.08, green: 0.08, blue: 0.11, alpha: 0.85)
        disc.strokeColor = .clear
        lock.addChild(disc)
        let loop = CGMutablePath()
        loop.move(to: CGPoint(x: -4, y: 0))
        loop.addLine(to: CGPoint(x: -4, y: 3.2))
        loop.addArc(center: CGPoint(x: 0, y: 3.2), radius: 4, startAngle: .pi, endAngle: 0, clockwise: true)
        loop.addLine(to: CGPoint(x: 4, y: 0))
        let shackle = SKShapeNode(path: loop)
        shackle.strokeColor = SKColor(white: 0.88, alpha: 1)
        shackle.lineWidth = 2.1
        shackle.lineCap = .round
        lock.addChild(shackle)
        let body = SKShapeNode(rect: CGRect(x: -6, y: -6.5, width: 12, height: 9), cornerRadius: 2)
        body.fillColor = SKColor(white: 0.88, alpha: 1)
        body.strokeColor = .clear
        lock.addChild(body)
        return lock
    }

    /// Pale diagonal stripes, white, fading out down the card - the shop
    /// card's texture.
    /// Shared with the hotbar's slots in 3D (Dec 2026).
    static let stripes: SKTexture = {
        let size = CGSize(width: 152, height: 90)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 2
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: size, format: format).image { context in
            let g = context.cgContext
            g.setStrokeColor(UIColor(white: 1, alpha: 0.16).cgColor)
            g.setLineWidth(7)
            var x: CGFloat = -size.height
            while x < size.width + size.height {
                g.move(to: CGPoint(x: x, y: 0))
                g.addLine(to: CGPoint(x: x + size.height, y: size.height))
                x += 20
            }
            g.strokePath()
            // Fade down the card: clear the lower part progressively.
            let colours = [UIColor(white: 0, alpha: 0).cgColor, UIColor(white: 0, alpha: 1).cgColor] as CFArray
            if let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colours, locations: [0, 1]) {
                g.setBlendMode(.destinationOut)
                g.drawLinearGradient(fade, start: CGPoint(x: 0, y: size.height * 0.3),
                                     end: CGPoint(x: 0, y: size.height), options: [.drawsAfterEndLocation])
            }
        }
        return SKTexture(image: image)
    }()

    // MARK: - Scrolling

    func tap(at point: CGPoint) {
        guard Rank.enabled else { return }
        if let tab = SheetTabs.tab(at: point), tab != .roadmap { onTab?(tab) }
    }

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

        // Smoothed, so one jittery frame does not decide the flick.
        let now = CACurrentMediaTime()
        let elapsed = now - lastDragTime
        if elapsed > 0.001 {
            let instant = (point.x - lastDragX) / CGFloat(elapsed)
            velocity = velocity * 0.15 + instant * 0.85
        }
        lastDragX = point.x
        lastDragTime = now
        let target = stripStart + (point.x - start.x)

        // A little give past either end, so the edge is felt rather than hit.
        let clamped = clamp(target)
        strip.position.x = clamped + (target - clamped) * 0.3
    }

    func dragEnded(at point: CGPoint) {
        // Barely moved: a tap on a card, which opens it. Decided on release so a
        // swipe that starts on a card scrolls rather than opening it.
        if dragStart != nil, dragDistance < 8, let card = card(at: point) {
            dragStart = nil
            returnTo = strip.position.x
            SoundPlayer.shared.play(.select)
            onSelect?(card.feature, card.level)
            return
        }
        dragStart = nil

        // A finger that stopped before lifting has no flick left in it.
        if CACurrentMediaTime() - lastDragTime > 0.08 { velocity = 0 }

        // Glide on with the speed it was let go at, easing to a stop. An ease-out
        // starts at twice its average speed, so a glide of `carry` seconds covers
        // the distance that keeps the row moving at exactly the finger's speed.
        let carry: CGFloat = 0.35
        let speed = max(-4000, min(4000, velocity))
        let target = clamp(strip.position.x + speed * carry)
        let distance = abs(target - strip.position.x)
        let duration = TimeInterval(distance < 1 || abs(speed) < 50 ? 0.22 : carry * 2)

        let glide = SKAction.moveTo(x: target, duration: duration)
        glide.timingMode = .easeOut
        strip.run(glide, withKey: "settle")
    }

    /// The card under a point in the content's space, if any.
    private func card(at point: CGPoint) -> (feature: Feature, level: Int)? {
        let size = RoadmapSheetContent.cardSize
        guard abs(point.y - cardRowY) <= size.height / 2,
              abs(point.x) <= width / 2 else { return nil }
        let x = point.x - strip.position.x
        return cardCentres.first { abs($0.x - x) <= size.width / 2 }
            .map { ($0.feature, $0.level) }
    }

    private func clamp(_ x: CGFloat) -> CGFloat {
        min(stripMax, max(stripMin, x))
    }
}
