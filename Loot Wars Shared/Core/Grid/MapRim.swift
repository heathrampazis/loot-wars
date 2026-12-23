//
//  MapRim.swift
//  Loot Wars
//
//  The edge of a round map (Dec 2026). Heath: "Instead of the world border,
//  utilise the mist around the map. Instead of it being square as well, utilise
//  a circular map ... as well as the big mountain."
//
//  The tiles are still a square grid; the ones outside the circle are stone, so
//  nothing is ever placed, dropped or built out there. WALKING does not use
//  those tiles - a circle made of squares catches your shoulder on every step -
//  it uses the true circle, and the true foot of the mountain, so you slide
//  along both (see TileMap.keptInside).
//
//  A map without a rim (How to Play's little pictures) is square, as before.
//

import Foundation

/// The big mountain, standing on the edge somewhere in the northern half: an
/// oval you cannot walk through. North on purpose - the camera looks north from above, so it
/// rises away from the fighting and never stands in front of it.
struct Mountain: Equatable, Codable {
    let centre: Vec2

    /// Half its width and depth at the foot, in tiles.
    static let halfWidth: Double = 9.6
    static let halfDepth: Double = 6.1
    /// Room left between a figure and the rock, so no shoulder goes into it.
    static let berth: Double = 0.2

    /// How far out a point is, as a share of the way to the rock's face: under
    /// 1 is inside it. The face is not a plain oval - it bulges in and out, and
    /// this is the drawn one's own line (ToonMountain's lowest tier: `lobe`
    /// with a turn of 1 and 0.3 of the lobes, and the 1.05 its foot sticks
    /// out). A plain oval let you walk up to a tile into the bulges (Dec 2026:
    /// "the player can sometimes feel like it walks into the mountain").
    func share(at point: Vec2, grownBy grow: Double = 0) -> Double {
        let x = (point.x - centre.x) / (Mountain.halfWidth + grow)
        let y = (point.y - centre.y) / (Mountain.halfDepth + grow)
        let angle = atan2(-y, x)
        let two: Double = 0.09 * sin(2 * angle + 1)
        let three: Double = 0.08 * sin(3 * angle + 1.7)
        let five: Double = 0.045 * sin(5 * angle + 2.3)
        let face: Double = 1.05 * (1 + 0.3 * (two + three + five))
        return (x * x + y * y).squareRoot() / face
    }

    /// Whether a point is on the mountain, or within `grow` tiles of it.
    func contains(_ point: Vec2, grownBy grow: Double = 0) -> Bool {
        share(at: point, grownBy: grow) < 1
    }

    /// About how far a point is from the rock: negative inside it.
    func room(at point: Vec2) -> Double {
        let share = self.share(at: point)
        guard share > 0.0001 else { return -Mountain.halfDepth }
        return (point - centre).length * (1 - 1 / share)
    }
}

/// The spot on the beach with the parasol and the lighthouse: which way it is
/// from the middle of the map. Picked for its room - away from the mountain, the
/// river's mouths and every base. Here rather than with the look because a rare
/// crate comes there, fog or sea.
struct Cove: Equatable, Codable {
    let angle: Double
    /// Which side of it the lighthouse is on: 1 is anticlockwise.
    let side: Double

    /// The lighthouse is this far round from the cove.
    static let lightTurn: Double = 0.27

