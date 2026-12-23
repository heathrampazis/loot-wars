//
//  MapFactory.swift
//  Loot Wars
//
//  Builds a map from a seed. Same seed in, same map out - always. That includes
//  which way each tree spins, so two runs of the same seed are identical.
//
//  An edge, eight base claims on a ring, scattered tree clumps and crates.
//  Terrain features beyond that arrive later.
//

import Foundation

/// Everything the generator produces.
///
/// Claims, trees, crates and even which team you play are all part of the map's
/// identity rather than things bolted on afterwards, so they all come out of the
/// same seeded pass. One number rebuilds an identical match.
struct GeneratedMap: Codable {
    let map: TileMap
    let claims: [TeamID: BaseClaim]
    let trees: [TreePatch]
    // Which biome each tile is in; only the look and the tree density depend on it.
    let biomes: BiomeMap
    let lootboxes: [Lootbox]
    let arcades: [Arcade]
    /// The wall plan each team builds to, in the order it lays them.
    let baseLayouts: [TeamID: BaseLayout]
    /// Which team this device plays. Random per seed, so your colour and your
    /// corner of the map change every game.
    /// Whose match this is - a friend's phone sets its own (PartyGuest).
    var localTeam: TeamID
    /// Kept so the world can start its own generator from the same number.
    let seed: UInt64

    /// Where rare crates turn up: the places worth going (Dec 2026) - see
    /// MapFactory.rareSpots.
    /// Rare crates appear here and nowhere else - see World.tickRareSites.
    /// Empty for How to Play, which builds its own map.
    var rareSites: [GridPoint] = []
    /// The ruined fort and the watchtowers (Dec 2026) - see POI.
    var pois: [POI] = []
    /// The river, when this map has one (Dec 2026) - see River.
    var river: River? = nil
}

enum MapFactory {

    static func generate(seed: UInt64) -> GeneratedMap {
        var rng = SeededRandom(seed: seed)
        var map = TileMap(width: GameConfig.Map.width, height: GameConfig.Map.height)

        // Round, with the big mountain on its edge (Dec 2026) - see MapRim. In
        // a different spot each match, from its own generator: anywhere from
        // the north east round to the north west ("the mountain can spawn in
        // different spots"). Never further south: the camera looks north, so
        // there it would stand in front of the ground behind it.
        var peakRng = SeededRandom(seed: seed ^ 0x3A7E_90D2_5C1B_F468)
        let middle = Vec2(x: Double(map.width) / 2, y: Double(map.height) / 2)
        let radius = GameConfig.Map.radius
        let bearing = Double.pi / 2 + Double.random(in: -0.8...0.8, using: &peakRng)
        map.rim = MapRim(centre: middle, radius: radius,
                         mountain: Mountain(centre: middle + Vec2.fromAngle(bearing) * (radius + 0.8)))

        sealEdges(of: &map)
        let (claims, localTeam) = makeClaims(in: map, using: &rng)
        // After the bases, so region borders can bend round them.
        var biomes = BiomeFactory.generate(width: map.width, height: map.height,
                                           seed: seed, around: claims, rim: map.rim)
        // The river (Dec 2026), round the bases - see River. Then the beach spot,
        // and the snow, well
        // away from it, from the beach and from every base.
        let river = RiverFactory.make(in: &map, around: claims, seed: seed)
        if let rim = map.rim {
            map.rim?.cove = Cove.pick(on: rim, river: river, claims: Array(claims.values))
            BiomeFactory.laySnow(&biomes, rim: rim, claims: Array(claims.values),
                                 off: river?.keepClear ?? [], seed: seed)
        }
        // Machines first: they are big and there are only a handful, so they get
        // the pick of the open ground, and the trees then grow round them. Crates
        // then fit around both.
        //
        // The trees used to go first, despite what this comment said. Once they
        // were spread evenly with walkable gaps between them, the open middle of
        // the map was dotted with clumps and a machine - which needs a clear block
        // two tiles round it - often found nowhere to stand, so maps came up with
        // no machines at all (Oct 2026).
        // The fort and the towers next (Dec 2026) - see POI. With their own
        // generator, so the rest of the map draws the numbers it always did.
        var poiRng = SeededRandom(seed: seed ^ 0x9015_F0E7_7A11_3E5D)
        let pois = GameConfig.POIs.enabled
            ? placePOIs(in: &map, avoiding: claims, river: river?.keepClear ?? [], using: &poiRng) : []
        // What machines and trees must keep off - the whole of each place and a
        // tile round it - and what crates must (the walls, footings, lookout
        // and that tile round; a crate may turn up in the fort's courtyard).
        var clearMap = map
        var crateMap = map
        for tile in river?.keepClear ?? [] {
            clearMap[tile] = .stone
            crateMap[tile] = .stone
        }
        for poi in pois {
            for row in (poi.origin.row - 1)...(poi.origin.row + poi.size) {
                for col in (poi.origin.col - 1)...(poi.origin.col + poi.size) {
                    let tile = GridPoint(col: col, row: row)
                    clearMap[tile] = .stone
                    let inside = col > poi.origin.col && col < poi.origin.col + poi.size - 1
                        && row > poi.origin.row && row < poi.origin.row + poi.size - 1
                    if poi.kind == .tower || !inside { crateMap[tile] = .stone }
                }
            }
            if let spot = poi.lookout {
                for row in (spot.row - 1)...(spot.row + 1) {
                    for col in (spot.col - 1)...(spot.col + 1) {
                        clearMap[GridPoint(col: col, row: row)] = .stone
                        crateMap[GridPoint(col: col, row: row)] = .stone
                    }
                }
            }
        }
        // The rare crates come at the places (Dec 2026: "at these interesting
        // locations, spawn rare lootboxes commonly") - see rareSpots. Settled
        // now, so no kiosk or tree is put on one.
        var rareSites = rareSpots(in: map, pois: pois, river: river, claims: Array(claims.values))
        var rareRoom = Set<GridPoint>()
        for site in rareSites {
            // Further below it, where a tree would hide it from the camera.
            for dy in -3...1 {
                for dx in -1...1 { rareRoom.insert(GridPoint(col: site.col + dx, row: site.row + dy)) }
            }
        }
        for tile in rareRoom where map[tile] == .floor { clearMap[tile] = .stone }
        let keepClear = (river?.keepClear ?? []).union(rareRoom).union(pois.flatMap { poi -> [GridPoint] in
            var tiles: [GridPoint] = []
            for row in (poi.origin.row - 1)...(poi.origin.row + poi.size) {
                for col in (poi.origin.col - 1)...(poi.origin.col + poi.size) {
                    tiles.append(GridPoint(col: col, row: row))
                }
            }
            if let spot = poi.lookout {
                for row in (spot.row - 1)...(spot.row + 1) {
                    for col in (spot.col - 1)...(spot.col + 1) { tiles.append(GridPoint(col: col, row: row)) }
                }
            }
            return tiles
        })
        let arcades = placeArcades(in: clearMap, avoiding: claims, and: [], near: pois, using: &rng)
        let trees = plantTrees(in: map, biomes: biomes, avoiding: claims,
                               and: arcades, keepClear: keepClear, using: &rng)
        // With no places, one by each machine as before.
        if rareSites.isEmpty {
            rareSites = findRareSites(around: arcades, in: clearMap, avoiding: claims, and: trees)
        }
        let lootboxes = scatterLootboxes(in: crateMap, avoiding: claims, and: trees,
                                         around: arcades, reserving: rareSites, using: &rng)

        var baseLayouts: [TeamID: BaseLayout] = [:]
        for index in 0..<TeamID.count {
            let team = TeamID(index)
            guard let claim = claims[team] else { continue }
            baseLayouts[team] = BaseLayoutFactory.make(for: claim, using: &rng)
        }

        return GeneratedMap(map: map,
                            claims: claims,
                            trees: trees,
                            biomes: biomes,
                            lootboxes: lootboxes,
                            arcades: arcades,
                            baseLayouts: baseLayouts,
                            localTeam: localTeam,
                            seed: seed,
                            rareSites: rareSites,
                            pois: pois,
                            river: river)
    }

