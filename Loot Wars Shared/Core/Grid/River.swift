//
//  River.swift
//  Loot Wars
//
//  The river (Dec 2026). It comes in out of the mist on one side, winds between
//  the bases on a different course each match, opens into a pond on the way -
//  with a jetty to walk out on, and a rowing boat - and runs out into the mist
//  on another. Two or three bridges cross it. (It ran from a waterfall on the
//  mountain at first: "the mountain doesnt need the waterfall".) Water stops you
//  walking but not shooting: shots, throws and blasts carry over it. The snow is
//  laid afterwards, clear of it - see BiomeFactory.laySnow.
//
//  Each match tries a few courses and keeps the best: one with a lake, at least
//  two bridges, room left in the middle for the fort, and that does not hug the
//  edge. Simulated over hundreds of maps before it went in: every map gets a
//  river and a lake, and 19 in 20 keep the fort.
//
//  Drawn from its own generator, so the rest of the map draws the numbers it
//  always did.
//

import Foundation

/// A straight deck across the water, bank to bank, two tiles wide.
struct Bridge: Equatable, Codable {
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

/// Where the water is, as a distance rather than as tiles: the course, the
/// lake, run together smoothly. Negative in the
/// water. The tiles and the picture are both made from this, so they agree.
struct WaterShape: Codable {
    /// The middle of the river, from well out in the mist to well out in the mist.
    let course: [Vec2]
    let lake: Vec2?

    static let lakeRadius: Double = 3.5
    /// The lake is a touch wider than it is deep.
    static let lakeStretch: Double = 1.12

    func depth(at point: Vec2) -> Double {
        depth(at: point, fromCourse: RiverFactory.distance(from: point, to: course))
    }

    /// The same, when the distance to the course is already known.
    func depth(at point: Vec2, fromCourse gap: Double) -> Double {
        var value = gap - River.halfWidth
        if let lake {
            let away = point - lake
            let round = Vec2(x: away.x / WaterShape.lakeStretch, y: away.y).length - WaterShape.lakeRadius
            value = WaterShape.join(value, round, 1.6)
        }
        return value
    }

    /// The nearer of two shapes, with the corner between them rounded by `soft`.
    static func join(_ a: Double, _ b: Double, _ soft: Double) -> Double {
        let h = max(0, min(1, 0.5 + 0.5 * (b - a) / soft))
        return b + (a - b) * h - soft * h * (1 - h)
    }
}

struct River: Codable {
    let shape: WaterShape
    let water: Set<GridPoint>
    let bridges: [Bridge]
    /// The jetty out into the lake: a deck like a bridge's, one tile wide, that
    /// goes nowhere. `along` points from the bank out over the water.
    let jetty: Bridge?
    /// Where nothing else is put: the water, a tile of bank, the decks and
    /// the ground just off each end of a bridge and the jetty.
    let keepClear: Set<GridPoint>
    /// Which side of the river each dry tile is on, for the bots. The decks
    /// are on neither.
    let banks: [GridPoint: Int]

    /// The same two as flat tables, a byte a tile (Dec 2026, performance): the
    /// bots ask about dozens of tiles each, every step, and looking a tile up
    /// in a set is many times slower. 0 is dry, 1 water; a bank is its number,
    /// or -1.
    private let width: Int
    private let height: Int
    private let wet: [Bool]
    private let sides: [Int8]

    init(shape: WaterShape, water: Set<GridPoint>, bridges: [Bridge], jetty: Bridge?,
         keepClear: Set<GridPoint>, banks: [GridPoint: Int], width: Int, height: Int) {
        self.shape = shape
        self.water = water
        self.bridges = bridges
        self.jetty = jetty
        self.keepClear = keepClear
        self.banks = banks
        self.width = width
        self.height = height
        var wet = [Bool](repeating: false, count: width * height)
        for tile in water where tile.col >= 0 && tile.col < width && tile.row >= 0 && tile.row < height {
            wet[tile.row * width + tile.col] = true
        }
        var sides = [Int8](repeating: -1, count: width * height)
        for (tile, side) in banks { sides[tile.row * width + tile.col] = Int8(min(side, 127)) }
        self.wet = wet
        self.sides = sides
    }

