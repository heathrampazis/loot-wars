//
//  River.swift
//  Loot Wars
//
//  A river across the map with two bridges (Dec 2026, back again, kept simple:
//  "i want to add the river too"). It runs edge to edge between the bases -
//  well clear of every one - on a different course each match. Water stops
//  you walking but not shooting: shots, throws and blasts carry over it. You
//  cross on the bridges, which are ordinary ground. Never through the snow:
//  any snow it touches swaps places with the biggest dry patch it does not.
//
//  Drawn from its own generator, so the rest of the map draws the numbers it
//  always did.
//

import Foundation

/// A straight deck across the water, bank to bank, two tiles wide.
struct Bridge: Equatable {
    let centre: Vec2
    /// The way across, a unit step along x or y.
    let along: Vec2
    /// Its length across the water, and its width, in tiles.
    let length: Double
    let width: Double
    /// The deck's tiles - ground where the water was.
    let tiles: [GridPoint]

    func contains(_ point: Vec2) -> Bool {
        let d = point - centre
        let on = d.x * along.x + d.y * along.y
        let side = -d.x * along.y + d.y * along.x
        return abs(on) <= length / 2 + 0.2 && abs(side) <= width / 2
    }

    /// Just off each end, on dry ground.
    var ends: (Vec2, Vec2) {
        let reach = length / 2 + 0.8
        return (centre - along * reach, centre + along * reach)
    }
}

struct River {
    /// The middle of the water, from one edge of the map to the other.
    let course: [Vec2]
    let water: Set<GridPoint>
    let bridges: [Bridge]
    /// Where nothing else is put: the water, a tile of bank, the decks and
    /// the ground just off each end of a bridge.
    let keepClear: Set<GridPoint>

    /// Half the river's width: a tile is water when its middle is within
    /// this of the course - about two to three tiles wide.
    static let halfWidth = 1.15
    static let bridgeCount = 2
    /// Tiles kept between the course and any base, tried in turn. The bases
    /// stand in a ring with narrow gaps, so this cannot be generous (Dec
    /// 2026: at 4 and 3 no course fitted and the river never appeared).
    /// Dec 2026: 3 tried first now, for more room round the bases.
    static let baseGaps = [3, 2, 1]
    /// Tiles kept between a bridge and any base, tried in turn (Dec 2026:
    /// "make sure bridges etc dont spawn too close to bases so there is
    /// enough room and space").
    static let bridgeBaseGaps = [6, 4]

    func bridge(at point: Vec2) -> Bridge? {
        bridges.first { $0.contains(point) }
    }

    /// Whether a straight walk from one point to another goes into the water.
    func crosses(from a: Vec2, to b: Vec2) -> Bool {
        let span = b - a
        let steps = max(1, Int((span.length / 0.4).rounded(.up)))
        for step in 0...steps {
            let point = a + span * (Double(step) / Double(steps))
            if water.contains(GridPoint(containing: point)) { return true }
        }
        return false
    }
}

enum RiverFactory {

    private static let attempts = 12

