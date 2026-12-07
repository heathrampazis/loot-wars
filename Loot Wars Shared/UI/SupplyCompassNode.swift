//
//  SupplyCompassNode.swift
//  Loot Wars
//
//  Arrows on the edge of the screen pointing at supply drops you cannot see.
//
//  One marker per drop: a gold badge with the crate in it and an arrow on the
//  side facing the drop. No countdown here - that lives over the crate itself -
//  but the marker pulses once the drop can be opened.
//  It rides round the edge of the screen as you move, and goes away the moment
//  the drop itself comes into view, where the crate's own badge takes over.
//
//  Knows nothing about the world's geometry: GameScene hands it each drop as an
//  offset from the middle of the screen, in screen points, plus the rectangle the
//  markers may use. Everything here is layout and look.
//

import SpriteKit
import UIKit

final class SupplyCompassNode: SKNode {

    struct Target {
        let id: LootboxID
        /// Where the drop is, relative to the middle of the screen, in points.
        let offset: CGPoint
        /// Whole seconds until it opens, or nil once it can be opened. Only whether
        /// it is open is shown here; the number is drawn over the crate.
        let secondsLeft: Int?
    }

    private final class Marker {
        let root = SKNode()
        let arrow: SKShapeNode
        var open = false

        init(radius: CGFloat) {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: radius + 13, y: 0))
            path.addLine(to: CGPoint(x: radius + 1, y: 9))
            path.addLine(to: CGPoint(x: radius + 1, y: -9))
            path.closeSubpath()
            arrow = SKShapeNode(path: path)
        }
    }

    private var markers: [LootboxID: Marker] = [:]

    private static let radius: CGFloat = 21

    // The 3D supply crate's own picture in a 3D match (Dec 2026).
    private lazy var crate: SKTexture = (Stage3D.wanted ? ToonIcons.supplyCrate() : nil)
        ?? SKTexture(imageNamed: "LootboxGold")

    override init() {
        super.init()
        // Over the buttons, hotbar and sticks (1000), which it runs along the
        // edge past and used to vanish behind. Under every panel - the timer and
        // leaderboard (1045), the quick buy and hints (1050), the shop and chest
        // (1100) - which are there to be read and should win.
        zPosition = 1040
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    /// - Parameter bounds: the part of the screen the markers may sit in, in the
    ///   same space as the offsets. A drop inside it is on screen and needs no
    ///   marker.
    /// - Parameter keepOut: controls and panels they must not sit on - see
    ///   EdgeMarker.
    func update(targets: [Target], bounds: CGRect, avoiding keepOut: [CGRect] = []) {
        let wanted = Set(targets.map(\.id))
        for (id, marker) in markers where !wanted.contains(id) {
            marker.root.removeFromParent()
            markers[id] = nil
        }

        for target in targets {
            let marker = markers[target.id] ?? make(target.id)
            let point = target.offset

            // On screen: the crate is right there, wearing its own countdown.
            guard !bounds.contains(point) else {
                marker.root.isHidden = true
                continue
            }
            marker.root.isHidden = false

            // Along the line from the middle of the screen towards the drop, to
            // wherever that line leaves the rectangle.
            let centre = CGPoint(x: bounds.midX, y: bounds.midY)
            let dx = point.x - centre.x
            let dy = point.y - centre.y
            let halfW = bounds.width / 2
            let halfH = bounds.height / 2
            let scale = min(dx == 0 ? .greatestFiniteMagnitude : halfW / abs(dx),
                            dy == 0 ? .greatestFiniteMagnitude : halfH / abs(dy))

            marker.root.position = EdgeMarker.clear(
                CGPoint(x: centre.x + dx * scale, y: centre.y + dy * scale),
                of: keepOut, radius: SupplyCompassNode.radius + 8, within: bounds)
            marker.arrow.zRotation = atan2(dy, dx)

            setOpen(on: marker, open: target.secondsLeft == nil)
        }
    }

    /// Pulses the marker once its drop can be opened, and stops it if it is not.
    private func setOpen(on marker: Marker, open: Bool) {
        guard open != marker.open else { return }
        marker.open = open

        if open {
            marker.root.run(.repeatForever(.sequence([
                .scale(to: 1.14, duration: 0.35),
                .scale(to: 1, duration: 0.35)
            ])), withKey: "pulse")
        } else {
            marker.root.removeAction(forKey: "pulse")
            marker.root.setScale(1)
        }
    }

    private func make(_ id: LootboxID) -> Marker {
        let radius = SupplyCompassNode.radius
        let marker = Marker(radius: radius)

        // The same see-through black as the hotbar and the other controls, arrow
        // included, so the marker sits with the rest of the interface. The gold
        // crate inside is what says "supply drop".
        marker.arrow.fillColor = SKColor(white: 0, alpha: 0.55)
        marker.arrow.strokeColor = .clear
        marker.root.addChild(marker.arrow)

        let disc = SKShapeNode(circleOfRadius: radius)
        disc.fillColor = SKColor(white: 0, alpha: 0.55)
        disc.strokeColor = .clear
        marker.root.addChild(disc)

        let art = crate.size()
        let width = radius * 1.35
        let icon = SKSpriteNode(texture: crate,
                                size: CGSize(width: width,
                                             height: art.width > 0 ? width * art.height / art.width : width))
        icon.zPosition = 1
        marker.root.addChild(icon)

        // Arrives with a pop, so a new drop off to one side is noticed.
        marker.root.setScale(0.2)
        marker.root.run(.sequence([.scale(to: 1.2, duration: 0.14), .scale(to: 1, duration: 0.1)]))

        addChild(marker.root)
        markers[id] = marker
        return marker
    }
}
