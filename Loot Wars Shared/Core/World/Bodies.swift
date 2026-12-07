//
//  Bodies.swift
//  Loot Wars
//
//  What shape things are for collisions, pickups and reach (Dec 2026).
//
//  The 2D game's shapes are its art's: a figure is a tall box the height of its
//  sprite, with its feet at the bottom, and furniture fills most of its tiles.
//  The 3D world draws different things - a figure is a round body standing on
//  the spot, an arcade is a slim cabinet in the middle of its footprint - so a
//  3D match uses the 3D models' footprints instead, and walls, pickups,
//  bullets and reach all agree with what is on screen.
//
//  Set by the app when a match starts and never during one, so the simulation
//  stays deterministic. Everything that asks about a shape (Actor.hitbox,
//  Actor.feet, GameConfig.Player's half sizes, the furniture hitboxes) reads it
//  here; nothing else needs to know.
//

enum Bodies {

    /// True in a 3D match: the 3D models' shapes. False (the 2D shapes) otherwise.
    /// How much further than the body a pickup reaches, in tiles, in 3D.
    static let pickupReach = 0.3

    /// How much further a chest can be reached from, in tiles, in 3D.
    static let chestReachBonus = 0.6

    static var solid = false

    /// Half the figure's footprint: its body is 0.33 tiles round, and a box a
    /// little inside that circle is what it bumps into things with.
    static let figureHalf: Double = 0.3

    /// The chest model: 0.86 wide, 0.60 deep.
    static let chestSize = Vec2(x: 0.86, y: 0.60)

    /// The esky model at its map size (1.0 x 0.62, shown at 0.92).
    static let lootboxSize = Vec2(x: 0.92, y: 0.57)

    /// The arcade cabinet at its map size (Stage3D shows a full machine at 1.7
    /// and a mini at 1.3): 0.66 wide and 0.70 deep, sitting a little towards
    /// the front (south) of its footprint because the control panel sticks out.
    /// Shots in 3D are balls (Dec 2026: Heath, "almost feel like balls"), this
    /// big. They fly at the 2D speed - slower ones read as hovering - and only
    /// LOOK as if they bounce (Stage3D); a ball hits whatever it TOUCHES, not
    /// only what its centre is inside, so every target is this much bigger to a shot.
    static let ballRadius: Double = 0.16

    /// How much bigger a target is to a shot: the ball's radius in 3D, nothing in 2D.
    static var shotReach: Double { solid ? ballRadius : 0 }

    static func arcade(_ kind: ArcadeKind) -> (size: Vec2, south: Double) {
        let scale = kind == .full ? 1.7 : 1.3
        return (Vec2(x: 0.66 * scale, y: 0.70 * scale), 0.05 * scale)
    }
}
