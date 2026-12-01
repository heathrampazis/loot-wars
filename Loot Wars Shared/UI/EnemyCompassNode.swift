//
//  EnemyCompassNode.swift
//  Loot Wars
//
//  The final battle's markers (Nov 2026): an arrow on the edge of the screen
//  for every opponent still in, once only a few are left. Heath: "At the end
//  of the game it also shouldn't be so difficult to find the players, it
//  should feel like a final battle, where they are hunting you as well."
//
//  The supply compass's shape - a dark disc with an arrow on the side facing
//  them - with a crosshair in the opponent's colour inside, so you can tell
//  them apart at a glance. Gone while they are on screen, and while they are
//  hidden (invisible or in foam), which is the point of hiding. GameScene
//  hands over offsets from the middle of the screen; this is layout and look.
//

import SpriteKit
import UIKit

final class EnemyCompassNode: SKNode {

    struct Target {
        let id: ActorID
        /// Where they are, relative to the middle of the screen, in points.
        let offset: CGPoint
        let colour: SKColor
    }

    private final class Marker {
        let root = SKNode()
        let arrow: SKShapeNode
        let ring: SKShapeNode

        init(radius: CGFloat) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: radius + 11, y: 0))
            path.addLine(to: CGPoint(x: radius + 1, y: 8))
            path.addLine(to: CGPoint(x: radius + 1, y: -8))
            path.closeSubpath()
            arrow = SKShapeNode(path: path)
            ring = SKShapeNode(circleOfRadius: radius)
        }
    }

    private var markers: [ActorID: Marker] = [:]
    private static let radius: CGFloat = 16

    override init() {
        super.init()
        // Just under the supply compass (1040): a drop is the louder thing.
        zPosition = 1039
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameter bounds: where markers may sit, in the offsets' space. An
    ///   opponent inside it is on screen and needs no marker.
    func update(targets: [Target], bounds: CGRect, avoiding keepOut: [CGRect] = []) {
        let wanted = Set(targets.map(\.id))
        for (id, marker) in markers where !wanted.contains(id) {
            marker.root.run(.sequence([.fadeOut(withDuration: 0.2), .removeFromParent()]))
            markers[id] = nil
        }

        for target in targets {
            let marker = markers[target.id] ?? make(target)
            let point = target.offset

            guard !bounds.contains(point) else {
                marker.root.isHidden = true
                continue
            }
            marker.root.isHidden = false

            let centre = CGPoint(x: bounds.midX, y: bounds.midY)
            let dx = point.x - centre.x
            let dy = point.y - centre.y
            let scale = min(dx == 0 ? .greatestFiniteMagnitude : bounds.width / 2 / abs(dx),
                            dy == 0 ? .greatestFiniteMagnitude : bounds.height / 2 / abs(dy))
            marker.root.position = EdgeMarker.clear(
                CGPoint(x: centre.x + dx * scale, y: centre.y + dy * scale),
                of: keepOut, radius: EnemyCompassNode.radius + 8, within: bounds)
            marker.arrow.zRotation = atan2(dy, dx)
        }
    }

    /// All of them away - the match over.
    func clear() {
        for marker in markers.values { marker.root.removeFromParent() }
        markers.removeAll()
    }

    private func make(_ target: Target) -> Marker {
        let radius = EnemyCompassNode.radius
        let marker = Marker(radius: radius)

        marker.arrow.fillColor = target.colour
        marker.arrow.strokeColor = .clear
        marker.root.addChild(marker.arrow)

        marker.ring.fillColor = SKColor(white: 0, alpha: 0.6)
        marker.ring.strokeColor = target.colour
        marker.ring.lineWidth = 2
        marker.root.addChild(marker.ring)

        let mark = SKSpriteNode(texture: Glyphs.crosshair)
        mark.size = CGSize(width: radius * 1.15, height: radius * 1.15)
        mark.color = target.colour
        mark.colorBlendFactor = 1
        mark.zPosition = 1
        marker.root.addChild(mark)

        marker.root.setScale(0.2)
        marker.root.run(.sequence([.scale(to: 1.2, duration: 0.14), .scale(to: 1, duration: 0.1)]))
        addChild(marker.root)
        markers[target.id] = marker
        return marker
    }
}
