//
//  TileMap.swift
//  Loot Wars
//
//  The map is one flat array, not an array of arrays - simpler to reason about
//  and much friendlier to the CPU cache.
//

import Foundation

struct TileMap: Codable {
    let width: Int
    let height: Int
    private var tiles: [TileType]
    /// The edge of a round map (Dec 2026) - see MapRim. Nil for a square one.
    var rim: MapRim?

    init(width: Int, height: Int, filledWith fill: TileType = .floor) {
        self.width = width
        self.height = height
        self.tiles = Array(repeating: fill, count: width * height)
    }

    func contains(_ point: GridPoint) -> Bool {
        point.col >= 0 && point.col < width && point.row >= 0 && point.row < height
    }

    /// Reading off the edge of the map gives you stone, so the world is sealed by
    /// default and nothing can ever wander into empty space.
    subscript(_ point: GridPoint) -> TileType {
        get {
            guard contains(point) else { return .stone }
            return tiles[point.row * width + point.col]
        }
        set {
            guard contains(point) else { return }
            tiles[point.row * width + point.col] = newValue
        }
    }

    /// Every tile with somebody's block on it, in row order. Read straight off
    /// the array, for the places that go over the whole map each time a wall
    /// changes (Dec 2026, performance).
    var blocks: [(index: Int, owner: TeamID)] {
        var found: [(index: Int, owner: TeamID)] = []
        for index in tiles.indices {
            if case .block(let owner) = tiles[index] { found.append((index, owner)) }
        }
        return found
    }

    /// Whether a tile stops a particular team from moving through it.
    ///
    /// Note this is a question, not a property: a wall is solid to everyone EXCEPT
    /// the team that built it. That is what lets a base wall keep enemies out
    /// without sealing its owner in.
    func blocksMovement(at point: GridPoint, for team: TeamID) -> Bool {
        switch self[point] {
        case .floor:
            return false
        case .stone, .water:
            return true
        case .block(let owner):
            return owner != team
        }
    }

    /// Is there anything here at all? Used when deciding if a tile is free to build on.
    func isOccupied(_ point: GridPoint) -> Bool {
        self[point] != .floor
    }

    /// Whether a shot, a throw or a line of sight stops here. Everything
    /// that is not floor - except water, which they carry over (Dec 2026).
    func stopsShots(_ point: GridPoint) -> Bool {
        let tile = self[point]
        // A round map's edge (Dec 2026): you stand right up to the circle, so
        // you may be on a tile that is mostly mist. A shot goes on until the
        // whole tile is past the edge, or it would stop in the barrel.
        if tile == .stone, let rim, isRim(point) { return rim.room(at: point.center) < -0.75 }
        return tile != .floor && tile != .water
    }
}
