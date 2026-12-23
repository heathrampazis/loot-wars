//
//  ToonPOIs.swift
//  Loot Wars
//
//  The ruined fort and the watchtower (Dec 2026) - see POI. Simple and warm:
//  pale weathered stone with a little moss for the ruin, honey wood and a red
//  roof for the tower, all in the same outlined toon style as everything else.
//

import SceneKit
import simd

extension ToonModels {

    static let ruinStone = Toon.h("#BDB6AA")
    static let ruinStoneDark = Toon.h("#A69F93")
    static let ruinMoss = Toon.h("#8DB862")
    static let paving = Toon.h("#D3CBBC")
    static let pavingDark = Toon.h("#C4BBAA")
    static let towerWood = Toon.h("#A8774F")
    static let towerDeck = Toon.h("#C79262")
    static let towerRoof = Toon.h("#D9614E")

    /// One block of the fort's ruined wall, standing on its tile and centred
    /// on it. `variant` picks one of a handful of heights and finishes; a
    /// corner is a taller pillar with merlons on top.
    static func ruinBlock(variant: Int, corner: Bool) -> SCNNode {
        let v = corner ? 99 : variant % 6
        return cached("poi-ruin-\(v)", scale: 1) { g in
            if corner {
                let h = wallHeight * 1.2
                g.add(Toon.rbox(1.0, h, 1.0, 0.1, 4), Toon.X(F3(0, h / 2, 0)), ruinStone, 1)
                for (x, z) in [(-0.36, -0.36), (0.36, -0.36), (-0.36, 0.36), (0.36, 0.36)] as [(Float, Float)] {
                    g.add(Toon.rbox(0.26, 0.24, 0.26, 0.05, 3), Toon.X(F3(x, h + 0.12, z)), ruinStone, 1)
                }
                // A band of darker stone a little way up.
                g.add(Toon.rbox(1.04, 0.12, 1.04, 0.04, 3), Toon.X(F3(0, h * 0.3, 0)), ruinStoneDark, 1)
                return
            }
            let heights: [Float] = [0.55, 0.95, 0.75, 0.6, 1.0, 0.8]
            let h = wallHeight * heights[v]
            let col = v % 3 == 1 ? ruinStoneDark : ruinStone
            g.add(Toon.rbox(0.96, h, 0.96, 0.12, 4), Toon.X(F3(0, h / 2, 0)), col, 1)
            // Broken top: a smaller stone left on it, or moss, or both.
            if v % 2 == 0 {
                g.add(Toon.rbox(0.5, 0.22, 0.46, 0.08, 3), Toon.X(F3(0.14, h + 0.11, -0.1), F3(0, 14, 0)), ruinStone, 1)
            }
            if v != 3 {
                g.add(Toon.rbox(0.78, 0.07, 0.7, 0.035, 3), Toon.X(F3(-0.04, h + 0.02, 0.06)), ruinMoss, 1)
            }
        }
    }

    /// A patch of moss lying on top of the fort's wall, `top` up.
    static func ruinMossCap(variant: Int, top: Float) -> SCNNode {
        cached("poi-moss-\(variant % 3)-\(Int(top * 100))", scale: 1, shadow: false) { g in
            let sizes: [(Float, Float)] = [(0.62, 0.48), (0.45, 0.4), (0.7, 0.36)]
            let size = sizes[variant % 3]
            g.add(Toon.rbox(size.0, 0.06, size.1, 0.03, 3),
                  Toon.X(F3(0.05 * Float(variant % 2 == 0 ? 1 : -1), top + 0.015, 0.04)), ruinMoss, 1)
        }
    }

    /// Fallen stones lying where the wall has come down.
    static func rubble(variant: Int) -> SCNNode {
        cached("poi-rubble-\(variant % 3)", scale: 1) { g in
            let spots: [(F3, F3, F3)] = [
                (F3(-0.22, 0.09, 0.12), F3(0, 20, 6), F3(0.34, 0.18, 0.28)),
                (F3(0.2, 0.07, -0.16), F3(0, -30, 0), F3(0.26, 0.14, 0.22)),
                (F3(0.12, 0.06, 0.26), F3(0, 50, -8), F3(0.2, 0.12, 0.18))
            ]
            for (index, spot) in spots.enumerated() where index <= variant % 3 + 1 {
                g.add(Toon.rbox(spot.2.x, spot.2.y, spot.2.z, 0.05, 3), Toon.X(spot.0, spot.1), ruinStone, 1)
            }
        }
    }

    /// The courtyard: one soft, pale slab (Dec 2026: simpler).
    static func paving(width: Int, height: Int) -> SCNNode {
        cached("poi-paving-\(width)x\(height)", scale: 1, shadow: false) { g in
            g.add(Toon.rbox(Float(width) + 0.4, 0.05, Float(height) + 0.4, 0.3, 4), Toon.X(F3(0, 0.025, 0)), paving, 0)
        }
    }

