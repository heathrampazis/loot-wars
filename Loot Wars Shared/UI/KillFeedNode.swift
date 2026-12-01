//
//  KillFeedNode.swift
//  Loot Wars
//
//  A small elimination feed under the shop button, top left (Nov 2026). It
//  started in the top right, over the leaderboard; Heath: "it needs to be next
//  to the shop button if anything or under it... it can be slightly smaller
//  too". Heath, when it was first asked for:
//  "There are too many alerts in the game, it is becoming too overwhelming
//  for the player... Maybe there could be a small elimination feed or
//  something?"
//
//  What used to arrive as hints across the middle of the screen - RED IS OUT,
//  BLUE LOST THEIR FLAG - now comes in here, one quiet line each, along with
//  every elimination on the map: who, a crosshair, whom, in their colours,
//  with OUT on the end when that was their last life, and a flag in place of
//  the crosshair for a flag taken. Newest at the top, at most three, each
//  sliding in from the left edge and fading after a few seconds. Your own
//  lines sit on a slightly stronger plate. GameScene moves it down out of the
//  way while the quick buy offer is showing under the shop button.
//

import SpriteKit
import UIKit

final class KillFeedNode: SKNode {

    enum Kind {
        case elimination
        case knockout
        case flag
    }

    private static let rowHeight: CGFloat = 18
    private static let gap: CGFloat = 3
    private static let maxRows = 3
    private static let life: TimeInterval = 4.5
    private static let nameSize: CGFloat = 9.5

    /// How tall the feed is at its fullest - for laying out round it.
    static var fullHeight: CGFloat { CGFloat(maxRows) * (rowHeight + gap) - gap }

    private var rows: [SKNode] = []

    override init() {
        super.init()
        zPosition = 1050
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// One line. `actor` is who did it - nil for a trap, gas or a turret.
    func add(actor: (name: String, colour: SKColor)?,
             victim: (name: String, colour: SKColor),
             kind: Kind, mine: Bool) {
        let row = makeRow(actor: actor, victim: victim, kind: kind, mine: mine)
        addChild(row)
        rows.insert(row, at: 0)

        // Everything already here steps down a line.
        for (index, old) in rows.enumerated() where index > 0 {
            old.run(Motion.eased(.moveTo(y: y(for: index), duration: 0.2), Motion.cubicOut),
                    withKey: "slot")
        }
        while rows.count > KillFeedNode.maxRows {
            let gone = rows.removeLast()
            gone.removeAllActions()
            gone.run(.sequence([Motion.eased(.fadeOut(withDuration: 0.15), Motion.cubicIn),
                                .removeFromParent()]))
        }

        // In from the edge, then away after a while.
        row.position = CGPoint(x: -24, y: y(for: 0))
        row.alpha = 0
        row.run(.group([Motion.eased(.moveTo(x: 0, duration: 0.24), Motion.cubicOut),
                        Motion.eased(.fadeIn(withDuration: 0.18), Motion.cubicOut)]))
        row.run(.sequence([
            .wait(forDuration: KillFeedNode.life),
            Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicIn),
            .run { [weak self, weak row] in
                guard let self, let row else { return }
                self.rows.removeAll { $0 === row }
            },
            .removeFromParent()
        ]), withKey: "life")
    }

    /// Clears it - the match ending.
    func dismiss() {
        run(Motion.eased(.fadeOut(withDuration: 0.25), Motion.cubicIn))
    }

    private func y(for slot: Int) -> CGFloat {
        -KillFeedNode.rowHeight / 2 - CGFloat(slot) * (KillFeedNode.rowHeight + KillFeedNode.gap)
    }

    /// Laid out left to right from x = 0, which is the left edge under the
    /// shop button.
    private func makeRow(actor: (name: String, colour: SKColor)?,
                         victim: (name: String, colour: SKColor),
                         kind: Kind, mine: Bool) -> SKNode {
        let row = SKNode()
        let padding: CGFloat = 7
        let spacing: CGFloat = 5
        var pieces: [SKNode] = []
        var widths: [CGFloat] = []

        func label(_ text: String, _ colour: SKColor) {
            let words = SKLabelNode()
            words.attributedText = MenuButtonNode.text(text.uppercased(), size: KillFeedNode.nameSize,
                                                       weight: .heavy, colour: colour)
            words.verticalAlignmentMode = .center
            words.horizontalAlignmentMode = .left
            pieces.append(words)
            widths.append(words.frame.width)
        }

        if let actor { label(actor.name, actor.colour) }

        let icon = SKSpriteNode(texture: kind == .flag ? Glyphs.flag : Glyphs.crosshair)
        let side: CGFloat = 10
        icon.size = CGSize(width: side, height: side)
        icon.color = .white
        icon.colorBlendFactor = 1
        icon.alpha = 0.9
        icon.anchorPoint = CGPoint(x: 0, y: 0.5)
        pieces.append(icon)
        widths.append(side)

        label(victim.name, victim.colour)

        if kind == .knockout {
            label("OUT", SKColor(white: 1, alpha: 0.7))
        }

        let total = widths.reduce(0, +) + spacing * CGFloat(widths.count - 1) + padding * 2
        let plate = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: 0, y: -KillFeedNode.rowHeight / 2,
                                width: total, height: KillFeedNode.rowHeight),
            cornerWidth: KillFeedNode.rowHeight / 2, cornerHeight: KillFeedNode.rowHeight / 2,
            transform: nil))
        plate.fillColor = SKColor(white: 0, alpha: mine ? 0.62 : 0.45)
        plate.strokeColor = mine ? SKColor(white: 1, alpha: 0.28) : .clear
        plate.lineWidth = 1
        row.addChild(plate)

        var x = padding
        for (piece, width) in zip(pieces, widths) {
            piece.position = CGPoint(x: x, y: 0)
            piece.zPosition = 1
            row.addChild(piece)
            x += width + spacing
        }
        return row
    }
}