    /// Eight claims, one to a sector, scattered inside a band around the middle.
    ///
    /// Every match used to be the same octagon. Eight fixed points on a circle,
    /// shuffled between the teams - so the only thing that changed was which corner
    /// was yours, and after a few games you knew where every base on every map was
    /// before you left home.
    ///
    /// Now each team gets an eighth of the map and lands somewhere inside it: any
    /// angle within its own sector, any radius within a band. That split is what
    /// keeps the change from costing anything. Throwing eight claims at the map at
    /// random produces maps where three teams share a corner and one owns the whole
    /// west side, which is a different match for each of them and nobody agreed to
    /// play the unfair one; a sector each means everybody has neighbours, and the
    /// jitter inside it means nobody knows where.
    ///
    /// WHO gets which sector is still shuffled, so a colour is never a position.
    private static func makeClaims(in map: TileMap,
                                   using rng: inout SeededRandom) -> ([TeamID: BaseClaim], TeamID) {
        let centre = Vec2(x: Double(map.width) / 2, y: Double(map.height) / 2)
        let sector = 2 * Double.pi / Double(TeamID.count)
        // Turned so the gap between two bases faces the mountain, wherever on
        // the edge it is (Dec 2026).
        let turn = map.rim?.mountain.map { ($0.centre - centre).angle } ?? sector / 2

        // Relaxed a tile at a time when a sector cannot find room, which the
        // measurement says happens on about three maps in a hundred. A layout that
        // is slightly tight beats a generator that can hang, and the floor stops it
        // relaxing into claims that overlap.
        var spacing = GameConfig.Map.claimSpacing
        var positions: [GridPoint] = []

        for index in 0..<TeamID.count {
            var placed: GridPoint?

            while placed == nil {
                for _ in 0..<MapFactory.claimAttempts {
                    let jitter = GameConfig.Map.claimSectorJitter
                    let offset = Double.random(in: (0.5 - jitter)...(0.5 + jitter), using: &rng)
                    let angle = (Double(index) + offset) * sector + turn

                    let radius = Double.random(in: GameConfig.Map.claimRadius, using: &rng)
                    let spot = centre + Vec2.fromAngle(angle) * radius
                    let tile = MapFactory.clamped(spot, in: map)

                    let clear = MapFactory.standsClear(tile, in: map) && positions.allSatisfy {
                        (Vec2(x: Double($0.col), y: Double($0.row))
                            - Vec2(x: Double(tile.col), y: Double(tile.row))).length >= spacing
                    } && MapFactory.leavesGap(tile, from: positions)

                    if clear {
                        placed = tile
                        break
                    }
                }

                if placed == nil {
                    spacing -= 1

                    // Out of room even at the floor: take the middle of the sector
                    // and move on. A map that is tight in one corner is a worse map;
                    // a generator that never returns is not a map at all.
                    if spacing < GameConfig.Map.claimSpacingFloor {
                        placed = MapFactory.fallbackSpot(sector: index, of: sector, turned: turn, around: centre,
                                                         clearOf: positions, in: map)
                    }
                }
            }

            positions.append(placed ?? GridPoint(col: map.width / 2, row: map.height / 2))
        }

        positions.shuffle(using: &rng)

        var claims: [TeamID: BaseClaim] = [:]
        for index in 0..<TeamID.count {
            let team = TeamID(index)
            claims[team] = BaseClaim(team: team,
                                     centredOn: positions[index],
                                     size: GameConfig.Map.claimSize)
        }

        // Which colour you play is part of the match, so it comes from the seed too.
        let localTeam = TeamID(Int.random(in: 0..<TeamID.count, using: &rng))

        return (claims, localTeam)
    }

