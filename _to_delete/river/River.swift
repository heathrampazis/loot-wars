//
//  River.swift
//  Loot Wars
//
//  A river across the map, with bridges (Dec 2026: "I want to add a river as
//  well with a nice bridge in the map. it should be random every time and the
//  water should flow and look beautiful").
//
//  It runs edge to edge, winding between the bases - never through one, and
//  never close enough to crowd one - on a different course every match. Water
//  stops you walking but not shooting: shots, throws and blasts carry over it.
//  You cross on the bridges, which are ordinary ground.
//
//  Drawn from its own generator, made from the seed, so the rest of the map
//  draws the same numbers it always did.
//

import Foundation

/// A bridge: a straight deck of tiles across the water, bank to bank.
struct Bridge: Equatable {
    /// Its middle, in tile space.
    let centre: Vec2
    /// The way you walk across it: (1, 0) or (0, 1).
    let along: Vec2
    /// End to end, bank to bank, in tiles.
    let length: Double
    /// Side to side, in tiles.
    let width: Double
    /// The tiles it covers - ground, where the water was.
    let tiles: [GridPoint]

    /// Whether a point is on the deck.
    func contains(_ point: Vec2) -> Bool {
        let d = point - centre
        let on = d.x * along.x + d.y * along.y
        let side = -d.x * along.y + d.y * along.x
        return abs(on) <= length / 2 && abs(side) <= width / 2
    }

    /// How far across a point is: 0 at one end, 1 at the other.
    func progress(_ point: Vec2) -> Double {
        let d = point - centre
        return (d.x * along.x + d.y * along.y) / length + 0.5
    }

    /// Just off each end, on the bank, in the middle of the deck.
    var ends: (Vec2, Vec2) {
        let reach = length / 2 + 0.7
        return (centre - along * reach, centre + along * reach)
    }
}

struct River {
    /// The middle of the water, from where it comes onto the map to where it
    /// leaves - smoothed, and running a little past both edges.
    let course: [Vec2]
    /// The tiles that are water.
    let water: Set<GridPoint>
    let bridges: [Bridge]
    /// Where nothing else is put: the water, its banks, the bridges and the
    /// ground at their ends.
    let keepClear: Set<GridPoint>
    /// The water and the ground within `crateGap` of it, where no crate is
    /// put (Dec 2026: "lootboxes shouldnt spawn too close to rivers").
    let shore: Set<GridPoint>

    /// Half the river's width, in tiles: a tile is water when its middle is
    /// this close to the course.
    /// Whether maps get one. Turned off for a while (Dec 2026: "the river isnt
    /// right, maybe lets just remove it"), then back on with clearer water
    /// that keeps out of the snow.
    static let enabled = true

    static let halfWidth = 1.15
    static let bridgeCount = 2
    /// Tiles kept between the water and a crate.
    static let crateGap = 3
    /// Tiles kept between the water and a base (Dec 2026: "bases shouldnt
    /// spawn too close to the river").
    static let baseGap = 3

    /// The bridge a point is on, if any.
    func bridge(at point: Vec2) -> Bridge? {
        bridges.first { $0.contains(point) }
    }
}

/// The river's course, worked out before the bases are placed so they can
/// keep away from it: the smoothed line and the water it makes.
struct RiverPlan {
    let course: [Vec2]
    let water: Set<GridPoint>

    /// Whether a base on this square would be too close to the water.
    func crowds(_ claim: BaseClaim) -> Bool {
        let gap = River.baseGap
        for row in (claim.origin.row - gap)..<(claim.origin.row + claim.size + gap) {
            for col in (claim.origin.col - gap)..<(claim.origin.col + claim.size + gap)
                where water.contains(GridPoint(col: col, row: row)) {
                return true
            }
        }
        return false
    }
}

extension BaseClaim {
    /// Whether a tile is inside this claim or within `gap` tiles of it.
    func isNear(_ tile: GridPoint, within gap: Int) -> Bool {
        tile.col >= origin.col - gap && tile.col < origin.col + size + gap
            && tile.row >= origin.row - gap && tile.row < origin.row + size + gap
    }

    /// Tiles kept between a base and a crate (Dec 2026: "lootboxes shouldnt
    /// spawn too close to ... bases").
    static let crateGap = 2
}

