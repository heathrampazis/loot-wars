//
//  ToonIsland.swift
//  Loot Wars
//
//  The round map as an island (Dec 2026): the shoreline, the beach, palms on it,
//  a lighthouse on a rock just off it, and by that the spot people go to - a
//  parasol, a ball, a sailing boat. Heath: "can we make it more of an
//  island (lets keep a setting whether to use ocean or fog) surrounding the map.
//  The ocean should look like it did with the HTML. We can also add the light
//  tower and beach to the map this way."
//
//  The sea itself is the river's water shader with the shoreline joined on to the
//  river's banks - see ToonModels.water - so a river runs out into it with no seam. All of it
//  is looks: you are kept on a circle a step or two short of the water. The fog
//  that was the other choice went (Dec 2026: "always ocean").
//

import SceneKit
import simd
import UIKit

enum ToonIsland {

    /// How wide the beach is, in tiles. Wider at the cove - see Shore.
    static let beach: Float = 3.0

    // MARK: - The shoreline

    /// Where the sea begins, and how the shore bulges out and the beach widens at
    /// the cove - see Cove (Core).
    struct Shore {
        let rim: MapRim
        let cove: Cove

        /// How much further out the shore is at the cove, and how much further in
        /// the grass starts.
        static let out: Double = 2.8
        static let wider: Double = 5.6

        func spot(out: Double, along: Double) -> Vec2 { cove.spot(on: rim, out: out, along: along) }

        private func nook(_ point: Vec2) -> Double {
            exp(-26 * (1 - cos((point - rim.centre).angle - cove.angle)))
        }

        /// How wide the beach is at a point's bit of shore.
        func sandWide(at point: Vec2) -> Double { Double(ToonIsland.beach) + Shore.wider * nook(point) }

        /// How far a point is out to sea; less than nothing on land.
        func land(at point: Vec2) -> Double {
            let off = point - rim.centre
            let turn = -off.angle
            let wave: Double = 0.35 * sin(turn * 3 + 1) + 0.2 * sin(turn * 7)
            let disc = off.length - (rim.radius + 1.15 + wave + Shore.out * nook(point))
            guard let mountain = rim.mountain else { return disc }
            let away = point - mountain.centre
            let x = away.x / (Mountain.halfWidth + ToonIsland.berth), y = away.y / (Mountain.halfDepth + ToonIsland.berth)
            let share = max((x * x + y * y).squareRoot(), 0.001)
            return WaterShape.join(disc, away.length * (1 - 1 / share), 3)
        }

        /// Whether a tile is beach (or sea). The sand is painted a whole tile at a
        /// time, like the snow and the forest, so its edge follows the ground's
        /// squares and never cuts one in half (Dec 2026, Heath).
        func isSand(_ tile: GridPoint) -> Bool {
            let point = tile.center
            return land(at: point) + sandWide(at: point) > 0
        }
    }

    /// The shore keeps this far off the mountain.
    private static let berth: Double = 2.4

    // MARK: - The lighthouse

    private static let rock = Toon.h("#B9B3C6"), rockDark = Toon.h("#A7A1B8")

    /// The mockup's lighthouse, on its rock, facing the camera.
    static func lighthouse() -> SCNNode {
        // The lamp is its own piece, in a colour the time of day leaves alone, so
        // it is lit at night.
        let lamp = SCNNode(geometry: SCNCylinder(radius: 0.37, height: 0.62))
        let glow = SCNMaterial()
        glow.lightingModel = .constant
        glow.diffuse.contents = UIColor(red: 1, green: 0.91, blue: 0.62, alpha: 1)
        lamp.geometry?.materials = [glow]
        lamp.position = SCNVector3(0, 5.08, 0)
        lamp.castsShadow = false
        let whole = SCNNode()
        whole.addChildNode(tower())
        whole.addChildNode(lamp)
        return whole
    }

