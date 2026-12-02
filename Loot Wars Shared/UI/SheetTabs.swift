//
//  SheetTabs.swift
//  Loot Wars
//
//  ROADMAP | RANK across the top of the profile sheet (Dec 2026): the page
//  behind the level badge, which now holds your rank as well as your level.
//  Heath: "I want to be able to view more information about rank progression"
//  - tap the profile badge, and the rank is the second tab.
//
//  Two pills on a soft track, the chosen one filled. Each page draws the row
//  at its own top and asks it which tab a tap landed on.
//

import SpriteKit
import UIKit

enum SheetTab: Int, CaseIterable {
    case roadmap, rank

    var title: String {
        switch self {
        case .roadmap: return "ROADMAP"
        case .rank:    return "RANK"
        }
    }
}

enum SheetTabs {

    /// The room the row takes at the top of a page, gap below included.
    static let height: CGFloat = 46

    private static let pillSize = CGSize(width: 120, height: 32)
    private static let inset: CGFloat = 3

    /// Draws the row, centred at the top of a page.
    static func make(selected: SheetTab) -> SKNode {
        let root = SKNode()
        let count = CGFloat(SheetTab.allCases.count)
        let trackWidth = pillSize.width * count + inset * 2
        let trackHeight = pillSize.height + inset * 2
        let centreY = -trackHeight / 2 - 2

        let track = SKShapeNode(path: CGPath(
            roundedRect: CGRect(x: -trackWidth / 2, y: centreY - trackHeight / 2,
                                width: trackWidth, height: trackHeight),
            cornerWidth: trackHeight / 2, cornerHeight: trackHeight / 2, transform: nil))
        track.fillColor = SKColor(white: 0.9, alpha: 1)
        track.strokeColor = .clear
        root.addChild(track)

        for tab in SheetTab.allCases {
            let x = centre(of: tab)
            let chosen = tab == selected
            if chosen {
                let pill = SKShapeNode(path: CGPath(
                    roundedRect: CGRect(x: x - pillSize.width / 2, y: centreY - pillSize.height / 2,
                                        width: pillSize.width, height: pillSize.height),
                    cornerWidth: pillSize.height / 2, cornerHeight: pillSize.height / 2, transform: nil))
                pill.fillColor = .white
                pill.strokeColor = SKColor(white: 0.8, alpha: 1)
                pill.lineWidth = 1.5
                pill.zPosition = 1
                root.addChild(pill)
            }
            let label = SKLabelNode()
            label.attributedText = MenuButtonNode.text(tab.title, size: 13, weight: .heavy,
                                                       colour: chosen ? RenderPalette.menuInk
                                                                      : SKColor(white: 0, alpha: 0.42))
            label.verticalAlignmentMode = .center
            label.position = CGPoint(x: x, y: centreY)
            label.zPosition = 2
            root.addChild(label)
        }
        return root
    }

    /// The tab under a point in the page's space, if any.
    static func tab(at point: CGPoint) -> SheetTab? {
        let trackHeight = pillSize.height + inset * 2
        guard point.y <= 0, point.y >= -trackHeight - 6 else { return nil }
        return SheetTab.allCases.first { abs(point.x - centre(of: $0)) <= pillSize.width / 2 }
    }

    private static func centre(of tab: SheetTab) -> CGFloat {
        let count = CGFloat(SheetTab.allCases.count)
        return (CGFloat(tab.rawValue) - (count - 1) / 2) * pillSize.width
    }
}