    /// The courtyard's old flagstones: a slab a tile with a gap between,
    /// two soft tones, each a touch turned, and about one in six gone.
    static func flagstones(width: Int, height: Int, seed: Int) -> SCNNode {
        cached("poi-flags-\(width)x\(height)-\(seed % 7)", scale: 1, shadow: false) { g in
            for row in 0..<height {
                for col in 0..<width {
                    let h = ((col &* 73_856_093) ^ (row &* 19_349_663) ^ (seed % 7 &* 83_492_791)) & 0x7FFF
                    guard h % 6 != 0 else { continue }
                    let x = Float(col) - Float(width - 1) / 2
                    let z = -(Float(row) - Float(height - 1) / 2)
                    let tone = h % 3 == 0 ? pavingDark : paving
                    let turn = Float(h % 9 - 4) * 1.2
                    // Paper thin and flush with the ground (Dec 2026: people
                    // were walking into it and their team ring was hidden).
                    g.add(Toon.rbox(0.84, 0.012, 0.84, 0.006, 3), Toon.X(F3(x, 0.002, z), F3(0, turn, 0)), tone, 0)
                }
            }
        }
    }

    /// The fort's wall: one smooth, low run of pale stone round the ring,
    /// rounded like the base walls (Dec 2026: "more simple and not look the
    /// way it does at the moment with the cubes").
    static func fortWall(_ stones: [GridPoint], mapWidth: Int, mapHeight: Int) -> SCNNode? {
        let owner = TeamID.all[0]
        var ring = TileMap(width: mapWidth, height: mapHeight)
        for tile in stones { ring[tile] = .block(owner: owner) }
        return walls(of: owner, in: ring, colour: ruinStone, height: wallHeight * 0.8)
    }

    /// The watchtower, centred on its 2 x 2 footprint and standing on the
    /// ground. No ladder (Dec 2026: "doesnt need to be able to go up").
    static func watchtower() -> SCNNode {
        cached("poi-tower", scale: 1) { g in
            let deck: Float = 2.4, half: Float = 0.72
            // Stone footings and four legs leaning in a touch.
            for (x, z) in [(-half, -half), (half, -half), (-half, half), (half, half)] as [(Float, Float)] {
                g.add(Toon.rbox(0.42, 0.3, 0.42, 0.08, 3), Toon.X(F3(x, 0.15, z)), ruinStone, 1)
                g.add(Toon.rbox(0.16, deck, 0.16, 0.05, 3),
                      Toon.X(F3(x * 0.94, 0.3 + deck / 2 - 0.15, z * 0.94), F3(-z * 3, 0, x * 3)), towerWood, 1)
            }
            // Cross braces on the two sides you can see past.
            for z in [-half, half] {
                g.add(Toon.rbox(1.7, 0.08, 0.08, 0.03, 2), Toon.X(F3(0, 1.2, z), F3(0, 0, 35)), towerWood, 1)
            }
            for x in [-half, half] {
                g.add(Toon.rbox(0.08, 0.08, 1.7, 0.03, 2), Toon.X(F3(x, 1.2, 0), F3(-35, 0, 0)), towerWood, 1)
            }
            // The deck, its rail, and the posts holding the roof.
            g.add(Toon.rbox(1.95, 0.16, 1.95, 0.05, 3), Toon.X(F3(0, deck, 0)), towerDeck, 1)
            for (x, z, w, d) in [(0, -0.92, 1.9, 0.08), (0, 0.92, 1.9, 0.08), (-0.92, 0, 0.08, 1.9), (0.92, 0, 0.08, 1.9)]
                as [(Float, Float, Float, Float)] {
                g.add(Toon.rbox(w, 0.08, d, 0.03, 2), Toon.X(F3(x, deck + 0.5, z)), towerWood, 1)
            }
            for (x, z) in [(-0.88, -0.88), (0.88, -0.88), (-0.88, 0.88), (0.88, 0.88)] as [(Float, Float)] {
                g.add(Toon.rbox(0.1, 1.0, 0.1, 0.03, 2), Toon.X(F3(x, deck + 0.55, z)), towerWood, 1)
            }
            // A pointed roof.
            var roof = Mesh()
            let r: Float = 1.25, apex = F3(0, 0.9, 0)
            let corners = [F3(-r, 0, r), F3(r, 0, r), F3(r, 0, -r), F3(-r, 0, -r)]
            for i in 0..<4 {
                let a = corners[i], b = corners[(i + 1) % 4]
                let n = simd_normalize(simd_cross(b - a, apex - a))
                roof.tri(a, b, apex, n)
            }
            roof.quad(corners[3], corners[2], corners[1], corners[0], F3(0, -1, 0))
            g.add(roof, Toon.X(F3(0, deck + 1.05, 0)), towerRoof, 1)
        }
    }