    /// Half the river's width.
    static let halfWidth: Double = 1.4
    /// Bridges aimed for, and what is made do with.
    static let bridgeCount = 3
    /// Tiles kept between the course and any base, tried in turn.
    static let baseGaps = [3, 2]
    /// Tiles kept between a bridge and any base, tried in turn (Dec 2026:
    /// "make sure bridges etc dont spawn too close to bases so there is
    /// enough room and space").
    static let bridgeBaseGaps = [4, 3]

    func bridge(at point: Vec2) -> Bridge? {
        bridges.first { $0.contains(point) }
    }

    /// Which side of the river a point is on, or nil on a deck or in the water.
    func bank(at point: Vec2) -> Int? {
        let col = Int(point.x.rounded(.down)), row = Int(point.y.rounded(.down))
        guard col >= 0, col < width, row >= 0, row < height else { return nil }
        let side = sides[row * width + col]
        return side < 0 ? nil : Int(side)
    }

    /// Whether a straight walk from one point to another goes into the water.
    func crosses(from a: Vec2, to b: Vec2) -> Bool {
        let span = b - a
        let steps = max(1, Int((span.length / 0.4).rounded(.up)))
        for step in 0...steps {
            let share = Double(step) / Double(steps)
            let col = Int((a.x + span.x * share).rounded(.down)), row = Int((a.y + span.y * share).rounded(.down))
            if col >= 0, col < width, row >= 0, row < height, wet[row * width + col] { return true }
        }
        return false
    }

    /// The way out of the water from here: from the nearest bit of the course
    /// to the point.
    func awayFromWater(at point: Vec2) -> Vec2 {
        var nearest = point, gap = Double.infinity
        for spot in shape.course {
            let distance = (spot - point).length
            if distance < gap { gap = distance; nearest = spot }
        }
        return (point - nearest).normalized()
    }
}

enum RiverFactory {

    /// How many courses are tried for the best one.
    private static let attempts = 24
    /// A course good enough to stop at: fort, lake, jetty and two bridges.
    private static let goodEnough = 13

    private struct Plan {
        let score: Int
        let shape: WaterShape
        let water: Set<GridPoint>
        let bridges: [Bridge]
        let jetty: Bridge?
        let keepClear: Set<GridPoint>
        let banks: [GridPoint: Int]
    }

    /// Lays a river into the map round the bases already placed. Nil - and nothing changed - when no course
    /// works, or on a square map.
    static func make(in map: inout TileMap, around claims: [TeamID: BaseClaim], seed: UInt64) -> River? {
        guard GameConfig.River.enabled, let rim = map.rim else { return nil }
        var rng = SeededRandom(seed: seed ^ 0x51CE_A77E_0F10_E5ED)
        let bases = claims.values.sorted { $0.team.raw < $1.team.raw }

        let hill: Double = rim.mountain.map { ($0.centre - rim.centre).angle } ?? Double.pi / 2
        let first = Int.random(in: 0..<5, using: &rng)
        var best: Plan?
        for attempt in 0..<attempts {
            let gap = attempt < attempts / 2 ? River.baseGaps[0] : River.baseGaps[1]
            // In and out through two of the gaps between the bases, well apart.
            // Measured round from the mountain, which stands in one of them.
            let ways: [(Double, Double)] = [(60, 240), (-60, 120), (60, 180), (-60, 180), (120, 240)]
            let way = ways[(first + attempt) % ways.count]
            let entry: Double = hill + way.0 * Double.pi / 180 + Double.random(in: -0.25...0.25, using: &rng)
            let exit: Double = hill + way.1 * Double.pi / 180 + Double.random(in: -0.25...0.25, using: &rng)
            let cost = lumps(width: map.width, height: map.height, using: &rng)
            guard let line = course(in: map, rim: rim, entry: entry, exit: exit,
                                    bases: bases, gap: gap, cost: cost) else { continue }

            for lake in lakes(along: line, bases: bases) {
                let shape = WaterShape(course: line, lake: lake)
                if let plan = finish(shape, in: map, rim: rim, bases: bases),
                   plan.score > (best?.score ?? Int.min) {
                    best = plan
                }
            }
            // The best there is, or good enough after a fair look.
            if let best, best.score >= (attempt < 10 ? goodEnough : goodEnough - 2) { break }
        }

        guard let best else { return nil }
        for tile in best.water { map[tile] = .water }
        let river = River(shape: best.shape, water: best.water, bridges: best.bridges, jetty: best.jetty,
                          keepClear: best.keepClear, banks: best.banks, width: map.width, height: map.height)
        return river
    }

