//
//  RanksSheetContent.swift
//  Loot Wars
//
//  The ranks, behind the menu's rank badge (Dec 2026): the five in a row,
//  Bronze to Diamond, yours picked out, with what each means for a match and
//  where it starts. Over them, where you stand and how the points move.
//
//  Nothing to choose here - your rank is earned, and it sets the difficulty
//  (see Rank). It is the ladder, so you can see what you are climbing.
//

import SpriteKit
import UIKit

final class RanksSheetContent: MenuSheetContent {

    let node = SKNode()

    private static let gap: CGFloat = 10
    private static let cardHeight: CGFloat = 170
    private static let headerHeight: CGFloat = 52

    func preferredCardWidth(for screen: CGSize) -> CGFloat? {
        min(screen.width * 0.9, 720)
    }

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        node.removeAllChildren()

        let points = Prefs.rankPoints
        let progress = Rank.progress(forPoints: points)
        let ranks = Rank.allCases

        // MARK: Header

        let standing = SKLabelNode()
        let toGo = progress.needed.map { "  \u{00B7}  \($0 - progress.into) RP TO \(progress.rank.next?.title.uppercased() ?? "")" } ?? ""
        standing.attributedText = MenuButtonNode.text("\(progress.rank.title.uppercased())  \u{00B7}  \(progress.into) RP\(toGo)",
                                                      size: 14, weight: .heavy, colour: RenderPalette.menuInk)
        standing.horizontalAlignmentMode = .left
        standing.verticalAlignmentMode = .center
        standing.position = CGPoint(x: -width / 2 + 4, y: -12)
        node.addChild(standing)

        let how = SKLabelNode()
        how.attributedText = MenuButtonNode.text("Place high to climb. Finish low and you drop. Quitting counts as last.",
                                                 size: 11, weight: .bold,
                                                 colour: SKColor(white: 0, alpha: 0.45))
        how.horizontalAlignmentMode = .left
        how.verticalAlignmentMode = .center
        how.position = CGPoint(x: -width / 2 + 4, y: -34)
        node.addChild(how)

        // MARK: The ladder

        let gap = RanksSheetContent.gap
        let cardWidth = min(128, (width - gap * CGFloat(ranks.count - 1)) / CGFloat(ranks.count))
        let rowWidth = cardWidth * CGFloat(ranks.count) + gap * CGFloat(ranks.count - 1)
        let height = min(RanksSheetContent.cardHeight,
                         max(130, maxHeight - RanksSheetContent.headerHeight - 12))
        let rowY = -RanksSheetContent.headerHeight - height / 2

        for (index, rank) in ranks.enumerated() {
            let card = makeCard(rank, size: CGSize(width: cardWidth, height: height),
                                yours: rank == progress.rank, reached: rank.rawValue <= progress.rank.rawValue)
            card.position = CGPoint(x: -rowWidth / 2 + cardWidth / 2 + CGFloat(index) * (cardWidth + gap),
                                    y: rowY)
            node.addChild(card)
        }

        return RanksSheetContent.headerHeight + height + 10
    }

    private func makeCard(_ rank: Rank, size: CGSize, yours: Bool, reached: Bool) -> SKNode {
        let tone = RankArt.tone(for: rank)
        let root = SKNode()

        let plate = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -size.width / 2, y: -size.height / 2,
                                width: size.width, height: size.height),
            cornerWidth: 16, cornerHeight: 16, transform: nil))
        plate.fillColor = .white
        plate.strokeColor = yours ? tone.face : SKColor(white: 0.85, alpha: 1)
        plate.lineWidth = yours ? 4.5 : 3
        root.addChild(plate)

        let emblemSide = min(62, size.width * 0.56)
        let emblem = SKSpriteNode(texture: RankArt.emblem(rank),
                                  size: CGSize(width: emblemSide, height: emblemSide))
        emblem.position = CGPoint(x: 0, y: size.height / 2 - 14 - emblemSide / 2)
        emblem.zPosition = 1
        // Ranks above yours, faded: still to come.
        emblem.alpha = reached ? 1 : 0.45
        root.addChild(emblem)

        let name = SKLabelNode()
        name.attributedText = MenuButtonNode.text(rank.title.uppercased(), size: 13, weight: .heavy,
                                                  colour: RenderPalette.menuInk)
        name.verticalAlignmentMode = .center
        name.position = CGPoint(x: 0, y: emblem.position.y - emblemSide / 2 - 12)
        name.zPosition = 2
        root.addChild(name)

        // What it means for a match, wrapped to the card.
        let detail = SKLabelNode()
        let words = NSMutableAttributedString(
            attributedString: MenuButtonNode.text(RankArt.detail(for: rank), size: 10, weight: .semibold,
                                                  colour: SKColor(white: 0, alpha: 0.5)))
        let centred = NSMutableParagraphStyle()
        centred.alignment = .center
        words.addAttribute(.paragraphStyle, value: centred, range: NSRange(location: 0, length: words.length))
        detail.attributedText = words
        detail.numberOfLines = 0
        detail.preferredMaxLayoutWidth = size.width - 16
        detail.horizontalAlignmentMode = .center
        detail.verticalAlignmentMode = .top
        detail.position = CGPoint(x: 0, y: name.position.y - 11)
        detail.zPosition = 2
        root.addChild(detail)

        // YOU on your own, in its colour; where the others start.
        let pillY = -size.height / 2 + 17
        if yours {
            let label = SKLabelNode()
            label.attributedText = MenuButtonNode.text("YOU", size: 9.5, weight: .heavy, colour: .white)
            label.verticalAlignmentMode = .center
            label.zPosition = 1
            let pillWidth = label.frame.width + 22
            let pill = SKShapeNode(path: CGPath(
                roundedRect: CGRect(x: -pillWidth / 2, y: -9, width: pillWidth, height: 18),
                cornerWidth: 9, cornerHeight: 9, transform: nil))
            pill.fillColor = tone.face
            pill.strokeColor = .clear
            pill.position = CGPoint(x: 0, y: pillY)
            pill.zPosition = 2
            pill.addChild(label)
            root.addChild(pill)
        } else {
            let from = SKLabelNode()
            from.attributedText = MenuButtonNode.text(rank.floor == 0 ? "START" : "\(rank.floor) RP",
                                                      size: 10, weight: .heavy,
                                                      colour: SKColor(white: 0, alpha: 0.4))
            from.verticalAlignmentMode = .center
            from.position = CGPoint(x: 0, y: pillY)
            from.zPosition = 2
            root.addChild(from)
        }

        return root
    }

    func tap(at point: CGPoint) {}
}