    static func pick(on rim: MapRim, river: River?, claims: [BaseClaim]) -> Cove {
        let hill = rim.mountain.map { ($0.centre - rim.centre).angle } ?? Double.pi / 2
        func fromHill(_ angle: Double) -> Double {
            let turn = abs(angle - hill).truncatingRemainder(dividingBy: 2 * Double.pi)
            return min(turn, 2 * Double.pi - turn)
        }
        func dry(_ angle: Double) -> Double {
            river?.shape.depth(at: rim.centre + Vec2.fromAngle(angle) * (rim.radius + 1)) ?? 12
        }
        var best = Cove(angle: hill + Double.pi, side: 1), bestScore = -Double.infinity
        for step in 0..<72 {
            let angle = Double(step) / 72 * 2 * Double.pi
            guard fromHill(angle) > 0.7 else { continue }
            let spot = rim.centre + Vec2.fromAngle(angle) * (rim.radius - 3)
            var room = 7.0
            for claim in claims {
                let half = Double(claim.size) / 2
                let away = spot - Vec2(x: Double(claim.origin.col) + half, y: Double(claim.origin.row) + half)
                let gap = Vec2(x: max(abs(away.x) - half, 0), y: max(abs(away.y) - half, 0))
                room = min(room, gap.length)
            }
            for way in [1.0, -1.0] {
                let light = angle + way * lightTurn
                guard fromHill(light) > 0.6 else { continue }
                let water: Double = min(dry(angle), 9) + 0.6 * min(dry(light), 5)
                let north: Double = 2.5 * sin(angle)      // it shows more of itself there
                let score: Double = room + water + north
                if score > bestScore { best = Cove(angle: angle, side: way); bestScore = score }
            }
        }
        return best
    }

    /// A spot at the cove: `out` tiles past the edge you can walk to, and
    /// `along` the shore from its middle, towards the lighthouse.
    func spot(on rim: MapRim, out: Double, along: Double) -> Vec2 {
        rim.centre + Vec2.fromAngle(angle + side * along / rim.radius) * (rim.radius + out)
    }
}

struct MapRim: Equatable, Codable {
    let centre: Vec2
    let radius: Double
    let mountain: Mountain?
    /// The beach spot (Dec 2026) - see Cove. Set once the bases and the river are
    /// down.
    var cove: Cove? = nil

    /// How much open ground there is between a point and the edge - the mist
    /// or the mountain, whichever is nearer. Negative outside.
    func room(at point: Vec2) -> Double {
        let edge = radius - (point - centre).length
        guard let mountain else { return edge }
        return min(edge, mountain.room(at: point))
    }

    /// The same point, moved the least it takes to be `reach` tiles clear of
    /// the mist and the mountain. A couple of passes, because in the corner
    /// between the two, leaving one can step into the other.
    func keptInside(_ point: Vec2, by reach: Double) -> Vec2 {
        var spot = point
        for _ in 0..<4 {
            var moved = false
            let out = spot - centre
            let distance = out.length
            let limit = radius - reach
            if distance > limit, distance > 0.0001 {
                spot = centre + out * (limit / distance)
                moved = true
            }
            if let mountain {
                let gap = reach + Mountain.berth
                let share = mountain.share(at: spot, grownBy: gap)
                if share < 1 {
                    if share > 0.0001 {
                        spot = mountain.centre + (spot - mountain.centre) * (1.0001 / share)
                    } else {
                        spot = Vec2(x: mountain.centre.x, y: mountain.centre.y - Mountain.halfDepth - gap)
                    }
                    moved = true
                }
            }
            if !moved { break }
        }
        return spot
    }
}

extension TileMap {

    /// How near the edge a tile's middle may be and still be open ground.
    static let rimTile: Double = 0.3

    /// How far a crate stands off the edge, so there is room to walk round it.
    static let crateRoom: Double = 1.3

    /// Whether this tile is the edge of a round map: out in the mist, or the
    /// mountain. Always false on a square one.
    func isRim(_ point: GridPoint) -> Bool {
        guard let rim else { return false }
        return rim.room(at: point.center) < TileMap.rimTile
    }

    /// Open ground between a point and the edge, in tiles, for either shape.
    func room(at point: Vec2) -> Double {
        if let rim { return rim.room(at: point) }
        // A square map's edge never kept a crate off it, and still does not.
        let across = min(point.x, Double(width) - point.x), up = min(point.y, Double(height) - point.y)
        return min(across, up)
    }

    /// Keeps somebody on a round map. A square one is kept in by its stone.
    func keptInside(_ point: Vec2, by reach: Double) -> Vec2 {
        rim?.keptInside(point, by: reach) ?? point
    }
}