    /// Whether a claim centred here leaves at least GameConfig.Map.claimGap
    /// tiles of open ground between it and every claim already placed (Dec
    /// 2026: "Bases should have at least 1 block buffer between them"). The
    /// distance between centres alone let two claims sit edge to edge, or
    /// even share a row of tiles, when they were offset on both axes.
    private static func leavesGap(_ tile: GridPoint, from placed: [GridPoint]) -> Bool {
        let apart = GameConfig.Map.claimSize + GameConfig.Map.claimGap
        return placed.allSatisfy {
            max(abs($0.col - tile.col), abs($0.row - tile.row)) >= apart
        }
    }

    /// Whether a base centred here is well inside a round map (Dec 2026):
    /// every corner a tile and a half off the mist, and clear of the mountain.
    private static func standsClear(_ tile: GridPoint, in map: TileMap) -> Bool {
        guard let rim = map.rim else { return true }
        let half = Double(GameConfig.Map.claimSize) / 2
        let centre = tile.center
        for dx in [-half, half] {
            for dy in [-half, half] {
                let corner = Vec2(x: centre.x + dx, y: centre.y + dy)
                if (corner - rim.centre).length > rim.radius - 1.4 { return false }
            }
        }
        guard let mountain = rim.mountain else { return true }
        let reach = GameConfig.Map.claimSize / 2 + 1
        for dx in -reach...reach {
            for dy in -reach...reach {
                let spot = Vec2(x: centre.x + Double(dx), y: centre.y + Double(dy))
                if mountain.contains(spot, grownBy: 1.6) { return false }
            }
        }
        return true
    }

    /// Where a sector's claim goes when no random spot fits even at the
    /// spacing floor: the first spot, walking out from the sector's middle
    /// (angle, then radius, in a fixed order so no random number is spent),
    /// that still leaves the gap. The sector's middle at the outer radius if
    /// even that fails, as before.
    private static func fallbackSpot(sector index: Int, of sector: Double, turned turn: Double, around centre: Vec2,
                                     clearOf placed: [GridPoint], in map: TileMap) -> GridPoint {
        let radii = GameConfig.Map.claimRadius
        for step in 0...40 {
            let offset = 0.5 + Double((step + 1) / 2) * 0.025 * (step % 2 == 0 ? 1 : -1)
            let angle = (Double(index) + offset) * sector + turn
            var radius = radii.upperBound
            while radius >= radii.lowerBound {
                let tile = MapFactory.clamped(centre + Vec2.fromAngle(angle) * radius, in: map)
                if leavesGap(tile, from: placed), standsClear(tile, in: map) { return tile }
                radius -= 0.5
            }
        }
        let angle = (Double(index) + 0.5) * sector + turn
        return MapFactory.clamped(centre + Vec2.fromAngle(angle) * radii.upperBound, in: map)
    }

    /// How many spots a sector tries before the spacing is relaxed.
    private static let claimAttempts = 60

    /// Keeps a claim's centre far enough from the edge that its whole nine tiles,
    /// and the wall its owner will build round them, are on the map.
    private static func clamped(_ spot: Vec2, in map: TileMap) -> GridPoint {
        let margin = GameConfig.Map.claimMargin

        return GridPoint(col: min(max(Int(spot.x.rounded()), margin), map.width - 1 - margin),
                         row: min(max(Int(spot.y.rounded()), margin), map.height - 1 - margin))
    }

