//
//  ResultsNode.swift
//  Loot Wars
//
//  The end of the match, about you: where you came, your score, your level, and
//  how your match went - fights, loot and money. Nobody else's numbers.
//
//  Part of the match, not a card over it (Nov 2026). Heath: "After a replay and
//  also when getting eliminated, the menu should look more beautiful and blend
//  into the background", and then "there shouldnt be a background card when
//  the stats display, it should all just be apart of the scene before... all
//  of these components should display nicely without the background card".
//  It was the title screen's near-white card on a flat black veil, then a dark
//  glass card. Now there is no card: the match stays behind, blurred by
//  GameScene (resultsBlur), under a dark wash and a darker edge, and the
//  trophy, headline, level bar, stat tiles and buttons sit straight on it in
//  white, over a soft edgeless shadow, easing up out of the match.
//
//  It arrives in a short sequence: the card rises, a trophy pops for a top three
//  finish with a burst of confetti, your score counts up, then your stats fill in
//  one at a time. A new personal best gets a tag beside the score.
//

import SpriteKit
import UIKit

final class ResultsNode: SKNode {

    private static let cardWidth: CGFloat = 360
    private static let tileSize = CGSize(width: 104, height: 50)
    private static let tilesPerRow = 3
    private static let tileGap: CGFloat = 8
    private static let trophySide: CGFloat = 64

    private let scrim = SKShapeNode()
    /// A darker edge round the screen, over the wash.
    private let edge = SKSpriteNode(texture: MomentArt.vignette(.black, inner: 0.4, strength: 0.4))
    private let card = SKShapeNode()
    private let trophy = SKSpriteNode()
    private let headline = SKLabelNode()
    private let points = SKLabelNode()
    private let best = SKNode()

    /// The card's height for this result: taller with a trophy on it.
    private var cardHeight: CGFloat = 300

    // Your level: the number, the bar filling with this match's XP, and how much.
    private let levelRow = SKNode()
    private let levelLabel = SKLabelNode()
    private let xpFill = SKShapeNode()
    private let xpGained = SKLabelNode()
    /// "×1.43 BONUS" under the XP, when the difficulty or playing without
    /// assists paid extra - see Progress.award.
    private let xpBonus = SKLabelNode()
    private static let xpBarWidth: CGFloat = 196

    /// Your match in six numbers, two rows of three.
    private let statsGrid = SKNode()
    private var tiles: [SKNode] = []

    /// The card that says what a level-up unlocked, beside the results.
    private let unlockCard = SKNode()
    private var screen: CGSize = .zero
    private let again: MenuButtonNode
    private let menu: MenuButtonNode

    /// Once a button has been pressed nothing else on here answers, so a second
    /// tap during the press cannot start a second scene change.
    private var pressed = false

    // MARK: The 3D results (Dec 2026)
    //
    // Heath: "an immersive and beautiful game over screen, which has an
    // animation of the player celebrating. It should have simple stats, but
    // also show unlock progress and experience progress effectively." In a 3D
    // match the results are a stage: your figure dancing on a podium on the
    // left (Stage3D.showStage), and on the right your place, three numbers,
    // your level filling up and the next unlock filling with it - which
    // celebrates, figure and all, when it is reached.

    private var onStage = false
    private let stagePanel = SKNode()
    private static let stageWidth: CGFloat = 340
    private static let stageHeight: CGFloat = 352
    private static let stageBarWidth: CGFloat = 280
    private static let meterWidth: CGFloat = 170
    private static let gold = SKColor(red: 1.0, green: 0.79, blue: 0.24, alpha: 1)
    /// The wash over the match in 2D.
    private static let wash = SKColor(red: 0.02, green: 0.01, blue: 0.05, alpha: 0.2)
    private let stageHeadline = SKLabelNode()
    private let stagePoints = SKLabelNode()
    private let stageStats = SKNode()
    private let stageLevel = SKNode()
    private let badge = SKNode()
    private let badgeNumber = SKLabelNode()
    private let stageFill = SKShapeNode()
    private let stageGained = SKLabelNode()
    private let stageBonus = SKLabelNode()
    private let stageCount = SKLabelNode()
    private let nextUnlock = SKNode()
    private let nextPlate = SKShapeNode()
    /// The square behind the next unlock's picture: its rarity's card.
    private let nextSlot = SKShapeNode()
    /// The next unlock's rarity colour, nil for a skin.
    private var nextColour: SKColor?
    private let nextContent = SKNode()
    private let nextArt = SKNode()
    private let nextHeading = SKLabelNode()
    private let nextName = SKLabelNode()
    private let nextLevel = SKLabelNode()
    private let nextLeft = SKLabelNode()
    private let meterFill = SKShapeNode()
    private var shownLevel = 0
    private var stageXP: Double = 0
    private var lastCount = -1
    private var target: UnlockTarget?
    /// The level the unlock meter fills from: the last unlock before the next.
    private var targetFrom = 1

    /// The next thing the roadmap gives you: a feature or a skin.
    private struct UnlockTarget {
        let level: Int
        let feature: Feature?
        let skin: Skin?
        var title: String { feature?.title ?? skin?.title ?? "" }
    }