enum RiverFactory {

    private static let attempts = 16

    /// The course, first of all: from the middle half of one edge to the
    /// middle half of the opposite one, winding, and kept off the map's edge.
    /// The bases are placed after it and keep their distance (Dec 2026:
    /// "bases shouldnt spawn too close to the river") - see MapFactory. Nil
    /// when the river is off or no course works.
    static func plan(width: Int, height: Int, seed: UInt64) -> RiverPlan? {
        guard River.enabled, width > 12, height > 12 else { return nil }
        var rng = SeededRandom(seed: seed ^ 0x51CE_A77E_0F10_E5ED)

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

        for _ in 0..<attempts {
            let flowsAcross = Bool.random(using: &rng)
            let span = flowsAcross ? height : width
            let start = Int.random(in: (span / 4)...(span * 3 / 4), using: &rng)
            let finish = Int.random(in: (span / 4)...(span * 3 / 4), using: &rng)
            let from = flowsAcross ? GridPoint(col: 1, row: start) : GridPoint(col: start, row: 1)
            let to = flowsAcross ? GridPoint(col: width - 2, row: finish) : GridPoint(col: finish, row: height - 2)
            guard let path = cheapestPath(from: from, to: to, width: width, height: height,
                                          flowsAcross: flowsAcross, cost: lump) else { continue }
            let edgy = path.filter {
                min($0.col - 1, width - 2 - $0.col, $0.row - 1, height - 2 - $0.row) < 5
            }.count
            guard Double(edgy) <= Double(path.count) * 0.3 else { continue }
            let course = smooth(path, flowsAcross: flowsAcross, width: width, height: height)
            var water = Set<GridPoint>()
            for row in 1..<(height - 1) {
                for col in 1..<(width - 1) {
                    let tile = GridPoint(col: col, row: row)
                    if distance(from: tile.center, to: course) <= River.halfWidth { water.insert(tile) }
                }
            }
            guard !water.isEmpty else { continue }
            return RiverPlan(course: course, water: water)
        }
        return nil
    }