    private static func sealEdges(of map: inout TileMap) {
        // A round map: everything past the circle, and the mountain (Dec 2026).
        if map.rim != nil {
            for row in 0..<map.height {
                for col in 0..<map.width {
                    let tile = GridPoint(col: col, row: row)
                    if map.isRim(tile) { map[tile] = .stone }
                }
            }
            return
        }
        for col in 0..<map.width {
            map[GridPoint(col: col, row: 0)] = .stone
            map[GridPoint(col: col, row: map.height - 1)] = .stone
        }
        for row in 0..<map.height {
            map[GridPoint(col: 0, row: row)] = .stone
            map[GridPoint(col: map.width - 1, row: row)] = .stone
        }
    }

    // MARK: - Trees

    private static func plantTrees(in map: TileMap,
                                   biomes: BiomeMap,
                                   avoiding claims: [TeamID: BaseClaim],
                                   and arcades: [Arcade],
                                   keepClear: Set<GridPoint> = [],
                                   using rng: inout SeededRandom) -> [TreePatch] {
        // The clear block round every machine - its footprint and the rings it
        // pays tokens into - which no tree may reach into.
        let machineTiles = Set(arcades.flatMap { $0.tiles(within: GameConfig.Arcade.clearance) })

        var planted: [TreePatch] = []

        // treePatchCount is for an all-plains map; scale it by how dense this map's biomes are.
        let density = GameConfig.Biomes.treeDensity
        let densest = density.values.max() ?? 1
        let shares = biomes.shares
        // Summed in case order, so floating point never makes two devices disagree.
        let average = Biome.allCases.reduce(0.0) { $0 + (shares[$1] ?? 0) * (density[$1] ?? 1) }
        let target = Int((Double(GameConfig.Map.treePatchCount) * average).rounded())

        // Placement can fail, so try more often than we need and stop once we have
        // enough. A fixed attempt budget means generation always terminates.
        let attempts = target * 40

        for _ in 0..<attempts {
            guard planted.count < target else { break }

            let size = GameConfig.Map.treePatchSizes.randomElement(using: &rng) ?? 2
            let factor = GameConfig.Trees.collisionRadiusFactor[size] ?? 0.85

            // Draw every random value up front and in a fixed order, so the same
            // seed always produces the same forest.
            let col = Int.random(in: 1...(map.width - size - 1), using: &rng)
            let row = Int.random(in: 1...(map.height - size - 1), using: &rng)
            let speed = Double.random(in: GameConfig.Trees.minSpin...GameConfig.Trees.maxSpin,
                                      using: &rng)
            let clockwise = Bool.random(using: &rng)
            let startAngle = Double.random(in: 0..<(2 * .pi), using: &rng)
            // Kept in proportion to the local biome's density; drawn every time so the order stays fixed.
            let keep = Double.random(in: 0..<1, using: &rng)

            let candidate = TreePatch(
                origin: GridPoint(col: col, row: row),
                size: size,
                radius: Double(size) / 2 * factor,
                spin: clockwise ? speed : -speed,
                initialRotation: startAngle
            )

            let local = density[biomes.biome(at: candidate.centre)] ?? 1
            guard keep < local / densest else { continue }

            guard isClear(candidate, of: planted, and: claims, biomes: biomes, in: map) else { continue }
            guard !machineTiles.contains(where: { candidate.overlaps($0) }) else { continue }
            guard !keepClear.contains(where: { candidate.overlaps($0) }) else { continue }
            planted.append(candidate)
        }

        return planted
    }

    private static func treeGap(in biome: Biome) -> Double {
        GameConfig.Biomes.treeGap[biome] ?? GameConfig.Trees.spacing
    }

    /// A clump needs clear space around it: away from other clumps so they read as
    /// separate, and away from every claim so nobody is ever penned into their base.
    ///
    /// And every gap it leaves has to be one a player FITS through. A player is
    /// under a tile wide but nearly two tall, so a gap is measured against the
    /// player's size across it: two clumps side by side need a player's width
    /// between them to walk up through, two stacked need a player's height to
    /// walk across. The same goes for the gap beside a base and along the stone
    /// edge of the map, so no clump ever closes off a corner.
    private static func isClear(_ candidate: TreePatch,
                                of planted: [TreePatch],
                                and claims: [TeamID: BaseClaim],
                                biomes: BiomeMap,
                                in map: TileMap) -> Bool {
        let width = GameConfig.Player.halfWidth * 2 + GameConfig.Trees.passageMargin
        let height = GameConfig.Player.halfDepth * 2 + GameConfig.Trees.passageMargin

        let ownGap = treeGap(in: biomes.biome(at: candidate.centre))
        for other in planted {
            let delta = candidate.centre - other.centre
            let distance = delta.length
            guard distance > 0.0001 else { return false }

            // How much of a player lies along the line between the two: their
            // width if the clumps are side by side, their height if stacked.
            let across = abs(delta.x) / distance * width + abs(delta.y) / distance * height

            // The wider of the two biomes' gaps, so a forest edge stays walkable
            // from both sides - and never less than a player.
            let gap = max(ownGap, treeGap(in: biomes.biome(at: other.centre)), across)
            if distance < candidate.radius + other.radius + gap { return false }
        }

        for claim in claims.values {
            // The claim, grown by a player's width at the sides and a player's
            // height above and below, so there is always a way round a base.
            let closest = candidate.closestPoint(
                inBox: Vec2(x: Double(claim.origin.col) - width,
                            y: Double(claim.origin.row) - height),
                to: Vec2(x: Double(claim.origin.col + claim.size) + width,
                         y: Double(claim.origin.row + claim.size) + height)
            )
            if (closest - candidate.centre).length < candidate.radius { return false }
        }

        // Off the stone border by enough to walk between the two - or off the
        // mist and the mountain, on a round map.
        let centre = candidate.centre
        let radius = candidate.radius
        if let rim = map.rim { return rim.room(at: centre) - radius >= height }
        guard centre.x - radius >= 1 + width,
              centre.x + radius <= Double(map.width - 1) - width,
              centre.y - radius >= 1 + height,
              centre.y + radius <= Double(map.height - 1) - height else { return false }

        return true
    }
}