    private static func tower() -> SCNNode {
        ToonModels.cached("lighthouse", scale: 1, shadow: false) { whole in
            let g = whole.sub(Toon.X(F3(0, 0, 0), F3(0, 0, 0), 0.66))
            for (x, z, r) in [(0, 0, 2.5), (2, 0.8, 1.5), (-1.9, 1.1, 1.4), (0.8, 1.9, 1.3), (-0.8, -1.6, 1.5)] as [(Float, Float, Float)] {
                g.add(ToonMountain.lump(r, x + r), Toon.X(F3(x, 0.12 * r, z), F3(0, 0, 0), F3(1, 0.55, 1)), x == 0 ? rock : rockDark, 1)
            }
            let red = Toon.h("#EC7A5E"), white = Toon.h("#FFF6E6"), iron = Toon.h("#4B5268")
            let steps: [(Float, Float)] = [(1.25, 1.13), (1.13, 1.0), (1.0, 0.88), (0.88, 0.78)]
            for (k, step) in steps.enumerated() {
                let band = Toon.lathe([F2(0, 0), F2(step.0, 0), F2(step.1, 1.5), F2(0, 1.5)], 48)
                g.add(band, Toon.X(F3(0, 0.95 + Float(k) * 1.5, 0)), k % 2 == 0 ? red : white, 1)
            }
            g.add(Toon.rcyl(1.12, 0.26, 0.06, 44, 4), Toon.X(F3(0, 7.1, 0)), iron, 1)
            for k in 0..<6 {
                let a = Float(k) * 1.05
                g.add(Toon.rcyl(0.05, 1.0, 0.02, 10, 2), Toon.X(F3(cos(a) * 0.66, 7.7, sin(a) * 0.66)), iron, 1)
            }
            let roof: [F2] = [F2(0, 0), F2(0.8, 0), F2(0.95, 0.08), F2(0.82, 0.32), F2(0.6, 0.56), F2(0.36, 0.74), F2(0.12, 0.85), F2(0, 0.88)]
            g.add(Toon.lathe(roof, 48), Toon.X(F3(0, 8.15, 0)), red, 1)
            g.add(Toon.sphere(0.14, 16), Toon.X(F3(0, 9.1, 0)), Toon.h("#FFD34D"), 1)
            // The door and two windows, on the front.
            g.add(Toon.rbox(0.62, 1.1, 0.16, 0.07, 4), Toon.X(F3(0, 1.6, 1.17), F3(-5, 0, 0)), Toon.h("#3DA27E"), 1)
            g.add(Toon.rbox(0.36, 0.52, 0.12, 0.05, 4), Toon.X(F3(0, 3.4, 1.05), F3(-5, 0, 0)), Toon.h("#A9DDEB"), 0)
            g.add(Toon.rbox(0.34, 0.5, 0.12, 0.05, 4), Toon.X(F3(0, 5.2, 0.92), F3(-5, 0, 0)), Toon.h("#A9DDEB"), 0)
        }
    }

    // MARK: - Palms

    /// One frond: long, flat and drooping, growing out along +z from the crown.
    private static func frond(_ length: Float, _ width: Float) -> Mesh {
        Toon.grid(8, 9) { u, v in
            let a = u * 2 * Float.pi
            let swell: Float = sin(Float.pi * (0.1 + 0.88 * v))
            let w: Float = v > 0.995 ? 0.01 : width * (0.25 + 0.75 * swell)
            // Up a little first, then over.
            let y: Float = 0.5 * v - 1.15 * v * v
            // Its edges hang lower than its spine.
            let fold: Float = -0.35 * w * abs(cos(a))
            let p = F3(cos(a) * w, (y + 0.045 * sin(a) + fold) * length, v * length * (1 - 0.12 * v))
            let lean: Float = 0.5 - 2.3 * v
            return (p, Toon.norm(F3(cos(a) * 0.5, sin(a), -lean * sin(a) * 0.6)))
        }
    }