    /// Lays the planned river into the map once the bases are down: its
    /// bridges, a check that every bit of dry ground still reaches every
    /// other, the water itself, and the snow moved out of its way. Nil - and
    /// the map untouched - if any of that fails.
    static func finish(_ plan: RiverPlan, in map: inout TileMap, around claims: [TeamID: BaseClaim],
                       biomes: inout BiomeMap, seed: UInt64) -> River? {
        guard !claims.values.contains(where: { plan.crowds($0) }) else { return nil }
        var rng = SeededRandom(seed: seed ^ 0xB1D6_E5B1_D6E5)
        let width = map.width, height = map.height
        let course = plan.course
        var water = plan.water

        // The bridges, spread along it, each where the river runs straight
        // enough to cross square on.
        var lengths: [Double] = [0]
        for index in 1..<course.count {
            lengths.append(lengths[index - 1] + (course[index] - course[index - 1]).length)
        }
        let total = lengths[lengths.count - 1]
        var bridges: [Bridge] = []
        for number in 0..<River.bridgeCount {
            let aim = (Double(number) + 1) / Double(River.bridgeCount + 1)
                + Double.random(in: -0.06...0.06, using: &rng)
            var best: (score: Double, bridge: Bridge)?
            // Square on where it can; a little skew if it has to.
            for needed in [0.9, 0.75] where best == nil {
                for index in 1..<(course.count - 1) {
                    let share = lengths[index] / total
                    guard abs(share - aim) < 0.14 else { continue }
                    let point = course[index]
                    let tangent = (course[index + 1] - course[index - 1]).normalized()
                    let straight = max(abs(tangent.x), abs(tangent.y))
                    guard straight > needed,
                          let bridge = deck(at: point, flowsAlongX: abs(tangent.x) >= abs(tangent.y),
                                            water: water, map: map, claims: claims),
                          bridges.allSatisfy({ ($0.centre - bridge.centre).length > 8 }) else { continue }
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

        // Every bit of dry ground still reachable from every other.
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

        // Kept clear: the water and a tile of bank round it, the decks, and
        // two tiles of ground off each end of every bridge. The shore: the
        // water and `crateGap` tiles round it.
        var keepClear = Set<GridPoint>()
        var shore = Set<GridPoint>()
        let reach = River.crateGap
        for tile in plan.water {
            for dy in -reach...reach {
                for dx in -reach...reach {
                    let near = GridPoint(col: tile.col + dx, row: tile.row + dy)
                    shore.insert(near)
                    if abs(dx) <= 1, abs(dy) <= 1, water.contains(tile) { keepClear.insert(near) }
                }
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
        let river = River(course: course, water: water, bridges: bridges, keepClear: keepClear, shore: shore)
        for tile in water { map[tile] = .water }
        keepSnowDry(&biomes, around: river)
        return river
    }

    /// Never a river through the snow (Dec 2026: "it shouldnt flow through
    /// the snow either ever, it doesnt make sense").
    ///
    /// Banning the snow from the river's course was tried first, and left
    /// most maps with no river at all. So the river goes where it can, and the
    /// snow moves instead: any patch of snow the river or its banks touch
    /// becomes whatever the dry patch it swaps with was, and that patch - the
    /// biggest one the river does not touch - becomes the snow.
    private static func keepSnowDry(_ biomes: inout BiomeMap, around river: River) {
        let width = biomes.width, height = biomes.height
        var patchOf = [Int](repeating: -1, count: width * height)
        var patches: [(biome: Biome, tiles: [GridPoint], wet: Bool)] = []
        for row in 0..<height {
            for col in 0..<width where patchOf[row * width + col] < 0 {
                let biome = biomes[GridPoint(col: col, row: row)]
                let number = patches.count
                var tiles: [GridPoint] = []
                var wet = false
                var frontier = [GridPoint(col: col, row: row)]
                patchOf[row * width + col] = number
                while let tile = frontier.popLast() {
                    tiles.append(tile)
                    if river.keepClear.contains(tile) { wet = true }
                    for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                        let next = GridPoint(col: tile.col + dx, row: tile.row + dy)
                        guard next.col >= 0, next.col < width, next.row >= 0, next.row < height,
                              patchOf[next.row * width + next.col] < 0,
                              biomes[point: = biome else { continue }
                        patchOf[next.row * width + next.col] = number
                        frontier.append(next)
                    }
                }
                patches.append((biome, tiles, wet))
            }
        }
        let wetSnow = patches.indices.filter { patches[$0].biome == .snow && patches[$0].wet }
        guard !wetSnow.isEmpty else { return }
        let dry = patches.indices
            .filter { patches[$0].biome != .snow && !patches[$0].wet }
            .max { patches[$0].tiles.count < patches[$1].tiles.count }
        let thaw = dry.map { patches[$0].biome } ?? .plains
        for index in wetSnow {
            for tile in patches[index].tiles { biomes[point: tile] =
        }
        if let dry {
            for tile in patches[dry].tiles { biomes[point: tile] =}
        }
    }

    /// Dijkstra across the open middle of the map, from `from` to `to`,
    /// stepping in eight directions. Dearer near the side edges, so it keeps
    /// off them where it can.
    private static func cheapestPath(from: GridPoint, to: GridPoint, width: Int, height: Int,
                                     flowsAcross: Bool, cost: (Int, Int) -> Double) -> [GridPoint]? {
        let count = width * height
        var distance = [Double](repeating: .infinity, count: count)
        var previous = [Int](repeating: -1, count: count)
        var done = [Bool](repeating: false, count: count)
        let startIndex = from.row * width + from.col
        let goal = to.row * width + to.col
        distance[startIndex] = 0
        var open: Set<Int> = [startIndex]

        while !open.isEmpty {
            // The cheapest open tile; ties to the lowest index, so it is the same every time.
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
                    guard nc >= 1, nc <= width - 2, nr >= 1, nr <= height - 2 else { continue }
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

    /// The path smoothed into a course: every other step, run off both edges
    /// of the map, then Chaikin three times - soft bends, the ends kept.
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

    /// A straight deck two tiles wide across the water at `point`, from the
    /// first dry tile on one bank to the first on the other - or nil if
    /// either end is not good ground.
    private static func deck(at point: Vec2, flowsAlongX: Bool, water: Set<GridPoint>,
                             map: TileMap, claims: [TeamID: BaseClaim]) -> Bridge? {
        // Crossing a river that flows along x means walking along y.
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