// MARK: - Arcades

extension MapFactory {

    /// A handful of machines on open ground.
    ///
    /// The footprint AND the ring around it both have to be clear. A machine needs
    /// somewhere to put a token or it pays out nothing, so one that spawns already
    /// hemmed in by trees would be dead scenery for the whole match.
    fileprivate static func placeArcades(in map: TileMap,
                                         avoiding claims: [TeamID: BaseClaim],
                                         and trees: [TreePatch],
                                         near pois: [POI] = [],
                                         using rng: inout SeededRandom) -> [Arcade] {
        var placed: [Arcade] = []
        let kind: ArcadeKind = Bodies.solid ? .mini : .full
        // One beside each place first (Dec 2026: "have kiosks nearby"): the
        // nearest spot round it that fits, a couple of tiles out.
        for poi in pois where placed.count < GameConfig.Arcade.count {
            var spots: [GridPoint] = []
            for out in 2...5 {
                let low = GridPoint(col: poi.origin.col - out - kind.width + 1, row: poi.origin.row - out - kind.height + 1)
                let high = GridPoint(col: poi.origin.col + poi.size + out - 1, row: poi.origin.row + poi.size + out - 1)
                for row in low.row...high.row {
                    for col in low.col...high.col
                    where row == low.row || row == high.row || col == low.col || col == high.col {
                        spots.append(GridPoint(col: col, row: row))
                    }
                }
            }
            for spot in spots {
                guard spot.col >= 2, spot.row >= 2,
                      spot.col <= map.width - kind.width - 2, spot.row <= map.height - kind.height - 2 else { continue }
                let candidate = Arcade(id: ArcadeID(placed.count), kind: kind, origin: spot, owner: nil,
                                       emitTimer: Double(placed.count) * 0.7)
                if isClear(candidate, in: map, of: placed, trees: trees, claims: claims) {
                    placed.append(candidate)
                    break
                }
            }
        }
        // Measured: at 40 tries each, one map in fourteen came up a machine short.
        // At 80 it is one in three hundred. Generation happens once, so the extra
        // rejections cost nothing anyone can perceive.
        let attempts = GameConfig.Arcade.count * 80

        for _ in 0..<attempts {
            guard placed.count < GameConfig.Arcade.count else { break }

            // The map's own are always cabinets. A mini is something you find in
            // a crate and stand up behind your own wall - the point of the four out
            // here is that they are the best machines on the board and the risky
            // way to earn, and a small one in the open would be neither.
            // In the 3D world there are no big cabinets: the map's are minis.
            let size: ArcadeKind = Bodies.solid ? .mini : .full

            let col = Int.random(in: 2...(map.width - size.width - 2), using: &rng)
            let row = Int.random(in: 2...(map.height - size.height - 2), using: &rng)
            let stagger = Double.random(in: 0...GameConfig.Arcade.emitInterval, using: &rng)

            let candidate = Arcade(id: ArcadeID(placed.count),
                                   kind: size,
                                   origin: GridPoint(col: col, row: row),
                                   owner: nil,
                                   emitTimer: stagger)

            guard isClear(candidate, in: map, of: placed, trees: trees, claims: claims) else {
                continue
            }
            placed.append(candidate)
        }

        // Still short on a round map, where six bases leave little ground this far
        // from all of them: the rest come a bit nearer to one, each wherever is
        // furthest from any other kiosk, so no stretch is a long walk from one
        // (Dec 2026: "maybe a couple more kiosks and watch towers"). The map's own
        // pay no tokens out any more, so one clear tile round them is enough.
        guard map.rim != nil else { return placed }
        for (clearance, spacing) in GameConfig.Arcade.nearer where placed.count < GameConfig.Arcade.count {
            var open: [Arcade] = []
            for row in 2...(map.height - kind.height - 2) {
                for col in 2...(map.width - kind.width - 2) {
                    let candidate = Arcade(id: ArcadeID(0), kind: kind, origin: GridPoint(col: col, row: row),
                                           owner: nil, emitTimer: 0)
                    if isClear(candidate, in: map, of: [], trees: trees, claims: claims,
                               margin: 1, clearance: clearance) { open.append(candidate) }
                }
            }
            while placed.count < GameConfig.Arcade.count {
                var best: (gap: Double, origin: GridPoint)?
                for spot in open {
                    var gap = 99.0
                    for other in placed { gap = min(gap, (spot.centre - other.centre).length) }
                    if let held = best, held.gap >= gap { continue }
                    if gap >= spacing { best = (gap, spot.origin) }
                }
                guard let best else { break }
                placed.append(Arcade(id: ArcadeID(placed.count), kind: kind, origin: best.origin, owner: nil,
                                     emitTimer: Double(placed.count) * 0.7))
            }
        }
        return placed
    }