    /// The mockup's palm: a leaning ringed trunk, seven fronds and three nuts. It
    /// leans away from the camera, or from up there its crown would hide its trunk.
    static func addPalm(to whole: TG) {
        let g = whole.sub(Toon.X(F3(-0.1, 0, 0.3), F3(0, 0, 0), 0.82))
        func trunk(_ t: Float) -> F3 { F3(0.45 * t * t, 3.3 * t, -1.25 * t * t) }
        func ring(_ t: Float) -> (Float) -> F3 {
            let c = trunk(t), r: Float = 0.25 - 0.1 * t
            return { a in F3(c.x + cos(a) * r, c.y, c.z + sin(a) * r) }
        }
        g.add(ToonMountain.loft((0...8).map { ring(Float($0) / 8) }, 14), Toon.X(), Toon.h("#B98455"), 1)
        for t in [0.2, 0.4, 0.6, 0.8] as [Float] {
            let c = trunk(t)
            g.add(Toon.rcyl(0.275 - 0.1 * t, 0.07, 0.03, 20, 3), Toon.X(c, F3(-38 * t, 0, -14 * t)), Toon.h("#9C6B42"), 0)
        }
        let top = trunk(1)
        for k in 0..<7 {
            let turn: Float = Float(k) * 51.4 + 12
            g.add(frond(1.75, 0.3), Toon.X(top, F3(0, turn, 0)), k % 2 == 0 ? Toon.h("#7ACD6E") : Toon.h("#63BE66"), 1)
        }
        for (x, z) in [(0.17, 0.15), (-0.14, 0.13), (0, -0.16)] as [(Float, Float)] {
            g.add(Toon.sphere(0.15, 16), Toon.X(top + F3(x, -0.12, z)), Toon.h("#8E5B38"), 1)
        }
    }

    // MARK: - The beach spot

    /// Everything at the cove that stands still, placed on the map: the parasol
    /// and a ball, and palms. (A towel, a sandcastle and the shells went: Heath.) Whatever has any
    /// height to it is just past the edge you can walk to, so nobody walks through
    /// it. `shade` makes a soft dark patch, a tile across.
    static func spot(_ shore: Shore, shade: () -> SCNNode) -> SCNNode {
        let whole = SCNNode()
        func put(_ node: SCNNode, _ at: Vec2, size: Float = 1, turn: Float = 0, shadow: Float = 0) {
            node.position = SCNVector3(Float(at.x), 0, -Float(at.y))
            node.scale = SCNVector3(size, size, size)
            node.eulerAngles = SCNVector3(0, turn, 0)
            whole.addChildNode(node)
            guard shadow > 0 else { return }
            let patch = shade()
            // The light comes from the left and the front.
            patch.position = SCNVector3(Float(at.x) + shadow * 0.45, 0.016, -Float(at.y) - shadow * 0.5)
            patch.scale = SCNVector3(shadow, 1, shadow * 0.9)
            whole.addChildNode(patch)
        }
        put(parasol(), shore.spot(out: 1.1, along: -1.3), size: 0.92, shadow: 1.35)
        put(ball(), shore.spot(out: 0.75, along: -3.1), size: 0.8, shadow: 0.36)
        for (out, along, size, turn) in [(2.0, -4.6, 1.3, 0.3), (2.7, -3.3, 1.1, -0.5), (2.4, 4.5, 1.2, -0.2)]
            as [(Double, Double, Float, Float)] {
            put(ToonModels.scenery(.palm), shore.spot(out: out, along: along), size: size, turn: turn, shadow: size * 0.9)
        }
        return whole
    }

    private static let cream = Toon.h("#FFF3D6"), coral = Toon.h("#EC7A5E")