    /// The mockup's windmill: a cream tower on a stone foot, a coral cap, a
    /// green door with a round window over it, and four sails on a hub of their
    /// own so they can turn. Its square of ground is solid, so its corners have
    /// things stood in them: sacks, a barrel, hay.
    static func windmill() -> (node: SCNNode, sails: SCNNode) {
        let size: Float = 0.72
        let cream = Toon.h("#F8E8C6"), beam = Toon.h("#A9713F"), dark = Toon.h("#8A5834")
        let body = cached("poi-windmill", scale: 1, shadow: false) { whole in
            let g = whole.sub(Toon.X(F3(0, 0, 0), F3(0, 0, 0), size))
            let tower: [F2] = [F2(0, 0), F2(1.75, 0), F2(1.79, 0.2), F2(1.72, 1), F2(1.5, 2.4), F2(1.34, 3.5),
                               F2(1.2, 4.45), F2(1.1, 4.7), F2(0, 4.7)]
            g.add(Toon.lathe(tower, 56), Toon.X(), cream, 1)
            g.add(Toon.rcyl(1.98, 0.6, 0.12, 56, 5), Toon.X(F3(0, 0.3, 0)), Toon.h("#B9C1CC"), 1)
            let cap: [F2] = [F2(0, 0), F2(1.38, 0), F2(1.54, 0.12), F2(1.44, 0.45), F2(1.2, 0.8), F2(0.76, 1.24),
                             F2(0.36, 1.44), F2(0, 1.5)]
            g.add(Toon.lathe(cap, 56), Toon.X(F3(0, 4.6, 0)), Toon.h("#EC7A5E"), 1)
            // The door, a step, and the round window.
            g.add(Toon.rbox(1.12, 1.75, 0.3, 0.1, 5), Toon.X(F3(0, 1.0, 1.72), F3(-5, 0, 0)), dark, 1)
            g.add(Toon.rbox(0.82, 1.45, 0.2, 0.08, 5), Toon.X(F3(0, 0.94, 1.86), F3(-5, 0, 0)), Toon.h("#3DA27E"), 1)
            g.add(Toon.sphere(0.07, 12), Toon.X(F3(0.26, 0.95, 1.98)), Toon.h("#FFC24A"), 0)
            g.add(Toon.rcyl(0.36, 0.16, 0.05, 32, 4), Toon.X(F3(0, 3.02, 1.42), F3(82, 0, 0)), beam, 1)
            g.add(Toon.rcyl(0.25, 0.2, 0.04, 28, 4), Toon.X(F3(0, 3.02, 1.45), F3(82, 0, 0)), Toon.h("#A9DDEB"), 0)
            g.add(Toon.rcyl(0.16, 1.1, 0.05, 20, 3), Toon.X(F3(0, 5, 1.5), F3(90, 0, 0)), dark, 1)

            let sack = Toon.h("#E9D3A4"), hay = Toon.h("#F0CB62")
            for (x, z, r) in [(-1.2, 1.18, 0.26), (-1.24, 0.72, 0.22), (-0.8, 1.27, 0.2)] as [(Float, Float, Float)] {
                whole.add(Toon.sphere(r, 24), Toon.X(F3(x, r * 0.95, z), F3(0, 0, 0), F3(1, 1.15, 0.95)), sack, 1)
                whole.add(Toon.rcyl(r * 0.36, 0.1, 0.03, 16, 3), Toon.X(F3(x, r * 2.12, z)), sack, 1)
            }
            whole.add(Toon.rcyl(0.27, 0.56, 0.07, 28, 4), Toon.X(F3(1.2, 0.28, 1.18)), beam, 1)
            for y in [0.15, 0.41] as [Float] {
                whole.add(Toon.rcyl(0.285, 0.06, 0.02, 28, 3), Toon.X(F3(1.2, y, 1.18)), Toon.h("#5B6472"), 0)
            }
            for x in [-1.18, 1.18] as [Float] {
                whole.add(Toon.rcyl(0.3, 0.55, 0.06, 28, 4), Toon.X(F3(x, 0.3, -1.18), F3(0, 0, 90)), hay, 1)
            }
        }
        let sails = cached("poi-windmill-sails", scale: 1, shadow: false) { whole in
            for k in 0..<4 {
                let g = whole.sub(Toon.X(F3(0, 0, 0), F3(0, 0, Float(k) * 90), size))
                g.add(Toon.rbox(0.18, 3.3, 0.16, 0.05, 4), Toon.X(F3(0, 1.65, 0)), beam, 1)
                g.add(Toon.rbox(0.85, 2.3, 0.09, 0.04, 4), Toon.X(F3(0.46, 2, 0)), Toon.h("#FFF3D6"), 1)
                for j in 0..<3 {
                    g.add(Toon.rbox(0.86, 0.08, 0.05, 0.02, 2), Toon.X(F3(0.46, 1.3 + Float(j) * 0.65, 0.06)), beam, 0)
                }
            }
            whole.add(Toon.sphere(0.26 * size, 20), Toon.X(F3(0, 0, 0.1)), Toon.h("#FFD34D"), 1)
        }
        sails.position = SCNVector3(0, 5 * size, 2.05 * size)
        let node = SCNNode()
        node.addChildNode(body)
        node.addChildNode(sails)
        return (node, sails)
    }
}