    // MARK: - The course

    /// A smooth, lumpy cost over the map, so the cheapest way across winds.
    private static func lumps(width: Int, height: Int, using rng: inout SeededRandom) -> [Double] {
        let cell = 6
        let knotsWide = width / cell + 2, knotsHigh = height / cell + 2
        var knots: [Double] = []
        for _ in 0..<(knotsWide * knotsHigh) { knots.append(Double.random(in: 0...1, using: &rng)) }
        var result = [Double](repeating: 0, count: width * height)
        for row in 0..<height {
            let fy = Double(row) / Double(cell)
            let y0 = min(knotsHigh - 2, Int(fy))
            let ty = fy - Double(y0)
            let sy = ty * ty * (3 - 2 * ty)
            for col in 0..<width {
                let fx = Double(col) / Double(cell)
                let x0 = min(knotsWide - 2, Int(fx))
                let tx = fx - Double(x0)
                let sx = tx * tx * (3 - 2 * tx)
                let a = knots[y0 * knotsWide + x0], b = knots[y0 * knotsWide + x0 + 1]
                let c = knots[(y0 + 1) * knotsWide + x0], d = knots[(y0 + 1) * knotsWide + x0 + 1]
                let low = a + (b - a) * sx
                let high = c + (d - c) * sx
                result[row * width + col] = low + (high - low) * sy
            }
        }
        return result
    }