    /// Lays a river into the map round the bases already placed, and moves
    /// any snow out of its way. Nil - and nothing changed - when no course
    /// works.
    static func make(in map: inout TileMap, around claims: [TeamID: BaseClaim],
                     biomes: inout BiomeMap, seed: UInt64) -> River? {
        guard GameConfig.River.enabled else { return nil }
        var rng = SeededRandom(seed: seed ^ 0x51CE_A77E_0F10_E5ED)
        let width = map.width, height = map.height

        // A smooth, lumpy cost over the map, so the cheapest way across winds.
        let cell = 6
        let knotsWide = width / cell + 2, knotsHigh = height / cell + 2
        var knots: [Double] = []
        for _ in 0..<(knotsWide * knotsHigh) { knots.append(Double.random(in: 0...1, using: &rng)) }
        func lump(_ col: Int, _ row: Int) -> Double {
            let fx = Double(col) / Double(cell), fy = Double(row) / Double(cell)
            let x0 = min(knotsWide - 2, Int(fx)), y0 = min(knotsHigh - 2, Int(fy))
            let tx = fx - Double(x0), ty = fy - Double(y0)
            let sx = tx * tx * (3 - 2 * tx), sy = ty * ty * (3 - 2 * ty)
            let a = knots[y0 * knotsWide + x0], b = knots[y0 * knotsWide + x0 + 1]
            let c = knots[(y0 + 1) * knotsWide + x0], d = knots[(y0 + 1) * knotsWide + x0 + 1]
            return (a + (b - a) * sx) + ((c + (d - c) * sx) - (a + (b - a) * sx)) * sy
        }

        for gap in River.baseGaps {
            func banned(_ col: Int, _ row: Int) -> Bool {
                claims.values.contains { $0.isNear(GridPoint(col: col, row: row), within: gap) }
            }
            for _ in 0..<attempts {
                let flowsAcross = Bool.random(using: &rng)
                let span = flowsAcross ? height : width
                let start = Int.random(in: (span / 4)...(span * 3 / 4), using: &rng)
                let end = Int.random(in: (span / 4)...(span * 3 / 4), using: &rng)
                let from = flowsAcross ? GridPoint(col: 1, row: start) : GridPoint(col: start, row: 1)
                let to = flowsAcross ? GridPoint(col: width - 2, row: end) : GridPoint(col: end, row: height - 2)
                guard !banned(from.col, from.row), !banned(to.col, to.row),
                      let path = cheapestPath(from: from, to: to, width: width, height: height,
                                              flowsAcross: flowsAcross, banned: banned, cost: lump) else { continue }
                let course = smooth(path, flowsAcross: flowsAcross, width: width, height: height)
                var water = Set<GridPoint>()
                for row in 1..<(height - 1) {
                    for col in 1..<(width - 1) {
                        let tile = GridPoint(col: col, row: row)
                        guard map[tile] == .floor else { continue }
                        if distance(from: tile.center, to: course) <= River.halfWidth { water.insert(tile) }
                    }
                }
                // No water touching a base - a tile of ground between, at least.
                guard !water.isEmpty,
                      !claims.values.contains(where: { claim in water.contains { claim.isNear($0, within: gap - 1) } })
                else { continue }
                if let river = finish(course: course, water: water, in: &map, claims: claims, rng: &rng) {
                    keepSnowDry(&biomes, around: river)
                    return river
                }
            }
        }
        return nil
    }

    /// Bridges, a check that all the dry ground still joins up, then the
    /// water into the map. Nil if any of that fails.
    private static func finish(course: [Vec2], water planned: Set<GridPoint>, in map: inout TileMap,
                               claims: [TeamID: BaseClaim], rng: inout SeededRandom) -> River? {
        let width = map.width, height = map.height
        var water = planned

        var lengths: [Double] = [0]
        for index in 1..<course.count {
            lengths.append(lengths[index - 1] + (course[index] - course[index - 1]).length)
        }
        let total = max(0.001, lengths[lengths.count - 1])
        var bridges: [Bridge] = []
        for number in 0..<River.bridgeCount {
            let aim = (Double(number) + 1) / Double(River.bridgeCount + 1)
                + Double.random(in: -0.06...0.06, using: &rng)
            var best: (score: Double, bridge: Bridge)?
            for (needed, room) in River.bridgeBaseGaps.flatMap({ room in [(0.9, room), (0.75, room)] }) where best == nil {
                for index in 1..<(course.count - 1) {
                    let share = lengths[index] / total
                    guard abs(share - aim) < 0.16 else { continue }
                    let point = course[index]
                    let tangent = (course[index + 1] - course[index - 1]).normalized()
                    let straight = max(abs(tangent.x), abs(tangent.y))
                    guard straight > needed,
                          let bridge = deck(at: point, flowsAlongX: abs(tangent.x) >= abs(tangent.y),
                                            water: water, map: map, claims: claims),
                          bridges.allSatisfy({ ($0.centre - bridge.centre).length > 8 }),
                          !claims.values.contains(where: { claim in bridge.tiles.contains { claim.isNear($0, within: room) } })
                    else { continue }
                    let score = straight - abs(share - aim)
                    if best == nil || score > best!.score { best = (score, bridge) }
                }
            }
            if let found = best?.bridge { bridges.append(found) }
        }
        guard !bridges.isEmpty else { return nil }
        for bridge in bridges {
            for tile in bridge.tiles { water.remove(tile) }
        }

        // Every bit of dry ground still reaches every other.
        var dry = 0
        var first: GridPoint?
        for row in 1..<(height - 1) {
            for col in 1..<(width - 1) {
                let tile = GridPoint(col: col, row: row)
                guard map[tile] == .floor, !water.contains(tile) else { continue }
                dry += 1
                if first == nil { first = tile }
            }
        }
        guard let origin = first else { return nil }
        var seen: Set<GridPoint> = [origin]
        var frontier = [origin]
        while let tile = frontier.popLast() {
            for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                let next = GridPoint(col: tile.col + dx, row: tile.row + dy)
                guard next.col >= 1, next.col <= width - 2, next.row >= 1, next.row <= height - 2,
                      map[next] == .floor, !water.contains(next), !seen.contains(next) else { continue }
                seen.insert(next)
                frontier.append(next)
            }
        }
        guard seen.count == dry else { return nil }

