//
//  RankArt.swift
//  Loot Wars
//
//  How a rank looks (Dec 2026) - see Rank. Its colour, which the menu's level
//  badge wears, and a white shield with a mark cut out of it for the badge's
//  tile: one, two and three chevrons for Bronze, Silver and Gold, a star for
//  Platinum - so the four tell apart without the colour. Flat - no shine, no
//  gradient.
//

import SpriteKit
import UIKit

enum RankArt {

    static func tone(for rank: Rank) -> RenderPalette.MenuTone {
        switch rank {
        case .bronze:   return RenderPalette.rankBronze
        case .silver:   return RenderPalette.rankSilver
        case .gold:     return RenderPalette.rankGold
        case .platinum: return RenderPalette.rankPlatinum
        }
    }

    static func glyph(_ rank: Rank) -> SKTexture {
        if let held = glyphs[rank] { return held }
        let texture = draw(rank)
        glyphs[rank] = texture
        return texture
    }

    private static var glyphs: [Rank: SKTexture] = [:]

    // MARK: - Drawing

    private static let side: CGFloat = 128

    /// The shield, in image space (top-down): a flat top with rounded
    /// corners, straight sides, and curving in to a point.
    private static func shield(inset: CGFloat) -> UIBezierPath {
        let s = side
        let left = s * 0.14 + inset, right = s * 0.86 - inset
        let top = s * 0.08 + inset, shoulder = s * 0.5
        let point = CGPoint(x: s / 2, y: s * 0.94 - inset * 1.4)
        let corner = s * 0.1
        let path = UIBezierPath()
        path.move(to: CGPoint(x: left, y: top + corner))
        path.addQuadCurve(to: CGPoint(x: left + corner, y: top), controlPoint: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: right - corner, y: top))
        path.addQuadCurve(to: CGPoint(x: right, y: top + corner), controlPoint: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: right, y: shoulder))
        path.addQuadCurve(to: point, controlPoint: CGPoint(x: right, y: s * 0.78))
        path.addQuadCurve(to: CGPoint(x: left, y: shoulder), controlPoint: CGPoint(x: left, y: s * 0.78))
        path.close()
        return path
    }

    /// The white mark in the middle of the shield.
    private static func mark(for rank: Rank) -> UIBezierPath {
        let s = side
        let cx = s / 2
        switch rank {
        case .bronze, .silver, .gold:
            let count = rank.rawValue + 1
            let width = s * 0.42, depth = s * 0.13, thick = s * 0.085, gap = s * 0.035
            let block = CGFloat(count) * thick + CGFloat(count - 1) * gap + depth
            var y = s * 0.47 - block / 2
            let path = UIBezierPath()
            for _ in 0..<count {
                // A chevron pointing up: two strokes meeting in a peak.
                path.move(to: CGPoint(x: cx - width / 2, y: y + depth))
                path.addLine(to: CGPoint(x: cx, y: y))
                path.addLine(to: CGPoint(x: cx + width / 2, y: y + depth))
                path.addLine(to: CGPoint(x: cx + width / 2, y: y + depth + thick))
                path.addLine(to: CGPoint(x: cx, y: y + thick))
                path.addLine(to: CGPoint(x: cx - width / 2, y: y + depth + thick))
                path.close()
                y += thick + gap
            }
            return path
        case .platinum:
            let path = UIBezierPath()
            let centre = CGPoint(x: cx, y: s * 0.46)
            let outer = s * 0.22, inner = s * 0.095
            for index in 0..<10 {
                let radius = index % 2 == 0 ? outer : inner
                let angle = -CGFloat.pi / 2 + CGFloat(index) * .pi / 5
                let point = CGPoint(x: centre.x + cos(angle) * radius, y: centre.y + sin(angle) * radius)
                if index == 0 { path.move(to: point) } else { path.addLine(to: point) }
            }
            path.close()
            return path
        }
    }

    private static func draw(_ rank: Rank) -> SKTexture {
        let format = UIGraphicsImageRendererFormat.default()
        format.opaque = false
        let image = UIGraphicsImageRenderer(size: CGSize(width: side, height: side), format: format)
            .image { context in
                UIColor.white.setFill()
                shield(inset: 0).fill()
                context.cgContext.setBlendMode(.clear)
                mark(for: rank).fill()
            }
        return SKTexture(image: image)
    }
}