    /// From one edge to another by the cheapest way, smoothed, and carried on
    /// out into the mist at both ends.
    private static func course(in map: TileMap, rim: MapRim, entry: Double, exit: Double,
                               bases: [BaseClaim], gap: Int, cost: [Double]) -> [Vec2]? {
        let inward = Vec2.fromAngle(entry), outward = Vec2.fromAngle(exit)
        let start = GridPoint(containing: rim.centre + inward * (rim.radius - 1.2))
        let end = GridPoint(containing: rim.centre + outward * (rim.radius - 1.2))
        let width = map.width, height = map.height

        var open = [Bool](repeating: false, count: width * height)
        for row in 0..<height {
            for col in 0..<width {
                let tile = GridPoint(col: col, row: row)
                guard map[tile] == .floor else { continue }
                if bases.contains(where: { $0.isNear(tile, within: gap) }) { continue }
                if rim.mountain?.contains(tile.center, grownBy: 2.5) == true { continue }
                open[row * width + col] = true
            }
        }
        let startIndex = start.row * width + start.col
        let goal = end.row * width + end.col
        guard map.contains(start), map.contains(end), open[startIndex], open[goal] else { return nil }

        // Dijkstra in eight directions, with a heap.
        var distance = [Double](repeating: .infinity, count: width * height)
        var previous = [Int](repeating: -1, count: width * height)
        var done = [Bool](repeating: false, count: width * height)
        var heap = TileHeap()
        distance[startIndex] = 0
        heap.push(startIndex, 0)
        while let index = heap.pop() {
            if done[index] { continue }
            done[index] = true
            if index == goal { break }
            let col = index % width, row = index / width
            for dy in -1...1 {
                for dx in -1...1 where dx != 0 || dy != 0 {
                    let nc = col + dx, nr = row + dy
                    guard nc >= 0, nc < width, nr >= 0, nr < height else { continue }
                    let next = nr * width + nc
                    guard open[next], !done[next] else { continue }
                    let spot = Vec2(x: Double(nc) + 0.5, y: Double(nr) + 0.5)
                    let step = (dx != 0 && dy != 0) ? 1.4142 : 1
                    // Dearer near the edge, except where it comes in and goes out.
                    let toEdge = rim.radius - (spot - rim.centre).length
                    let ends = min((spot - end.center).length, (spot - start.center).length)
                    let edge = ends > 5 ? max(0, 5 - toEdge) * 1.5 : 0
                    // And round the middle rather than through it, for the fort.
                    let toMiddle = (spot - rim.centre).length
                    let middle = max(0, 7 - toMiddle) * 0.6
                    let total = distance[index] + step * (1 + 3 * cost[next] + edge + middle)
                    if total < distance[next] {
                        distance[next] = total
                        previous[next] = index
                        heap.push(next, total)
                    }
                }
            }
        }
        guard done[goal] else { return nil }
        var path: [Vec2] = []
        var at = goal
        while at >= 0 {
            path.append(Vec2(x: Double(at % width) + 0.5, y: Double(at / width) + 0.5))
            at = previous[at]
        }
        path.reverse()

        // Once it is near the edge for good it goes straight out from there. It
        // used to be able to run on along the shore to where it was aimed, which
        // left a thin strip of sand between river and sea (Dec 2026).
        func outlet(_ way: [Vec2]) -> [Vec2] {
            func room(_ point: Vec2) -> Double { rim.radius - (point - rim.centre).length }
            var near = way.count - 1
            while near > 0, room(way[near - 1]) < 4.5 { near -= 1 }
            for index in near..<way.count {
                let away = (way[index] - rim.centre).normalized()
                var spot = way[index]
                var clear = true
                while clear, room(spot) > 1.2 {
                    let tile = GridPoint(containing: spot)
                    clear = open[tile.row * width + tile.col]
                    spot = spot + away * 0.5
                }
                if clear { return Array(way.prefix(index + 1)) }
            }
            return way
        }
        path = outlet(path)
        path.reverse()
        path = outlet(path)
        path.reverse()
        guard path.count > 6, let first = path.first, let last = path.last else { return nil }
        let reach = rim.radius - 1.2 + outside
        let source = rim.centre + (first - rim.centre).normalized() * reach
        let mouth = rim.centre + (last - rim.centre).normalized() * reach

        // Every third step, then Chaikin three times.
        var points: [Vec2] = [source]
        for (index, point) in path.enumerated() where index % 3 == 0 || index == path.count - 1 {
            points.append(point)
        }
        points.append(mouth)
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

    /// How far the course is carried past the edge, at each end.
    private static let outside: Double = 8

    /// How far along the course each of its points is, from where it comes onto
    /// the map: less than nothing out in the mist before that.
    private static func lengths(of course: [Vec2]) -> [Double] {
        var result: [Double] = [-outside]
        for index in 1..<course.count {
            result.append(result[index - 1] + (course[index] - course[index - 1]).length)
        }
        return result
    }

    // MARK: - The lake

    /// A few places the lake could be, the roomiest first, and then none.
    private static func lakes(along course: [Vec2], bases: [BaseClaim]) -> [Vec2?] {
        let along = lengths(of: course)
        let total = max(0.001, along[along.count - 1] - outside)
        var spots: [(score: Double, at: Vec2)] = []
        for (index, point) in course.enumerated() {
            let share = along[index] / total
            guard share > 0.2, share < 0.8 else { continue }
            var room = Double.infinity
            for base in bases {
                let low = Vec2(x: Double(base.origin.col), y: Double(base.origin.row))
                let side = Double(base.size)
                let dx = max(low.x - point.x, 0, point.x - low.x - side)
                let dy = max(low.y - point.y, 0, point.y - low.y - side)
                room = min(room, Vec2(x: dx, y: dy).length)
            }
            if room >= WaterShape.lakeRadius + 1.8 {
                spots.append((min(room, 7) - abs(share - 0.5) * 4, point))
            }
        }
        spots.sort { $0.score > $1.score }
        var picked: [Vec2?] = []
        for index in [0, 14] where index < spots.count { picked.append(spots[index].at) }
        picked.append(nil)
        return picked
    }

    // MARK: - Bridges, and whether it all works

    /// The tiles, the bridges, and a check that all the dry ground still joins
    /// up. Nil if any of that fails.
    private static func finish(_ shape: WaterShape, in map: TileMap, rim: MapRim, bases: [BaseClaim]) -> Plan? {
        let course = shape.course
        var nearby = Set<GridPoint>()
        for index in stride(from: 0, to: course.count, by: 2) {
            let middle = GridPoint(containing: course[index])
            for dy in -5...5 {
                for dx in -5...5 {
                    let tile = GridPoint(col: middle.col + dx, row: middle.row + dy)
                    if map[tile] == .floor { nearby.insert(tile) }
                }
            }
        }
        var water = Set<GridPoint>()
        for tile in nearby where shape.depth(at: tile.center) <= 0.1 { water.insert(tile) }
        // No water touching a base - a tile of ground between, at least.
        guard !water.isEmpty,
              !bases.contains(where: { base in water.contains { base.isNear($0, within: 1) } }) else { return nil }

        let along = lengths(of: course)
        let total = max(0.001, along[along.count - 1] - outside)
        var bridges: [Bridge] = []
        for number in 0..<River.bridgeCount {
            let aim = Double(number + 1) / Double(River.bridgeCount + 1)
            var best: (score: Double, bridge: Bridge)?
            for (needed, room) in [(0.9, River.bridgeBaseGaps[0]), (0.7, River.bridgeBaseGaps[1])] where best == nil {
                for index in 1..<(course.count - 1) {
                    let share = along[index] / total
                    guard abs(share - aim) < 0.14, along[index] < total - 3 else { continue }
                    let tangent = (course[index + 1] - course[index - 1]).normalized()
                    let straight = max(abs(tangent.x), abs(tangent.y))
                    guard straight > needed,
                          let bridge = deck(at: course[index], flowsAlongX: abs(tangent.x) >= abs(tangent.y),
                                            water: water, map: map),
                          bridges.allSatisfy({ ($0.centre - bridge.centre).length >= 8 }),
                          !bases.contains(where: { base in bridge.tiles.contains { base.isNear($0, within: room) } })
                    else { continue }
                    if let lake = shape.lake, (lake - bridge.centre).length < WaterShape.lakeRadius + 2.8 { continue }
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
        let jetty = shape.lake.flatMap { dock(on: $0, course: course, water: water, map: map, bases: bases) }
        for tile in jetty?.tiles ?? [] { water.remove(tile) }

        // Every bit of dry ground still reaches every other. A few tiles cut
        // off in a corner by the edge become water.
        var dry = Set<GridPoint>()
        for row in 0..<map.height {
            for col in 0..<map.width {
                let tile = GridPoint(col: col, row: row)
                if map[tile] == .floor, !water.contains(tile) { dry.insert(tile) }
            }
        }
        let patches = pieces(of: dry)
        guard let main = patches.first else { return nil }
        for patch in patches.dropFirst() {
            guard patch.count <= 8 else { return nil }
            for tile in patch { water.insert(tile); dry.remove(tile) }
        }

        // The two sides of the river: the dry ground without the decks.
        let decks = Set(bridges.flatMap(\.tiles))
        var banks: [GridPoint: Int] = [:]
        for (number, side) in pieces(of: main.subtracting(decks)).enumerated() {
            for tile in side { banks[tile] = number }
        }

        var keepClear = Set<GridPoint>()
        for tile in water {
            for dy in -1...1 {
                for dx in -1...1 { keepClear.insert(GridPoint(col: tile.col + dx, row: tile.row + dy)) }
            }
        }
        for bridge in bridges + [jetty].compactMap({ $0 }) {
            for tile in bridge.tiles {
                keepClear.insert(tile)
                for step in 1...2 {
                    let push = Int(bridge.along.x.rounded()) * step, lift = Int(bridge.along.y.rounded()) * step
                    keepClear.insert(GridPoint(col: tile.col + push, row: tile.row + lift))
                    keepClear.insert(GridPoint(col: tile.col - push, row: tile.row - lift))
                }
            }
        }

        // How good a course it is.
        var hugging = 0
        for index in course.indices where along[index] > 6 && along[index] < total - 6 {
            if rim.radius - (course[index] - rim.centre).length < 6.5 { hugging += 1 }
        }
        // Tiles of it right along the shore, over and above going in and out.
        var skirting = -9.0
        for index in 1..<course.count {
            let toEdge = rim.radius - (course[index] - rim.centre).length
            if toEdge > 0, toEdge < 4.5 { skirting += (course[index] - course[index - 1]).length }
        }
        var score = 2 * min(bridges.count, 2) + (bridges.count > 2 ? 1 : 0)
        // One bridge makes too much of a choke of it: only when nothing else will do.
        if bridges.count < 2 { score -= 4 }
        if shape.lake != nil { score += 3 }
        if jetty != nil { score += 2 }
        if MapFactory.fortSpot(in: map, bases: bases, river: keepClear) != nil { score += 4 }
        if Double(hugging) > 0.1 * Double(course.count) { score -= 4 }
        if skirting > 4 { score -= 8 }

        return Plan(score: score, shape: shape, water: water, bridges: bridges, jetty: jetty,
                    keepClear: keepClear, banks: banks)
    }

    /// The jetty: straight out from whichever bank of the lake is furthest from
    /// where the river runs in and out, two tiles over the water. Nil if no
    /// bank has room to step on from.
    private static func dock(on lake: Vec2, course: [Vec2], water: Set<GridPoint>, map: TileMap,
                             bases: [BaseClaim]) -> Bridge? {
        let middle = GridPoint(containing: lake)
        var best: (score: Double, jetty: Bridge)?
        for (dx, dy) in [(-1, 0), (1, 0), (0, 1), (0, -1)] {
            func tile(_ step: Int) -> GridPoint { GridPoint(col: middle.col + dx * step, row: middle.row + dy * step) }
            var shore = 0
            while shore < 8, water.contains(tile(shore)) { shore += 1 }
            guard shore >= 3, shore < 8 else { continue }
            // Two dry tiles to step on from, with room to walk past a base.
            let landing = [tile(shore), tile(shore + 1)]
            guard landing.allSatisfy({ map[$0] == .floor && !water.contains($0) }),
                  !bases.contains(where: { base in landing.contains { base.isNear($0, within: 1) } }) else { continue }
            let clear = distance(from: landing[0].center, to: course)
            guard clear > River.halfWidth + 1 else { continue }
            if let held = best, held.score >= clear { continue }
            let tiles = [tile(shore - 1), tile(shore - 2)]
            let middleOfIt = (tiles[0].center + tiles[1].center) * 0.5
            let deck = Bridge(centre: middleOfIt, along: Vec2(x: Double(-dx), y: Double(-dy)),
                              length: 2, width: 1, tiles: tiles)
            best = (clear, deck)
        }
        return best?.jetty
    }

    /// A set of tiles split into the pieces that join edge to edge, the
    /// biggest first.
    private static func pieces(of tiles: Set<GridPoint>) -> [Set<GridPoint>] {
        var left = tiles
        var result: [Set<GridPoint>] = []
        // In map order, so the answer never depends on how a set is stored.
        for start in tiles.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) where left.contains(start) {
            var piece: Set<GridPoint> = [start]
            var frontier = [start]
            left.remove(start)
            while let tile = frontier.popLast() {
                for (dx, dy) in [(1, 0), (-1, 0), (0, 1), (0, -1)] {
                    let next = GridPoint(col: tile.col + dx, row: tile.row + dy)
                    if left.remove(next) != nil {
                        piece.insert(next)
                        frontier.append(next)
                    }
                }
            }
            result.append(piece)
        }
        // Stable for equal sizes, as sort is not promised to be.
        return result.enumerated()
            .sorted { ($0.element.count, -$0.offset) > ($1.element.count, -$1.offset) }
            .map(\.element)
    }

    /// A straight deck two tiles wide across the water at `point`, first dry
    /// tile to first dry tile - nil if either end is not good ground.
    private static func deck(at point: Vec2, flowsAlongX: Bool, water: Set<GridPoint>, map: TileMap) -> Bridge? {
        let lane = Int((flowsAlongX ? point.x : point.y).rounded())
        let lanes = [lane - 1, lane]
        func tile(_ lane: Int, _ step: Int) -> GridPoint {
            flowsAlongX ? GridPoint(col: lane, row: step) : GridPoint(col: step, row: lane)
        }
        func wet(_ step: Int) -> Bool { lanes.contains { water.contains(tile($0, step)) } }

        let middle = Int(floor(flowsAlongX ? point.y : point.x))
        guard wet(middle) else { return nil }
        var low = middle, high = middle
        while wet(low) { low -= 1 }
        while wet(high) { high += 1 }
        guard high - low <= 7 else { return nil }

        // Two dry tiles off each end, to walk on and off.
        for step in [low - 1, low, high, high + 1] {
            for lane in lanes where map[tile(lane, step)] != .floor { return nil }
        }
        var tiles: [GridPoint] = []
        for step in (low + 1)..<high {
            for lane in lanes {
                guard map[tile(lane, step)] == .floor else { return nil }
                tiles.append(tile(lane, step))
            }
        }
        let mid = Double(low + 1 + high) / 2
        let across = Double(lane)
        let centre = flowsAlongX ? Vec2(x: across, y: mid) : Vec2(x: mid, y: across)
        return Bridge(centre: centre, along: flowsAlongX ? Vec2(x: 0, y: 1) : Vec2(x: 1, y: 0),
                      length: Double(high - low - 1), width: 2, tiles: tiles)
    }

    /// The shortest distance from a point to a line through `points`.
    static func distance(from point: Vec2, to points: [Vec2]) -> Double {
        var nearest = Double.infinity
        for index in 0..<(points.count - 1) {
            let a = points[index], b = points[index + 1]
            let abx = b.x - a.x, aby = b.y - a.y
            let apx = point.x - a.x, apy = point.y - a.y
            let lengthSquared = abx * abx + aby * aby
            var t = lengthSquared > 0 ? (apx * abx + apy * aby) / lengthSquared : 0
            t = min(1, max(0, t))
            let dx = apx - abx * t, dy = apy - aby * t
            nearest = min(nearest, dx * dx + dy * dy)
        }
        return nearest.squareRoot()
    }
}

/// A small binary heap of tile numbers, cheapest first; ties go to the lower
/// number, so a seed always gives the same course.
private struct TileHeap {
    private var items: [(cost: Double, index: Int)] = []

    private func before(_ a: (cost: Double, index: Int), _ b: (cost: Double, index: Int)) -> Bool {
        a.cost != b.cost ? a.cost < b.cost : a.index < b.index
    }

    mutating func push(_ index: Int, _ cost: Double) {
        items.append((cost, index))
        var at = items.count - 1
        while at > 0 {
            let parent = (at - 1) / 2
            guard before(items[at], items[parent]) else { break }
            items.swapAt(at, parent)
            at = parent
        }
    }

    mutating func pop() -> Int? {
        guard let top = items.first else { return nil }
        let last = items.removeLast()
        if !items.isEmpty {
            items[0] = last
            var at = 0
            while true {
                let left = at * 2 + 1, right = left + 1
                var least = at
                if left < items.count, before(items[left], items[least]) { least = left }
                if right < items.count, before(items[right], items[least]) { least = right }
                if least == at { break }
                items.swapAt(at, least)
                at = least
            }
        }
        return top.index
    }
}
