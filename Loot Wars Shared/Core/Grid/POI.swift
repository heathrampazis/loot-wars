//
//  POI.swift
//  Loot Wars
//
//  Places worth walking to between the bases (Dec 2026). Heath: "I want to
//  make significant map improvements, its too boring and repetitive ... POIs
//  to explore ... the POIs are more like the watch tower or like a ruined fort
//  etc. Nothing crazy, lets start simple."
//
//  Three kinds, all made of stone tiles (indestructible, like the map edge):
//    fort  - a ruined square of wall round a small courtyard near the middle,
//            gaps where it has fallen in, and a rare crate in the courtyard
//            that comes back now and then (it is one of the rare sites).
//    tower - a wooden watchtower on stone footings; stand on the spot at its
//            foot (the ladder) and the camera draws back so you see much
//            further - see World.atLookout.
//    windmill - one a map, solid, its sails turning; the lookout is the tile
//            at its door, where its rare crate comes.
//

struct POI: Codable {
    enum Kind: Equatable, Codable {
        case fort
        case tower
        case windmill
    }

    let kind: Kind
    /// Bottom-left tile of the footprint.
    let origin: GridPoint
    /// The footprint's side, in tiles.
    let size: Int
    /// The tiles that are stone: the fort's standing wall, the tower's footings.
    let stones: [GridPoint]
    /// The tower's lookout spot - the tile at the foot of its ladder - or the
    /// windmill's doorstep.
    let lookout: GridPoint?

    var centre: Vec2 {
        Vec2(x: Double(origin.col) + Double(size) / 2, y: Double(origin.row) + Double(size) / 2)
    }

    func contains(_ tile: GridPoint) -> Bool {
        tile.col >= origin.col && tile.col < origin.col + size
            && tile.row >= origin.row && tile.row < origin.row + size
    }
}
