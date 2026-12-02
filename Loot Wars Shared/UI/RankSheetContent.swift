//
//  RankSheetContent.swift
//  Loot Wars
//
//  The RANK tab of the profile sheet (Dec 2026), beside the roadmap. Heath:
//  "I want to be able to view more information about rank progression. I
//  want to see ELO, how much ELO to next rank etc... I want to see
//  checkpoints for different ranks".
//
//  Kept simple on purpose (Dec 2026). Heath, on a first version with a full
//  ladder of checkpoints and a points table: "this is like wayyy to difficult
//  to understand, it should be like really simple". Then, on a simpler one:
//  "it lags a bit, and doesnt read the greatest, it should be even easier to
//  understand". So now it is one line of what you are, one bar from your
//  rank's shield to the next one's, how far along, and the one checkpoint
//  that matters. Drawn once into a single picture, the same height as the
//  roadmap so changing tab does not resize the sheet. See Rank for the rules.
//

import SpriteKit
import UIKit

final class RankSheetContent: MenuSheetContent {

    let node = SKNode()

    /// Called when the ROADMAP tab is tapped - see SheetTabs.
    var onTab: ((SheetTab) -> Void)?

    func preferredCardWidth(for screen: CGSize) -> CGFloat? {
        min(screen.width * 0.9, 720)
    }

    func tap(at point: CGPoint) {
        if let tab = SheetTabs.tab(at: point), tab != .rank { onTab?(tab) }
    }

    /// What the page was last drawn for - kept rather than rebuilt when
    /// nothing has changed, like the roadmap.
    private var laidOutFor: (width: CGFloat, points: Int, best: Int)?

    func layOut(width: CGFloat, maxHeight: CGFloat) -> CGFloat {
        let points = Prefs.rankPoints
        let best = Prefs.rankBest
        if let last = laidOutFor, last.width == width, last.points == points, last.best == best,
           !node.children.isEmpty {
            return RoadmapSheetContent.pageHeight
        }
        laidOutFor = (width, points, best)
        node.removeAllChildren()

        // Everything in one picture: a few shapes and labels re-drawn every
        // frame while the sheet fades and pops is what stuttered.
        let flat = SKEffectNode()
        flat.shouldRasterize = true
        node.addChild(flat)
        flat.addChild(SheetTabs.make(selected: .rank))

        let rank = Rank.rank(forPoints: points)
        let tone = RankArt.tone(for: rank)
        let safe = Rank.floor(forBest: best)
        let from = rank.floor
        let to = rank.next?.floor ?? Rank.maxPoints
        let ink = RenderPalette.menuInk
        let top = -SheetTabs.height

        // MARK: What you are

        let title = SKLabelNode()
        title.attributedText = MenuButtonNode.text(rank.title.uppercased(), size: 26, weight: .heavy,
                                                   colour: tone.edge)
        title.verticalAlignmentMode = .center
        title.position = CGPoint(x: 0, y: top - 22)
        flat.addChild(title)

        // MARK: From this shield to the next

        let rowY = top - 76
        let tileSide: CGFloat = 50
        let barWidth = min(300, width - tileSide * 2 - 60)
        let barHeight: CGFloat = 18
        let spread = barWidth / 2 + 14 + tileSide / 2

        flat.addChild(tile(for: rank, side: tileSide, at: CGPoint(x: -spread, y: rowY), faded: false))
        if let next = rank.next {
            flat.addChild(tile(for: next, side: tileSide, at: CGPoint(x: spread, y: rowY), faded: true))
        } else {
            // The top rank: the end of the bar is the top of the ladder.
            let cap = SKLabelNode()
            cap.attributedText = MenuButtonNode.text("MAX", size: 15, weight: .heavy,
                                                     colour: SKColor(white: 0, alpha: 0.4))
            cap.verticalAlignmentMode = .center
            cap.position = CGPoint(x: spread, y: rowY)
            flat.addChild(cap)
        }

        let track = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -barWidth / 2, y: rowY - barHeight / 2, width: barWidth, height: barHeight),
            cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
        track.fillColor = SKColor(white: 0.88, alpha: 1)
        track.strokeColor = .clear
        flat.addChild(track)

        let share = CGFloat(points - from) / CGFloat(max(1, to - from))
        if share > 0 {
            let fill = SKShapeNode(path: CGPath(
                roundedRect: CGRect(x: -barWidth / 2, y: rowY - barHeight / 2,
                                    width: max(barHeight, barWidth * min(1, share)), height: barHeight),
                cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
            fill.fillColor = tone.face
            fill.strokeColor = .clear
            flat.addChild(fill)
        }
        flat.addChild(BarArt.border(CGRect(x: -barWidth / 2, y: rowY - barHeight / 2,
                                           width: barWidth, height: barHeight),
                                    corner: barHeight / 2, width: 3))

        // MARK: How far along

        let score = SKLabelNode()
        score.attributedText = MenuButtonNode.text("\(points) / \(to) ELO", size: 17, weight: .heavy,
                                                   colour: ink)
        score.verticalAlignmentMode = .center
        score.position = CGPoint(x: 0, y: rowY - 44)
        flat.addChild(score)

        let toGo = SKLabelNode()
        let toGoText: String
        if let next = rank.next {
            toGoText = "Win matches to reach \(next.title)"
        } else {
            toGoText = points < Rank.maxPoints ? "You're in the top rank" : "You've reached the top"
        }
        toGo.attributedText = MenuButtonNode.text(toGoText, size: 14, weight: .bold,
                                                  colour: SKColor(white: 0, alpha: 0.6))
        toGo.verticalAlignmentMode = .center
        toGo.position = CGPoint(x: 0, y: rowY - 68)
        flat.addChild(toGo)

        // MARK: The one checkpoint that matters

        let safeLine = SKLabelNode()
        safeLine.attributedText = MenuButtonNode.text(
            safe > 0 ? "You can't drop below \(safe)" : "Reach \(Rank.checkpointEvery) and you can't drop below it",
            size: 14, weight: .heavy, colour: RenderPalette.menuPlay.edge)
        safeLine.verticalAlignmentMode = .center
        safeLine.position = CGPoint(x: 0, y: rowY - 100)
        flat.addChild(safeLine)

        return RoadmapSheetContent.pageHeight
    }

    /// A rank's shield on a tile of its colour.
    private func tile(for rank: Rank, side: CGFloat, at centre: CGPoint, faded: Bool) -> SKNode {
        let colours = RankArt.tone(for: rank)
        let root = SKNode()
        root.position = centre
        root.alpha = faded ? 0.45 : 1
        let box = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -side / 2, y: -side / 2, width: side, height: side),
            cornerWidth: 12, cornerHeight: 12, transform: nil))
        box.fillColor = colours.face
        box.strokeColor = colours.edge
        box.lineWidth = 3
        root.addChild(box)
        let mark = SKSpriteNode(texture: RankArt.glyph(rank), size: CGSize(width: side * 0.66, height: side * 0.66))
        mark.zPosition = 1
        root.addChild(mark)
        return root
    }
}