    private static func isClear(_ candidate: Arcade,
                                in map: TileMap,
                                of placed: [Arcade],
                                trees: [TreePatch],
                                claims: [TeamID: BaseClaim],
                                margin: Int = GameConfig.Arcade.clearance,
                                clearance: Double = GameConfig.Arcade.claimClearance) -> Bool {
        // Standing room, paying-out room, and room to WALK to what it pays out -
        // see Arcade.tiles(within:). A token on the ring with a tree behind it is
        // a token you can see and cannot reach, and that is most of what made the
        // machines on the map feel stingy.
        for tile in candidate.tiles(within: margin) {
            guard map.contains(tile), map[tile] == .floor else { return false }
            if trees.contains(where: { $0.overlaps(tile) }) { return false }
        }

        for other in placed {
            let gap = (candidate.centre - other.centre).length
            if gap < GameConfig.Arcade.spacing { return false }
        }

        // Well away from every base. Tokens should be worth leaving home for.
        for claim in claims.values {
            let home = Box(lower: Vec2(x: Double(claim.origin.col), y: Double(claim.origin.row)),
                           upper: Vec2(x: Double(claim.origin.col + claim.size),
                                       y: Double(claim.origin.row + claim.size)))
            if home.expanded(by: clearance)
                .intersects(candidate.hitbox) { return false }
        }

        return true
    }
}

// MARK: - Places to go (Dec 2026)

extension MapFactory {

    /// Where the fort goes: the nearest spot to the middle with a clear tile
    /// all round it, off every base and the river. Tried in a fixed order.
    static func fortSpot(in map: TileMap, bases: [BaseClaim], river: Set<GridPoint>) -> GridPoint? {
        let size = GameConfig.POIs.fortSize
        let gap = Int(GameConfig.POIs.claimClearance)
        let mid = GridPoint(col: map.width / 2 - size / 2, row: map.height / 2 - size / 2)

        func fits(_ origin: GridPoint) -> Bool {
            for base in bases {
                if origin.col < base.origin.col + base.size + gap, origin.col + size > base.origin.col - gap,
                   origin.row < base.origin.row + base.size + gap, origin.row + size > base.origin.row - gap {
                    return false
                }
            }
            for row in (origin.row - 1)...(origin.row + size) {
                for col in (origin.col - 1)...(origin.col + size) {
                    let tile = GridPoint(col: col, row: row)
                    if map[tile] != .floor || river.contains(tile) { return false }
                }
            }
            return true
        }

        for radius in 0...14 {
            for dRow in -radius...radius {
                for dCol in -radius...radius where max(abs(dCol), abs(dRow)) == radius {
                    let origin = GridPoint(col: mid.col + dCol, row: mid.row + dRow)
                    if fits(origin) { return origin }
                }
            }
        }
        return nil
    }

    /// Where rare crates come: the fort's courtyard, the foot of each tower, the
    /// windmill's door, the beach by the parasol, beside the pond's jetty and
    /// at the foot of the mountain. In open ground, clear of the bases, and
    /// never two together.
    fileprivate static func rareSpots(in map: TileMap, pois: [POI], river: River?, claims: [BaseClaim]) -> [GridPoint] {
        var sites: [GridPoint] = []
        for poi in pois {
            switch poi.kind {
            case .fort: sites.append(GridPoint(col: poi.origin.col + poi.size / 2, row: poi.origin.row + poi.size / 2))
            case .tower, .windmill: if let foot = poi.lookout { sites.append(foot) }
            }
        }
        guard let rim = map.rim else { return sites }

        func open(_ tile: GridPoint) -> Bool {
            guard map[tile] == .floor, map.room(at: tile.center) >= TileMap.crateRoom else { return false }
            if let river, river.keepClear.contains(tile) { return false }
            if claims.contains(where: { $0.isNear(tile, within: BaseClaim.crateGap) }) { return false }
            if pois.contains(where: { ($0.centre - tile.center).length < Double($0.size) / 2 + 2 }) { return false }
            return !sites.contains(where: { ($0.center - tile.center).length < 6 })
        }
        /// The nearest open tile to a point, up to four away.
        func add(near point: Vec2) {
            let middle = GridPoint(containing: point)
            var best: (gap: Double, tile: GridPoint)?
            for dy in -4...4 {
                for dx in -4...4 {
                    let tile = GridPoint(col: middle.col + dx, row: middle.row + dy)
                    let gap = (tile.center - point).length
                    if let held = best, held.gap <= gap { continue }
                    if open(tile) { best = (gap, tile) }
                }
            }
            if let best { sites.append(best.tile) }
        }
        if let cove = rim.cove { add(near: cove.spot(on: rim, out: -2.6, along: 0.8)) }
        if let jetty = river?.jetty, let first = jetty.tiles.first {
            let across = Vec2(x: -jetty.along.y, y: jetty.along.x)
            add(near: first.center - jetty.along * 2.5 + across * 2)
        }
        if let mountain = rim.mountain {
            let inward = (rim.centre - mountain.centre).normalized()
            var out = 5.0
            while out < 14, mountain.room(at: mountain.centre + inward * out) < 1.8 { out += 0.25 }
            add(near: mountain.centre + inward * out)
        }
        return sites
    }