        var keepClear = Set<GridPoint>()
        for tile in water {
            for dy in -1...1 {
                for dx in -1...1 { keepClear.insert(GridPoint(col: tile.col + dx, row: tile.row + dy)) }
            }
        }
        for bridge in bridges {
            for tile in bridge.tiles {
                keepClear.insert(tile)
                for step in 1...2 {
                    let push = Int(bridge.along.x.rounded()) * step, lift = Int(bridge.along.y.rounded()) * step
                    keepClear.insert(GridPoint(col: tile.col + push, row: tile.row + lift))
                    keepClear.insert(GridPoint(col: tile.col - push, row: tile.row - lift))
                }
            }
        }
        for tile in water { map[tile] = .water }
        return River(course: course, water: water, bridges: bridges, keepClear: keepClear)
    }

    /// Never a river through the snow: any snow patch the river or its bank
    /// touches becomes what the biggest dry patch was, and that patch becomes
    /// the snow - so the map keeps its snow.
    private static func keepSnowDry(_ biomes: inout BiomeMap, around river: River) {
        let width = biomes.width, height = biomes.height
        var patchOf = [Int](repeating: -1, count: width * height)
        var patches: [(biome: Biome, tiles: [GridPoint], wet: Bool)] = []
        for row in 0..<height {
            for col in 0..<width where patchOf[row * width + col] < 0 {
                let start = GridPoint(col: col, row: row)
                let biome = biomes[start]
                let number = patches.count
                var tiles: [GridPoint] = []
                var wet = false
                var frontier = [start]
                patchOf[row * width + col] = number
                while let tile = frontier.popLast() {
                    tiles.append(tile)
                    if river.keepClear.contains(tile) { wet = true }
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let next = GridPoint(col: tile.col + dx, row: tile.row + dy)
                        guard next.col >= 0, next.col < width, next.row >= 0, next.row < height,
                              patchOf[next.row * width + next.col] < 0,
                              biomes[next] == biome else { continue }
                        patchOf[next.row * width + next.col] = number
                        frontier.append(next)
                    }
                }
                patches.append((biome, tiles, wet))
            }
        }
        let wetSnow = patches.indices.filter { patches[$0].biome == .snow && patches[$0].wet }
        guard !wetSnow.isEmpty else { return }
        let dryPatch = patches.indices
            .filter { patches[$0].biome != .snow && !patches[$0].wet }
            .max { patches[$0].tiles.count < patches[$1].tiles.count }
        let thaw = dryPatch.map { patches[$0].biome } ?? .plains
        for index in wetSnow {
            for tile in patches[index].tiles { biomes[tile] = thaw }
        }
        if let dryPatch {
            for tile in patches[dryPatch].tiles { biomes[tile] = .snow }
        }
    }

    /// Dijkstra across the map from `from` to `to`, in eight directions,
    /// never onto a banned tile, dearer near the side edges.
    private static func cheapestPath(from: GridPoint, to: GridPoint, width: Int, height: Int,
                                     flowsAcross: Bool, banned: (Int, Int) -> Bool,
                                     cost: (Int, Int) -> Double) -> [GridPoint]? {
        let count = width * height
        var distance = [Double](repeating: .infinity, count: count)
        var previous = [Int](repeating: -1, count: count)
        var done = [Bool](repeating: false, count: count)
        let startIndex = from.row * width + from.col
        let goal = to.row * width + to.col
        distance[startIndex] = 0
        var open: Set<Int> = [startIndex]

        while !open.isEmpty {
            var best = -1
            for index in open where best < 0 || distance[index] < distance[best]
                || (distance[index] == distance[best] && index < best) {
                best = index
            }
            open.remove(best)
            done[best] = true
            if best == goal {
                var path: [GridPoint] = []
                var at = best
                while at >= 0 {
                    path.append(GridPoint(col: at % width, row: at / width))
                    at = previous[at]
                }
                return path.reversed()
            }
            let col = best % width, row = best / width
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let nc = col + dx, nr = row + dy
                    guard nc >= 1, nc <= width - 2, nr >= 1, nr <= height - 2, !banned(nc, nr) else { continue }
                    let next = nr * width + nc
                    guard !done[next] else { continue }
                    let step = (dx != 0 && dy != 0) ? 1.4142 : 1
                    let side = flowsAcross ? min(nr - 1, height - 2 - nr) : min(nc - 1, width - 2 - nc)
                    let edge = side < 6 ? Double(6 - side) * 1.5 : 0
                    let total = distance[best] + step * (1 + 3 * cost(nc, nr) + edge)
                    if total < distance[next] {
                        distance[next] = total
                        previous[next] = best
                        open.insert(next)
                    }
                }
            }
        }
        return nil
    }

    /// Every other step, run off both edges, then Chaikin three times.
    private static func smooth(_ path: [GridPoint], flowsAcross: Bool, width: Int, height: Int) -> [Vec2] {
        var points: [Vec2] = []
        for (index, tile) in path.enumerated() where index % 2 == 0 || index == path.count - 1 {
            points.append(tile.center)
        }
        guard let first = points.first, let last = points.last else { return points }
        if flowsAcross {
            points.insert(Vec2(x: -2, y: first.y), at: 0)
            points.append(Vec2(x: Double(width) + 2, y: last.y))
        } else {
            points.insert(Vec2(x: first.x, y: -2), at: 0)
            points.append(Vec2(x: last.x, y: Double(height) + 2))
        }
        for _ in 0..<3 {
            var soft: [Vec2] = [points[0]]
            for index in 0..<(points.count - 1) {
                let a = points[index], b = points[index + 1]
                soft.append(a * 0.75 + b * 0.25)
                soft.append(a * 0.25 + b * 0.75)
            }
            soft.append(points[points.count - 1])
            points = soft
        }
        return points
    }

    /// A straight deck two tiles wide across the water at `point`, first dry
    /// tile to first dry tile - nil if either end is not good ground.
    private static func deck(at point: Vec2, flowsAlongX: Bool, water: Set<GridPoint>,
                             map: TileMap, claims: [TeamID: BaseClaim]) -> Bridge? {
        let lanes: [Int]
        if flowsAlongX {
            let c = Int(point.x.rounded())
            lanes = [c - 1, c]
        } else {
            let r = Int(point.y.rounded())
            lanes = [r - 1, r]
        }
        func wet(_ step: Int) -> Bool {
            lanes.contains { lane in
                water.contains(flowsAlongX ? GridPoint(col: lane, row: step) : GridPoint(col: step, row: lane))
            }
        }
        let middle = flowsAlongX ? Int(floor(point.y)) : Int(floor(point.x))
        guard wet(middle) else { return nil }
        var low = middle, high = middle
        let limit = flowsAlongX ? map.height : map.width
        while low > 1, wet(low) { low -= 1 }
        while high < limit - 2, wet(high) { high += 1 }
        guard !wet(low), !wet(high), high - low <= 7 else { return nil }
        low += 1
        high -= 1
        guard high >= low else { return nil }

        var tiles: [GridPoint] = []
        for step in low...high {
            for lane in lanes {
                let tile = flowsAlongX ? GridPoint(col: lane, row: step) : GridPoint(col: step, row: lane)
                guard map[tile] == .floor, !claims.values.contains(where: { $0.contains(tile) }) else { return nil }
                tiles.append(tile)
            }
        }
        let lengthTiles = Double(high - low + 1)
        let mid = Double(low + high + 1) / 2
        let across = Double(lanes[1])
        let centre = flowsAlongX ? Vec2(x: across, y: mid) : Vec2(x: mid, y: across)
        return Bridge(centre: centre, along: flowsAlongX ? Vec2(x: 0, y: 1) : Vec2(x: 1, y: 0),
                      length: lengthTiles, width: 2, tiles: tiles)
    }

    /// The shortest distance from a point to a line through `points`.
    static func distance(from point: Vec2, to points: [Vec2]) -> Double {
        var nearest = Double.infinity
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1]
            let ab = b - a
            let lengthSquared = ab.x * ab.x + ab.y * ab.y
            var t = lengthSquared > 0 ? ((point.x - a.x) * ab.x + (point.y - a.y) * ab.y) / lengthSquared : 0
            t = min(1, max(0, t))
            nearest = min(nearest, (point - (a + ab * t)).length)
        }
        return nearest
    }
}