    private static func parasol() -> SCNNode {
        ToonModels.cached("beach-parasol", scale: 1, shadow: false) { g in
            g.add(Toon.rcyl(0.06, 2.7, 0.03, 20, 3), Toon.X(F3(0, 1.35, 0)), cream, 1)
            // Eight panels, each bulging a touch between its ribs.
            let profile: [F2] = [F2(0, 0.78), F2(0.75, 0.6), F2(1.35, 0.24), F2(1.62, -0.06)]
            for k in 0..<8 {
                let panel = Toon.grid(6, 9) { u, v in
                    let s: Float = v * 3
                    let i = min(2, Int(s))
                    let t: Float = s - Float(i)
                    let p: F2 = profile[i] + (profile[i + 1] - profile[i]) * t
                    let a: Float = (Float(k) + u) / 8 * 2 * Float.pi
                    let dip: Float = 0.06 * v * sin(u * Float.pi)
                    let out = F3(cos(a), 0, sin(a))
                    let lean: Float = 0.25 + 0.75 * v
                    let at = F3(out.x * p.x, p.y + dip, out.z * p.x)
                    return (at, Toon.norm(F3(out.x * lean, 1, out.z * lean)))
                }
                g.add(panel, Toon.X(F3(0, 2.05, 0)), k % 2 == 0 ? coral : cream, 0)
            }
            // The black line round it (Dec 2026, Heath). The panels are a thin
            // sheet, and a sheet's own shell only shows from underneath, so the
            // line comes from a closed shape: over the top, round the rim and
            // back underneath. How far out, how high, how much of the dip, and
            // which way it faces.
            let edge: [(out: Float, up: Float, dip: Float, faces: F2)] = [
                (0, 0.78, 0, F2(0, 1)), (0.75, 0.6, 0.33, F2(0.5, 1)), (1.35, 0.24, 0.67, F2(0.75, 1)),
                (1.62, -0.06, 1, F2(1, 0.6)), (1.6, -0.14, 1, F2(0.6, -1)), (0, 0.5, 0, F2(0, -1))
            ]
            let closed = Toon.grid(48, edge.count - 1) { u, v in
                let at = edge[Int((v * Float(edge.count - 1)).rounded())]
                let a: Float = u * 2 * Float.pi
                let across: Float = (u * 8).truncatingRemainder(dividingBy: 1)
                let dip: Float = 0.06 * at.dip * sin(across * Float.pi)
                let p = F3(cos(a) * at.out, at.up + dip, sin(a) * at.out)
                return (p, Toon.norm(F3(cos(a) * at.faces.x, at.faces.y, sin(a) * at.faces.x)))
            }
            g.add(closed, Toon.X(F3(0, 2.05, 0)), coral, 5)
            g.add(Toon.sphere(0.12, 16), Toon.X(F3(0, 2.88, 0)), Toon.h("#FFD34D"), 1)
        }
    }

    private static func ball() -> SCNNode {
        ToonModels.cached("beach-ball", scale: 1, shadow: false) { g in
            // Six slices.
            let colours = [coral, cream, Toon.h("#5E8FE0"), cream, Toon.h("#FFC24A"), cream]
            for k in 0..<6 {
                let slice = Toon.grid(4, 12) { u, v in
                    let a: Float = (Float(k) + u) / 6 * 2 * Float.pi, b: Float = v * Float.pi
                    let n = F3(sin(b) * cos(a), cos(b), sin(b) * sin(a))
                    return (n * 0.38, n)
                }
                g.add(slice, Toon.X(F3(0, 0.37, 0), F3(24, 0, -18)), colours[k], 1)
            }
        }
    }

    /// The mockup's little sailing boat, its bow at +x.
    static func sailingBoat() -> SCNNode {
        ToonModels.cached("sailing-boat", scale: 1, shadow: false) { whole in
            let g = whole.sub(Toon.X(F3(0, 0, 0), F3(0, 0, 0), 0.78))
            let hull = ToonModels.fillet([F2(-1.5, -0.62), F2(0.9, -0.62), F2(1.95, 0), F2(0.9, 0.62), F2(-1.5, 0.62)],
                                         [0.4, 0.4, 0.25, 0.4, 0.4], 5)
            let deck = ToonModels.fillet([F2(-1.25, -0.42), F2(0.8, -0.42), F2(1.5, 0), F2(0.8, 0.42), F2(-1.25, 0.42)],
                                         [0.3, 0.3, 0.2, 0.3, 0.3], 4)
            let sail = ToonModels.fillet([F2(-1.6, 0.1), F2(0, 0), F2(0, 2.75)], [0.2, 0.1, 0.1], 4)
            let jib = ToonModels.fillet([F2(0, 0), F2(0.95, 0.05), F2(0, 2.1)], [0.1, 0.16, 0.1], 4)
            let flat = F3(-90, 0, 0)
            g.add(ToonModels.slab(hull, 0.62, 0.15, 4), Toon.X(F3(0, 0.25, 0), flat), coral, 1)
            g.add(ToonModels.slab(deck, 0.06, 0.02, 2), Toon.X(F3(0, 0.55, 0), flat), Toon.h("#C98C54"), 0)
            g.add(Toon.rcyl(0.075, 3.5, 0.03, 18, 3), Toon.X(F3(0.2, 2.1, 0)), Toon.h("#8A5834"), 1)
            g.add(ToonModels.slab(sail, 0.1, 0.03, 2), Toon.X(F3(0.1, 0.95, 0)), cream, 1)
            g.add(ToonModels.slab(jib, 0.1, 0.03, 2), Toon.X(F3(0.32, 0.95, 0)), Toon.h("#FFC24A"), 1)
        }
    }
}