    /// The ruined fort, as near the middle as there is room, then the windmill
    /// and the towers out between the bases. Marks their stone into the map.
    fileprivate static func placePOIs(in map: inout TileMap,
                                      avoiding claims: [TeamID: BaseClaim],
                                      river: Set<GridPoint>,
                                      using rng: inout SeededRandom) -> [POI] {
        var placed: [POI] = []

        /// Room for a footprint of `size` at `origin`: all floor with a ring of
        /// `margin` round it, well off every base and every other place.
        func fits(_ origin: GridPoint, size: Int, margin: Int, spacing: Double,
                  clearance: Double = GameConfig.POIs.claimClearance) -> Bool {
            for row in (origin.row - margin)...(origin.row + size - 1 + margin) {
                for col in (origin.col - margin)...(origin.col + size - 1 + margin) {
                    let tile = GridPoint(col: col, row: row)
                    guard col >= 2, row >= 2, col <= map.width - 3, row <= map.height - 3,
                          map[tile] == .floor, !river.contains(tile) else { return false }
                }
            }
            let box = Box(lower: Vec2(x: Double(origin.col), y: Double(origin.row)),
                          upper: Vec2(x: Double(origin.col + size), y: Double(origin.row + size)))
            for claim in claims.values {
                let home = Box(lower: Vec2(x: Double(claim.origin.col), y: Double(claim.origin.row)),
                               upper: Vec2(x: Double(claim.origin.col + claim.size),
                                           y: Double(claim.origin.row + claim.size)))
                if home.expanded(by: clearance).intersects(box) { return false }
            }
            let centre = Vec2(x: Double(origin.col) + Double(size) / 2, y: Double(origin.row) + Double(size) / 2)
            for other in placed where (other.centre - centre).length < spacing { return false }
            // Not on the beach spot: that is a place already.
            if let rim = map.rim, let cove = rim.cove,
               (cove.spot(on: rim, out: -1, along: 0) - centre).length < 7.5 { return false }
            return true
        }

        // The fort: the nearest spot to the middle that fits. The river has
        // already looked for it, so it leaves the room - see RiverFactory.
        let size = GameConfig.POIs.fortSize
        if let origin = fortSpot(in: map, bases: Array(claims.values), river: river) {
            // The ring, open in the middle of every side, and fallen in at one
            // more spot on each side (never a corner).
            var stones: [GridPoint] = []
            let last = size - 1
            let doorway = size / 2
            var fallen = Set<GridPoint>()
            for side in 0..<4 {
                let choices = (1..<last).filter { abs($0 - doorway) > 1 }
                guard let pick = choices.randomElement(using: &rng) else { continue }
                switch side {
                case 0: fallen.insert(GridPoint(col: pick, row: 0))
                case 1: fallen.insert(GridPoint(col: pick, row: last))
                case 2: fallen.insert(GridPoint(col: 0, row: pick))
                default: fallen.insert(GridPoint(col: last, row: pick))
                }
            }
            for row in 0...last {
                for col in 0...last {
                    let edge = row == 0 || row == last || col == 0 || col == last
                    guard edge else { continue }
                    let local = GridPoint(col: col, row: row)
                    let door = (col == doorway && (row == 0 || row == last))
                        || (row == doorway && (col == 0 || col == last))
                    if door || fallen.contains(local) { continue }
                    stones.append(GridPoint(col: origin.col + col, row: origin.row + row))
                }
            }
            for tile in stones { map[tile] = .stone }
            placed.append(POI(kind: .fort, origin: origin, size: size, stones: stones, lookout: nil))
        }

        // The windmill: one a map, so every spot is looked at, and if there is
        // none with the usual room round it, a little less will do.
        let mill = GameConfig.POIs.windmillSize
        for (clearance, spacing) in [(GameConfig.POIs.claimClearance, GameConfig.POIs.spacing), (4.0, 10.0), (3.0, 9.0), (2.0, 8.0)] {
            var spots: [GridPoint] = []
            for row in 4...(map.height - mill - 3) {
                for col in 3...(map.width - mill - 3) {
                    let origin = GridPoint(col: col, row: row)
                    if fits(origin, size: mill, margin: 1, spacing: spacing, clearance: clearance) { spots.append(origin) }
                }
            }
            guard let origin = spots.randomElement(using: &rng) else { continue }
            var stones: [GridPoint] = []
            for row in 0..<mill {
                for col in 0..<mill { stones.append(GridPoint(col: origin.col + col, row: origin.row + row)) }
            }
            for tile in stones { map[tile] = .stone }
            placed.append(POI(kind: .windmill, origin: origin, size: mill, stones: stones,
                              lookout: GridPoint(col: origin.col + mill / 2, row: origin.row - 1)))
            break
        }

        // The towers: well apart, and like the windmill a little closer in if
        // that is what it takes to have them all (Dec 2026: "maybe a couple more
        // kiosks and watch towers").
        for _ in 0..<GameConfig.POIs.towerCount {
            for (clearance, spacing) in [(GameConfig.POIs.claimClearance, GameConfig.POIs.spacing), (4.0, 10.0), (3.0, 9.0)] {
                var spots: [GridPoint] = []
                for row in 4...(map.height - 5) {
                    for col in 3...(map.width - 6) {
                        // The footings and the lookout below them (lower row =
                        // nearer the camera).
                        let origin = GridPoint(col: col, row: row), below = GridPoint(col: col, row: row - 1)
                        if fits(origin, size: 2, margin: 1, spacing: spacing, clearance: clearance),
                           fits(below, size: 2, margin: 1, spacing: spacing, clearance: clearance) { spots.append(origin) }
                    }
                }
                guard let origin = spots.randomElement(using: &rng) else { continue }
                let col = origin.col, row = origin.row
                let stones = [origin, GridPoint(col: col + 1, row: row),
                              GridPoint(col: col, row: row + 1), GridPoint(col: col + 1, row: row + 1)]
                for tile in stones { map[tile] = .stone }
                placed.append(POI(kind: .tower, origin: origin, size: 2, stones: stones,
                                  lookout: GridPoint(col: col, row: row - 1)))
                break
            }
        }
        return placed
    }
}