    override init() {
        again = MenuButtonNode(play: 168, height: 52, tone: RenderPalette.menuPlay)
        menu = MenuButtonNode(glyph: Glyphs.home, side: 52, tone: RenderPalette.menuInfo)

        super.init()
        zPosition = 1500
        isHidden = true

        // Enough to read white on, light enough that the blurred match shows
        // through - see the header.
        // 0.42 -> 0.2 (Nov 2026): Heath, "not so dark on the background".
        scrim.fillColor = ResultsNode.wash
        scrim.strokeColor = .clear
        scrim.zPosition = -0.5   // under the card's shadow
        addChild(scrim)
        edge.zPosition = -0.45
        addChild(edge)

        // Dressed in arrange, once its height is known - see PanelArt.
        card.zPosition = 1
        addChild(card)

        trophy.zPosition = 3
        card.addChild(trophy)

        headline.verticalAlignmentMode = .center
        headline.zPosition = 2
        card.addChild(headline)

        points.verticalAlignmentMode = .center
        points.zPosition = 2
        card.addChild(points)

        buildBest()
        buildLevel()

        statsGrid.zPosition = 2
        card.addChild(statsGrid)

        for button in [again, menu] {
            button.zPosition = 2
            card.addChild(button)
        }

        unlockCard.zPosition = 5
        addChild(unlockCard)

        buildStage()
        arrange(podium: false)
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    // MARK: - Building

    /// NEW BEST, a small green tag beside the points. Built once, shown when earned.
    private func buildBest() {
        let tag = SKShapeNode(path: CGPath(roundedRect: CGRect(x: -38, y: -10, width: 76, height: 20),
                                           cornerWidth: 10, cornerHeight: 10, transform: nil))
        tag.fillColor = RenderPalette.menuPlay.face
        tag.strokeColor = RenderPalette.menuPlay.edge
        tag.lineWidth = 2
        best.addChild(tag)

        let word = SKLabelNode()
        word.attributedText = MenuButtonNode.text("NEW BEST", size: 11, weight: .heavy, colour: .white)
        word.verticalAlignmentMode = .center
        word.zPosition = 1
        best.addChild(word)

        best.zPosition = 2
        best.isHidden = true
        card.addChild(best)
    }

    /// LEVEL 7, a bar, +245 XP - one row under your score.
    private func buildLevel() {
        let width = ResultsNode.xpBarWidth
        levelRow.zPosition = 2
        card.addChild(levelRow)

        levelLabel.horizontalAlignmentMode = .right
        levelLabel.verticalAlignmentMode = .center
        levelLabel.position = CGPoint(x: -width / 2 - 10, y: 0)
        levelRow.addChild(levelLabel)

        let track = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -width / 2, y: -6, width: width, height: 12),
            cornerWidth: 6, cornerHeight: 6, transform: nil))
        track.fillColor = SKColor(red: 0.03, green: 0.02, blue: 0.06, alpha: 0.45)
        track.strokeColor = .clear
        levelRow.addChild(track)

        xpFill.fillColor = RenderPalette.menuPlay.face
        xpFill.strokeColor = .clear
        xpFill.position = CGPoint(x: -width / 2, y: 0)
        xpFill.zPosition = 1
        levelRow.addChild(xpFill)

        let border = BarArt.border(CGRect(x: -width / 2, y: -6, width: width, height: 12), corner: 6)
        border.zPosition = 2
        levelRow.addChild(border)

        xpGained.horizontalAlignmentMode = .left
        xpGained.verticalAlignmentMode = .center
        xpGained.position = CGPoint(x: width / 2 + 10, y: 0)
        levelRow.addChild(xpGained)

        xpBonus.horizontalAlignmentMode = .left
        xpBonus.verticalAlignmentMode = .center
        xpBonus.position = CGPoint(x: width / 2 + 10, y: -13)
        levelRow.addChild(xpBonus)
    }

    private func setXPBar(_ share: CGFloat) {
        let width = ResultsNode.xpBarWidth * max(0, min(1, share))
        xpFill.path = CGPath(roundedRect: CGRect(x: 0, y: -6, width: max(12, width), height: 12),
                             cornerWidth: 6, cornerHeight: 6, transform: nil)
        xpFill.isHidden = share <= 0
    }

    private func setLevel(_ level: Int) {
        levelLabel.attributedText = ResultsNode.ink("LEVEL \(level)", size: 13, weight: .heavy)
    }

    /// Places everything down the card, top to bottom, and sizes the card to fit.
    /// The trophy only takes room when there is one.
    private func arrange(podium: Bool) {
        let tile = ResultsNode.tileSize
        let gap = ResultsNode.tileGap
        let gridHeight = tile.height * 2 + gap

        // Distances down from the card's top edge.
        let headlineDown: CGFloat = podium ? 96 : 38
        let pointsDown = headlineDown + 25
        let levelDown = pointsDown + 29
        let gridTopDown = levelDown + 22
        let buttonDown = gridTopDown + gridHeight + 16 + 26
        cardHeight = buttonDown + 26 + 18

        let top = cardHeight / 2
        let width = ResultsNode.cardWidth
        card.path = CGPath(roundedRect: CGRect(x: -width / 2, y: -top, width: width, height: cardHeight),
                           cornerWidth: 22, cornerHeight: 22, transform: nil)
        // No card (Nov 2026) - see dressGlass.
        ResultsNode.dressGlass(card, size: CGSize(width: width, height: cardHeight), corner: 24)

        trophy.position = CGPoint(x: 0, y: top - 18 - ResultsNode.trophySide / 2)
        headline.position = CGPoint(x: 0, y: top - headlineDown)
        points.position = CGPoint(x: 0, y: top - pointsDown)
        levelRow.position = CGPoint(x: 0, y: top - levelDown)
        statsGrid.position = CGPoint(x: 0, y: top - gridTopDown)

        let span = again.box.width + 16 + menu.box.width
        again.position = CGPoint(x: -span / 2 + again.box.width / 2, y: top - buttonDown)
        menu.position = CGPoint(x: span / 2 - menu.box.width / 2, y: top - buttonDown)

        fit()
    }

    /// One stat: the number big, what it is small underneath, on a soft tile.
    private func makeTile(value: String, label: String) -> SKNode {
        let size = ResultsNode.tileSize
        let node = SKNode()

        let plate = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                width: size.width, height: size.height),
            cornerWidth: 12, cornerHeight: 12, transform: nil))
        // Dark, so a white number reads on any map behind (Nov 2026).
        plate.fillColor = SKColor(red: 0.03, green: 0.02, blue: 0.06, alpha: 0.42)
        plate.strokeColor = SKColor(white: 1, alpha: 0.1)
        plate.lineWidth = 1
        node.addChild(plate)

        let number = SKLabelNode()
        number.attributedText = ResultsNode.ink(value, size: 19, weight: .heavy)
        number.verticalAlignmentMode = .center
        number.position = CGPoint(x: 0, y: 6)
        number.zPosition = 1
        node.addChild(number)

        let caption = SKLabelNode()
        caption.attributedText = ResultsNode.ink(label, size: 10, weight: .heavy, faint: true)
        caption.verticalAlignmentMode = .center
        caption.position = CGPoint(x: 0, y: -13)
        caption.zPosition = 1
        node.addChild(caption)

        return node
    }

    private func fillStats(_ stats: MatchStats) {
        statsGrid.removeAllChildren()
        tiles = []

        let accuracy = stats.accuracy.map { "\(Int(($0 * 100).rounded()))%" } ?? "0%"
        let entries: [(String, String)] = [
            ("\(stats.kills)", "KILLS"),
            ("\(stats.deaths)", "DEATHS"),
            (accuracy, "ACCURACY"),
            (ResultsNode.grouped(stats.damageDealt), "DAMAGE"),
            ("\(stats.chestsRaided)", "RAIDS"),
            (ResultsNode.grouped(stats.tokensEarned), "TOKENS"),
        ]

        let size = ResultsNode.tileSize
        let gap = ResultsNode.tileGap
        let perRow = ResultsNode.tilesPerRow
        let rowWidth = size.width * CGFloat(perRow) + gap * CGFloat(perRow - 1)

        for (index, entry) in entries.enumerated() {
            let column = CGFloat(index % perRow)
            let row = CGFloat(index / perRow)
            let tile = makeTile(value: entry.0, label: entry.1)
            tile.position = CGPoint(x: -rowWidth / 2 + size.width / 2 + column * (size.width + gap),
                                    y: -size.height / 2 - row * (size.height + gap))
            statsGrid.addChild(tile)
            tiles.append(tile)
        }
    }

    // MARK: - Layout and taps

    /// The veil covers the screen, and the card shrinks to fit a short one.
    func layOut(for screen: CGSize) {
        self.screen = screen
        scrim.path = CGPath(rect: CGRect(x: -screen.width / 2, y: -screen.height / 2,
                                         width: screen.width, height: screen.height),
                            transform: nil)
        edge.size = screen
        fit()
        if onStage, stagePanel.action(forKey: "enter") == nil { placeStage() }
    }

    private func fit() {
        guard screen != .zero else { return }
        let needed = cardHeight + 24
        card.setScale(min(1, screen.height / needed))
        card.position = .zero
    }

    func isPlayAgain(atLocalPoint point: CGPoint) -> Bool {
        !pressed && again.contains(localPoint: convert(point, to: again))
    }

    func isMenu(atLocalPoint point: CGPoint) -> Bool {
        !pressed && menu.contains(localPoint: convert(point, to: menu))
    }

    /// Plays the button's press, then does the thing.
    func pressPlayAgain(then done: @escaping () -> Void) {
        pressed = true
        again.press(then: done)
    }

    func pressMenu(then done: @escaping () -> Void) {
        pressed = true
        menu.press(then: done)
    }

    // MARK: - Showing

    /// - Parameter fanfare: false when the win already had its fanfare, on the
    ///   victory dance before this came up - see GameScene.beginVictory.
    func show(with world: World, award: Progress.Award? = nil, fanfare: Bool = true) {
        guard isHidden else { return }
        isHidden = false
        pressed = false

        // In 3D, a stage - see showOnStage.
        if Stage3D.shared.isActive, let me = world.localPlayer {
            showOnStage(world: world, me: me, award: award, fanfare: fanfare)
            return
        }
        onStage = false
        card.isHidden = false
        stagePanel.isHidden = true
        edge.isHidden = false
        scrim.fillColor = ResultsNode.wash
        for button in [again, menu] where button.parent !== card {
            button.move(toParent: card)
        }

        let standings = world.standings
        let you = world.localPlayer?.team
        let place = standings.firstIndex { $0.team == you }
        let podium = place.map { $0 < 3 } ?? false

        // Wins, not points, since flags (Nov 2026). Read before Prefs records
        // this match, so this one is added here. It counts up like the score did.
        let yourScore = Prefs.wins + (place == 0 ? 1 : 0)
        let newBest = false

        arrange(podium: podium)

        // MARK: Header

        if let place {
            headline.attributedText = ResultsNode.ink(place == 0 ? "YOU WON" : "\(ResultsNode.ordinal(place + 1)) PLACE",
                                                      size: 26, weight: .heavy)
        } else {
            headline.attributedText = ResultsNode.ink("TIME", size: 26, weight: .heavy)
        }

        trophy.isHidden = !podium
        if let place, podium {
            let texture = (Stage3D.shared.isActive ? ToonIcons.trophy(place: place) : nil)
                ?? ResultsNode.trophyTexture(place: place)
            trophy.texture = texture
            trophy.size = Stage3D.shared.isActive
                ? ItemArt.size(of: texture, fittingInto: ResultsNode.trophySide)
                : CGSize(width: ResultsNode.trophySide, height: ResultsNode.trophySide)
        }
        setPoints(0)

        fillStats(world.stats[world.localPlayerID] ?? MatchStats())

        // MARK: Entrance

        // The wash and the edge come up slowly over the match, and the card
        // eases up out of it a beat later - no snap, no bounce (Nov 2026).
        for veil in [scrim, edge] as [SKNode] {
            veil.removeAllActions()
            veil.alpha = 0
            veil.run(Motion.eased(.fadeIn(withDuration: 0.55), Motion.cubicOut))
        }

        let rest = card.position
        card.alpha = 0
        card.position = CGPoint(x: rest.x, y: rest.y - 26)
        card.run(.sequence([
            .wait(forDuration: 0.12),
            .group([Motion.eased(.move(to: rest, duration: 0.55), Motion.cubicOut),
                    Motion.eased(.fadeIn(withDuration: 0.4), Motion.cubicOut)])
        ]))

        if podium, let place {
            trophy.setScale(0)
            // First place gets its fanfare on the trophy's pop.
            if place == 0, fanfare {
                run(.sequence([.wait(forDuration: 0.28),
                               .run { SoundPlayer.shared.play(.victory) }]))
            }
            // Slams in with a twist and a springy settle, and the confetti goes
            // off as it lands (Nov 2026 polish pass). Then it stays still, with
            // a gleam across it now and then, rather than wobbling forever.
            trophy.zRotation = -0.35
            trophy.run(.sequence([
                .wait(forDuration: 0.28),
                .group([Motion.pop(to: 1, duration: 0.42, overshoot: 2.6),
                        Motion.eased(.rotate(toAngle: 0, duration: 0.42)) { Motion.backOut($0, overshoot: 2) }]),
            ]))
            run(.sequence([
                .wait(forDuration: 0.4),
                .run { [weak self] in
                    guard let self else { return }
                    self.confetti(from: self.trophy, pieces: place == 0 ? 60 : 36)
                }
            ]))
            if let texture = trophy.texture {
                let side = ResultsNode.trophySide
                let mask = SKSpriteNode(texture: texture, size: CGSize(width: side, height: side))
                Motion.shine(on: trophy, mask: mask, size: CGSize(width: side, height: side),
                             every: 2.8, after: 1.0, strength: 0.5)
            }
        }

        // The score counts up.
        let countTime = 0.8
        run(.sequence([
            .wait(forDuration: 0.4),
            .customAction(withDuration: countTime) { [weak self] _, elapsed in
                let share = min(1, elapsed / CGFloat(countTime))
                let eased = 1 - (1 - share) * (1 - share)
                self?.setPoints(Int((CGFloat(yourScore) * eased).rounded()))
            },
            .run { [weak self] in
                self?.setPoints(yourScore)
                if newBest { self?.revealBest() }
            }
        ]), withKey: "count")

        // Your stats pop in one at a time.
        for (index, tile) in tiles.enumerated() {
            Motion.popIn(tile, delay: 0.5 + Double(index) * Motion.Time.stagger, from: 0.7, to: 1)
        }

        // The buttons last, popping up one after the other.
        Motion.popIn(again, delay: 0.9, from: 0.6, to: 1)
        Motion.popIn(menu, delay: 0.96, from: 0.6, to: 1)

        playLevel(award)
    }

    // MARK: - Level

    /// The bar fills with this match's XP, rolling over at each level-up with a
    /// bump on the number, and any unlock is shown once it has finished.
    private func playLevel(_ award: Progress.Award?) {
        unlockCard.removeAllChildren()

        guard let award else {
            levelLabel.isHidden = true
            xpGained.isHidden = true
            xpBonus.isHidden = true
            setXPBar(0)
            return
        }

        let start = Roadmap.level(forXP: award.xpBefore)
        setLevel(start.level)
        setXPBar(CGFloat(start.into) / CGFloat(start.needed))
        // At the top level there is nothing to earn, so it says so rather than
        // showing +0.
        let topped = Roadmap.isMax(start.level)
        xpGained.attributedText = ResultsNode.ink(topped ? "MAX LEVEL" : "+\(award.gained) XP",
                                                  size: 13, weight: .bold, faint: true)

        // The extra for a harder game, in the green the game uses for good news.
        xpBonus.isHidden = topped || award.multiplier < 1.001
        let bonus = (award.multiplier * 100).rounded() / 100
        var number = String(format: "%.2f", bonus)
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        xpBonus.attributedText = MenuButtonNode.text("\u{00D7}\(number) BONUS", size: 10,
                                                     weight: .heavy,
                                                     colour: RenderPalette.menuPlay.face)

        // One step per level crossed, then the remainder.
        var steps: [SKAction] = [.wait(forDuration: 1.25)]
        var xp = award.xpBefore
        var left = award.gained

        while left > 0 {
            let here = Roadmap.level(forXP: xp)
            // The award is capped at the top level, but stop here too so the
            // bar can never be asked to fill a level that does not exist.
            if Roadmap.isMax(here.level) { break }
            let room = here.needed - here.into
            let from = CGFloat(here.into) / CGFloat(here.needed)

            if left >= room {
                steps.append(fill(from: from, to: 1, duration: 0.35))
                let next = here.level + 1
                steps.append(.run { [weak self] in
                    self?.setLevel(next)
                    // The top level is a full bar, not a fresh one to fill.
                    self?.setXPBar(Roadmap.isMax(next) ? 1 : 0)
                    if let label = self?.levelLabel { Motion.punch(label, by: 0.3) }
                })
                xp += room
                left -= room
            } else {
                let to = CGFloat(here.into + left) / CGFloat(here.needed)
                steps.append(fill(from: from, to: to, duration: 0.45))
                xp += left
                left = 0
            }
        }

        if !award.unlocked.isEmpty || !award.skins.isEmpty {
            steps.append(.run { [weak self] in self?.showUnlocks(award.unlocked, skins: award.skins) })
        }

        run(.sequence(steps), withKey: "level")
    }

    private func fill(from: CGFloat, to: CGFloat, duration: TimeInterval) -> SKAction {
        .customAction(withDuration: duration) { [weak self] _, elapsed in
            let t = CGFloat(Motion.cubicOut(Float(min(1, elapsed / CGFloat(duration)))))
            self?.setXPBar(from + (to - from) * t)
        }
    }

    /// NEW UNLOCK, beside the results: each feature this match unlocked, with its
    /// art and what it does, then any new skins (Dec 2026). Pops in, and stays.
    private func showUnlocks(_ features: [Feature], skins: [Skin] = []) {
        unlockCard.removeAllChildren()

        let width: CGFloat = 150
        let rowHeight: CGFloat = 92
        let height = 36 + rowHeight * CGFloat(features.count + skins.count)

        let plate = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -width / 2, y: -height / 2, width: width, height: height),
            cornerWidth: 18, cornerHeight: 18, transform: nil))
        // No plate (Nov 2026) - a soft pool, like the results themselves.
        plate.fillColor = .clear
        plate.strokeColor = .clear
        unlockCard.addChild(plate)
        let pool = SKSpriteNode(texture: MomentArt.softPool,
                                size: CGSize(width: width * 1.8, height: height * 1.4))
        pool.zPosition = -1
        unlockCard.addChild(pool)

        let heading = SKLabelNode()
        heading.attributedText = MenuButtonNode.text("NEW UNLOCK", size: 12, weight: .heavy,
                                                     colour: RenderPalette.menuPlay.face)
        heading.verticalAlignmentMode = .center
        heading.position = CGPoint(x: 0, y: height / 2 - 18)
        heading.zPosition = 1
        unlockCard.addChild(heading)

        for (index, feature) in features.enumerated() {
            let y = height / 2 - 36 - rowHeight * (CGFloat(index) + 0.5)

            let texture = ItemArt.texture(for: feature.item)
            let art = SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 44))
            art.position = CGPoint(x: 0, y: y + 14)
            art.zPosition = 1
            unlockCard.addChild(art)

            let name = SKLabelNode()
            name.attributedText = ResultsNode.ink(feature.title, size: 13, weight: .heavy)
            name.verticalAlignmentMode = .center
            name.position = CGPoint(x: 0, y: y - 20)
            name.zPosition = 1
            unlockCard.addChild(name)

            let blurb = SKLabelNode()
            blurb.attributedText = ResultsNode.ink(feature.blurb, size: 11, weight: .semibold, faint: true)
            blurb.verticalAlignmentMode = .center
            blurb.position = CGPoint(x: 0, y: y - 36)
            blurb.zPosition = 1
            unlockCard.addChild(blurb)
        }

        for (index, skin) in skins.enumerated() {
            let y = height / 2 - 36 - rowHeight * (CGFloat(features.count + index) + 0.5)

            let art = PlayerArt.preview(of: skin, height: 50)
            art.position = CGPoint(x: 0, y: y + 14)
            art.zPosition = 1
            unlockCard.addChild(art)

            let name = SKLabelNode()
            name.attributedText = ResultsNode.ink(skin.title, size: 13, weight: .heavy)
            name.verticalAlignmentMode = .center
            name.position = CGPoint(x: 0, y: y - 20)
            name.zPosition = 1
            unlockCard.addChild(name)

            let blurb = SKLabelNode()
            blurb.attributedText = ResultsNode.ink("New skin", size: 11, weight: .semibold, faint: true)
            blurb.verticalAlignmentMode = .center
            blurb.position = CGPoint(x: 0, y: y - 36)
            blurb.zPosition = 1
            unlockCard.addChild(blurb)
        }

        // Beside the card where there is room, otherwise over its top corner.
        let scale = card.xScale
        let cardRight = card.position.x + ResultsNode.cardWidth / 2 * scale
        let roomRight = screen.width / 2 - cardRight
        unlockCard.setScale(scale)
        if roomRight >= (width + 24) * scale {
            unlockCard.position = CGPoint(x: cardRight + 12 * scale + width / 2 * scale,
                                          y: card.position.y)
        } else {
            unlockCard.position = CGPoint(x: cardRight - width / 2 * scale,
                                          y: card.position.y + cardHeight / 2 * scale - height / 2 * scale)
        }

        let rest = unlockCard.xScale
        unlockCard.setScale(0)
        unlockCard.zRotation = 0.18
        unlockCard.run(.group([
            Motion.pop(to: rest, duration: 0.46, overshoot: 2.2),
            Motion.eased(.rotate(toAngle: 0, duration: 0.46)) { Motion.backOut($0, overshoot: 2) }
        ]))
        SoundPlayer.shared.play(.upgrade)
        confetti(from: unlockCard, pieces: 24)
    }

    // MARK: - The 3D results (Dec 2026)

    private func buildStage() {
        stagePanel.isHidden = true
        stagePanel.zPosition = 1
        addChild(stagePanel)

        // A soft, edgeless dark pool behind it, so the white reads over any
        // part of the map - as the 2D results have (dressGlass).
        let pool = SKSpriteNode(texture: MomentArt.softPool,
                                size: CGSize(width: ResultsNode.stageWidth * 1.9, height: ResultsNode.stageHeight * 1.6))
        pool.alpha = 0.95
        pool.zPosition = -1
        stagePanel.addChild(pool)

        for label in [stageHeadline, stagePoints] {
            label.verticalAlignmentMode = .center
            label.zPosition = 2
            stagePanel.addChild(label)
        }
        stageStats.zPosition = 2
        stagePanel.addChild(stageStats)

        // Your level: a badge with the number, and a chunky bar.
        let bar = ResultsNode.stageBarWidth
        let left = -ResultsNode.stageWidth / 2 + 52
        stageLevel.zPosition = 2
        stagePanel.addChild(stageLevel)

        let disc = SKShapeNode(circleOfRadius: 22)
        disc.fillColor = RenderPalette.menuPlay.face
        disc.strokeColor = RenderPalette.menuPlay.edge
        disc.lineWidth = 3
        badge.addChild(disc)
        badgeNumber.verticalAlignmentMode = .center
        badgeNumber.zPosition = 1
        badge.addChild(badgeNumber)
        badge.position = CGPoint(x: -ResultsNode.stageWidth / 2 + 22, y: 0)
        badge.zPosition = 2
        stageLevel.addChild(badge)
        let caption = SKLabelNode()
        caption.attributedText = ResultsNode.ink("LEVEL", size: 9, weight: .heavy, faint: true)
        caption.verticalAlignmentMode = .center
        caption.position = CGPoint(x: badge.position.x, y: -32)
        stageLevel.addChild(caption)

        let box = CGRect(x: left, y: -7, width: bar, height: 14)
        let track = SKShapeNode(path: CGPath(roundedRect: box, cornerWidth: 7, cornerHeight: 7, transform: nil))
        track.fillColor = SKColor(red: 0.03, green: 0.02, blue: 0.08, alpha: 0.5)
        track.strokeColor = .clear
        stageLevel.addChild(track)
        stageFill.fillColor = RenderPalette.menuPlay.face
        stageFill.strokeColor = .clear
        stageFill.position = CGPoint(x: left, y: 0)
        stageFill.zPosition = 1
        stageLevel.addChild(stageFill)
        let border = BarArt.border(box, corner: 7)
        border.zPosition = 2
        stageLevel.addChild(border)

        stageGained.horizontalAlignmentMode = .left
        stageGained.verticalAlignmentMode = .center
        stageGained.position = CGPoint(x: left, y: 19)
        stageLevel.addChild(stageGained)
        stageBonus.horizontalAlignmentMode = .right
        stageBonus.verticalAlignmentMode = .center
        stageBonus.position = CGPoint(x: left + bar, y: 19)
        stageLevel.addChild(stageBonus)
        stageCount.horizontalAlignmentMode = .right
        stageCount.verticalAlignmentMode = .center
        stageCount.position = CGPoint(x: left + bar, y: -19)
        stageLevel.addChild(stageCount)

        // The next unlock: its picture, its name and a meter to it.
        let width = ResultsNode.stageWidth, height: CGFloat = 84
        nextPlate.path = CGPath(roundedRect: CGRect(x: -width / 2, y: -height / 2, width: width, height: height),
                                cornerWidth: 18, cornerHeight: 18, transform: nil)
        nextPlate.fillColor = SKColor(red: 0.03, green: 0.02, blue: 0.08, alpha: 0.45)
        nextPlate.strokeColor = SKColor(white: 1, alpha: 0.12)
        nextPlate.lineWidth = 1.5
        nextUnlock.addChild(nextPlate)
        nextUnlock.zPosition = 2
        stagePanel.addChild(nextUnlock)

        let slot = nextSlot
        slot.path = CGPath(roundedRect: CGRect(x: -32, y: -32, width: 64, height: 64),
                           cornerWidth: 14, cornerHeight: 14, transform: nil)
        slot.fillColor = SKColor(white: 1, alpha: 0.08)
        slot.strokeColor = .clear
        slot.position = CGPoint(x: -width / 2 + 44, y: 0)
        nextUnlock.addChild(slot)

        nextContent.zPosition = 1
        nextUnlock.addChild(nextContent)
        nextArt.position = slot.position
        nextArt.zPosition = 1
        nextContent.addChild(nextArt)

        let x0 = -width / 2 + 88, x1 = width / 2 - 12
        let rows: [(SKLabelNode, CGFloat, CGFloat, Bool)] = [
            (nextHeading, x0, 23, false), (nextName, x0, 2, false),
            (nextLevel, x1, 23, true), (nextLeft, x1, -23, true)
        ]
        for (label, x, y, right) in rows {
            label.horizontalAlignmentMode = right ? .right : .left
            label.verticalAlignmentMode = .center
            label.position = CGPoint(x: x, y: y)
            nextContent.addChild(label)
        }
        let meter = CGRect(x: x0, y: -28, width: ResultsNode.meterWidth, height: 10)
        let meterTrack = SKShapeNode(path: CGPath(roundedRect: meter, cornerWidth: 5, cornerHeight: 5, transform: nil))
        meterTrack.fillColor = SKColor(red: 0.03, green: 0.02, blue: 0.08, alpha: 0.55)
        meterTrack.strokeColor = .clear
        nextUnlock.addChild(meterTrack)
        meterFill.fillColor = ResultsNode.gold
        meterFill.strokeColor = .clear
        meterFill.position = CGPoint(x: x0, y: -23)
        meterFill.zPosition = 1
        nextUnlock.addChild(meterFill)
    }

    /// Where the panel goes and how big, and where across the screen the
    /// figure should stand: in the middle of what is left on the left.
    @discardableResult
    private func placeStage() -> CGFloat {
        guard screen != .zero else { return -0.25 }
        let width = ResultsNode.stageWidth
        let scale = min(1, screen.height / (ResultsNode.stageHeight + 24),
                        screen.width * 0.52 / (width + 24))
        let margin = max(20, screen.width * 0.06)
        let x = screen.width / 2 - margin - width / 2 * scale
        stagePanel.setScale(scale)
        stagePanel.position = CGPoint(x: x, y: 0)
        let free = x - width / 2 * scale
        return (-screen.width / 2 + free) / 2 / screen.width
    }

    private func showOnStage(world: World, me: Actor, award: Progress.Award?, fanfare: Bool) {
        onStage = true
        card.isHidden = true
        unlockCard.removeAllChildren()
        stagePanel.isHidden = false
        edge.isHidden = true
        for button in [again, menu] where button.parent !== stagePanel {
            button.move(toParent: stagePanel)
        }

        let top = ResultsNode.stageHeight / 2
        let span = again.box.width + 16 + menu.box.width
        again.position = CGPoint(x: -span / 2 + again.box.width / 2, y: top - 326)
        menu.position = CGPoint(x: span / 2 - menu.box.width / 2, y: top - 326)
        stageHeadline.position = CGPoint(x: 0, y: top - 24)
        stagePoints.position = CGPoint(x: 0, y: top - 56)
        stageStats.position = CGPoint(x: 0, y: top - 104)
        stageLevel.position = CGPoint(x: 0, y: top - 170)
        nextUnlock.position = CGPoint(x: 0, y: top - 250)

        let place = world.standings.firstIndex { $0.team == me.team }
        let title: String
        switch place {
        case 0?: title = "VICTORY!"
        case let place?: title = "\(ResultsNode.ordinal(place + 1)) PLACE"
        case nil: title = "TIME"
        }
        stageHeadline.attributedText = ResultsNode.ink(title, size: 32, weight: .heavy)
        let wins = Prefs.wins + (place == 0 ? 1 : 0)
        stagePoints.attributedText = ResultsNode.ink(
            "\(ResultsNode.grouped(wins)) WIN\(wins == 1 ? "" : "S")", size: 14, weight: .bold, faint: true)

        // Three numbers.
        let stats = world.stats[world.localPlayerID] ?? MatchStats()
        stageStats.removeAllChildren()
        let entries = [("\(stats.kills)", "KILLS"), ("\(stats.chestsRaided)", "RAIDS"),
                       (ResultsNode.grouped(stats.tokensEarned), "TOKENS")]
        let size = ResultsNode.tileSize, gap = ResultsNode.tileGap
        let row = size.width * 3 + gap * 2
        var tiles: [SKNode] = []
        for (index, entry) in entries.enumerated() {
            let tile = makeTile(value: entry.0, label: entry.1)
            tile.position = CGPoint(x: -row / 2 + size.width / 2 + CGFloat(index) * (size.width + gap), y: 0)
            stageStats.addChild(tile)
            tiles.append(tile)
        }

        let across = placeStage()
        let rest = stagePanel.position

        // The camera glides down onto you in the match (Stage3D.showStage).
        // No wash or dark edge over it (Dec 2026: "maybe we dont even need
        // the darker background ... just darker around the results") - only
        // the soft pool behind the panel.
        Stage3D.shared.showStage(id: me.id, team: me.team, helmet: me.helmet, blaster: me.blaster,
                                 at: me.feet, won: place == 0, across: across)
        scrim.removeAllActions()
        scrim.alpha = 0
        if place == 0, fanfare {
            run(.sequence([.wait(forDuration: 0.8), .run { SoundPlayer.shared.play(.victory) }]))
        }

        stagePanel.alpha = 0
        stagePanel.position = CGPoint(x: rest.x + 40, y: rest.y)
        stagePanel.run(.sequence([
            .wait(forDuration: 0.5),
            .group([Motion.eased(.move(to: rest, duration: 0.55), Motion.cubicOut),
                    Motion.eased(.fadeIn(withDuration: 0.4), Motion.cubicOut)])
        ]), withKey: "enter")
        stageHeadline.setScale(0)
        stageHeadline.run(.sequence([.wait(forDuration: 0.6),
                                     Motion.pop(to: 1, duration: 0.42, overshoot: 2.6)]))
        stagePoints.alpha = 0
        stagePoints.run(.sequence([.wait(forDuration: 0.75), .fadeIn(withDuration: 0.3)]))
        for (index, tile) in tiles.enumerated() {
            Motion.popIn(tile, delay: 0.8 + Double(index) * 0.08, from: 0.7, to: 1)
        }
        stageLevel.alpha = 0
        stageLevel.run(.sequence([.wait(forDuration: 1.0), .fadeIn(withDuration: 0.3)]))
        Motion.popIn(nextUnlock, delay: 1.1, from: 0.8, to: 1)
        Motion.popIn(again, delay: 1.2, from: 0.6, to: 1)
        Motion.popIn(menu, delay: 1.26, from: 0.6, to: 1)

        playStageXP(award)
    }

    /// The XP rolls into the bar, and into the meter to the next unlock with
    /// it: a bump and LEVEL UP at each level, and a celebration - here and on
    /// the stage - at each unlock, before moving on to the next.
    private func playStageXP(_ award: Progress.Award?) {
        nextUnlock.isHidden = award == nil
        stageLevel.isHidden = award == nil
        guard let award else { return }

        let before = award.xpBefore, after = award.xpAfter
        var level = Roadmap.level(forXP: before).level
        shownLevel = 0
        lastCount = -1
        pickTarget(after: level)
        setStageXP(Double(before))

        let topped = Roadmap.isMax(level)
        stageGained.attributedText = ResultsNode.ink(topped ? "MAX LEVEL" : "+\(award.gained) XP",
                                                     size: 13, weight: .heavy)
        let bonus = (award.multiplier * 100).rounded() / 100
        var number = String(format: "%.2f", bonus)
        while number.hasSuffix("0") { number.removeLast() }
        if number.hasSuffix(".") { number.removeLast() }
        stageBonus.isHidden = topped || award.multiplier < 1.001
        stageBonus.attributedText = MenuButtonNode.text("\u{00D7}\(number) BONUS", size: 10, weight: .heavy,
                                                        colour: RenderPalette.menuPlay.face)

        var steps: [SKAction] = [.wait(forDuration: 1.45)]
        var xp = before
        while let next = ResultsNode.unlockTarget(after: level), ResultsNode.xpAt(next.level) <= after {
            let goal = ResultsNode.xpAt(next.level)
            steps.append(roll(from: xp, to: goal))
            steps.append(.run { [weak self] in self?.celebrateUnlock() })
            steps.append(.wait(forDuration: 1.7))
            let reached = next.level
            steps.append(.run { [weak self] in self?.advanceTarget(after: reached) })
            steps.append(.wait(forDuration: 0.35))
            xp = goal
            level = reached
        }
        if xp < after { steps.append(roll(from: xp, to: after)) }
        run(.sequence(steps), withKey: "level")
    }

    private func roll(from: Int, to: Int) -> SKAction {
        let duration = 0.35 + min(1.1, Double(to - from) / 260)
        return .sequence([
            .customAction(withDuration: duration) { [weak self] _, elapsed in
                let t = Double(Motion.cubicOut(Float(min(1, elapsed / CGFloat(duration)))))
                self?.setStageXP(Double(from) + Double(to - from) * t)
            },
            .run { [weak self] in self?.setStageXP(Double(to)) }
        ])
    }

    private func setStageXP(_ x: Double) {
        stageXP = x
        let whole = Int(x.rounded(.down))
        let state = Roadmap.level(forXP: whole)
        if state.level != shownLevel {
            let first = shownLevel == 0
            shownLevel = state.level
            badgeNumber.attributedText = ResultsNode.ink("\(state.level)", size: 19, weight: .heavy)
            if !first { levelUp() }
        }
        let topped = Roadmap.isMax(state.level)
        let into = topped ? 1 : (x - Double(ResultsNode.xpAt(state.level))) / Double(max(1, state.needed))
        let width = ResultsNode.stageBarWidth * CGFloat(max(0, min(1, into)))
        stageFill.path = CGPath(roundedRect: CGRect(x: 0, y: -7, width: max(14, width), height: 14),
                                cornerWidth: 7, cornerHeight: 7, transform: nil)
        stageFill.isHidden = into <= 0
        let count = topped ? -2 : whole
        if count != lastCount {
            lastCount = count
            stageCount.attributedText = ResultsNode.ink(
                topped ? "MAX LEVEL" : "\(whole - ResultsNode.xpAt(state.level)) / \(state.needed) XP",
                size: 10, weight: .bold, faint: true)
        }

        guard let target else { return }
        let low = Double(ResultsNode.xpAt(targetFrom)), high = Double(ResultsNode.xpAt(target.level))
        setMeter(CGFloat((x - low) / max(1, high - low)))
        let left = target.level - state.level
        nextLeft.attributedText = ResultsNode.ink(left > 0 ? "\(left) LEVEL\(left == 1 ? "" : "S") TO GO" : "",
                                                  size: 9, weight: .heavy, faint: true)
    }

    private func setMeter(_ share: CGFloat) {
        let share = max(0, min(1, share))
        meterFill.path = CGPath(roundedRect: CGRect(x: 0, y: -5, width: max(10, ResultsNode.meterWidth * share),
                                                    height: 10),
                                cornerWidth: 5, cornerHeight: 5, transform: nil)
        meterFill.isHidden = share <= 0
    }

    private func levelUp() {
        Motion.punch(badge, by: 0.35)
        let word = SKLabelNode()
        word.attributedText = MenuButtonNode.text("LEVEL UP!", size: 13, weight: .heavy, colour: ResultsNode.gold)
        word.verticalAlignmentMode = .center
        word.position = CGPoint(x: badge.position.x + 8, y: 36)
        word.zPosition = 5
        stageLevel.addChild(word)
        word.setScale(0)
        word.run(.sequence([
            Motion.pop(to: 1, duration: 0.34, overshoot: 2.4),
            .wait(forDuration: 0.7),
            .group([.moveBy(x: 0, y: 12, duration: 0.4), .fadeOut(withDuration: 0.4)]),
            .removeFromParent()
        ]))
        confetti(from: badge, pieces: 14)
        SoundPlayer.shared.play(.collect)
    }

    private func celebrateUnlock() {
        guard target != nil else { return }
        nextHeading.attributedText = MenuButtonNode.text("UNLOCKED!", size: 11, weight: .heavy,
                                                         colour: ResultsNode.gold)
        nextLeft.attributedText = nil
        setMeter(1)
        nextPlate.strokeColor = nextColour ?? ResultsNode.gold
        nextPlate.lineWidth = 2.5
        Motion.punch(nextArt, by: 0.45)
        Motion.punch(nextUnlock, by: 0.06)
        confetti(from: nextArt, pieces: 30)
        SoundPlayer.shared.play(.upgrade)
        Haptics.shared.play(.success)
        Stage3D.shared.stageCheer()
    }

    private func advanceTarget(after level: Int) {
        nextContent.run(.sequence([
            .fadeOut(withDuration: 0.15),
            .run { [weak self] in
                guard let self else { return }
                self.nextPlate.lineWidth = 1.5
                self.pickTarget(after: level)
                self.setStageXP(self.stageXP)
            },
            .fadeIn(withDuration: 0.2)
        ]))
    }

    /// Shows the next unlock after a level, or that the roadmap is done.
    private func pickTarget(after level: Int) {
        target = ResultsNode.unlockTarget(after: level)
        let reached = Roadmap.shown.map(\.level).filter { $0 <= level }
            + Skin.offered.map(\.level).filter { $0 <= level }
        targetFrom = max(1, reached.max() ?? 1)

        nextArt.removeAllChildren()
        let shown: UnlockTarget? = target ?? Roadmap.shown.last.map {
            UnlockTarget(level: $0.level, feature: $0.feature, skin: nil)
        }
        if let feature = shown?.feature {
            let texture = ItemArt.texture(for: feature.item)
            nextArt.addChild(SKSpriteNode(texture: texture, size: ItemArt.size(of: texture, fittingInto: 54)))
        } else if let skin = shown?.skin {
            nextArt.addChild(PlayerArt.preview(of: skin, height: 50))
        }
        nextArt.setScale(1)

        // In the unlock's own rarity (Dec 2026: "next unlocks should utilise
        // the item rarity"): its picture on that rarity's card, as in the shop
        // and on the roadmap, the edge of the panel and the meter in its
        // colour, and the heading too. A skin has no rarity and keeps the
        // plain look.
        let rarity = shown?.feature.map { RoadmapSheetContent.cardRarity(of: $0) }
        nextColour = rarity.map { RenderPalette.colour(of: $0) }
        if let colour = nextColour {
            nextSlot.fillColor = colour
            nextSlot.strokeColor = ColourMix.mix(colour, .black, 0.45)
            nextSlot.lineWidth = 2.5
            nextPlate.strokeColor = colour.withAlphaComponent(0.55)
            meterFill.fillColor = colour
        } else {
            nextSlot.fillColor = SKColor(white: 1, alpha: 0.08)
            nextSlot.strokeColor = .clear
            nextPlate.strokeColor = SKColor(white: 1, alpha: 0.12)
            meterFill.fillColor = ResultsNode.gold
        }
        nextHeading.attributedText = MenuButtonNode.text(target == nil ? "ALL UNLOCKED" : "NEXT UNLOCK",
                                                         size: 10, weight: .heavy,
                                                         colour: nextColour ?? RenderPalette.menuPlay.face)
        nextName.setScale(1)
        nextName.attributedText = ResultsNode.ink(shown?.title ?? "", size: 17, weight: .heavy)
        nextName.setScale(min(1, 236 / max(1, nextName.frame.width)))
        nextLevel.attributedText = ResultsNode.ink(target.map { "LEVEL \($0.level)" } ?? "",
                                                   size: 10, weight: .heavy, faint: true)
        nextLeft.attributedText = nil
        if target == nil { setMeter(1) }
    }

    private static func unlockTarget(after level: Int) -> UnlockTarget? {
        let feature = Roadmap.shown.first { $0.level > level }
        let skin = Skin.offered.filter { $0.level > level }.min { $0.level < $1.level }
        if let feature, feature.level <= (skin?.level ?? Int.max) {
            return UnlockTarget(level: feature.level, feature: feature.feature, skin: nil)
        }
        if let skin { return UnlockTarget(level: skin.level, feature: nil, skin: skin) }
        return nil
    }

    /// The XP total that reaches a level.
    private static func xpAt(_ level: Int) -> Int {
        (1..<max(1, level)).reduce(0) { $0 + Roadmap.xpToNext(from: $1) }
    }

    // MARK: - Pieces

    private func setPoints(_ value: Int) {
        points.attributedText = ResultsNode.ink("\(ResultsNode.grouped(value)) WIN\(value == 1 ? "" : "S")", size: 15,
                                                weight: .bold, faint: true)
        best.position = CGPoint(x: points.frame.maxX + 46, y: points.position.y)
    }

    private func revealBest() {
        best.isHidden = false
        best.setScale(0)
        best.run(Motion.pop(to: 1, duration: 0.34, overshoot: 2.4))
    }

    /// A burst of confetti out of a node: little flat strips in the menu's
    /// colours, thrown up and out, then fluttering down as they spin and fade.
    private func confetti(from origin: SKNode, pieces: Int) {
        let centre = convert(CGPoint.zero, from: origin)
        let colours: [SKColor] = [RenderPalette.menuPlay.face, RenderPalette.menuInfo.face,
                                  RenderPalette.menuCaution.face, RenderPalette.menuDanger.face,
                                  RenderPalette.menuProfile.face, RenderPalette.menuSettings.face]

        for index in 0..<pieces {
            let piece = SKSpriteNode(color: colours[index % colours.count],
                                     size: CGSize(width: CGFloat.random(in: 5...8),
                                                  height: CGFloat.random(in: 9...13)))
            piece.position = centre
            piece.zPosition = 10
            piece.zRotation = CGFloat.random(in: 0...(2 * .pi))
            addChild(piece)

            // Up and out in a fan, then a long fall that drifts sideways.
            let angle = CGFloat.random(in: 0.25...(CGFloat.pi - 0.25))
            let burst = CGFloat.random(in: 90...190)
            let peak = CGPoint(x: centre.x + cos(angle) * burst,
                               y: centre.y + sin(angle) * burst)
            let landing = CGPoint(x: peak.x + CGFloat.random(in: -50...50),
                                  y: peak.y - CGFloat.random(in: 160...260))

            let up = SKAction.move(to: peak, duration: Double.random(in: 0.35...0.5))
            up.timingMode = .easeOut
            let fall = SKAction.move(to: landing, duration: Double.random(in: 1.1...1.6))
            fall.timingMode = .easeIn
            let spin = SKAction.rotate(byAngle: CGFloat.random(in: -10...10), duration: 2)
            // Flips as it falls: squashing the width reads as the strip turning over.
            let flutter = SKAction.repeatForever(.sequence([
                .scaleX(to: 0.2, duration: 0.18), .scaleX(to: 1, duration: 0.18)]))

            piece.run(flutter)
            piece.run(.group([
                spin,
                .sequence([up, .group([fall, .sequence([.wait(forDuration: 0.7),
                                                         .fadeOut(withDuration: 0.6)])]),
                           .removeFromParent()])
            ]))
        }
    }

    // MARK: - Trophy

    /// A trophy in the game's own style - a cup, two handles, a stem and a base,
    /// flat colour with a darker shade on the lower right, the black outline and
    /// one shine - in gold, silver or bronze. Drawn once per finish.
    private static func trophyTexture(place: Int) -> SKTexture {
        let colours: [(face: UIColor, shade: UIColor)] = [
            (UIColor(red: 1.00, green: 0.76, blue: 0.10, alpha: 1),     // gold
             UIColor(red: 0.89, green: 0.60, blue: 0.00, alpha: 1)),
            (UIColor(red: 0.80, green: 0.84, blue: 0.89, alpha: 1),     // silver
             UIColor(red: 0.60, green: 0.66, blue: 0.73, alpha: 1)),
            (UIColor(red: 0.88, green: 0.58, blue: 0.33, alpha: 1),     // bronze
             UIColor(red: 0.73, green: 0.44, blue: 0.22, alpha: 1)),
        ]
        let face = colours[min(max(place, 0), 2)].face
        let shade = colours[min(max(place, 0), 2)].shade

        let side: CGFloat = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format).image { context in
            let gc = context.cgContext
            let ink = UIColor(white: 0.07, alpha: 1)
            let outline: CGFloat = 6

            // Handles first, so the cup sits over their inner ends.
            for flip in [-1.0, 1.0] as [CGFloat] {
                let handle = UIBezierPath()
                handle.move(to: CGPoint(x: 64 + flip * 30, y: 30))
                handle.addCurve(to: CGPoint(x: 64 + flip * 26, y: 62),
                                controlPoint1: CGPoint(x: 64 + flip * 58, y: 28),
                                controlPoint2: CGPoint(x: 64 + flip * 56, y: 62))
                handle.lineCapStyle = .round
                ink.setStroke()
                handle.lineWidth = 16
                handle.stroke()
                shade.setStroke()
                handle.lineWidth = 16 - outline * 1.6
                handle.stroke()
            }

            func shaded(_ path: UIBezierPath, nudge: CGFloat) {
                gc.saveGState()
                path.addClip()
                shade.setFill()
                path.fill()
                gc.translateBy(x: -nudge, y: -nudge)
                face.setFill()
                path.fill()
                gc.restoreGState()
                ink.setStroke()
                path.lineWidth = outline
                path.lineJoinStyle = .round
                path.stroke()
            }

            // Base, stem, cup - back to front.
            shaded(UIBezierPath(roundedRect: CGRect(x: 36, y: 100, width: 56, height: 18), cornerRadius: 6), nudge: 4)
            shaded(UIBezierPath(rect: CGRect(x: 56, y: 82, width: 16, height: 20)), nudge: 3)

            let cup = UIBezierPath()
            cup.move(to: CGPoint(x: 32, y: 16))
            cup.addLine(to: CGPoint(x: 96, y: 16))
            cup.addLine(to: CGPoint(x: 96, y: 40))
            cup.addCurve(to: CGPoint(x: 64, y: 84),
                         controlPoint1: CGPoint(x: 96, y: 66), controlPoint2: CGPoint(x: 82, y: 84))
            cup.addCurve(to: CGPoint(x: 32, y: 40),
                         controlPoint1: CGPoint(x: 46, y: 84), controlPoint2: CGPoint(x: 32, y: 66))
            cup.close()
            shaded(cup, nudge: 9)

            // One shine, top left of the cup.
            gc.saveGState()
            gc.translateBy(x: 46, y: 34)
            gc.rotate(by: -0.3)
            UIColor(white: 1, alpha: 0.55).setFill()
            UIBezierPath(ovalIn: CGRect(x: -4, y: -9, width: 8, height: 18)).fill()
            gc.restoreGState()
        }
        return SKTexture(image: image)
    }

    // MARK: - Helpers

    /// White, with a soft dark shadow so it holds up over the blurred match,
    /// and the small print only a little softer (Nov 2026: Heath, "make sure
    /// the text is a bit more readable on the screen at the end").
    private static func ink(_ text: String, size: CGFloat, weight: UIFont.Weight,
                            faint: Bool = false) -> NSAttributedString {
        let shadow = NSShadow()
        shadow.shadowColor = UIColor(white: 0, alpha: 0.7)
        shadow.shadowOffset = CGSize(width: 0, height: 1.5)
        shadow.shadowBlurRadius = 3
        return NSAttributedString(string: text, attributes: [
            .font: GameFont.of(size: size, weight: weight),
            .foregroundColor: faint ? SKColor(white: 1, alpha: 0.85) : SKColor.white,
            .shadow: shadow
        ])
    }

    // MARK: - Glass

    /// The card's smoked glass, a little see-through so the blurred match
    /// tints it.
    static let glassFace = SKColor(red: 0.06, green: 0.05, blue: 0.1, alpha: 0.8)
    private static let glassName = "results.glass"

    /// No card at all (Nov 2026): the card's own shape is left clear, and a
    /// soft, edgeless dark pool a good way bigger than it sits behind the
    /// contents so the white reads over any part of the map. The smoked glass
    /// card that was here went - see the header.
    private static func dressGlass(_ card: SKShapeNode, size: CGSize, corner: CGFloat) {
        _ = corner
        for old in card.children where old.name == glassName { old.removeFromParent() }
        card.fillColor = .clear
        card.strokeColor = .clear
        card.lineWidth = 0

        let pool = SKSpriteNode(texture: MomentArt.softPool,
                                size: CGSize(width: size.width * 1.9, height: size.height * 1.6))
        pool.alpha = 0.8
        pool.name = glassName
        pool.zPosition = -1
        card.addChild(pool)
    }

    /// 1240 as "1,240".
    private static func grouped(_ n: Int) -> String {
        let digits = String(abs(n))
        var out = ""
        for (index, character) in digits.enumerated() {
            if index > 0, (digits.count - index) % 3 == 0 { out.append(",") }
            out.append(character)
        }
        return n < 0 ? "-" + out : out
    }

    static func ordinal(_ n: Int) -> String {
        switch n {
        case 1: return "1ST"
        case 2: return "2ND"
        case 3: return "3RD"
        default: return "\(n)TH"
        }
    }
}
