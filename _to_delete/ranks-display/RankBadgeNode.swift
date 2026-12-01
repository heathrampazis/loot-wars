//
//  RankBadgeNode.swift
//  Loot Wars
//
//  Your rank on the title screen (Dec 2026), stacked over the level badge
//  and built the same way - a flat face edged in a darker shade, on a soft
//  drop shadow - in the rank's own colour: its emblem on a tile, the rank's
//  name, and a bar of how far you are to the next one. Tap it for the ranks.
//
//  When a match was walked out of, the points it cost show beside it for a
//  moment as the menu comes up - see Progress.settleWalkout.
//

import SpriteKit
import UIKit

final class RankBadgeNode: SKNode {

    static let size = LevelBadgeNode.size

    private static let edge: CGFloat = 4
    private static let corner: CGFloat = 13
    private static let padding: CGFloat = 8

    /// - Parameter lost: rank points a walked-out match just cost, to show.
    init(lost: Int? = nil) {
        super.init()

        let size = RankBadgeNode.size
        let progress = Rank.progress(forPoints: Prefs.rankPoints)
        let tone = RankArt.tone(for: progress.rank)

        let body = SKNode()
        body.position = CGPoint(x: size.width / 2, y: -size.height / 2)
        addChild(body)

        let parts = ButtonArt.parts(size: size, corner: RankBadgeNode.corner, tone: tone,
                                    edge: RankBadgeNode.edge)
        let shadow = MenuButtonNode.dropShadow(width: size.width, height: size.height,
                                               corner: RankBadgeNode.corner)
        shadow.position = CGPoint(x: 0, y: -parts.depth)
        body.addChild(shadow)
        body.addChild(parts.lip)
        body.addChild(parts.face)

        // The emblem's tile, in the edge colour, with the white shield on it.
        let pad = RankBadgeNode.padding
        let square = size.height - pad * 2
        let tile = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: pad, y: -pad - square, width: square, height: square),
            cornerWidth: 9, cornerHeight: 9, transform: nil))
        tile.fillColor = tone.edge
        tile.strokeColor = .clear
        tile.zPosition = 1
        addChild(tile)

        let icon = SKSpriteNode(texture: RankArt.glyph(progress.rank),
                                size: CGSize(width: square * 0.74, height: square * 0.74))
        icon.position = CGPoint(x: pad + square / 2, y: -size.height / 2)
        icon.zPosition = 2
        addChild(icon)

        let left = pad + square + 10
        let right = size.width - 14

        let title = SKLabelNode()
        title.attributedText = MenuButtonNode.text(progress.rank.title.uppercased(),
                                                   size: 14, weight: .heavy, colour: .white)
        title.horizontalAlignmentMode = .left
        title.verticalAlignmentMode = .center
        title.position = CGPoint(x: left, y: -size.height / 2 + 8)
        title.zPosition = 2
        addChild(title)

        let barY = -size.height / 2 - 10

        // Diamond has no top, so no bar to fill: its points where the bar
        // would be.
        if progress.needed == nil {
            let points = SKLabelNode()
            points.attributedText = MenuButtonNode.text("\(progress.into) RP", size: 12,
                                                        weight: .heavy,
                                                        colour: SKColor(white: 1, alpha: 0.9))
            points.horizontalAlignmentMode = .left
            points.verticalAlignmentMode = .center
            points.position = CGPoint(x: left, y: barY)
            points.zPosition = 2
            addChild(points)
        } else {
            addBar(left: left, right: right, y: barY, tone: tone,
                   share: CGFloat(progress.into) / CGFloat(max(1, progress.needed ?? 1)))
        }

        if let lost, lost != 0 {
            showLoss(lost)
        }
    }

    private func addBar(left: CGFloat, right: CGFloat, y barY: CGFloat,
                        tone: RenderPalette.MenuTone, share: CGFloat) {
        let barHeight: CGFloat = 8
        let barWidth = right - left

        let track = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: left, y: barY - barHeight / 2, width: barWidth, height: barHeight),
            cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
        track.fillColor = tone.edge
        track.strokeColor = .clear
        track.zPosition = 2
        addChild(track)

        if share > 0 {
            let fill = SKShapeNode(path: CGPath(
                roundedRect: CGRect(x: left, y: barY - barHeight / 2,
                                    width: max(barHeight, barWidth * min(1, share)),
                                    height: barHeight),
                cornerWidth: barHeight / 2, cornerHeight: barHeight / 2, transform: nil))
            fill.fillColor = .white
            fill.strokeColor = .clear
            fill.zPosition = 3
            addChild(fill)
        }
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// "-25 RP" on a red pill just right of the badge, for a few seconds.
    private func showLoss(_ points: Int) {
        let size = RankBadgeNode.size
        let label = SKLabelNode()
        label.attributedText = MenuButtonNode.text("\(points) RP", size: 12, weight: .heavy,
                                                   colour: .white)
        label.verticalAlignmentMode = .center
        label.zPosition = 1
        let width = label.frame.width + 18
        let pill = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -width / 2, y: -11, width: width, height: 22),
            cornerWidth: 11, cornerHeight: 11, transform: nil))
        pill.fillColor = RenderPalette.menuDanger.face
        pill.strokeColor = RenderPalette.menuDanger.edge
        pill.lineWidth = 2
        pill.addChild(label)
        pill.position = CGPoint(x: size.width + 10 + width / 2, y: -size.height / 2)
        pill.zPosition = 4
        pill.alpha = 0
        addChild(pill)
        pill.run(.sequence([
            .wait(forDuration: 0.7),
            Motion.eased(.fadeIn(withDuration: 0.25), Motion.cubicOut),
            .wait(forDuration: 3),
            Motion.eased(.fadeOut(withDuration: 0.4), Motion.cubicIn),
            .removeFromParent()
        ]))
    }

    /// The node's origin is its top-left corner.
    func contains(localPoint point: CGPoint) -> Bool {
        let size = RankBadgeNode.size
        return point.x >= -8 && point.x <= size.width + 8
            && point.y <= 8 && point.y >= -size.height - 8
    }

    func press(then done: @escaping () -> Void) {
        run(.sequence([Motion.eased(.scaleX(to: 1.02, y: 0.94, duration: Motion.Time.tap), Motion.cubicOut),
                       .run(done),
                       Motion.pop(to: 1, duration: 0.26, overshoot: 2.4)]))
    }
}