// MARK: - Lootboxes

extension MapFactory {

    fileprivate static func scatterLootboxes(in map: TileMap,
                                             avoiding claims: [TeamID: BaseClaim],
                                             and trees: [TreePatch],
                                             around arcades: [Arcade],
                                             reserving rareSites: [GridPoint],
                                             using rng: inout SeededRandom) -> [Lootbox] {
        var placed: [Lootbox] = []
        let attempts = GameConfig.Loot.lootboxCount * 30

        for _ in 0..<attempts {
            guard placed.count < GameConfig.Loot.lootboxCount else { break }

            let tile = GridPoint(col: Int.random(in: 1...(map.width - 2), using: &rng),
                                 row: Int.random(in: 1...(map.height - 2), using: &rng))

            guard map[tile] == .floor, map.room(at: tile.center) >= TileMap.crateRoom else { continue }

            // Not inside anyone's base - the whole point is that you go out for
            // loot - and not hard up against one (Dec 2026).
            if claims.values.contains(where: { $0.isNear(tile, within: BaseClaim.crateGap) }) { continue }

            // Not buried inside a tree clump, where you could never reach it.
            if trees.contains(where: { $0.overlaps(tile) }) { continue }

            // Not inside a machine, and not pressed against one either - a crate in
            // the ring is one less place a token can be paid out to.
            let boxed = Box(tile: tile)
            if arcades.contains(where: { $0.hitbox.expanded(by: 1).intersects(boxed) }) { continue }

            // Spread out, so one corner of the map is not the only place worth going.
            let centre = tile.center
            let tooClose = placed.contains {
                ($0.position - centre).length < GameConfig.Loot.lootboxSpacing
            } || rareSites.contains {
                ($0.center - centre).length < GameConfig.Loot.lootboxSpacing
            }
            if tooClose { continue }

            // Never rare (Nov 2026). Rare crates only turn up at the machines -
            // see rareSites and World.tickRareSites.
            placed.append(Lootbox(id: LootboxID(placed.count), tile: tile, rare: false))
        }

        return placed
    }
}

// MARK: - Rare crate sites

extension MapFactory {

    /// One spot beside each map arcade where its rare crates turn up (Nov 2026).
    /// Heath: rare crates "should also only spawn on arcade sites and be more
    /// rare". In front of the machine if there is room, then either side, then
    /// behind - the first open floor tile, in that fixed order, so no random
    /// number is spent and a seed builds the same map it always did. Just
    /// outside the ring where the machine pays tokens out.
    fileprivate static func findRareSites(around arcades: [Arcade], in map: TileMap,
                                          avoiding claims: [TeamID: BaseClaim],
                                          and trees: [TreePatch]) -> [GridPoint] {
        arcades.compactMap { arcade -> GridPoint? in
            let c = arcade.origin.col, r = arcade.origin.row
            let w = arcade.width, h = arcade.height
            let candidates = [
                GridPoint(col: c, row: r - 2), GridPoint(col: c + w - 1, row: r - 2),
                GridPoint(col: c - 2, row: r), GridPoint(col: c + w + 1, row: r),
                GridPoint(col: c, row: r + h + 1), GridPoint(col: c + w - 1, row: r + h + 1)
            ]
            return candidates.first { tile in
                tile.col >= 1 && tile.row >= 1
                    && tile.col <= map.width - 2 && tile.row <= map.height - 2
                    && map[tile] == .floor
                    && !claims.values.contains(where: { $0.contains(tile) })
                    && !trees.contains(where: { $0.overlaps(tile) })
                    && !arcades.contains(where: { $0.hitbox.expanded(by: 1).intersects(Box(tile: tile)) })
            }
        }
    }
}
