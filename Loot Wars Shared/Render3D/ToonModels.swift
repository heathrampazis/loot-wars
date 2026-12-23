//
//  ToonModels.swift
//  Loot Wars
//
//  Every model in the 3D look (Dec 2026), each a straight port of the HTML
//  mockup function of the same name: the figure, the pickups, the chest, the
//  esky, the arcade, the ticket and the walls. Measurements, colours and flags
//  are copied, not re-imagined, so the game matches what Heath signed off.
//
//  Models are built once into a cache and cloned per entity (a clone shares
//  geometry, so a hundred tickets cost one ticket's worth of memory).
//

import Foundation
import simd
import SceneKit
import SpriteKit
import UIKit

enum ToonModels {

    // MARK: - Palette (the HTML's IC table)

    enum IC {
        static let ink = Toon.h("#141518")
        static let yellow = Toon.h("#FFC45E")
        static let teal = Toon.h("#3DA17D")
        static let pink = Toon.h("#FF5C8A")
        static let blue = Toon.h("#5BA8F5")
        static let lblue = Toon.h("#8EC9FF")
        static let lilac = Toon.h("#8A8CFF")
        static let indigo = Toon.h("#4F57A8")
        static let orange = Toon.h("#FFB347")
        static let rope = Toon.h("#D9A066")
        static let ropeDark = Toon.h("#A8743F")
        static let bomb = Toon.h("#7B55F5")
        static let bombCap = Toon.h("#E0566A")
        static let white = Toon.h("#FFFFFF")
        static let heart = Toon.h("#FF4F7B")
        static let tan = Toon.h("#C8936D")
        static let grey = Toon.h("#5E6676")
    }

    // MARK: - Cache

    private static var cache: [String: SCNNode] = [:]

    /// A model, built the first time it is asked for and cloned after that.
    /// `scale` is the size it will be shown at, which sets its outline width.
    /// `shadow` false for effect pieces: dozens of sparks and scraps of paper
    /// each casting a shadow was the shadow pass's biggest cost.
    static func cached(_ key: String, scale: Float, shadow: Bool = true, _ build: (TG) -> Void) -> SCNNode {
        if let made = cache[key] { return made.clone() }
        let builder = ToonBuilder(scale: scale)
        build(builder.root)
        let node = builder.node(castsShadow: shadow)
        cache[key] = node
        return node.clone()
    }

    static func clearCache() { cache.removeAll() }

    /// Every model made so far.
    static var built: [SCNNode] { Array(cache.values) }

    // MARK: - Small helpers shared by the items

    private static func capX(_ g: TG, _ len: Float, _ r: Float, _ M: float4x4, _ col: Col, _ o: Float = 1) {
        g.add(Toon.rcyl(r, len, r, 32, 10), M * Toon.RZ(90), col, o)
    }

    private static func fuse(_ g: TG, _ from: F3, _ dir: F3, _ n: Int = 10, _ len: Float = 0.32, _ r: Float = 0.035) {
        for i in 0..<n {
            let t = Float(i) / Float(n - 1)
            let p = F3(from.x + dir.x * len * t + 0.04 * sin(t * 5),
                       from.y + dir.y * len * t,
                       from.z + dir.z * len * t)
            let flag: Float = (i == 0 || i == n - 1) ? 1 : 0
            g.add(Toon.sphere(r, 14), Toon.X(p), i % 2 == 1 ? IC.rope : IC.ropeDark, flag)
        }
    }

    private static func knob(_ g: TG, _ x: Float, _ y: Float) {
        g.add(Toon.rcyl(0.06, 0.1, 0.05, 20, 6), Toon.X(F3(x, y, 0), F3(0, 0, -30)), IC.pink)
    }

    private static func nozzle(_ g: TG, _ x: Float, _ y: Float, _ col: Col = IC.blue, _ r: Float = 0.06) {
        capX(g, 0.16, r, Toon.X(F3(x, y, 0)), col)
    }

    private static func handle(_ g: TG, _ x: Float, _ y: Float, _ col: Col, _ len: Float = 0.42, _ ang: Float = 22) {
        g.add(Toon.rcyl(0.075, len, 0.075, 24, 8), Toon.X(F3(x, y - len / 2 + 0.05, 0), F3(0, 0, ang)), col)
    }

    // MARK: - Blasters (Dec 2026 v2: 1-1 with the 2D sprites Blaster1...6)
    //
    // Built in the sprites' own pixels: the art is 1146 px to a tile, and the
    // hand is the sprite's anchor (0.30, 0.32 from the bottom left), so the
    // model's origin is the grip and it is the 2D gun's size in tiles. x along
    // the barrel, y up, z out of the picture. Every part is the sprite's own
    // shape measured off the art: pills for its rounded bars, tubes for its
    // pipes, balls, boxes and one slab (the tier 4 stock). Ink collars are the
    // lines the sprite draws where one part goes into another.

    private static let showCollars = false

    private enum BC {
        static let yellow = Toon.h("#FFC462")
        static let teal = Toon.h("#3EA27E")
        static let pink = Toon.h("#FF517B")
        static let blue = Toon.h("#69B2FF")
        static let lblue = Toon.h("#95C7FF")
        static let lilac = Toon.h("#8B91FF")
        static let indigo = Toon.h("#5059A1")
        static let dindigo = Toon.h("#353D80")
        static let tip = Toon.h("#CABEFF")
        static let ink = Col(0.09, 0.09, 0.12)
    }

    /// Sprite pixels to model units, round the hand.
    private struct GunPx {
        let g: TG
        let ax: Float
        let ay: Float
        let s: Float = 1 / 1146
        /// The width of an ink line, in model units.
        let line: Float
        init(_ g: TG, _ w: Float, _ h: Float, line: Float) {
            self.g = g
            ax = 0.30 * w
            ay = (1 - 0.32) * h
            self.line = line
        }
        func p(_ x: Float, _ y: Float) -> F2 { F2((x - ax) * s, (ay - y) * s) }
    }

    /// A tube with rounded ends between two points, radius r px, ends rounded by e px.
    private static func gTube(_ b: GunPx, _ from: F2, _ to: F2, _ r: Float, _ col: Col, _ e: Float? = nil) {
        let p0 = b.p(from.x, from.y), p1 = b.p(to.x, to.y)
        let radius = r * b.s
        let length = simd_length(p1 - p0)
        let ends = (e ?? r) * b.s
        let angle = atan2(p1.y - p0.y, p1.x - p0.x) * 180 / .pi
        let mid = (p0 + p1) / 2
        b.g.add(Toon.rcyl(radius, length + 2 * ends, ends, 40, 10), Toon.X(F3(mid.x, mid.y, 0), F3(0, 0, angle - 90)), col)
    }

    /// A pill lying along x, from its box in the sprite, ends rounded by e px.
    private static func gPill(_ b: GunPx, _ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float, _ col: Col, _ e: Float? = nil) {
        let r = (y1 - y0) / 2, cy = (y0 + y1) / 2
        let ends = e ?? r
        let a = b.p(x0, cy), c = b.p(x1, cy)
        b.g.add(Toon.rcyl(r * b.s, (x1 - x0) * b.s, ends * b.s, 44, 10),
                Toon.X(F3((a.x + c.x) / 2, c.y, 0), F3(0, 0, 90)), col)
    }

    /// A capsule from its centre, length, thickness and angle (degrees, anticlockwise from +x).
    private static func gCapsule(_ b: GunPx, _ cx: Float, _ cy: Float, _ length: Float, _ thick: Float,
                                 _ angle: Float, _ col: Col) {
        let r = thick / 2, h = length / 2 - r, a = angle * .pi / 180
        gTube(b, F2(cx - cos(a) * h, cy + sin(a) * h), F2(cx + cos(a) * h, cy - sin(a) * h), r, col)
    }

    private static func gBox(_ b: GunPx, _ x0: Float, _ y0: Float, _ x1: Float, _ y1: Float,
                             _ depth: Float, _ r: Float, _ col: Col) {
        let a = b.p(x0, y1), c = b.p(x1, y0)
        b.g.add(Toon.rbox((x1 - x0) * b.s, (y1 - y0) * b.s, depth * b.s, r * b.s, 10),
                Toon.X(F3((a.x + c.x) / 2, (a.y + c.y) / 2, 0)), col)
    }

    /// A ball, `depth` of it front to back: the sprites' round tanks are
    /// discs, and a full sphere that size read as a bowling ball.
    private static func gBall(_ b: GunPx, _ cx: Float, _ cy: Float, _ r: Float, _ col: Col, depth: Float = 1) {
        let p = b.p(cx, cy)
        b.g.add(Toon.sphere(r * b.s, 40), Toon.X(F3(p.x, p.y, 0), F3(0, 0, 0), F3(1, 1, depth)), col)
    }

    /// A grip: the visible capsule (centre, length, thickness) running up at
    /// `angle` into the body, to sprite y `top`.
    private static func gGrip(_ b: GunPx, _ cx: Float, _ cy: Float, _ length: Float, _ thick: Float,
                              _ angle: Float, _ top: Float, _ col: Col) {
        let r = thick / 2, a = angle * .pi / 180
        let dx = cos(a), dy = -sin(a)
        let bottom = F2(cx - dx * (length / 2 - r), cy - dy * (length / 2 - r))
        let t = (bottom.y - top) / (-dy)
        gTube(b, bottom, F2(bottom.x + dx * t, bottom.y + dy * t), r, col)
    }

    /// An ink ring round a tube where it goes into something. `face` is the
    /// direction of that surface's normal: round a tube going in at a slant
    /// the ring is an ellipse.
    private static func gCollar(_ b: GunPx, _ at: F2, _ angle: Float, _ r: Float, _ face: Float? = nil) {
        // Off (Dec 2026): each part's own outline shell already draws the
        // line where it meets the next, so these doubled it into a heavy
        // black ring at every joint. Kept for a quick look back.
        guard showCollars else { return }
        let q = b.p(at.x, at.y)
        let f = face ?? angle
        let k = 1 / max(0.3, abs(sin((angle - f + 90) * .pi / 180)))
        b.g.add(Toon.torus(r * b.s + b.line * 0.2, b.line * 0.5, .pi * 2, 40, 8),
                Toon.X(F3(q.x, q.y, 0), F3(0, 90, f), F3(1, k, 1)), BC.ink, 3)
    }

    /// A flat piece cut from an outline in sprite px, every corner rounded by
    /// its own radius, `depth` thick with its edges rounded by `bevel`.
    private static func gSlab(_ b: GunPx, _ pts: [F2], _ radii: [Float], _ depth: Float, _ bevel: Float, _ col: Col) {
        var model = pts.map { b.p($0.x, $0.y) }
        var r = radii
        var area: Float = 0
        for i in 0..<model.count {
            let p = model[i], q = model[(i + 1) % model.count]
            area += p.x * q.y - q.x * p.y
        }
        if area < 0 {
            model.reverse()
            r.reverse()
        }
        let outline = fillet(model, r.map { $0 * b.s }, 8)
        b.g.add(slab(outline, depth * b.s, bevel * b.s, 6), Toon.X(), col)
    }

    /// An outline with every corner rounded. Anticlockwise.
    static func fillet(_ pts: [F2], _ radii: [Float], _ k: Int) -> [F2] {
        var out: [F2] = []
        let n = pts.count
        for i in 0..<n {
            let p = pts[i], before = pts[(i + n - 1) % n], after = pts[(i + 1) % n]
            let rr = radii[i]
            let u = simd_normalize(before - p), v = simd_normalize(after - p)
            let cosine = max(-1, min(1, simd_dot(u, v)))
            let half = acos(cosine) / 2
            if rr <= 0 || half < 1e-3 || half > .pi / 2 - 1e-3 {
                out.append(p)
                continue
            }
            let t = rr / tan(half)
            let bisector = simd_normalize(u + v)
            let centre = p + bisector * (rr / sin(half))
            let p0 = p + u * t, p1 = p + v * t
            let a0 = atan2(p0.y - centre.y, p0.x - centre.x)
            let a1 = atan2(p1.y - centre.y, p1.x - centre.x)
            var sweep = a1 - a0
            while sweep > .pi { sweep -= 2 * .pi }
            while sweep < -.pi { sweep += 2 * .pi }
            for j in 0...k {
                let a = a0 + sweep * Float(j) / Float(k)
                out.append(centre + F2(cos(a), sin(a)) * rr)
            }
        }
        return out
    }

    /// Ear clipping, for an anticlockwise outline. Done in Double: the rounded
    /// corners put many points nearly in line.
    private static func earcut(_ points: [F2]) -> [(Int, Int, Int)] {
        let pts = points.map { SIMD2<Double>(Double($0.x), Double($0.y)) }
        func area2(_ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Double {
            (b.x - a.x) * (c.y - a.y) - (b.y - a.y) * (c.x - a.x)
        }
        func inside(_ p: SIMD2<Double>, _ a: SIMD2<Double>, _ b: SIMD2<Double>, _ c: SIMD2<Double>) -> Bool {
            area2(a, b, p) >= 0 && area2(b, c, p) >= 0 && area2(c, a, p) >= 0
        }
        var idx = Array(0..<pts.count)
        var tris: [(Int, Int, Int)] = []
        var tries = 0
        while idx.count > 3 && tries < 10000 {
            tries += 1
            var cut = false
            for i in 0..<idx.count {
                let ia = idx[(i + idx.count - 1) % idx.count], ib = idx[i], ic = idx[(i + 1) % idx.count]
                let a = pts[ia], b = pts[ib], c = pts[ic]
                if area2(a, b, c) <= 1e-14 { continue }
                var ok = true
                for j in idx where j != ia && j != ib && j != ic {
                    if inside(pts[j], a, b, c) {
                        ok = false
                        break
                    }
                }
                if !ok { continue }
                tris.append((ia, ib, ic))
                idx.remove(at: i)
                cut = true
                break
            }
            if !cut { break }
        }
        if idx.count == 3 { tris.append((idx[0], idx[1], idx[2])) }
        return tris
    }

    /// The outline extruded `depth` along z, its edges rounded by `bevel`.
    static func slab(_ pts: [F2], _ depth: Float, _ bevel: Float, _ k: Int) -> Mesh {
        var m = Mesh()
        let n = pts.count
        let normals: [F2] = (0..<n).map { i in
            let p = pts[i], a = pts[(i + n - 1) % n], c = pts[(i + 1) % n]
            let e1 = simd_normalize(p - a), e2 = simd_normalize(c - p)
            return simd_normalize(F2(e1.y + e2.y, -(e1.x + e2.x)))
        }
        let hz = depth / 2 - bevel
        var rings: [(c: Float, s: Float, z: Float)] = []
        for j in 0...k {
            let ph = -Float.pi / 2 + (Float.pi / 2) * Float(j) / Float(k)
            rings.append((c: cos(ph), s: sin(ph), z: -hz))
        }
        for j in 0...k {
            let ph = (Float.pi / 2) * Float(j) / Float(k)
            rings.append((c: cos(ph), s: sin(ph), z: hz))
        }
        for ring in rings {
            for i in 0..<n {
                let inset = bevel * (1 - ring.c)
                let x = pts[i].x - normals[i].x * inset
                let y = pts[i].y - normals[i].y * inset
                m.P.append(F3(x, y, ring.z + bevel * ring.s))
                m.N.append(simd_normalize(F3(normals[i].x * ring.c, normals[i].y * ring.c, ring.s)))
            }
        }
        for r in 0..<(rings.count - 1) {
            for i in 0..<n {
                let a = r * n + i, b = r * n + (i + 1) % n
                let c = (r + 1) * n + i, d = (r + 1) * n + (i + 1) % n
                m.I.append(contentsOf: [a, b, d, a, d, c])
            }
        }
        let inner: [F2] = (0..<n).map { pts[$0] - normals[$0] * bevel }
        let tris = earcut(inner)
        let front = m.P.count
        for p in inner {
            m.P.append(F3(p.x, p.y, depth / 2))
            m.N.append(F3(0, 0, 1))
        }
        let back = m.P.count
        for p in inner {
            m.P.append(F3(p.x, p.y, -depth / 2))
            m.N.append(F3(0, 0, -1))
        }
        for t in tris {
            m.I.append(contentsOf: [front + t.0, front + t.1, front + t.2])
            m.I.append(contentsOf: [back + t.0, back + t.2, back + t.1])
        }
        return m
    }

    /// The blaster, grip at the origin, in tiles - the 2D gun's own size.
    /// `line` is how wide an ink line is in these units.
    static func gunItem(_ tier: BlasterTier, _ root: TG, line: Float = Toon.line) {
        switch tier {
        case .one:
            let b = GunPx(root, 1146, 1150, line: line)
            gPill(b, 356, 479, 765, 620, BC.yellow, 58)
            gGrip(b, 406, 702, 144, 69, 66.4, 560, BC.teal)
            gTube(b, F2(757, 550), F2(823, 550), 18, BC.blue)
            gCapsule(b, 373, 477, 67, 36, 35, BC.pink)
            gCollar(b, F2(442, 616), 66.4, 34.5, 90)
            gCollar(b, F2(768, 550), 0, 18)
        case .two:
            let b = GunPx(root, 1146, 1150, line: line)
            gPill(b, 257, 366, 788, 445, BC.yellow, 34)
            for x: Float in [385, 698] { gTube(b, F2(x, 440), F2(x, 530), 12, BC.teal, 4) }
            gPill(b, 221, 526, 856, 625, BC.teal, 44)
            gGrip(b, 333, 721, 189, 98, 66.4, 576, BC.teal)
            gTube(b, F2(850, 576), F2(912, 576), 14.5, BC.blue)
            gCapsule(b, 280, 345, 57, 29, 18.4, BC.pink)
            for x: Float in [385, 698] {
                gCollar(b, F2(x, 447), 90, 12)
                gCollar(b, F2(x, 524), 90, 12)
            }
            gCollar(b, F2(375, 625), 66.4, 49, 90)
            gCollar(b, F2(858, 576), 0, 14.5)
        case .three:
            let b = GunPx(root, 1146, 1148, line: line)
            gBall(b, 329.5, 602.5, 182, BC.yellow, depth: 0.6)
            gPill(b, 330, 421, 930, 516, BC.teal, 42)
            gPill(b, 330, 688, 863, 784, BC.teal, 42)
            gTube(b, F2(685, 500), F2(597, 705), 24, BC.teal)
            gTube(b, F2(920, 468), F2(986, 468), 11.5, BC.blue)
            gCapsule(b, 191, 462, 48, 23, 45, BC.pink)
            gCollar(b, F2(678, 516), 66.8, 24, 90)
            gCollar(b, F2(604, 688), 66.8, 24, 90)
            gCollar(b, F2(932, 468), 0, 11.5)
        case .four:
            let b = GunPx(root, 1146, 1148, line: line)
            gBox(b, 376, 246, 613, 399, 150, 62, BC.yellow)
            gTube(b, F2(495, 390), F2(495, 485), 11, BC.teal, 3)
            let stock: [F2] = [F2(119, 475), F2(689, 475), F2(689, 678), F2(332, 678),
                               F2(332, 553), F2(305, 553), F2(119, 640)]
            gSlab(b, stock, [32, 8, 32, 32, 24, 0, 34], 140, 22, BC.teal)
            gPill(b, 640, 475, 976, 554, BC.blue, 34)
            gTube(b, F2(965, 514), F2(1018, 514), 9, BC.tip)
            gGrip(b, 380, 759, 145, 73, 66.4, 600, BC.teal)
            gGrip(b, 632, 858, 245, 73, 102, 640, BC.lblue)
            gCapsule(b, 393, 244, 39, 17, 33.7, BC.pink)
            gCollar(b, F2(495, 401), 90, 11)
            gCollar(b, F2(495, 473), 90, 11)
            gCollar(b, F2(691, 514), 0, 39.5)
            gCollar(b, F2(978, 514), 0, 9)
            gCollar(b, F2(415, 678), 66.4, 36.5, 90)
            gCollar(b, F2(594, 678), 102, 36.5, 90)
        case .five:
            let b = GunPx(root, 1146, 1148, line: line)
            gBox(b, 52, 420, 261, 628, 190, 40, BC.lilac)
            gTube(b, F2(250, 524), F2(370, 524), 9, BC.teal)
            gBox(b, 355, 420, 718, 628, 190, 40, BC.teal)
            let arch = b.p(541.5, 428)
            b.g.add(Toon.torus(80.5 * b.s, 9.5 * b.s, .pi, 32, 10), Toon.X(F3(arch.x, arch.y, 0)), BC.teal)
            gTube(b, F2(705, 524), F2(830, 524), 9, BC.teal)
            gBall(b, 918, 524, 104, BC.yellow, depth: 0.75)
            gTube(b, F2(1010, 524), F2(1084, 524), 9, BC.blue)
            gGrip(b, 405, 718, 165, 75, 66.4, 560, BC.teal)
            gGrip(b, 650, 804, 251, 75, 102, 580, BC.lblue)
            for x: Float in [263, 353, 720, 816, 1020] { gCollar(b, F2(x, 524), 0, 9) }
            gCollar(b, F2(461, 421), 90, 9.5)
            gCollar(b, F2(622, 421), 90, 9.5)
            gCollar(b, F2(444, 628), 66.4, 37.5, 90)
            gCollar(b, F2(612, 628), 102, 37.5, 90)
        case .six:
            let b = GunPx(root, 1154, 1156, line: line)
            gPill(b, 420, 437, 1038, 548, BC.indigo, 48)
            gPill(b, 74, 408, 526, 576, BC.lblue, 72)
            gTube(b, F2(216, 630), F2(700, 630), 26, BC.indigo)
            gTube(b, F2(622, 532), F2(575, 615), 14, BC.indigo)
            gPill(b, 704, 580, 963, 686, BC.dindigo, 46)
            gTube(b, F2(280, 792), F2(339, 630), 37, BC.indigo)
            gTube(b, F2(1030, 492), F2(1091, 492), 9, BC.pink)
            gCapsule(b, 87, 408, 52, 32, 24, BC.pink)
            gCollar(b, F2(1040, 492), 0, 9)
        }
    }

    /// How a blaster lies as a pickup: centred, standing on the ground, and
    /// scaled up from its in-hand size to about a tile long - a little longer
    /// for the bigger guns. (centre x, bottom y, scale.)
    private static func gunPickupFit(_ tier: BlasterTier) -> (cx: Float, bottom: Float, k: Float) {
        switch tier {
        case .one:   return (0.217, -0.021, 1.81)
        case .two:   return (0.202, -0.056, 1.40)
        case .three: return (0.200, -0.034, 1.24)
        case .four:  return (0.200, -0.204, 1.23)
        case .five:  return (0.200, -0.159, 1.13)
        case .six:   return (0.206, -0.067, 1.19)
        }
    }

    static func gunPickup(_ tier: BlasterTier, _ root: TG, shownAt s: Float) {
        let fit = gunPickupFit(tier)
        let g = root.sub(Toon.X(F3(-fit.cx * fit.k, -fit.bottom * fit.k + 0.02, 0), F3(0, 0, 0), fit.k))
        gunItem(tier, g, line: Toon.line / (s * fit.k))
    }

    // MARK: - Helmet item: the figure's head wearing it, tipped over

    static func helmetItem(_ col: Col, _ root: TG, look: Float = 0) {
        let g = root.sub(Toon.X(F3(0, 0.5, 0), F3(0, 0, -14)))
        g.add(Toon.lathe([F2(0, -0.62), F2(0.5, -0.62), F2(0.52, -0.6), F2(0.52, 0.05), F2(0, 0.05)], 48),
              Toon.X(), IC.teal)
        var top: [F2] = [F2(0, 0), F2(0.6, 0)]
        top.append(contentsOf: Toon.arc(0, 0, 0.6, 0, 90, 24).dropFirst())
        g.add(Toon.lathe(top, 48), Toon.X(), col)
        g.add(Toon.torus(0.585, 0.035, .pi * 2, 64, 10), Toon.X(F3(0, 0, 0), F3(90, 0, 0)), IC.ink, 3)
        for ex: Float in [-0.2, 0.2] {
            g.add(Toon.sphere(0.13, 24), Toon.X(F3(ex, -0.26, 0.47), F3(0, ex * 90, 0), F3(1, 1, 0.4)), IC.white, 0)
            g.add(Toon.sphere(0.05, 16), Toon.X(F3(ex + 0.03 + look * 0.045, -0.26, 0.52), F3(0, ex * 90, 0), F3(1, 1, 0.4)), IC.ink, 0)
        }
    }

    // MARK: - Bombs

    static func bombItem(_ root: TG) {
        let g = root
        g.add(Toon.sphere(0.42, 40), Toon.X(F3(0, 0.44, 0)), IC.bomb)
        g.add(Toon.rcyl(0.1, 0.12, 0.03, 24, 6), Toon.X(F3(0.2, 0.83, 0), F3(0, 0, -30)), IC.bombCap)
        fuse(g, F3(0.27, 0.9, 0), F3(0.4, 0.9, 0), 8, 0.26, 0.03)
    }

    /// The stink bomb (Dec 2026): the foam bomb's can, in greens.
    static func stinkItem(_ root: TG) {
        // The cap in the label's colour (Dec 2026: "lids should be the same
        // colour as the label").
        canItem(root, label: Toon.h("#7FD86A"), cap: Toon.h("#7FD86A"), skull: true)
    }

    /// The foam bomb, after the 2D art (Dec 2026): a pink can with a purple
    /// band and cap, a yellow ring pull, and a puff of foam out of the top.
    static func foamItem(_ root: TG) {
        canItem(root, label: Toon.h("#FF6FB5"), cap: Toon.h("#FF6FB5"), skull: false)
    }

    /// The foam's own derpy question mark (Heath's pick, the second one), in
    /// white on the front of the foam can's label.
    /// The sign on a can's label, laid on as a picture: the foam's derpy
    /// question mark (Heath's pick, the second) or the stink's smoke skull
    /// (the first), in white.
    /// Comes with the can's brushed-aluminium sleeve (canMetal), so the four
    /// places a can is drawn - ground, hand, card picture - all get both.
    static func canDecal(_ material: SCNMaterial) -> SCNNode {
        let holder = SCNNode()
        let plane = SCNPlane(width: 0.21, height: 0.21)
        plane.materials = [material]
        let node = SCNNode(geometry: plane)
        node.position = SCNVector3(0.135, 0.33, 0.258)
        node.eulerAngles = SCNVector3(0, 0, -25 * Float.pi / 180)
        node.castsShadow = false
        holder.addChildNode(node)
        holder.addChildNode(canMetal())
        return holder
    }

    /// The can's bare metal as real brushed aluminium (Dec 2026: "should look
    /// like actual alluminum not just a picture, it should be more a texture
    /// ... not be shiny, it should be soft"; then "needs to be improved more,
    /// it should be detailed"): two open sleeves, above and below the label,
    /// wearing aluminiumPicture on a toon material lit like everything else.
    /// Stood and tilted as canItem stands its can.
    static func canMetal() -> SCNNode {
        let can = SCNNode()
        can.position = SCNVector3(0, 0.04, 0)
        can.eulerAngles = SCNVector3(0, 0, -25 * Float.pi / 180)
        for (y0, y1) in [(Float(0.09), Float(0.198)), (Float(0.442), Float(0.562))] {
            let band = SCNNode(geometry: sleeve(radius: 0.2468, from: y0, to: y1))
            band.geometry?.materials = [aluminium]
            band.castsShadow = false
            can.addChildNode(band)
        }
        return can
    }

    static let aluminium: SCNMaterial = ToonMaterials.pictured("aluminium") { aluminiumPicture() }

    /// An open cylinder round the y axis, its picture wrapped twice round.
    /// v runs down the picture by the band's height on a 0.6-tall can, so
    /// the two bands read as one sheet of metal behind the label.
    private static func sleeve(radius r: Float, from y0: Float, to y1: Float) -> SCNGeometry {
        let seg = 48
        var points: [SCNVector3] = [], normals: [SCNVector3] = [], uvs: [CGPoint] = []
        var index: [UInt16] = []
        for i in 0...seg {
            let a = Float(i) / Float(seg) * 2 * Float.pi
            let d = SCNVector3(cos(a), 0, sin(a))
            for y in [y0, y1] {
                points.append(SCNVector3(d.x * r, y, d.z * r))
                normals.append(d)
                uvs.append(CGPoint(x: Double(i) / Double(seg) * 2, y: Double(1 - y / 0.6)))
            }
        }
        for i in 0..<seg {
            let k = UInt16(i * 2)
            index += [k, k + 1, k + 2, k + 1, k + 3, k + 2]
        }
        return SCNGeometry(sources: [SCNGeometrySource(vertices: points),
                                     SCNGeometrySource(normals: normals),
                                     SCNGeometrySource(textureCoordinates: uvs)],
                           elements: [SCNGeometryElement(indices: index, primitiveType: .triangles)])
    }

    /// Brushed aluminium, soft: a cool silver grained top to bottom - every
    /// column of pixels its own shade, a few long faint bands of lighter and
    /// darker running round, broken streaks where the brush caught, and a
    /// fine speckle. Contrast kept low, so it reads as metal, never as shine.
    /// A fixed seed, so every can is the same can.
    private static func aluminiumPicture() -> UIImage {
        let w = 512, h = 128
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: CGSize(width: w, height: h), format: format).image { context in
            let c = context.cgContext
            var seed: UInt32 = 0x5EED_A1
            func roll() -> CGFloat {
                seed = seed &* 1_664_525 &+ 1_013_904_223
                return CGFloat((seed >> 8) & 0xFFFF) / 65_535
            }
            let base = (r: CGFloat(0.80), g: CGFloat(0.835), b: CGFloat(0.875))
            func fill(_ k: CGFloat, _ alpha: CGFloat, _ rect: CGRect) {
                c.setFillColor(red: min(1, base.r * k), green: min(1, base.g * k), blue: min(1, base.b * k), alpha: alpha)
                c.fill(rect)
            }
            // The grain: one shade per column, over slow bands that wrap
            // seamlessly round the can (whole numbers of waves).
            for x in 0..<w {
                let t = CGFloat(x) / CGFloat(w) * 2 * .pi
                let broad = 0.028 * sin(t * 3 + 0.7) + 0.016 * sin(t * 8 + 2.1)
                let fine = (roll() - 0.5) * 0.06
                fill(1 + broad + fine, 1, CGRect(x: x, y: 0, width: 1, height: h))
            }
            // Brush streaks: short broken lines, a shade either way.
            for _ in 0..<320 {
                let x = CGFloat(Int(roll() * CGFloat(w)))
                let y = roll() * CGFloat(h), length = 6 + roll() * 46
                fill(roll() > 0.5 ? 1.07 : 0.93, 0.55, CGRect(x: x, y: y, width: 1, height: length))
            }
            // Speckle.
            for _ in 0..<700 {
                fill(roll() > 0.5 ? 1.08 : 0.92, 0.35,
                     CGRect(x: CGFloat(Int(roll() * CGFloat(w))), y: CGFloat(Int(roll() * CGFloat(h))), width: 1, height: 1))
            }
        }
    }

    /// A spray can (Dec 2026: "more aluminium"): a silver can with a ridged
    /// top and bottom, a band of label in its colour with its sign on the
    /// front - a skull for stink, a question mark for foam - and a cap in
    /// the darker colour. No smoke.
    private static func canItem(_ root: TG, label: Col, cap: Col, skull: Bool) {
        // Aluminium, not grey (Dec 2026: "foam and gas bombs should feel more
        // alluminium not just grey"), then "it should be more a texture ...
        // look like alluminum but not be shiny, it should be soft": a soft,
        // cool silver, its bare metal a brushed-aluminium picture (canMetal),
        // lit like everything else, with no shine laid on.
        let metal = Toon.h("#CDD4DD"), dark = Toon.h("#8E99A8")
        let g = root.sub(Toon.X(F3(0, 0.04, 0), F3(0, 0, -25), 1))
        g.add(Toon.rcyl(0.24, 0.6, 0.06, 32, 6), Toon.X(F3(0, 0.33, 0)), metal)
        // Rims round the bottom and the shoulder.
        g.add(Toon.rcyl(0.246, 0.035, 0.01, 32, 2), Toon.X(F3(0, 0.07, 0)), dark, 0)
        g.add(Toon.rcyl(0.246, 0.035, 0.01, 32, 2), Toon.X(F3(0, 0.58, 0)), dark, 0)
        // The label - a little narrower, so more metal shows - and its sign
        // facing out.
        g.add(Toon.rcyl(0.247, 0.24, 0.01, 32, 2), Toon.X(F3(0, 0.32, 0)), label, 0)
        // The bare metal's brushed aluminium is a picture on its own sleeves
        // - see canMetal, which comes with canDecal.
        // (The sign - skull or question mark - is a picture laid on: canDecal.)
        _ = skull
        // The cap and its nozzle.
        g.add(Toon.rcyl(0.19, 0.12, 0.04, 28, 4), Toon.X(F3(0, 0.69, 0)), cap)
        g.add(Toon.rcyl(0.05, 0.07, 0.015, 14, 2), Toon.X(F3(0.06, 0.78, 0)), dark)
    }

    /// A party popper (Dec 2026, after the 2D ConfettiPopper art and a real
    /// champagne popper): a purple bottle - a round body with rounded
    /// shoulders running up into a neck - a gold foil band round the neck, a
    /// pink cap, and the pull string curling out of the top. Leaning over
    /// like the 2D one.
    static func popperItem(_ root: TG) {
        let purple = Toon.h("#7B5CF5"), gold = Toon.h("#FFC45E"), cap = Toon.h("#FF6B7D")
        let g = root.sub(Toon.X(F3(0, 0.08, 0), F3(0, 0, -26)))
        var profile: [F2] = [F2(0, 0), F2(0.2, 0)]
        profile.append(contentsOf: Toon.arc(0.2, 0.06, 0.06, -90, 0, 6).dropFirst())
        profile.append(F2(0.26, 0.44))
        // The shoulder runs into the neck in one S-curve, upright at both
        // ends (Dec 2026: "remove the red line from poppers model") - the
        // round shoulder used to meet the neck in a sharp inside corner, and
        // the outline shell showed through it as a ring.
        for step in 1...14 {
            let t = Float(step) / 14
            profile.append(F2(0.1 + 0.16 * (1 + cos(t * .pi)) / 2, 0.44 + 0.24 * t))
        }
        profile.append(contentsOf: [F2(0.1, 0.84), F2(0, 0.84)])
        g.add(Toon.lathe(profile, 40), Toon.X(), purple)
        // The foil round the neck, and the cap. No ink on the foil, and the
        // cap pulled down over the neck's top edge (Dec 2026: "Poppers
        // shouldnt have the black line in the middle of the model near the
        // top") - the foil's outline and the neck's rim drew dark rings
        // across the bottle.
        // Square-edged (Dec 2026: "remove the red line from poppers model"):
        // the foil's rounded underside shaded down to a red ring.
        g.add(Toon.rcyl(0.112, 0.1, 0.003, 32, 2), Toon.X(F3(0, 0.74, 0)), gold, 0)
        g.add(Toon.rcyl(0.106, 0.12, 0.03, 28, 4), Toon.X(F3(0, 0.885, 0)), cap)
        // The pull string, curling up and away.
        fuse(g, F3(0.02, 0.95, 0), F3(0.35, 0.9, 0), 9, 0.3, 0.026)
    }

    static func fireworkItem(_ root: TG) {
        let g = root.sub(Toon.X(F3(0, 0.35, 0), F3(0, 0, -35)))
        g.add(Toon.rcyl(0.17, 0.62, 0.05, 32, 6), Toon.X(F3(0, 0.4, 0)), IC.white)
        for y: Float in [0.22, 0.38, 0.54] {
            g.add(Toon.rcyl(0.175, 0.05, 0.01, 32, 3), Toon.X(F3(0, y, 0)), IC.indigo, 0)
        }
        g.add(Toon.cone(0.2, 0.34, 32), Toon.X(F3(0, 0.7, 0)), IC.indigo)
        for s: Float in [-1, 1] {
            g.add(Toon.rbox(0.12, 0.24, 0.04, 0.02, 4), Toon.X(F3(s * 0.2, 0.18, 0), F3(0, 0, s * 25)), IC.indigo)
        }
        g.add(Toon.rcyl(0.03, 0.5, 0.015, 12, 4), Toon.X(F3(0, -0.05, 0)), IC.rope)
    }

    // MARK: - Healing

    private static func heartBadge(_ g: TG, _ M: float4x4, _ s: Float = 1) {
        let b = g.sub(M * Toon.X(F3(0, 0, 0), F3(0, 0, 0), s))
        b.add(Toon.rcyl(0.26, 0.05, 0.02, 48, 4), Toon.X(F3(0, 0, 0), F3(90, 0, 0)), IC.ink, 0)
        b.add(Toon.rcyl(0.215, 0.06, 0.02, 48, 4), Toon.X(F3(0, 0, 0.008), F3(90, 0, 0)), IC.white, 0)
        b.add(Toon.extrudePoly(Toon.heartPts(0.15), 0.05), Toon.X(F3(0, 0.005, 0.045)), IC.ink, 0)
        b.add(Toon.extrudePoly(Toon.heartPts(0.12), 0.06), Toon.X(F3(0, 0.005, 0.05)), IC.heart, 0)
    }

    static func bandageItem(_ g: TG) {
        g.add(Toon.rbox(0.8, 0.8, 0.36, 0.12, 14), Toon.X(F3(0, 0.4, 0)), IC.tan)
        heartBadge(g, Toon.X(F3(0, 0.4, 0.18)), 1.05)
        let screw = Toon.h("#7E5A44")
        let corners: [(Float, Float)] = [(-1, -1), (1, -1), (-1, 1), (1, 1)]
        for (sx, sy) in corners {
            g.add(Toon.sphere(0.028, 10), Toon.X(F3(sx * 0.3, 0.4 + sy * 0.3, 0.18), F3(0, 0, 0), F3(1, 1, 0.5)), screw, 0)
        }
    }

    static func medkitItem(_ g: TG) {
        let W: Float = 1.0, H: Float = 0.64, D: Float = 0.36
        g.add(Toon.rbox(W, H, D, 0.1, 14), Toon.X(F3(0, H / 2, 0)), Toon.h("#8CC56A"))
        g.add(Toon.torus(0.16, 0.04, .pi, 32, 10), Toon.X(F3(0, H, 0)), IC.grey)
        heartBadge(g, Toon.X(F3(0, H / 2, D / 2)), 0.95)
    }

    // MARK: - Power-ups: a ball with the swirl wrapped all the way round

    private static func stripeAround(_ R: Float, _ a0: Float, _ width: Float, _ twist: Float, _ n: Int = 24, _ m: Int = 6) -> Mesh {
        Toon.grid(n, m) { u, v in
            let th = (0.02 + u * 0.96) * Float.pi
            let st = sin(th)
            let spread = (v - 0.5) * width * st / max(0.35, st)
            let turn = twist * sin(u * Float.pi) * u * 2
            let phi = (a0 + spread + turn) * Float.pi / 180
            let d = F3(st * cos(phi), st * sin(phi), cos(th))
            return (d * (R * 1.012), d)
        }
    }

    /// `tilted` false is the icon's version: straight on, as icon_front.html had it.
    static func candy(_ col: Col, _ root: TG, tilted: Bool = true) {
        let g = root.sub(tilted ? Toon.X(F3(0, 0.5, 0), F3(-20, 0, -18)) : Toon.X(F3(0, 0.5, 0)))
        let R: Float = 0.34
        let light = Toon.lighten(col, 0.45)
        g.add(Toon.sphere(R, 48), Toon.X(), col)
        for k in 0..<6 {
            g.add(stripeAround(R, Float(k) * 60, 26, 140), Toon.X(), light, 0)
        }
    }

    static func candyColour(_ perk: Perk) -> Col {
        switch perk {
        case .speed: return Toon.h("#6EC1FF")
        case .strength: return Toon.h("#FF5C8A")
        case .regeneration: return Toon.h("#B58CFF")
        case .resistance: return Toon.h("#FFA05C")
        default: return Toon.h("#AEB6C2")
        }
    }

    // MARK: - Disco balls

    static let discoSilver = ["#E8EEF7", "#C9D3E3", "#AEBBD0", "#D8E4FF", "#F1DDFF"].map(Toon.h)
    static let discoMythic = ["#E6D9FF", "#C9B2FF", "#A98BFF", "#F3D1FF", "#FFE2A8"].map(Toon.h)

    private static func sparkle(_ g: TG, _ p: F3, _ s: Float, _ col: Col = IC.white) {
        var P: [F2] = []
        for i in 0..<8 {
            let a = Float(i) * Float.pi / 4
            let r: Float = i % 2 == 1 ? 0.28 : 1
            P.append(F2(cos(a) * r * s, sin(a) * r * s))
        }
        g.add(Toon.extrudePoly(P, 0.02), Toon.X(p), col, 3)
    }

    /// Which parts of a disco ball to build: the turning card picture (Dec
    /// 2026) spins the ball on its own and keeps the sparkles still.
    enum DiscoParts { case all, ball, sparkles }

    static func discoItem(_ pal: [Col], _ cap: Col, _ grout: Col, _ root: TG, picture: Bool = false,
                          parts: DiscoParts = .all) {
        let g = root.sub(Toon.X(F3(0, 0.5, 0)))
        let R: Float = 0.42
        // The grout ball unoutlined (its line only ever showed in broken bits
        // between the tiles), and one clean outline round the tiled surface
        // instead (Dec 2026: "the disco ball models should have better black
        // outlines").
        if parts == .sparkles {
            discoSparkles(g, picture: picture)
            return
        }
        g.add(Toon.sphere(R * 0.95, 40), Toon.X(), grout, 0)
        g.add(Toon.sphere(R * 1.01, 40), Toon.X(), grout, 5)
        let rows = 8
        func rnd(_ i: Int, _ j: Int) -> Float {
            let h = sin(Double(i) * 127.1 + Double(j) * 311.7) * 43758.5453
            return Float(h - floor(h))
        }
        let Ld = Toon.norm(F3(-0.5, 0.9, 0.75))
        func pt(_ t: Float, _ p: Float) -> F3 {
            F3(R * sin(t) * cos(p), R * cos(t), R * sin(t) * sin(p))
        }
        for i in 0..<rows {
            let t0 = Float.pi * Float(i) / Float(rows)
            let t1 = Float.pi * Float(i + 1) / Float(rows)
            let tm = (t0 + t1) / 2
            let cols = max(4, Int((15 * sin(tm)).rounded()))
            for j in 0..<cols {
                let p0 = 2 * Float.pi * Float(j) / Float(cols)
                let p1 = 2 * Float.pi * Float(j + 1) / Float(cols)
                let pm = (p0 + p1) / 2
                let gap: Float = 0.09
                let T0 = t0 + (t1 - t0) * gap, T1 = t1 - (t1 - t0) * gap
                let P0 = p0 + (p1 - p0) * gap, P1 = p1 - (p1 - p0) * gap
                let nrm = F3(sin(tm) * cos(pm), cos(tm), sin(tm) * sin(pm))
                var m = Mesh()
                m.quad(pt(T0, P0), pt(T0, P1), pt(T1, P1), pt(T1, P0), nrm)
                m.I.reverse()
                let r = rnd(i, j)
                let bright = (simd_dot(nrm, Ld) > 0.78 && r > 0.3) || r > 0.94
                let pick = pal[min(pal.count - 1, Int(r * Float(pal.count) * 0.999))]
                g.add(m, Toon.X(), bright ? IC.white : pick, bright ? 3 : 0)
            }
        }
        g.add(Toon.rcyl(0.07, 0.1, 0.02, 20, 4), Toon.X(F3(0, R + 0.03, 0)), cap)
        g.add(Toon.torus(0.045, 0.014, .pi * 2, 20, 6), Toon.X(F3(0, R + 0.11, 0)), cap)
        if parts == .all { discoSparkles(g, picture: picture) }
    }

    private static func discoSparkles(_ g: TG, picture: Bool) {
        if picture {
            // On a card the sparkles sit opposite each other, hugging the
            // ball - top left and bottom right - so they frame it rather
            // than pulling the picture off centre (Dec 2026: "disco ball
            // sparkles are making the disco ball not centered").
            sparkle(g, F3(-0.4, 0.31, 0.2), 0.1)
            sparkle(g, F3(0.41, -0.3, 0.2), 0.08)
        } else {
            sparkle(g, F3(-0.5, 0.35, 0.15), 0.12)
            sparkle(g, F3(0.48, 0.5, 0.05), 0.08)
        }
    }

    // MARK: - Ticket (a token on the ground), centred on its origin

    static func ticket(_ g: TG, golden: Bool = false) {
        let W: Float = 0.56, H: Float = 0.3, T: Float = 0.07
        // A golden token (Dec 2026) is the same ticket in gold.
        let red = golden ? Toon.h("#FFC21A") : Toon.h("#FF517B")
        let dot = golden ? Toon.h("#C98A00") : Toon.h("#C23A5C")
        g.add(Toon.rbox(W - 0.12, H, T, 0.016, 8), Toon.X(), red)
        for sx: Float in [-1, 1] {
            for sy: Float in [-1, 1] {
                let lx: Float = sx * (W / 2 - 0.05)
                let ly: Float = sy * (H / 2 - H * 0.18)
                g.add(Toon.rbox(0.1, H * 0.36, T, 0.016, 6), Toon.X(F3(lx, ly, 0)), red)
            }
        }
        for i in 0..<4 {
            let dx: Float = -W / 2 + 0.15
            let dy: Float = -H / 2 + 0.06 + Float(i) * 0.06
            let dz: Float = T / 2 + 0.002
            g.add(Toon.sphere(0.012, 10), Toon.X(F3(dx, dy, dz), F3(0, 0, 0), F3(1, 1.6, 0.4)), dot, 0)
        }
    }

    // MARK: - Chest and esky (never opened: one closed shape each)

    private static func chestProfile(_ H: Float, _ D: Float, _ arcH: Float, _ rb: Float, _ off: Float) -> (P: [F2], N: [F2]) {
        var P: [F2] = []
        func A(_ cz: Float, _ cy: Float, _ r: Float, _ a0: Float, _ a1: Float, _ k: Int) {
            for i in 0...k {
                let a = Toon.rad(a0 + (a1 - a0) * Float(i) / Float(k))
                P.append(F2(cz + r * cos(a), cy + r * sin(a)))
            }
        }
        A(D / 2 - rb, rb, rb, -90, 0, 6)
        for i in 1..<6 { P.append(F2(D / 2, rb + (H - rb) * Float(i) / 6)) }
        for i in 0...24 {
            let t = Float.pi * Float(i) / 24
            P.append(F2(D / 2 * cos(t), H + arcH * sin(t)))
        }
        for i in stride(from: 5, through: 1, by: -1) {
            let y: Float = rb + (H - rb) * Float(i) / 6
            P.append(F2(-D / 2, y))
        }
        A(-D / 2 + rb, rb, rb, 180, 270, 6)
        let n = P.count
        var N: [F2] = []
        for i in 0..<n {
            let a = P[(i - 1 + n) % n], b = P[(i + 1) % n]
            let t = b - a
            let l = max(1e-9, simd_length(t))
            N.append(F2(t.y / l, -t.x / l))
        }
        return (P.enumerated().map { $0.element + N[$0.offset] * off }, N)
    }

    private static func chestShape(_ W: Float, _ H: Float, _ D: Float, _ arcH: Float,
                                   _ rb: Float, _ bev: Float, _ off: Float = 0) -> Mesh {
        let pr = chestProfile(H, D, arcH, rb, off)
        let n = pr.P.count
        var m = Mesh()
        func V(_ x: Float, _ p: F2) -> F3 { F3(x, p.y, p.x) }
        func ring(_ i: Int, _ inset: Float) -> F2 { pr.P[i] - pr.N[i] * inset }
        let hw: Float = W / 2
        let xs: [Float] = [-hw, bev - hw, hw - bev, hw]
        for i in 0..<n {
            let j = (i + 1) % n
            let ni = F3(0, pr.N[i].y, pr.N[i].x), nj = F3(0, pr.N[j].y, pr.N[j].x)
            var o = m.P.count
            m.P.append(contentsOf: [V(xs[1], pr.P[i]), V(xs[2], pr.P[i]), V(xs[2], pr.P[j]), V(xs[1], pr.P[j])])
            m.N.append(contentsOf: [ni, ni, nj, nj])
            m.I.append(contentsOf: [o, o + 1, o + 2, o, o + 2, o + 3])
            if bev > 0 {
                for s: Float in [-1, 1] {
                    let xo = s < 0 ? xs[0] : xs[3], xi = s < 0 ? xs[1] : xs[2]
                    let bi = Toon.norm(F3(s, ni.y, ni.z)), bj = Toon.norm(F3(s, nj.y, nj.z))
                    o = m.P.count
                    m.P.append(contentsOf: [V(xi, pr.P[i]), V(xo, ring(i, bev)), V(xo, ring(j, bev)), V(xi, pr.P[j])])
                    m.N.append(contentsOf: [bi, bi, bj, bj])
                    if s > 0 {
                        m.I.append(contentsOf: [o, o + 1, o + 2, o, o + 2, o + 3])
                    } else {
                        m.I.append(contentsOf: [o, o + 2, o + 1, o, o + 3, o + 2])
                    }
                }
            }
        }
        // End caps: the arched lid part and the box part fanned separately.
        let a0 = 12, a1 = 36
        var up: [Int] = []
        var low: [Int] = []
        for i in a0...a1 { up.append(i) }
        for i in a1..<(n + a0 + 1) { low.append(i % n) }
        for s: Float in [-1, 1] {
            for loop in [up, low] {
                let xo: Float = bev > 0 ? (s < 0 ? xs[0] : xs[3]) : (s < 0 ? xs[1] : xs[2])
                let pts: [F2] = loop.map { bev > 0 ? ring($0, bev) : pr.P[$0] }
                var c = F2(0, 0)
                for p in pts { c += p }
                c /= Float(pts.count)
                for k in 0..<pts.count {
                    let o = m.P.count
                    m.P.append(contentsOf: [V(xo, c), V(xo, pts[k]), V(xo, pts[(k + 1) % pts.count])])
                    m.N.append(contentsOf: [F3(s, 0, 0), F3(s, 0, 0), F3(s, 0, 0)])
                    if s > 0 { m.I.append(contentsOf: [o, o + 1, o + 2]) } else { m.I.append(contentsOf: [o, o + 2, o + 1]) }
                }
            }
        }
        return m
    }

    /// One mesh in two colours, split at the mesh's own height `cut`.
    private static func addSplit(_ g: TG, _ m: Mesh, _ M: float4x4, _ cut: Float, _ low: Col, _ high: Col, _ flag: Float = 1) {
        var lo = Mesh(), hi = Mesh()
        lo.P = m.P; lo.N = m.N
        hi.P = m.P; hi.N = m.N
        var k = 0
        while k + 2 < m.I.count {
            let a = m.I[k], b = m.I[k + 1], c = m.I[k + 2]
            let y = (m.P[a].y + m.P[b].y + m.P[c].y) / 3
            if y > cut { hi.I.append(contentsOf: [a, b, c]) } else { lo.I.append(contentsOf: [a, b, c]) }
            k += 3
        }
        g.add(lo, M, low, flag)
        g.add(hi, M, high, flag)
    }

    /// A vertical strip of height h following a closed xz loop, pushed out by off.
    private static func ringBand(_ pts: [F2], _ y: Float, _ h: Float, _ off: Float) -> Mesh {
        let n = pts.count
        var m = Mesh()
        var N: [F2] = []
        for i in 0..<n {
            let a = pts[(i - 1 + n) % n], b = pts[(i + 1) % n]
            let t = b - a
            let l = max(1e-9, simd_length(t))
            N.append(F2(t.y / l, -t.x / l))
        }
        var c = F2(0, 0)
        for p in pts { c += p }
        c /= Float(n)
        let side = simd_dot(pts[0] - c, N[0])
        let s: Float = side < 0 ? -1 : 1
        let Q = (0..<n).map { pts[$0] + N[$0] * (s * off) }
        let NN = N.map { F3($0.x * s, 0, $0.y * s) }
        for i in 0..<n {
            let j = (i + 1) % n
            let o = m.P.count
            m.P.append(contentsOf: [F3(Q[i].x, y - h / 2, Q[i].y), F3(Q[j].x, y - h / 2, Q[j].y),
                                    F3(Q[j].x, y + h / 2, Q[j].y), F3(Q[i].x, y + h / 2, Q[i].y)])
            m.N.append(contentsOf: [NN[i], NN[j], NN[j], NN[i]])
            m.I.append(contentsOf: [o, o + 1, o + 2, o, o + 2, o + 3])
        }
        return m
    }

    private static func octagon(_ W: Float, _ D: Float, _ c: Float) -> [F2] {
        let x: Float = W / 2, z: Float = D / 2
        let xi: Float = x - c, zi: Float = z - c
        var P: [F2] = []
        P.append(F2(xi, z))
        P.append(F2(x, zi))
        P.append(F2(x, -zi))
        P.append(F2(xi, -z))
        P.append(F2(-xi, -z))
        P.append(F2(-x, -zi))
        P.append(F2(-x, zi))
        P.append(F2(-xi, z))
        return P
    }

    private static func roundRect(_ W: Float, _ D: Float, _ r: Float, _ k: Int = 10) -> [F2] {
        var P: [F2] = []
        let x: Float = W / 2 - r, z: Float = D / 2 - r
        let C: [(Float, Float, Float)] = [(x, z, 0), (-x, z, 90), (-x, -z, 180), (x, -z, 270)]
        for (cx, cz, a0) in C {
            for i in 0...k {
                let a = Toon.rad(a0 + 90 * Float(i) / Float(k))
                P.append(F2(cx + r * cos(a), cz + r * sin(a)))
            }
        }
        return P
    }

    /// A plate with an ink border exactly one line wide, flush on the surface.
    private static func platePainted(_ g: TG, _ w: Float, _ h: Float, _ x: Float, _ y: Float, _ z: Float,
                                     _ r: Float, _ col: Col, _ line: Float) {
        g.add(Toon.rbox(w + line * 2, h + line * 2, 0.012, min(r + line, (h + line * 2) / 2), 8),
              Toon.X(F3(x, y, z)), IC.ink, 0)
        g.add(Toon.rbox(w, h, 0.02, min(r, h / 2), 8), Toon.X(F3(x, y, z + 0.004)), col, 0)
    }

    static func chest(_ g: TG, scale s: Float) {
        let L = Toon.line / s
        let W: Float = 0.86, H: Float = 0.42, D: Float = 0.6, AH: Float = 0.21, BEV: Float = 0.075
        addSplit(g, chestShape(W, H, D, AH, 0.08, BEV), Toon.X(), H, Toon.h("#C8946F"), Toon.h("#D3A17C"))   // lighter (Dec 2026)
        for bx: Float in [-0.25, 0.25] {
            g.add(chestShape(0.085, H, D, AH, 0.08, 0, 0.006), Toon.X(F3(bx, 0, 0)), Toon.h("#6B7282"), 0)
        }
        g.add(ringBand(octagon(W, D, BEV), H, L, 0.012), Toon.X(), IC.ink, 0)
        platePainted(g, 0.15, 0.17, 0, H, D / 2 + 0.01, 0.045, Toon.h("#C4DBFF"), L)
        g.add(Toon.rbox(0.032, 0.065, 0.01, 0.016, 4), Toon.X(F3(0, H - 0.012, D / 2 + 0.026)), IC.ink, 0)
    }

    /// The chest in two parts that open (Dec 2026): the box, and the lid on
    /// its hinge. The same shape as chest(), cut at the joint, with a dark
    /// inside to the box, an underside to the lid, and the lock on the lid
    /// hanging over the box like a hasp.
    static let chestHeight: Float = 0.42
    static let chestDepth: Float = 0.6

    private static func chestPart(_ g: TG, lid: Bool) {
        let L = Toon.line
        let W: Float = 0.86, H: Float = chestHeight, D: Float = chestDepth, AH: Float = 0.21, BEV: Float = 0.075
        func cut(_ m: Mesh) -> Mesh {
            var part = Mesh()
            part.P = m.P
            part.N = m.N
            var k = 0
            while k + 2 < m.I.count {
                let a = m.I[k], b = m.I[k + 1], c = m.I[k + 2]
                let y = (m.P[a].y + m.P[b].y + m.P[c].y) / 3
                if (y > H) == lid { part.I.append(contentsOf: [a, b, c]) }
                k += 3
            }
            return part
        }
        g.add(cut(chestShape(W, H, D, AH, 0.08, BEV)), Toon.X(), lid ? Toon.h("#B4836A") : Toon.h("#A97962"))
        for bx: Float in [-0.25, 0.25] {
            g.add(cut(chestShape(0.085, H, D, AH, 0.08, 0, 0.006)), Toon.X(F3(bx, 0, 0)), Toon.h("#4A4F5C"), 0)
        }
        let outline = octagon(W - 0.02, D - 0.02, BEV)
        if lid {
            g.add(Toon.extrudePoly(outline, 0.01), Toon.X(F3(0, H + 0.006, 0), F3(90, 0, 0)), Toon.h("#8E6450"), 0)
            platePainted(g, 0.15, 0.17, 0, H, D / 2 + 0.01, 0.045, Toon.h("#C4DBFF"), L)
            g.add(Toon.rbox(0.032, 0.065, 0.01, 0.016, 4), Toon.X(F3(0, H - 0.012, D / 2 + 0.026)), IC.ink, 0)
        } else {
            g.add(Toon.extrudePoly(outline, 0.01), Toon.X(F3(0, H - 0.03, 0), F3(90, 0, 0)), Toon.h("#4A3024"), 0)
            g.add(ringBand(octagon(W, D, BEV), H - L / 2, L, 0.012), Toon.X(), IC.ink, 0)
        }
    }

    static func chestBase() -> SCNNode {
        cached("chest-base", scale: 1) { chestPart($0, lid: false) }
    }

    static func chestLid() -> SCNNode {
        cached("chest-lid", scale: 1) { chestPart($0, lid: true) }
    }

    enum EskyKind { case ordinary, rare, supply }

    static func esky(_ g: TG, kind: EskyKind, scale s: Float) {
        let L = Toon.line / s
        let W: Float = 1.0, H: Float = 0.62, D: Float = 0.62, R: Float = 0.1, cut: Float = 0.42
        let tub: Col
        switch kind {
        case .ordinary: tub = Toon.h("#FF517A")
        case .rare: tub = Toon.h("#847BFF")
        case .supply: tub = Toon.h("#FFA960")
        }
        addSplit(g, Toon.rbox(W, H, D, R, 18), Toon.X(F3(0, H / 2, 0)), cut - H / 2, tub, IC.white)
        g.add(ringBand(roundRect(W, D, R), cut, L, 0.004), Toon.X(), IC.ink, 0)
        for lx: Float in [-0.27, 0.27] {
            platePainted(g, 0.075, 0.19, lx, cut, D / 2 + 0.008, 0.0375, Toon.h("#C4DBFF"), L)
        }
    }

    // MARK: - Arcade (ARCADE3): one closed mesh from a filleted side profile

    private struct FP { var p: F2; var n: F2?; var col: Col = Col(0, 0, 0) }

    private static func filletPts(_ prev: F2, _ cur: F2, _ next: F2, _ r: Float, _ k: Int = 7) -> [FP] {
        guard r > 0 else { return [FP(p: cur, n: nil)] }
        let d1 = simd_normalize(prev - cur), d2 = simd_normalize(next - cur)
        let cosT = max(-1, min(1, simd_dot(d1, d2)))
        let th = acos(cosT)
        let t = r / tan(th / 2)
        let bis = simd_normalize(d1 + d2)
        let dc = r / sin(th / 2)
        let c = cur + bis * dc
        let p1 = cur + d1 * t, p2 = cur + d2 * t
        let a1 = atan2(p1.y - c.y, p1.x - c.x), a2 = atan2(p2.y - c.y, p2.x - c.x)
        var da = a2 - a1
        while da > Float.pi { da -= 2 * Float.pi }
        while da < -Float.pi { da += 2 * Float.pi }
        return (0...k).map { i in
            let a = a1 + da * Float(i) / Float(k)
            return FP(p: F2(c.x + r * cos(a), c.y + r * sin(a)), n: F2(cos(a), sin(a)))
        }
    }

    private struct CabinetDef {
        let V: [String: F2]          // name: (z, y)
        let loop: [String]
        let fil: [String: Float]
        let edge: [String: Col]      // "A>B": colour
        let regions: [([String], Col)]
    }

    private enum AC {
        static let body = Toon.h("#6AB2FF")
        static let panel = Toon.h("#FFC463")
        static let panelDark = Toon.h("#D9A24F")
        static let pink = Toon.h("#FF517B")
        static let screen = Toon.h("#5D6884")
        static let green = Toon.h("#3DA17D")
    }

    private static let arcade3 = CabinetDef(
        V: ["A": F2(-0.30, 0), "B": F2(0.24, 0), "C": F2(0.24, 0.70), "D": F2(0.40, 0.78),
            "E": F2(0.40, 0.87), "F": F2(0.22, 0.93), "G": F2(0.12, 1.40), "H": F2(0.27, 1.44),
            "I": F2(0.27, 1.72), "J": F2(-0.22, 1.72), "M": F2(-0.30, 1.60)],
        loop: ["A", "B", "C", "D", "E", "F", "G", "H", "I", "J", "M"],
        fil: ["A": 0.06, "B": 0.06, "D": 0.04, "E": 0.045, "H": 0.04, "I": 0.08, "J": 0.05, "M": 0.04],
        edge: ["A>B": AC.body, "B>C": AC.body, "C>D": AC.panelDark, "D>E": AC.panel, "E>F": AC.panel,
               "F>G": AC.body, "G>H": AC.pink, "H>I": AC.pink, "I>J": AC.pink, "J>M": AC.pink, "M>A": AC.body],
        regions: [(["A", "B", "C", "F", "G", "M"], AC.body), (["C", "D", "E", "F"], AC.panel),
                  (["G", "H", "I", "J", "M"], AC.pink)])

    private static func addCabinet(_ g: TG, _ def: CabinetDef, _ W: Float) {
        let L = def.loop, n = L.count
        var P: [F3] = [], N: [F3] = []
        var groups: [(col: Col, I: [Int])] = []
        func push(_ col: Col, _ tri: [Int]) {
            if let i = groups.firstIndex(where: { $0.col == col }) {
                groups[i].I.append(contentsOf: tri)
            } else {
                groups.append((col: col, I: tri))
            }
        }
        func V3(_ x: Float, _ q: F2) -> F3 { F3(x, q.y, q.x) }
        func edge(_ a: String, _ b: String) -> Col { def.edge["\(a)>\(b)"] ?? AC.body }

        var pts: [FP] = []
        for i in 0..<n {
            let prevName = L[(i - 1 + n) % n], name = L[i], nextName = L[(i + 1) % n]
            let arc = filletPts(def.V[prevName]!, def.V[name]!, def.V[nextName]!, def.fil[name] ?? 0)
            for (j, a) in arc.enumerated() {
                var point = a
                point.col = (arc.count > 1 && Float(j) < Float(arc.count) / 2) ? edge(prevName, name) : edge(name, nextName)
                pts.append(point)
            }
        }
        for i in 0..<pts.count {
            let a = pts[i], b = pts[(i + 1) % pts.count]
            let dz = b.p.x - a.p.x, dy = b.p.y - a.p.y
            let l = (dz * dz + dy * dy).squareRoot()
            if l < 1e-6 { continue }
            let fn = F3(0, -dz / l, dy / l)
            let na = a.n.map { F3(0, $0.y, $0.x) } ?? fn
            let nb = b.n.map { F3(0, $0.y, $0.x) } ?? fn
            let o = P.count
            P.append(contentsOf: [V3(-W / 2, a.p), V3(W / 2, a.p), V3(W / 2, b.p), V3(-W / 2, b.p)])
            N.append(contentsOf: [na, na, nb, nb])
            push(a.col, [o, o + 1, o + 2, o, o + 2, o + 3])
        }
        for (ids, col) in def.regions {
            let m = ids.count
            var poly: [F2] = []
            for i in 0..<m {
                let id = ids[i]
                let arc = filletPts(def.V[ids[(i - 1 + m) % m]]!, def.V[id]!, def.V[ids[(i + 1) % m]]!, def.fil[id] ?? 0)
                poly.append(contentsOf: arc.map { $0.p })
            }
            var c = F2(0, 0)
            for p in poly { c += p }
            c /= Float(poly.count)
            for s: Float in [-1, 1] {
                let nn = F3(s, 0, 0)
                for i in 0..<poly.count {
                    let o = P.count
                    P.append(contentsOf: [V3(s * W / 2, c), V3(s * W / 2, poly[i]), V3(s * W / 2, poly[(i + 1) % poly.count])])
                    N.append(contentsOf: [nn, nn, nn])
                    push(col, [o, o + 1, o + 2])
                }
            }
        }
        for group in groups {
            var mesh = Mesh()
            mesh.P = P
            mesh.N = N
            mesh.I = group.I
            g.add(mesh, Toon.X(), group.col, 1)
        }
    }

    /// A frame lying on the profile edge a->b (z, y), facing outward; local y runs a->b.
    private static func faceFrame(_ a: F2, _ b: F2, _ t: Float = 0) -> (M: float4x4, mid: F2) {
        let dz = b.x - a.x, dy = b.y - a.y
        let l = (dz * dz + dy * dy).squareRoot()
        let ny = -dz / l, nz = dy / l
        let d = atan2(-ny, nz) * 180 / Float.pi
        let mid = F2((a.x + b.x) / 2, (a.y + b.y) / 2)
        return (Toon.X(F3(0, mid.y + ny * t, mid.x + nz * t), F3(d, 0, 0)), mid)
    }

    private static func inkPlate2(_ g: TG, _ w: Float, _ h: Float, _ x: Float, _ y: Float, _ r: Float,
                                  _ col: Col, _ L: Float, _ flag: Float = 0, _ z: Float = 0.004) {
        let bw: Float = w + L * 2, bh: Float = h + L * 2
        g.add(Toon.rbox(bw, bh, 0.01, min(r + L, bh / 2), 8), Toon.X(F3(x, y, z)), IC.ink, 0)
        g.add(Toon.rbox(w, h, 0.016, min(r, h / 2), 8), Toon.X(F3(x, y, z + 0.004)), col, flag)
    }

    private static func controls(_ g: TG, _ a: F2, _ b: F2, _ W: Float, _ s: Float, _ L: Float) {
        let f = faceFrame(a, b)
        let p = g.sub(f.M)
        for bx in [Float(0.1), Float(0.24)].map({ $0 * W / 0.86 }) {
            p.add(Toon.rcyl(0.052 * s + L * 0.6, 0.01, 0.004, 32, 2), Toon.X(F3(bx, 0, 0.004), F3(90, 0, 0)), IC.ink, 0)
            p.add(Toon.rcyl(0.052 * s, 0.018, 0.008, 32, 3), Toon.X(F3(bx, 0, 0.01), F3(90, 0, 0)), AC.green, 0)
        }
        let jx: Float = -0.22 * W / 0.86
        p.add(Toon.rcyl(0.06 * s, 0.01, 0.004, 32, 2), Toon.X(F3(jx, 0, 0.004), F3(90, 0, 0)), IC.ink, 0)
        let base = F3(jx, f.mid.y, f.mid.x)
        g.add(Toon.rcyl(0.022 * s, 0.15 * s, 0.01, 16, 4), Toon.X(F3(base.x, base.y + 0.075 * s, base.z)), IC.ink, 0)
        g.add(Toon.sphere(0.066 * s, 28), Toon.X(F3(base.x, base.y + 0.16 * s, base.z)), AC.pink, 1)
    }

    private static func inkJoints(_ g: TG, _ def: CabinetDef, _ W: Float, _ seams: [(String, String)],
                                  _ creases: [String], _ L: Float) {
        for (a, b) in seams {
            let p = def.V[a]!, q = def.V[b]!
            let dz = q.x - p.x, dy = q.y - p.y
            let l = (dz * dz + dy * dy).squareRoot()
            let d = atan2(-dy, dz) * 180 / Float.pi
            for s: Float in [-1, 1] {
                let sx: Float = s * (W / 2 + 0.003)
                let my: Float = (p.y + q.y) / 2
                let mz: Float = (p.x + q.x) / 2
                g.add(Toon.rbox(0.008, L, l, L * 0.45, 3), Toon.X(F3(sx, my, mz), F3(d, 0, 0)), IC.ink, 0)
            }
        }
        for c in creases {
            let p = def.V[c]!
            g.add(Toon.rcyl(L * 0.55, W + 0.004, L * 0.5, 16, 3), Toon.X(F3(0, p.y, p.x), F3(0, 0, 90)), IC.ink, 0)
        }
    }

    static func arcade(_ g: TG, scale s: Float) {
        let L = Toon.line / s
        let D = arcade3.V, W: Float = 0.66
        addCabinet(g, arcade3, W)
        let f = faceFrame(D["F"]!, D["G"]!)
        inkPlate2(g.sub(f.M), W - 0.17, 0.34, 0, 0.01, 0.045, AC.screen, L)
        controls(g, D["E"]!, D["F"]!, W, 0.85, L)
        inkJoints(g, arcade3, W, [("C", "F"), ("M", "G")], ["C", "F", "G"], L)
    }

    // MARK: - The figure (PlayerArt's measurements; body radius = 1)

    static let PX: Float = 1 / 111.5
    static let domeY: Float = (545.5 - 133) * PX
    static let helmetR: Float = 129.25 * PX
    static let helmetY: Float = (545.5 - 145) * PX
    static let eyeR: Float = 29 * PX
    static let pupilR: Float = 8.5 * PX
    static let pupilRest: Float = 9.5 * PX
    static let eyeX: Float = 0.425
    /// The figure's size on the map: body radius in tiles.
    static let figureScale: Float = 0.33

    static func eyeY(helmet: Bool) -> Float { (545.5 - (helmet ? 208 : 199)) * PX }

    private static func bodyProfile() -> [F2] {
        let rb: Float = 0.04
        var p: [F2] = [F2(0, 0)]
        for i in 0...6 { p.append(F2((1 - rb) * Float(i) / 6, 0)) }
        p.append(contentsOf: Toon.arc(1 - rb, rb, rb, -90, 0, 6).dropFirst())
        for i in 1...28 { p.append(F2(1, rb + (domeY - rb) * Float(i) / 28)) }
        p.append(contentsOf: Toon.arc(0, domeY, 1, 0, 90, 48).dropFirst())
        return p
    }

    private static func helmetProfile() -> [F2] {
        let R = helmetR, cy = helmetY, f: Float = 0.03
        var p: [F2] = [F2(0, cy)]
        for i in 1...6 { p.append(F2((R - f) * Float(i) / 6, cy)) }
        p.append(contentsOf: Toon.arc(R - f, cy + f, f, -90, 0, 6).dropFirst())
        p.append(contentsOf: Toon.arc(0, cy + f, R, 0, 90, 56).dropFirst())
        return p
    }

    private static func skinZ(_ x: Float, _ y: Float) -> Float {
        let dy = max(0, y - domeY)
        return max(0, 1 - x * x - dy * dy).squareRoot()
    }

    /// A round decal shrink-wrapped onto the body: perfectly round seen from the front.
    private static func decal(_ cx: Float, _ cy: Float, _ r: Float, _ lift: Float, _ bulge: Float) -> Mesh {
        Toon.grid(32, 8) { u, v in
            let th = u * Float.pi * 2, rho = r * v
            let x = cx + rho * cos(th), y = cy + rho * sin(th)
            let z = skinZ(x, y)
            let dy = max(0, y - domeY)
            let nb = Toon.norm(F3(x, dy, z))
            let push: Float = v * bulge * 3
            let n = Toon.norm(F3(nb.x + cos(th) * push, nb.y + sin(th) * push, nb.z))
            return (F3(x + nb.x * lift, y + nb.y * lift, z + nb.z * lift), n)
        }
    }

    /// The body on its own.
    static func figureBody() -> SCNNode {
        cached("figure-body", scale: figureScale) { root in
            root.add(Toon.lathe(bodyProfile(), 64), Toon.X(), Toon.col(PlayerArt.bodyColour))
        }
    }

    /// The helmet and its rim, apart from the body so a new one can drop on.
    static func helmetNode(_ tier: HelmetTier) -> SCNNode? {
        guard tier != .none else { return nil }
        return cached("helmet-\(tier)", scale: figureScale) { root in
            root.add(Toon.lathe(helmetProfile(), 64), Toon.X(), Toon.col(PlayerArt.colour(of: tier)))
            root.add(Toon.torus(helmetR - 0.01, 0.075, .pi * 2, 64, 12),
                     Toon.X(F3(0, helmetY, 0), F3(90, 0, 0)), Toon.h("#111214"), 3)
        }
    }

    /// The eye whites, centred on their own height so they can blink about it.
    static func eyeWhites(helmet: Bool) -> SCNNode {
        let ey = eyeY(helmet: helmet)
        return cached("whites-\(helmet)", scale: figureScale) { root in
            for sx in [-eyeX, eyeX] {
                root.add(decal(sx, ey, eyeR, 0.004, 0.045), Toon.X(F3(0, -ey, 0)), IC.white, 2)
            }
        }
    }

    /// Happy eyes (Dec 2026, the 2D game's happy arches): a dark arch over
    /// each eye, standing just proud of the body, centred on the eye height.
    static func happyEyes(helmet: Bool) -> SCNNode {
        let ey = eyeY(helmet: helmet)
        return cached("happy-\(helmet)", scale: figureScale) { root in
            for sx in [-eyeX, eyeX] {
                let z = skinZ(sx, ey) + 0.03
                let yaw = atan2(sx, z) * 180 / .pi
                root.add(Toon.torus(eyeR * 0.72, 0.06, .pi, 18, 8),
                         Toon.X(F3(sx, -0.3 * eyeR, z), F3(0, yaw, 0), F3(1, 1, 0.5)),
                         Toon.h("#111214"), 2)
            }
        }
    }

    /// The pupils, centred on the eye height. Straight ahead: the whole figure
    /// turns to look where it is going (Stage3D), and the pupils lead it.
    static func pupils(helmet: Bool) -> SCNNode {
        let ey = eyeY(helmet: helmet)
        let look: Float = 0
        return cached("pupils-\(helmet)", scale: figureScale) { root in
            for sx in [-eyeX, eyeX] {
                root.add(decal(sx + look * pupilRest, ey, pupilR, 0.009, 0.012), Toon.X(F3(0, -ey, 0)),
                         Toon.h("#111214"), 2)
            }
        }
    }

    /// The blaster in the hand: built round its grip at the 2D gun's own size
    /// in tiles, so it is shown as it is.
    static let heldGunScale: Float = 1
    /// How much finer a held gun's outline is than the world's.
    static let gunInk: Float = 1.8

    static func heldGun(_ tier: BlasterTier) -> SCNNode {
        // Inked at the sprite's own weight (Dec 2026: "the black outlines can
        // be a bit excessive"): the 2D art's line is about 22 of its 1146 px,
        // 0.019 of a tile - the world's 0.035 was nearly twice that, and round
        // the thin pipes it swamped them.
        cached("held-v3-\(tier)", scale: heldGunScale * gunInk) { root in
            gunItem(tier, root, line: Toon.line / (heldGunScale * gunInk))
        }
    }

    // MARK: - Pickups on the ground

    /// The model for a pickup and the size the HTML showed it at.
    static func pickup(_ type: ItemType) -> (node: SCNNode, scale: Float) {
        let key = "item-\(type)"
        switch type {
        case .helmet(let tier):
            // A touch smaller than the HTML's 0.53 (Dec 2026: Heath).
            let s: Float = 0.47
            let shown = tier == .none ? HelmetTier.common : tier
            return (cached(key, scale: s) { helmetItem(Toon.col(PlayerArt.colour(of: shown)), $0) }, s)
        case .blaster(let tier):
            let s: Float = 0.9
            return (cached(key, scale: s) { gunPickup(tier, $0, shownAt: s) }, s)
        case .bomb:
            return (cached(key, scale: 0.66) { bombItem($0) }, 0.66)
        case .stink:
            // Bigger on the ground (Dec 2026: "cans item drops should be bigger").
            let node = cached(key, scale: 0.84) { stinkItem($0) }
            node.addChildNode(canDecal(Stage3D.skullMaterial(0, white: true)))
            return (node, 0.84)
        case .foam:
            let node = cached(key, scale: 0.84) { foamItem($0) }
            node.addChildNode(canDecal(Stage3D.questionMaterial(1, white: true)))
            return (node, 0.84)
        case .fireworks:
            return (cached(key, scale: 0.7) { fireworkItem($0) }, 0.7)
        case .popper:
            return (cached(key, scale: 0.62) { popperItem($0) }, 0.62)
        // Bigger than the HTML's 0.6 and 0.56 (Dec 2026: Heath, "need to be bigger").
        case .bandage:
            return (cached(key, scale: 0.78) { bandageItem($0) }, 0.78)
        case .medkit:
            return (cached(key, scale: 0.74) { medkitItem($0) }, 0.74)
        case .perk(.overdrive):
            return (cached(key, scale: 0.78) { discoItem(discoSilver, IC.grey, Toon.h("#3C4252"), $0) }, 0.78)
        case .perk(.ultimate):
            return (cached(key, scale: 0.85) { discoItem(discoMythic, IC.yellow, Toon.h("#3E2C72"), $0) }, 0.85)
        case .perk(let perk):
            // A bit bigger than the HTML's 0.62 (Dec 2026: Heath).
            return (cached(key, scale: 0.76) { candy(candyColour(perk), $0) }, 0.76)
        case .chest:
            return (cached(key, scale: 0.6) { chest($0, scale: 0.6) }, 0.6)
        case .turret:
            // A tad bigger (Dec 2026): 0.42 -> 0.5.
            return (turret(ItemArt.viewer ?? TeamID.all[0]), 0.5)
        case .spikes:
            let node = SCNNode()
            node.addChildNode(spikePlate(ItemArt.viewer ?? TeamID.all[0]))
            node.addChildNode(spikeTeeth())
            return (node, 0.42)
        case .sticky:
            return (stickyGoo(), 0.42)
        case .reinforce:
            return (cached("item-reinforce", scale: 0.8) { reinforceItem($0, TeamID.all[0]) }, 0.8)
        case .wall:
            return (cached("item-wall", scale: 0.8) { wallItem($0) }, 0.8)
        case .arcade(.mini):
            // A kiosk for your base (Dec 2026). Built full size and shown at
            // the scale returned - it was scaled twice before, which made it
            // tiny ("way too small as a floor item").
            return (cached("item-kiosk", scale: 0.46) { addKiosk($0) }, 0.46)
        case .arcade:
            return (cached(key, scale: 0.45) { arcade($0, scale: 0.45) }, 0.45)
        default:
            // Withheld in 3D (stink, foam, poppers, spikes, turrets); a bomb if one turns up.
            return (cached("item-bomb", scale: 0.66) { bombItem($0) }, 0.66)
        }
    }

    /// A flat, soft-edged blob whose outline swells and pinches on three
    /// waves - a splat. Radius R, height h, centred at (ox, oz).
    private static func warpBlob(_ R: Float, _ h: Float, _ seed: Float, _ ox: Float = 0, _ oz: Float = 0,
                                 _ amp: Float = 1) -> Mesh {
        func w(_ t: Float) -> Float {
            1 + amp * (0.13 * sin(3 * t + seed) + 0.08 * sin(5 * t + seed * 2.1) + 0.05 * sin(7 * t + seed * 0.7))
        }
        return Toon.grid(64, 8) { u, v in
            let t = u * 2 * .pi, f = v * .pi / 2, r = R * w(t)
            let p = F3(ox + cos(t) * r * sin(f), h * cos(f), oz + sin(t) * r * sin(f))
            let n = Toon.norm(F3(cos(t) * sin(f) / r, cos(f) / h, sin(t) * sin(f) / r))
            return (p, n)
        }
    }

    /// A sticky trap (Dec 2026, Heath's pick): a warped splat of bubblegum
    /// pink filling most of its two by two, a darker rim peeking out under it
    /// and a lighter middle. Centred, lying on the ground.
    static func addStickyGoo(_ g: TG, variant: Int = 0) {
        // Each variant wobbles its own way (Dec 2026: "different variants").
        let seeds: [Float] = [0.4, 2.2, 4.1, 5.6]
        let seed = seeds[abs(variant) % seeds.count]
        g.add(warpBlob(0.95, 0.06, seed), Toon.X(), Toon.h("#E25C9C"))
        g.add(warpBlob(0.84, 0.12, seed + 0.3), Toon.X(), Toon.h("#FF7FC8"), 0)
        g.add(warpBlob(0.45, 0.125, seed + 2, -0.15, 0.05, 1.4), Toon.X(), Toon.h("#FFA3D8"), 0)
    }

    static let stickyVariants = 4

    static func stickyGoo(variant: Int = 0) -> SCNNode {
        let v = abs(variant) % stickyVariants
        return cached("sticky-goo-\(v)", scale: 1) { addStickyGoo($0, variant: v) }
    }

    // MARK: - Token kiosk (Dec 2026)

    /// The shop on the map, in 3D: Heath's pick of the mock-ups, the token
    /// kiosk in the Grape colours. A round purple booth with a gold rim, a
    /// dark window behind six cream posts, a striped pink and cream canopy,
    /// goods on the counter and a ticket on its front. The ticket on top is
    /// its own node (ticketNode), so it can turn. Foot at y = 0, facing +z;
    /// in the mock-up's units, built at 0.8.
    static let kioskScale: Float = 0.8

    static func kiosk() -> SCNNode {
        cached("kiosk", scale: 1) { addKiosk($0) }
    }

    /// The kiosk's parts, for the map's model, a pickup and an icon - the
    /// kiosk you can put in your base (Dec 2026) is the same booth.
    /// The kiosk without the ticket on its front - only for the white rim
    /// round the one in reach, which on the ticket looked wrong (Dec 2026).
    static func kioskShape() -> SCNNode {
        cached("kiosk-shape", scale: 1) { addKiosk($0, ticket: false) }
    }

    static func addKiosk(_ root: TG, ticket withTicket: Bool = true) {
        do {
            let g = root.sub(Toon.X(F3(0, 0, 0), F3(0, 0, 0), kioskScale))
            let body = Toon.h("#8B7CF5"), trim = Toon.h("#FFC462"), accent = Toon.h("#FF517B")
            let dark = Toon.h("#4F57A8"), cream = Toon.h("#FFF1C9"), window = Toon.h("#2B2F45")
            // Foot, booth, rim and the dark window above it.
            g.add(Toon.rcyl(0.72, 0.1, 0.03, 48, 4), Toon.X(F3(0, 0.05, 0)), dark)
            g.add(Toon.rcyl(0.66, 0.95, 0.06, 48, 8), Toon.X(F3(0, 0.08 + 0.475, 0)), body)
            g.add(Toon.torus(0.67, 0.06, .pi * 2, 56, 10), Toon.X(F3(0, 1.02, 0), F3(90, 0, 0)), trim)
            g.add(Toon.rcyl(0.6, 0.7, 0.02, 48, 4), Toon.X(F3(0, 1.35, 0)), window, 0)
            for i in 0..<6 {
                let a = Float(i) / 6 * 2 * .pi + 0.5
                g.add(Toon.rcyl(0.04, 0.72, 0.015, 12, 4), Toon.X(F3(cos(a) * 0.62, 1.38, sin(a) * 0.62)), cream)
            }
            // The canopy: a cone, closed underneath, with pink stripes laid on it.
            g.add(Toon.lathe([F2(0, 0), F2(0.9, 0), F2(0, 0.62)], 48), Toon.X(F3(0, 1.72, 0)), cream)
            let slices = 12
            for i in stride(from: 0, to: slices, by: 2) {
                let stripe = Toon.grid(4, 6) { u, v in
                    let a = (Float(i) + u) / Float(slices) * 2 * .pi
                    let R = 0.9 * (1 - v) * 1.012, y = 0.62 * v * 1.012
                    return (F3(R * cos(a), y, R * sin(a)), Toon.norm(F3(cos(a), 0.62 / 0.9, sin(a))))
                }
                g.add(stripe, Toon.X(F3(0, 1.72, 0)), accent, 0)
            }
            g.add(Toon.torus(0.88, 0.05, .pi * 2, 56, 10), Toon.X(F3(0, 1.72, 0), F3(90, 0, 0)), accent)
            // The stick the ticket on top turns on.
            g.add(Toon.rcyl(0.02, 0.3, 0.008, 8, 2), Toon.X(F3(0, 2.47, 0)), dark)
            // No counter or goods any more (Dec 2026: "Improve the kiosk model,
            // to be just a bit more simple (dont need that store front)").
            // A ticket on the front.
            if withTicket { ticket(g.sub(Toon.X(F3(0, 0.55, 0.69), F3(0, 0, -6), 0.95))) }
        }
    }

    /// What makes the kiosk's picture a picture (Dec 2026: "kiosk items are
    /// looking boring in the item card"): the ticket that turns on its stick
    /// in the world, plus a ticket flying out of the side (the golden one went:
    /// "goldn token can be removed from kiosk item card").
    /// `root` is what addKiosk was given.
    static func kioskPictureFlair(_ root: TG) {
        let g = root.sub(Toon.X(F3(0, 0, 0), F3(0, 0, 0), kioskScale))
        ticket(g.sub(Toon.X(F3(0, 2.62, 0), F3(0, 28, -10), 0.95)))
        ticket(g.sub(Toon.X(F3(1.0, 1.95, 0.25), F3(0, -24, -18), 0.68)))
    }

    static func ticketNode(golden: Bool = false) -> SCNNode {
        cached(golden ? "ticket-gold" : "ticket", scale: 1) { ticket($0, golden: golden) }
    }

    static func chestNode() -> SCNNode {
        cached("chest", scale: 1) { chest($0, scale: 1) }
    }

    static let eskyScale: Float = 0.92

    static func eskyNode(_ kind: EskyKind) -> SCNNode {
        cached("esky-\(kind)", scale: eskyScale) { esky($0, kind: kind, scale: eskyScale) }
    }

    static func arcadeNode(scale: Float) -> SCNNode {
        cached("arcade-\(scale)", scale: scale) { arcade($0, scale: scale) }
    }

    /// A shot: a pale ball with a white band round it, so you can see it roll,
    /// outlined like everything else - as big as the simulation thinks it is
    /// (Bodies.ballRadius). It rolls about z; the band's plane holds that axis.
    static func projectileNode() -> SCNNode {
        cached("projectile", scale: 1) { g in
            let r = Float(Bodies.ballRadius)
            g.add(Toon.sphere(r, 28), Toon.X(), Toon.col(RenderPalette.projectile))
            g.add(Toon.torus(r * 1.005, 0.022, .pi * 2, 40, 6), Toon.X(F3(0, 0, 0), F3(90, 0, 0)), IC.white, 0)
        }
    }

    /// The ring round a figure's feet, in its team's colour.
    static func teamRing(_ team: TeamID) -> SCNNode {
        cached("ring-\(team.raw)", scale: 1) { g in
            g.add(Toon.torus(0.5, 0.045, .pi * 2, 72, 10), Toon.X(F3(0, 0.015, 0), F3(90, 0, 0)),
                  Toon.col(RenderPalette.colour(for: team)), 3)
        }
    }

    /// The base flag: a stand, a pole and a notched pennant in the team's bright colour.
    static func flag(_ team: TeamID) -> (node: SCNNode, pennant: SCNNode) {
        let holder = SCNNode()
        let grey = Toon.col(UIColor(white: 0.62, alpha: 1))
        let dark = Toon.col(UIColor(white: 0.35, alpha: 1))
        let pole = cached("flag-pole", scale: 1) { g in
            g.add(Toon.rcyl(0.24, 0.08, 0.035, 32, 6), Toon.X(F3(0, 0.04, 0)), dark)
            g.add(Toon.rcyl(0.035, 1.2, 0.03, 16, 4), Toon.X(F3(0, 0.66, 0)), grey)
            g.add(Toon.sphere(0.06, 16), Toon.X(F3(0, 1.28, 0)), grey)
        }
        holder.addChildNode(pole)
        // The cloth itself is rebuilt every frame by Stage3D - see cloth().
        let swing = SCNNode()
        swing.position = SCNVector3(0.03, 1.02, 0)
        holder.addChildNode(swing)
        return (holder, swing)
    }

    /// The flag's cloth at this moment (Dec 2026: "flow around like a real
    /// flag"): the notched pennant, 0.68 x 0.44, held at the pole and rippling
    /// out from it, the waves growing towards the free end, sagging a touch.
    /// Two-sided and outlined like everything else.
    static func cloth(time: Double, phase: Double, colour: Col) -> (body: SCNGeometry, hull: SCNGeometry) {
        let w: Float = 0.68, h: Float = 0.44, notch: Float = 0.16
        let half: Float = 0.015
        let line: Float = Toon.line
        let nu = 14, nv = 6
        let t = Float(time), ph = Float(phase)

        var grid: [F3] = []
        for j in 0...nv {
            for i in 0...nu {
                let u: Float = Float(i) / Float(nu)
                let v: Float = Float(j) / Float(nv)
                let edge: Float = w - notch * (1 - abs(v - 0.5) * 2)
                let ripple: Float = sin(u * 7.0 - t * 6.5 + v * 0.9 + ph)
                let swell: Float = 0.5 + 0.5 * sin(t * 1.7 + ph)
                let reach: Float = pow(u, 1.15)
                let z: Float = (0.06 + 0.04 * swell) * reach * ripple
                let x: Float = u * edge * (1 - 0.05 * reach * abs(ripple))
                let y: Float = (v - 0.5) * h - 0.035 * u * u
                grid.append(F3(x, y, z))
            }
        }
        func at(_ i: Int, _ j: Int) -> F3 { grid[j * (nu + 1) + i] }

        var normals: [F3] = []
        var outward: [F3] = []
        for j in 0...nv {
            for i in 0...nu {
                let du: F3 = at(min(nu, i + 1), j) - at(max(0, i - 1), j)
                let dv: F3 = at(i, min(nv, j + 1)) - at(i, max(0, j - 1))
                normals.append(Toon.norm(simd_cross(du, dv)))
                var e = F3(0, 0, 0)
                if i == 0 { e -= Toon.norm(du) }
                if i == nu { e += Toon.norm(du) }
                if j == 0 { e -= Toon.norm(dv) }
                if j == nv { e += Toon.norm(dv) }
                outward.append(simd_length(e) > 0 ? Toon.norm(e) : e)
            }
        }

        // Front and back sheets `thick` either side of the cloth, pushed `grow`
        // out past its edges, joined by a rim all round.
        func shell(_ thick: Float, _ grow: Float) -> (P: [SCNVector3], N: [SCNVector3], I: [UInt32]) {
            var P: [SCNVector3] = []
            var N: [SCNVector3] = []
            var I: [UInt32] = []
            let count = grid.count
            for side: Float in [1, -1] {
                for k in 0..<count {
                    let p: F3 = grid[k] + normals[k] * (side * thick) + outward[k] * grow
                    let n: F3 = normals[k] * side
                    P.append(SCNVector3(p.x, p.y, p.z))
                    N.append(SCNVector3(n.x, n.y, n.z))
                }
            }
            let back = UInt32(count)
            for j in 0..<nv {
                for i in 0..<nu {
                    let a = UInt32(j * (nu + 1) + i)
                    let b: UInt32 = a + 1
                    let c: UInt32 = a + UInt32(nu + 1)
                    let d: UInt32 = c + 1
                    I.append(contentsOf: [a, b, d, a, d, c])
                    I.append(contentsOf: [back + a, back + d, back + b, back + a, back + c, back + d])
                }
            }
            var loop: [Int] = []
            for i in 0...nu { loop.append(i) }
            for j in 1...nv { loop.append(j * (nu + 1) + nu) }
            for i in stride(from: nu - 1, through: 0, by: -1) { loop.append(nv * (nu + 1) + i) }
            for j in stride(from: nv - 1, through: 1, by: -1) { loop.append(j * (nu + 1)) }
            for k in 0..<loop.count {
                let a = loop[k], b = loop[(k + 1) % loop.count]
                let fa = UInt32(a), fb = UInt32(b)
                let ba: UInt32 = back + fa, bb: UInt32 = back + fb
                let pa: F3 = grid[a] + normals[a] * thick
                let pb: F3 = grid[b] + normals[b] * thick
                let qa: F3 = grid[a] - normals[a] * thick
                let fn: F3 = simd_cross(pb - pa, qa - pa)
                let out: F3 = outward[a] + outward[b]
                if simd_dot(fn, out) >= 0 {
                    I.append(contentsOf: [fa, fb, bb, fa, bb, ba])
                } else {
                    I.append(contentsOf: [fa, bb, fb, fa, ba, bb])
                }
            }
            return (P, N, I)
        }

        let body = shell(half, 0)
        let uv = ToonPalette.uv(colour)
        ToonPalette.publish()
        let uvs = [CGPoint](repeating: uv, count: body.P.count)
        let bodyGeo = SCNGeometry(sources: [SCNGeometrySource(vertices: body.P),
                                            SCNGeometrySource(normals: body.N),
                                            SCNGeometrySource(textureCoordinates: uvs)],
                                  elements: [SCNGeometryElement(indices: body.I, primitiveType: .triangles)])
        bodyGeo.materials = [ToonMaterials.shared(0)]

        let shellOut = shell(half + line, line)
        let hullGeo = SCNGeometry(sources: [SCNGeometrySource(vertices: shellOut.P),
                                            SCNGeometrySource(normals: shellOut.N)],
                                  elements: [SCNGeometryElement(indices: shellOut.I, primitiveType: .triangles)])
        hullGeo.materials = [ToonMaterials.outline]
        return (bodyGeo, hullGeo)
    }

    // MARK: - Walls

    /// Every block a team owns as ONE model: tops, exposed sides, and ink along
    /// the exposed edges and up the corners - the HTML's ringWall and ringInk,
    /// made from tiles instead of a rectangle. Rebuilt when the map changes.
    ///
    /// `rising` gives some tiles a share of the full height - blocks coming up
    /// out of the ground (Stage3D). They are part of the one wall while they
    /// rise, so there is no seam or outline between a new block and the wall
    /// it is joining: the wall itself grows.
    ///
    /// `include` limits which tiles are drawn, while the sides still know about
    /// every tile - for drawing a stretch of wall apart from the rest with no
    /// seam where they meet (Stage3D's fade).
    /// How tall a built block stands, about the figure's shoulders.
    static let wallHeight: Float = 0.9

    static func walls(of team: TeamID, in map: TileMap, rising: [GridPoint: Float] = [:],
                      cols: Range<Int>? = nil, rows: Range<Int>? = nil,
                      include: ((GridPoint) -> Bool)? = nil,
                      reinforced: Set<GridPoint> = [],
                      colour: Col? = nil, height tall: Float? = nil) -> SCNNode? {
        if roundWalls {
            return roundedWalls(of: team, in: map, rising: rising, cols: cols, rows: rows,
                                include: include, reinforced: reinforced, colour: colour, height: tall)
        }
        let h: Float = wallHeight
        let w: Float = 0.045
        /// How tall the wall is on a tile: nothing where it is not this team's.
        func height(_ c: Int, _ r: Int) -> Float {
            let tile = GridPoint(col: c, row: r)
            guard map[tile].blockOwner == team else { return 0 }
            return h * (rising[tile] ?? 1)
        }
        var body = Mesh()
        // The strip of side above a lower wall beside it - a block still
        // rising into place. Drawn in the wall's colour but with no outline
        // shell, so a block joining a wall comes up with no line round the
        // step (Dec 2026: "the connecting blocks when building a base to be
        // even more seamless").
        var joins = Mesh()
        var ink = Mesh()
        // Reinforced blocks (Dec 2026): a darker cube with a bolt in each
        // corner of every face that shows - see ReinforceSystem.
        var armour = Mesh()
        var bolts = Mesh()
        var armoured = false
        func side(_ joined: Bool, _ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: F3) {
            if joined { joins.quad(a, b, c, d, n) } else if armoured { armour.quad(a, b, c, d, n) } else { body.quad(a, b, c, d, n) }
        }
        /// Four bolts on a face: just a darker dot each.
        func boltFace(_ M: (Float, Float) -> float4x4) {
            for (u, v) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                bolts.append(Toon.transformed(boltDot, M(u, v)))
            }
        }
        func inkBox(_ cx: Float, _ cy: Float, _ cz: Float, _ sx: Float, _ sy: Float, _ sz: Float) {
            guard wallInk else { return }
            let x0: Float = cx - sx / 2, x1: Float = cx + sx / 2
            let y0: Float = cy - sy / 2, y1: Float = cy + sy / 2
            let z0: Float = cz - sz / 2, z1: Float = cz + sz / 2
            ink.quad(F3(x0, y1, z1), F3(x1, y1, z1), F3(x1, y1, z0), F3(x0, y1, z0), F3(0, 1, 0))
            ink.quad(F3(x0, y0, z1), F3(x1, y0, z1), F3(x1, y1, z1), F3(x0, y1, z1), F3(0, 0, 1))
            ink.quad(F3(x1, y0, z0), F3(x0, y0, z0), F3(x0, y1, z0), F3(x1, y1, z0), F3(0, 0, -1))
            ink.quad(F3(x1, y0, z1), F3(x1, y0, z0), F3(x1, y1, z0), F3(x1, y1, z1), F3(1, 0, 0))
            ink.quad(F3(x0, y0, z0), F3(x0, y0, z1), F3(x0, y1, z1), F3(x0, y1, z0), F3(-1, 0, 0))
        }
        var any = false
        // Only a window of the map when asked (Dec 2026: walls are built in
        // chunks, so a change rebuilds a few tiles' worth, not a whole base).
        let rowRange = (rows ?? 0..<map.height).clamped(to: 0..<map.height)
        let colRange = (cols ?? 0..<map.width).clamped(to: 0..<map.width)
        for row in rowRange {
            for col in colRange {
                let top = height(col, row)
                guard top > 0.004 else { continue }
                if let include, !include(GridPoint(col: col, row: row)) { continue }
                any = true
                // Tile (col, row) covers x col...col+1 and z -(row+1)...-row.
                let x0 = Float(col), x1 = Float(col + 1)
                let zN = -Float(row + 1), zS = -Float(row)
                armoured = reinforced.contains(GridPoint(col: col, row: row))
                if armoured {
                    armour.quad(F3(x0, top, zS), F3(x1, top, zS), F3(x1, top, zN), F3(x0, top, zN), F3(0, 1, 0))
                } else {
                    body.quad(F3(x0, top, zS), F3(x1, top, zS), F3(x1, top, zN), F3(x0, top, zN), F3(0, 1, 0))
                }

                // A side wherever this tile stands taller than its neighbour -
                // all of it against open ground, only the part above a lower
                // (rising) neighbour.
                let hS = height(col, row - 1), hN = height(col, row + 1)
                let hE = height(col + 1, row), hW = height(col - 1, row)
                let line = top - 0.02
                if top > hS + 0.001 {
                    side(hS > 0, F3(x0, hS, zS), F3(x1, hS, zS), F3(x1, top, zS), F3(x0, top, zS), F3(0, 0, 1))
                    if hS == 0 { inkBox((x0 + x1) / 2, line, zS, 1 + w, w, w) }
                    if hS == 0 { inkBox((x0 + x1) / 2, 0.012, zS, 1 + w, w, w) }
                }
                if top > hN + 0.001 {
                    side(hN > 0, F3(x1, hN, zN), F3(x0, hN, zN), F3(x0, top, zN), F3(x1, top, zN), F3(0, 0, -1))
                    if hN == 0 { inkBox((x0 + x1) / 2, line, zN, 1 + w, w, w) }
                    if hN == 0 { inkBox((x0 + x1) / 2, 0.012, zN, 1 + w, w, w) }
                }
                if top > hE + 0.001 {
                    side(hE > 0, F3(x1, hE, zS), F3(x1, hE, zN), F3(x1, top, zN), F3(x1, top, zS), F3(1, 0, 0))
                    if hE == 0 { inkBox(x1, line, (zN + zS) / 2, w, w, 1 + w) }
                    if hE == 0 { inkBox(x1, 0.012, (zN + zS) / 2, w, w, 1 + w) }
                }
                if top > hW + 0.001 {
                    side(hW > 0, F3(x0, hW, zN), F3(x0, hW, zS), F3(x0, top, zS), F3(x0, top, zN), F3(-1, 0, 0))
                    if hW == 0 { inkBox(x0, line, (zN + zS) / 2, w, w, 1 + w) }
                    if hW == 0 { inkBox(x0, 0.012, (zN + zS) / 2, w, w, 1 + w) }
                }
                // Corner posts: where two open sides meet, and in the inside of
                // a bend - against open ground only.
                let south = hS == 0, north = hN == 0, east = hE == 0, west = hW == 0
                let corners: [(Bool, Bool, Int, Int, Float, Float)] = [
                    (south, west, -1, -1, x0, zS), (south, east, 1, -1, x1, zS),
                    (north, west, -1, 1, x0, zN), (north, east, 1, 1, x1, zN)
                ]
                for (a, b, dc, dr, x, z) in corners {
                    let convex = a && b
                    let concave = !a && !b && height(col + dc, row + dr) == 0
                    if convex || concave {
                        inkBox(x, top / 2, z, w, top, w)
                    }
                }
                if armoured, top > h * 0.98 {
                    // Seams round the top, and up the corners of every face
                    // that shows, so it reads as a cube of its own.
                    let s: Float = 0.032, cx = (x0 + x1) / 2, cz = (zN + zS) / 2
                    inkBox(cx, top - 0.01, zS, 1, s, s); inkBox(cx, top - 0.01, zN, 1, s, s)
                    inkBox(x0, top - 0.01, cz, s, s, 1); inkBox(x1, top - 0.01, cz, s, s, 1)
                    if south { inkBox(x0, top / 2, zS, s, top, s); inkBox(x1, top / 2, zS, s, top, s) }
                    if north { inkBox(x0, top / 2, zN, s, top, s); inkBox(x1, top / 2, zN, s, top, s) }
                    if east { inkBox(x1, top / 2, zS, s, top, s); inkBox(x1, top / 2, zN, s, top, s) }
                    if west { inkBox(x0, top / 2, zS, s, top, s); inkBox(x0, top / 2, zN, s, top, s) }

                    let inset: Float = 0.34, low: Float = 0.17
                    let midY = top / 2, spanY = top / 2 - low
                    boltFace { u, v in Toon.X(F3(cx + u * inset, top, cz + v * inset)) }
                    if south { boltFace { u, v in Toon.X(F3(cx + u * inset, midY + v * spanY, zS), F3(90, 0, 0)) } }
                    if north { boltFace { u, v in Toon.X(F3(cx + u * inset, midY + v * spanY, zN), F3(90, 0, 0)) } }
                    if east { boltFace { u, v in Toon.X(F3(x1, midY + v * spanY, cz + u * inset), F3(0, 0, 90)) } }
                    if west { boltFace { u, v in Toon.X(F3(x0, midY + v * spanY, cz + u * inset), F3(0, 0, 90)) } }
                }
            }
        }
        guard any else { return nil }
        let builder = ToonBuilder(scale: wallLineThinning)
        builder.add(body, Toon.X(), Toon.col(RenderPalette.colour(for: team)), 1.25)
        if !armour.P.isEmpty {
            builder.add(armour, Toon.X(), reinforcedColour(team), 1.25)
            builder.add(bolts, Toon.X(), boltColour(team), 0)
        }
        if !joins.P.isEmpty { builder.add(joins, Toon.X(), Toon.col(RenderPalette.colour(for: team)), 0) }
        if wallInk { builder.add(ink, Toon.X(), IC.ink, 3) }
        return builder.node()
    }

    // MARK: - Rounded walls (Dec 2026)

    /// Walls with soft edges (Dec 2026: "base walls are too sharp and harsh,
    /// they should feel more rounded ... the bottom of the base doesnt need to
    /// be rounded"). Every edge against open ground is rolled - the top edges
    /// and the upright corners - and the foot stays square. False brings back
    /// the sharp walls with ink lines drawn on them.
    static let roundWalls = true

    /// How far the rounding reaches in from an edge.
    /// 0.15 -> 0.19 (Dec 2026: "more smooth rounded, similar to the block item").
    static let wallRound: Float = 0.19

    /// Steps round a rolled edge.
    /// 8 -> 6 (Dec 2026, performance); the normals are smooth either way.
    private static let roundSteps = 6

    private static func roundedWalls(of team: TeamID, in map: TileMap, rising: [GridPoint: Float],
                                     cols: Range<Int>?, rows: Range<Int>?,
                                     include: ((GridPoint) -> Bool)?,
                                     reinforced: Set<GridPoint>,
                                     colour: Col? = nil, height tall: Float? = nil) -> SCNNode? {
        let h: Float = tall ?? wallHeight
        let w: Float = 0.045
        let bodyColour = colour ?? Toon.col(RenderPalette.colour(for: team))
        func height(_ c: Int, _ r: Int) -> Float {
            let tile = GridPoint(col: c, row: r)
            guard map[tile].blockOwner == team else { return 0 }
            return h * (rising[tile] ?? 1)
        }
        var body = Mesh(), joins = Mesh(), armour = Mesh(), ink = Mesh(), bolts = Mesh()

        /// A grid of points sharing its corners (Dec 2026, performance: a
        /// quad each with four corners of its own was four times the vertices).
        func grid(_ m: inout Mesh, _ cols: Int, _ rows: Int, _ vertex: (Int, Int) -> (F3, F3)) {
            guard cols > 1, rows > 1 else { return }
            let o = m.P.count
            m.P.reserveCapacity(o + cols * rows)
            m.N.reserveCapacity(o + cols * rows)
            for j in 0..<rows {
                for i in 0..<cols {
                    let v = vertex(i, j)
                    m.P.append(v.0)
                    m.N.append(v.1)
                }
            }
            for j in 0..<(rows - 1) {
                for i in 0..<(cols - 1) {
                    let a = o + j * cols + i, b = a + 1, c = a + cols + 1, d = a + cols
                    m.I.append(a); m.I.append(b); m.I.append(c)
                    m.I.append(a); m.I.append(c); m.I.append(d)
                }
            }
        }
        func inkBox(_ cx: Float, _ cy: Float, _ cz: Float, _ sx: Float, _ sy: Float, _ sz: Float) {
            guard wallInk else { return }
            let x0: Float = cx - sx / 2, x1: Float = cx + sx / 2
            let y0: Float = cy - sy / 2, y1: Float = cy + sy / 2
            let z0: Float = cz - sz / 2, z1: Float = cz + sz / 2
            ink.quad(F3(x0, y1, z1), F3(x1, y1, z1), F3(x1, y1, z0), F3(x0, y1, z0), F3(0, 1, 0))
            ink.quad(F3(x0, y0, z1), F3(x1, y0, z1), F3(x1, y1, z1), F3(x0, y1, z1), F3(0, 0, 1))
            ink.quad(F3(x1, y0, z0), F3(x0, y0, z0), F3(x0, y1, z0), F3(x1, y1, z0), F3(0, 0, -1))
            ink.quad(F3(x1, y0, z1), F3(x1, y0, z0), F3(x1, y1, z0), F3(x1, y1, z1), F3(1, 0, 0))
            ink.quad(F3(x0, y0, z0), F3(x0, y0, z1), F3(x0, y1, z1), F3(x0, y1, z0), F3(-1, 0, 0))
        }
        /// The foot line carried on round a rolled corner, so the line round
        /// the wall never breaks (Dec 2026: "the black outline ... seems to go
        /// away in some places like corners").
        func inkArc(_ cx: Float, _ cz: Float, _ radius: Float, _ from: Float) {
            guard wallInk else { return }
            let n = 4
            let ro = radius + w / 2, ri = max(0, radius - w / 2)
            let y0: Float = 0.012 - w / 2, y1: Float = 0.012 + w / 2
            func p(_ a: Float, _ r: Float, _ y: Float) -> F3 { F3(cx + cos(a) * r, y, cz + sin(a) * r) }
            for i in 0..<n {
                let a0 = from + Float.pi / 2 * Float(i) / Float(n)
                let a1 = from + Float.pi / 2 * Float(i + 1) / Float(n)
                let mid = (a0 + a1) / 2
                ink.quad(p(a0, ri, y1), p(a0, ro, y1), p(a1, ro, y1), p(a1, ri, y1), F3(0, 1, 0))
                ink.quad(p(a0, ro, y0), p(a1, ro, y0), p(a1, ro, y1), p(a0, ro, y1), F3(cos(mid), 0, sin(mid)))
            }
        }
        /// Breakpoints along a span, finely where an end is rolled.
        func steps(_ a: Float, _ b: Float, _ rollA: Bool, _ rollB: Bool, _ r: Float) -> [Float] {
            var out: [Float] = []
            let n = roundSteps
            out.reserveCapacity(2 * n + 3)
            if rollA { for i in 0..<n { out.append(a + r * Float(i) / Float(n)) } } else { out.append(a) }
            if rollB {
                for i in 0...n { out.append(b - r + r * Float(i) / Float(n)) }
            } else {
                if rollA { out.append(a + r) }
                out.append(b)
            }
            var clean: [Float] = []
            clean.reserveCapacity(out.count)
            for v in out where clean.last.map({ v > $0 + 0.0001 }) ?? true { clean.append(v) }
            return clean
        }

        var any = false
        let rowRange = (rows ?? 0..<map.height).clamped(to: 0..<map.height)
        let colRange = (cols ?? 0..<map.width).clamped(to: 0..<map.width)
        for row in rowRange {
            for col in colRange {
                let top = height(col, row)
                guard top > 0.004 else { continue }
                if let include, !include(GridPoint(col: col, row: row)) { continue }
                any = true
                let armoured = reinforced.contains(GridPoint(col: col, row: row))
                let x0 = Float(col), x1 = Float(col + 1)
                let zN = -Float(row + 1), zS = -Float(row)
                let hS = height(col, row - 1), hN = height(col, row + 1)
                let hE = height(col + 1, row), hW = height(col - 1, row)
                let eS = hS == 0, eN = hN == 0, eE = hE == 0, eW = hW == 0
                let r = min(wallRound, top * 0.5)
                let yh = top - r

                // The solid is a box swept round by a ball of radius r: its
                // core stops r short of every open side and of the top, and
                // runs right up to a side against more wall and to the ground.
                let lo = F3(x0 + (eW ? r : 0), 0, zN + (eN ? r : 0))
                let hi = F3(x1 - (eE ? r : 0), yh, zS - (eS ? r : 0))
                func project(_ q: F3, _ face: F3) -> (F3, F3) {
                    let inner = simd_clamp(q, lo, hi)
                    let d = q - inner
                    let len = simd_length(d)
                    guard len > 0.00001 else { return (q, face) }
                    let n = d / len
                    return (inner + n * r, n)
                }

                // Inside a bend (two sides against more wall, the corner
                // between them open): the two rolls beside it meet in a
                // fillet across this block's corner instead of leaving a notch.
                func isOpen(_ dc: Int, _ dr: Int) -> Bool { height(col + dc, row + dr) == 0 }
                let bendSE = !eS && !eE && isOpen(1, -1)
                let bendSW = !eS && !eW && isOpen(-1, -1)
                let bendNE = !eN && !eE && isOpen(1, 1)
                let bendNW = !eN && !eW && isOpen(-1, 1)
                let anyBend = bendSE || bendSW || bendNE || bendNW
                func bend(_ x: Float, _ z: Float, _ cx: Float, _ cz: Float, _ sx: Float, _ sz: Float) -> (F3, F3)? {
                    let t = (cx - x) * sx, s = (cz - z) * sz
                    guard t >= -0.0001, t <= r + 0.0001, s >= -0.0001, s <= r + 0.0001 else { return nil }
                    let a = r - max(0, min(r, s)), b = r - max(0, min(r, t))
                    let hA = yh + (r * r - a * a).squareRoot()
                    let hB = yh + (r * r - b * b).squareRoot()
                    if hA >= hB { return (F3(x, hA, z), simd_normalize(F3(0, hA - yh + 0.0001, sz * a))) }
                    return (F3(x, hB, z), simd_normalize(F3(sx * b, hB - yh + 0.0001, 0)))
                }
                func topPoint(_ x: Float, _ z: Float) -> (F3, F3) {
                    if anyBend {
                        if bendSE, let v = bend(x, z, x1, zS, 1, 1) { return v }
                        if bendSW, let v = bend(x, z, x0, zS, -1, 1) { return v }
                        if bendNE, let v = bend(x, z, x1, zN, 1, -1) { return v }
                        if bendNW, let v = bend(x, z, x0, zN, -1, -1) { return v }
                    }
                    return project(F3(x, top, z), F3(0, 1, 0))
                }

                // The top.
                let xs = steps(x0, x1, eW || bendSW || bendNW, eE || bendSE || bendNE, r)
                let zs = steps(zN, zS, eN || bendNW || bendNE, eS || bendSW || bendSE, r)
                if armoured {
                    grid(&armour, xs.count, zs.count) { i, j in topPoint(xs[i], zs[j]) }
                } else {
                    grid(&body, xs.count, zs.count) { i, j in topPoint(xs[i], zs[j]) }
                }

                // The sides: against open ground, the whole height, rolled
                // into the top and round any open corner; above a lower
                // (rising) neighbour, only the strip that shows, uninked.
                let ys = steps(0, top, false, true, r)
                func side(_ low: Float, _ face: F3, _ point: @escaping (Float, Float) -> F3, along: [Float], joined: Bool) {
                    var heights: [Float] = [low]
                    for y in ys where y > low + 0.0001 { heights.append(y) }
                    guard heights.count > 1 else { return }
                    let vertex: (Int, Int) -> (F3, F3) = { i, j in project(point(along[i], heights[j]), face) }
                    if joined {
                        grid(&joins, along.count, heights.count, vertex)
                    } else if armoured {
                        grid(&armour, along.count, heights.count, vertex)
                    } else {
                        grid(&body, along.count, heights.count, vertex)
                    }
                }
                let xRun = steps(x0, x1, eW, eE, r)
                let zRun = steps(zN, zS, eN, eS, r)
                if top > hS + 0.001 { side(hS, F3(0, 0, 1), { F3($0, $1, zS) }, along: xRun, joined: hS > 0) }
                if top > hN + 0.001 { side(hN, F3(0, 0, -1), { F3($0, $1, zN) }, along: xRun, joined: hN > 0) }
                if top > hE + 0.001 { side(hE, F3(1, 0, 0), { F3(x1, $1, $0) }, along: zRun, joined: hE > 0) }
                if top > hW + 0.001 { side(hW, F3(-1, 0, 0), { F3(x0, $1, $0) }, along: zRun, joined: hW > 0) }

                // Ink only at the foot now - along each open side and round
                // each rolled corner, one unbroken line. Nothing inside a bend
                // (Dec 2026: "There shouldnt be a black line in the inside of
                // corner blocks").
                let fx0 = eW ? x0 + r : x0 - w / 2, fx1 = eE ? x1 - r : x1 + w / 2
                let fz0 = eN ? zN + r : zN - w / 2, fz1 = eS ? zS - r : zS + w / 2
                if eS { inkBox((fx0 + fx1) / 2, 0.012, zS, fx1 - fx0, w, w) }
                if eN { inkBox((fx0 + fx1) / 2, 0.012, zN, fx1 - fx0, w, w) }
                if eE { inkBox(x1, 0.012, (fz0 + fz1) / 2, w, w, fz1 - fz0) }
                if eW { inkBox(x0, 0.012, (fz0 + fz1) / 2, w, w, fz1 - fz0) }
                if eS && eE { inkArc(x1 - r, zS - r, r, 0) }
                if eS && eW { inkArc(x0 + r, zS - r, r, Float.pi / 2) }
                if eN && eW { inkArc(x0 + r, zN + r, r, Float.pi) }
                if eN && eE { inkArc(x1 - r, zN + r, r, -Float.pi / 2) }

                if armoured, top > h * 0.98 {
                    // A darker dot in each corner of every face that shows.
                    // No black seams (Dec 2026: "Remove black lining on each
                    // reenforced wall").
                    let cx = (x0 + x1) / 2, cz = (zN + zS) / 2

                    let inset: Float = 0.3, low: Float = 0.17
                    let midY = (yh + low) / 2, spanY = (yh - low) / 2 - 0.05
                    func dots(_ M: (Float, Float) -> float4x4) {
                        for u: Float in [-1, 1] {
                            for v: Float in [-1, 1] { bolts.append(Toon.transformed(boltDot, M(u, v))) }
                        }
                    }
                    dots { u, v in Toon.X(F3(cx + u * inset, top, cz + v * inset)) }
                    if eS { dots { u, v in Toon.X(F3(cx + u * inset, midY + v * spanY, zS), F3(90, 0, 0)) } }
                    if eN { dots { u, v in Toon.X(F3(cx + u * inset, midY + v * spanY, zN), F3(-90, 0, 0)) } }
                    if eE { dots { u, v in Toon.X(F3(x1, midY + v * spanY, cz + u * inset), F3(0, 0, -90)) } }
                    if eW { dots { u, v in Toon.X(F3(x0, midY + v * spanY, cz + u * inset), F3(0, 0, 90)) } }
                }
            }
        }
        guard any else { return nil }
        let builder = ToonBuilder(scale: wallLineThinning)
        if !body.P.isEmpty { builder.add(body, Toon.X(), bodyColour, 1.25) }
        if !armour.P.isEmpty {
            builder.add(armour, Toon.X(), reinforcedColour(team), 1.25)
            builder.add(bolts, Toon.X(), boltColour(team), 0)
        }
        if !joins.P.isEmpty { builder.add(joins, Toon.X(), bodyColour, 0) }
        if wallInk, !ink.P.isEmpty { builder.add(ink, Toon.X(), IC.ink, 3) }
        return builder.node()
    }

    /// The black lines drawn ON a wall - along its top edges, at its foot and
    /// up its corners. Back on (Dec 2026: "just add all the outlines on the
    /// base walls again, except the inside line when placing a new block"):
    /// a top edge is inked only against open ground, so a block rising beside
    /// a wall no longer draws a line across the join.
    static let wallInk = true

    /// How much thinner a wall's outline shell is than everything else's.
    /// 1.6 lost it ("i still want the black outline, but just on the outer
    /// so its not so harsh"): a touch under full weight, round the outside
    /// only, with no lines drawn on the wall itself.
    /// 1 -> 0.82 (Dec 2026: "make the black tooncell outline on these walls a
    /// tad more thick") - the line is Toon.line divided by this.
    static let wallLineThinning: Float = 0.82

    private static var blockCache: [TeamID: SCNNode] = [:]

    // MARK: - Reinforced walls (Dec 2026)

    private static var reinforcedBlockCache: [TeamID: SCNNode] = [:]

    /// One reinforced block on its own, centred on its tile and standing on the
    /// ground - for the moment one is bolted on (Stage3D.reinforcePop).
    static func reinforcedBlock(_ team: TeamID) -> SCNNode {
        if let made = reinforcedBlockCache[team] { return made.clone() }
        let holder = SCNNode()
        if let block = walls(of: team, in: TileMap(width: 1, height: 1, filledWith: .block(owner: team)),
                             reinforced: [GridPoint(col: 0, row: 0)]) {
            block.position = SCNVector3(-0.5, 0, 0.5)
            holder.addChildNode(block)
        }
        reinforcedBlockCache[team] = holder
        return holder.clone()
    }

    /// A touch darker than the team's own wall.
    static func reinforcedColour(_ team: TeamID) -> Col {
        Toon.col(RenderPalette.reinforcedColour(for: team))
    }
    /// A bolt: just a dot a shade darker again (Dec 2026: "more subtle, be
    /// just like a slightly darker dot of the base colour").
    static func boltColour(_ team: TeamID) -> Col { reinforcedColour(team) * 0.84 }
    /// Round the Y axis, centred on the face it sits on - barely raised.
    /// Just a flat octagon lifted a hair off the face, up the Y axis - a few
    /// vertices rather than a rounded cylinder's hundred (Dec 2026, performance).
    private static let boltDot: Mesh = {
        var m = Mesh()
        let r: Float = 0.05, y: Float = 0.005, n = 8
        m.P.append(F3(0, y, 0)); m.N.append(F3(0, 1, 0))
        for i in 0..<n {
            let a = Float(i) / Float(n) * 2 * Float.pi
            m.P.append(F3(cos(a) * r, y, sin(a) * r)); m.N.append(F3(0, 1, 0))
        }
        for i in 0..<n { m.I.append(contentsOf: [0, 1 + i, 1 + (i + 1) % n]) }
        return m
    }()

    /// The item is always green, its rarity (Dec 2026: "on the item card walls
    /// should always be green") - only on a wall does it take the team's colour.
    /// Dark green (Dec 2026: "both should be green and dark green").
    static let reinforceItemGreen = Toon.h("#1F7A43")

    /// The plain wall block (Dec 2026): a green rounded cube on a grey-tier
    /// card ("the block itself should be green still, just the background
    /// should be grey").
    static func wallItem(_ g: TG) {
        let size: Float = 0.62
        g.add(Toon.rbox(size, size, size, 0.07, 4), Toon.X(F3(0, size / 2, 0)), Toon.h("#4FC873"), 1)
    }

    /// The item: one reinforced block on its own, bolts and all.
    static func reinforceItem(_ g: TG, _ team: TeamID) {
        _ = team
        let col = reinforceItemGreen
        let size: Float = 0.62, half = size / 2
        g.add(Toon.rbox(size, size, size, 0.05, 4), Toon.X(F3(0, half, 0)), col, 1)
        let inset: Float = 0.19, out: Float = 0.004
        var faces: [(F3) -> float4x4] = []
        faces.append { p in Toon.X(F3(p.x, size + out, p.y)) }
        faces.append { p in Toon.X(F3(p.x, half + p.y, half + out), F3(90, 0, 0)) }
        faces.append { p in Toon.X(F3(half + out, half + p.y, p.x), F3(0, 0, -90)) }
        faces.append { p in Toon.X(F3(-half - out, half + p.y, p.x), F3(0, 0, 90)) }
        faces.append { p in Toon.X(F3(p.x, half + p.y, -half - out), F3(-90, 0, 0)) }
        for face in faces {
            for (u, v) in [(-1, -1), (1, -1), (-1, 1), (1, 1)] as [(Float, Float)] {
                let at = face(F3(u * inset, v * inset, 0))
                g.add(boltDot, at, reinforceItemGreen * 0.84, 0)
            }
        }
    }

    /// One block on its own, centred on its tile and standing on the ground -
    /// for a block rising into place or sinking away.
    static func wallBlock(_ team: TeamID) -> SCNNode {
        if let made = blockCache[team] { return made.clone() }
        let holder = SCNNode()
        if let block = walls(of: team, in: TileMap(width: 1, height: 1, filledWith: .block(owner: team))) {
            block.position = SCNVector3(-0.5, 0, 0.5)
            holder.addChildNode(block)
        }
        blockCache[team] = holder
        return holder.clone()
    }

    // MARK: - Rarity glows (the HTML's pool, ring and beam)

    private static func rarityStyle(_ rarity: Rarity) -> (col: Col, strength: Float) {
        switch rarity {
        case .common: return (Toon.h("#8E9294"), 0.5)
        case .epic: return (Toon.h("#2BDE6A"), 1)
        case .legendary: return (Toon.h("#2CA6FF"), 1)
        case .mythical: return (Toon.h("#C258FF"), 1)
        case .cosmic: return (Toon.h("#FFBE1A"), 1)
        }
    }

    private static var glowCache: [Rarity: SCNNode] = [:]

    private static func image(width: Int, height: Int, _ pixel: (Int, Int) -> (Col, Float)) -> UIImage? {
        var data = [UInt8](repeating: 0, count: width * height * 4)
        for y in 0..<height {
            for x in 0..<width {
                let (c, a0) = pixel(x, y)
                let a = max(0, min(1, a0))
                let i = (y * width + x) * 4
                data[i] = UInt8(max(0, min(255, (c.x * a * 255).rounded())))
                data[i + 1] = UInt8(max(0, min(255, (c.y * a * 255).rounded())))
                data[i + 2] = UInt8(max(0, min(255, (c.z * a * 255).rounded())))
                data[i + 3] = UInt8((a * 255).rounded())
            }
        }
        let space = CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(data) as CFData),
              let cg = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        else { return nil }
        return UIImage(cgImage: cg)
    }

    private static func glowMaterial(_ contents: Any) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = contents
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        m.isDoubleSided = true
        return m
    }

    /// The glow under a pickup at size 1; scaled in x and z by the item's size.
    static func glow(_ rarity: Rarity) -> SCNNode {
        if let made = glowCache[rarity] { return made.clone() }
        let (col, str) = rarityStyle(rarity)
        let node = SCNNode()

        // Soft pool.
        let N = 96
        let pool = image(width: N, height: N) { x, y in
            let size = Float(N)
            let dx: Float = (Float(x) + 0.5) / size * 2 - 1
            let dy: Float = (Float(y) + 0.5) / size * 2 - 1
            let f = max(0, min(1, 1 - (dx * dx + dy * dy).squareRoot()))
            return (simd_mix(col, Col(1, 1, 1), Col(repeating: 0.35 * f * f)), str * 0.95 * pow(f, 1.1))
        }
        let plane = SCNPlane(width: 1.24, height: 1.24)
        plane.materials = [glowMaterial(pool ?? UIColor.clear)]
        let poolNode = SCNNode(geometry: plane)
        poolNode.eulerAngles.x = -.pi / 2
        poolNode.position.y = 0.012
        node.addChildNode(poolNode)

        // Crisp ring, flattened.
        let ringMesh = Toon.torus(0.42, 0.028, .pi * 2, 64, 6)
        let ringCol = simd_mix(col, Col(1, 1, 1), Col(repeating: 0.15))
        let ringGeo = SCNGeometry(sources: [SCNGeometrySource(vertices: ringMesh.P.map { SCNVector3($0.x, $0.y, $0.z) })],
                                  elements: [SCNGeometryElement(indices: ringMesh.I.map { UInt32($0) }, primitiveType: .triangles)])
        let ringMat = glowMaterial(UIColor(red: CGFloat(ringCol.x), green: CGFloat(ringCol.y), blue: CGFloat(ringCol.z), alpha: 1))
        ringMat.transparency = CGFloat(str * 0.9)
        ringGeo.materials = [ringMat]
        let ringNode = SCNNode(geometry: ringGeo)
        ringNode.simdTransform = Toon.X(F3(0, 0.02, 0), F3(90, 0, 0), F3(1, 1, 0.25))
        node.addChildNode(ringNode)

        // Beam: an open tube fading upward.
        let beamTex = image(width: 4, height: 64) { _, y in
            let h = 1 - Float(y) / 63
            let f = 1 - h
            return (simd_mix(col, Col(1, 1, 1), Col(repeating: 0.4 * f)), str * 0.62 * pow(f, 1.6))
        }
        let seg = 48, R: Float = 0.34, H: Float = 1.15
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var idx: [UInt32] = []
        for j in 0...1 {
            for i in 0...seg {
                let a = Float(i) / Float(seg) * Float.pi * 2
                verts.append(SCNVector3(R * cos(a), H * Float(j), R * sin(a)))
                uvs.append(CGPoint(x: CGFloat(i) / CGFloat(seg), y: CGFloat(1 - j)))
            }
        }
        for i in 0..<seg {
            let a = UInt32(i), b = UInt32(i + 1), c = UInt32(i + seg + 1), d = UInt32(i + seg + 2)
            idx.append(contentsOf: [a, b, d, a, d, c])
        }
        let beamGeo = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(textureCoordinates: uvs)],
                                  elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        beamGeo.materials = [glowMaterial(beamTex ?? UIColor.clear)]
        node.addChildNode(SCNNode(geometry: beamGeo))

        node.enumerateHierarchy { child, _ in
            child.castsShadow = false
            child.renderingOrder = 50
        }
        glowCache[rarity] = node
        return node.clone()
    }

    /// A flat square on the ground: the placement ghost's footprint, the build markers.
    static func groundSquare(_ colour: UIColor) -> SCNNode {
        let plane = SCNPlane(width: 1, height: 1)
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = colour
        m.blendMode = .alpha
        m.writesToDepthBuffer = false
        plane.materials = [m]
        let node = SCNNode(geometry: plane)
        node.eulerAngles.x = -.pi / 2
        node.castsShadow = false
        node.renderingOrder = 40
        let holder = SCNNode()
        holder.addChildNode(node)
        return holder
    }

    // MARK: - Trees, cacti and rocks (Dec 2026)

    /// What stands on a tree patch in 3D. Leafy trees on the plains, pines in
    /// the forest and the snow, cacti in the desert - and a rock now and then
    /// anywhere. Built a patch's radius of 1 across; shown at its radius.
    enum Scenery { case tree, shrub, pine, snowPine, cactus, rock, sandRock, grass, flowers, igloo, palm }

    static func scenery(_ kind: Scenery) -> SCNNode {
        cached("scenery-\(kind)", scale: 1.1) { addScenery(kind, to: $0) }
    }

    /// The same, built into a bigger model - the pines on the mountain.
    static func addScenery(_ kind: Scenery, to g: TG) {
        do {
            let trunk = Toon.h("#8A5A40")
            switch kind {
            case .tree:
                // A big leafy tree with some character (Dec 2026: "still too
                // simple ... it needs to have a bit of character"): a trunk
                // that flares into three roots and leans a touch, a branch
                // poking out with its own little tuft, a crown of eight puffs
                // joined into one shape (one outline, no circles across it -
                // see clump). (A lighter patch of leaves on top was tried and
                // dropped: "i dont like the weird light green patch".)
                let leaf = Toon.h("#62AC55")
                let t = g.sub(Toon.X(F3(0, 0, 0), F3(0, 0, -3.5), 1))
                t.add(Toon.lathe([F2(0, 0), F2(0.34, 0), F2(0.27, 0.08), F2(0.22, 0.3), F2(0.19, 0.8),
                                  F2(0.18, 1.4), F2(0, 1.4)], 28), Toon.X(), trunk)
                for (a, l) in [(Float(17), Float(0.36)), (Float(137), Float(0.32)), (Float(246), Float(0.3))] {
                    let r = Toon.rad(a)
                    t.add(Toon.rcyl(0.085, l, 0.07, 12, 4),
                          Toon.X(F3(cos(r) * 0.26, 0.07, sin(r) * 0.26), F3(sin(r) * 72, 0, -cos(r) * 72)), trunk)
                }
                t.add(Toon.rcyl(0.07, 0.6, 0.05, 12, 4), Toon.X(F3(0.3, 1.05, 0.05), F3(0, 0, -50)), trunk)
                g.add(clump([(F3(0, 0, 0), 0.3), (F3(0.15, 0.12, -0.12), 0.22)], seg: 32),
                      Toon.X(F3(0.58, 1.32, 0.05)), leaf)
                g.add(clump([
                    (F3(0, -0.02, 0), 0.8), (F3(-0.66, -0.28, 0.15), 0.55), (F3(0.62, -0.2, -0.1), 0.56),
                    (F3(0.15, -0.42, 0.6), 0.48), (F3(-0.15, -0.36, -0.6), 0.48), (F3(0.08, 0.62, 0.05), 0.46),
                    (F3(-0.42, 0.36, 0.32), 0.4), (F3(0.45, 0.38, 0.3), 0.38)
                ], seg: 64), Toon.X(F3(0, 1.95, 0)), leaf)
            case .shrub:
                // A low round bush, three or four puffs joined into one, with
                // a few berries.
                let leaf = Toon.h("#7CC062")
                g.add(clump([
                    (F3(0, 0.08, 0), 0.5), (F3(-0.5, -0.04, 0.15), 0.42),
                    (F3(0.48, -0.04, 0.05), 0.4), (F3(0.05, -0.06, 0.48), 0.36)
                ]), Toon.X(F3(0, 0.34, 0)), leaf)
                let berry = Toon.h("#FF5B6E")
                let berries: [F3] = [F3(-0.3, 0.62, 0.38), F3(0.35, 0.55, 0.36), F3(-0.62, 0.42, 0.42)]
                for spot in berries {
                    g.add(Toon.sphere(0.06, 12), Toon.X(spot), berry)
                }
            case .grass:
                // A tuft of blades - small and unoutlined, so a field of them
                // reads as texture, not clutter.
                let blade = Toon.h("#7DB54E")
                for k in 0..<6 {
                    let a = Float(k) * 63
                    let lean = Float(10 + 8 * (k % 3))
                    g.add(Toon.cone(0.045, 0.26 + 0.05 * Float(k % 3), 6),
                          Toon.X(F3(0.06 * cos(Toon.rad(a)), 0, 0.06 * sin(Toon.rad(a))), F3(lean, a, 0)), blade, 0)
                }
            case .flowers:
                let stem = Toon.h("#6FA84A")
                let petals: [Col] = [Toon.h("#FF7FAE"), Toon.h("#FFE066"), Toon.h("#FFFFFF")]
                let spots: [F3] = [F3(0, 0, 0), F3(0.14, 0, 0.08), F3(-0.1, 0, 0.12)]
                for (k, spot) in spots.enumerated() {
                    let h: Float = 0.22 + 0.05 * Float(k)
                    g.add(Toon.rcyl(0.015, h, 0.005, 6, 1), Toon.X(F3(spot.x, h / 2, spot.z)), stem, 0)
                    g.add(Toon.sphere(0.05, 10), Toon.X(F3(spot.x, h, spot.z)), petals[k % petals.count], 0)
                }
            case .pine, .snowPine:
                let needles = kind == .pine ? Toon.h("#3F9A5E") : Toon.h("#4E9A72")
                g.add(Toon.rcyl(0.17, 0.6, 0.06), Toon.X(F3(0, 0.3, 0)), trunk)
                let tiers: [(r: Float, h: Float, y: Float)] = [(0.95, 0.85, 0.45), (0.74, 0.8, 0.95), (0.5, 0.7, 1.45)]
                let snow = Toon.h("#F2F6FA")
                for (index, tier) in tiers.enumerated() {
                    g.add(Toon.cone(tier.r, tier.h, 32), Toon.X(F3(0, tier.y, 0)), needles)
                    // Snow on the very top only (Dec 2026: a cap on every tier
                    // read as "a weird middle white layer"): a pine like the
                    // others, with a white tip, sitting just proud of the needles.
                    if kind == .snowPine, index == tiers.count - 1 {
                        g.add(Toon.cone(tier.r * 0.58, tier.h * 0.56, 32),
                              Toon.X(F3(0, tier.y + tier.h * 0.45, 0)), snow)
                    }
                }
            case .palm:
                ToonIsland.addPalm(to: g)
            case .cactus:
                let green = Toon.h("#5FB36A")
                g.add(Toon.rcyl(0.3, 1.5, 0.3, 32, 10), Toon.X(F3(0, 0.75, 0)), green)
                g.add(Toon.rcyl(0.16, 0.5, 0.16, 24, 8), Toon.X(F3(-0.42, 0.72, 0), F3(0, 0, 90)), green)
                g.add(Toon.rcyl(0.16, 0.55, 0.16, 24, 8), Toon.X(F3(-0.62, 0.98, 0)), green)
                g.add(Toon.rcyl(0.15, 0.45, 0.15, 24, 8), Toon.X(F3(0.4, 0.95, 0), F3(0, 0, 90)), green)
                g.add(Toon.rcyl(0.15, 0.5, 0.15, 24, 8), Toon.X(F3(0.58, 1.18, 0)), green)
                g.add(Toon.sphere(0.12, 16), Toon.X(F3(0, 1.52, 0.05)), Toon.h("#FF7FAE"))
            case .igloo:
                // An igloo in the snow (Dec 2026): a soft white dome with the
                // rows of snow blocks drawn as pale blue lines, and a little
                // tunnel to the doorway facing you.
                let snow = Toon.h("#F2F7FB"), shade = Toon.h("#E2ECF4"), seam = Toon.h("#B7CBDB")
                let tall: Float = 0.78
                g.add(Toon.sphere(1, 40), Toon.X(F3(0, 0, 0), F3(0, 0, 0), F3(1, tall, 1)), snow, 1)
                for y in [0.24, 0.48, 0.66] as [Float] {
                    let r = (1 - (y / tall) * (y / tall)).squareRoot() + 0.004
                    g.add(Toon.torus(r, 0.016, .pi * 2, 48, 6), Toon.X(F3(0, y, 0), F3(90, 0, 0), F3(1, 1, 1)), seam, 0)
                }
                g.add(Toon.rbox(0.62, 0.56, 0.6, 0.24, 4), Toon.X(F3(0, 0.27, 0.86)), shade, 1)
                g.add(Toon.rbox(0.34, 0.36, 0.06, 0.15, 4), Toon.X(F3(0, 0.2, 1.15)), Toon.h("#3D4E61"), 0)
            case .rock, .sandRock:
                // Dec 2026 ("more rocky and less round"): chunky faceted
                // boulders - flat faces, lumpy, sat on a flat base. Then "the
                // rocks are really boring ... it needs to have a bit of
                // character": a crack down the front, a couple of pebbles
                // knocked off round the foot. (Moss on top was tried and taken
                // off.)
                let stone = kind == .rock ? Toon.h("#9AA3AE") : Toon.h("#D2AA80")
                let crack = Toon.h("#4A4F5C")
                let seed: Float = kind == .rock ? 1 : 7
                // Sat ON the grass, not sunk into it (Dec 2026: "shouldnt sink
                // into the ground"): the underside cut much lower, so the
                // rounded sides and their outline come down to the ground, and
                // the stones raised to stand on it. No pebbles round the foot.
                g.add(boulder(0.8, seed: seed, base: 0.78), Toon.X(F3(0, 0.45, 0), F3(0, 20, 0), F3(1, 0.72, 0.85)), stone)
                g.add(boulder(0.36, seed: seed + 3, base: 0.78), Toon.X(F3(0.75, 0.21, 0.4), F3(0, -30, 0), F3(1, 0.75, 0.9)), stone)
                g.add(Toon.rbox(0.045, 0.34, 0.03, 0.012, 2), Toon.X(F3(0.12, 0.57, 0.6), F3(0, 20, 22)), crack, 0)
                g.add(Toon.rbox(0.045, 0.2, 0.03, 0.012, 2), Toon.X(F3(0.2, 0.39, 0.62), F3(0, 20, -25)), crack, 0)
            }
        }
    }

    /// A rock: a coarse ball, each corner pushed in or out, flat on the
    /// bottom and drawn with flat faces so the light breaks across it.
    /// Balls joined into one surface (Dec 2026): seen from the middle, each
    /// direction goes out to where it leaves the balls - a soft maximum of
    /// where it leaves each one, so the joins are gently rounded rather than
    /// sharp. One mesh, so one outline round the outside, while the lumps
    /// still catch the light one by one. Every ball must take in the centre's
    /// line of sight, as a crown's or a bush's do.
    static func clump(_ balls: [(F3, Float)], soft: Float = 0.09, seg: Int = 56) -> Mesh {
        func point(_ u: Float, _ v: Float) -> F3 {
            let phi = u * 2 * .pi, th = min(1, max(0, v)) * .pi
            let d = F3(sin(th) * cos(phi), cos(th), sin(th) * sin(phi))
            var sum: Float = 0
            for (centre, r) in balls {
                let oc = -centre
                let b = -simd_dot(oc, d)
                let disc = b * b - (simd_length_squared(oc) - r * r)
                guard disc >= 0 else { continue }
                let t = b + disc.squareRoot()
                guard t > 0 else { continue }
                sum += exp(t / soft)
            }
            // A direction that meets no ball (a ball off to one side of the
            // middle) comes in to almost nothing rather than going inside out.
            return d * (sum > 0 ? soft * log(sum) : 0.001)
        }
        return Toon.grid(seg, seg / 2) { u, v in
            let p = point(u, v)
            let e: Float = 0.002
            var n = simd_cross(point(u, v + e) - point(u, v - e), point(u + e, v) - point(u - e, v))
            if simd_length(n) < 1e-7 { n = p }
            n = simd_normalize(n)
            if simd_dot(n, p) < 0 { n = -n }
            return (p, n)
        }
    }

    /// A soft lumpy ball - a sphere with broad swells (or, with a negative
    /// amount, gentle dents) toward each of `lobes` - squashed, and cut flat
    /// at `floor` if given (Dec 2026: tree crowns, bushes and rocks as one
    /// clean outlined shape each). `sharp` is how narrow each lump is.
    static func cloud(_ R: Float, squash: Float = 1, floor: Float? = nil,
                      lobes: [(F3, Float)], sharp: Float = 4, seg: Int = 44) -> Mesh {
        let dirs = lobes.map { (simd_normalize($0.0), $0.1) }
        func point(_ u: Float, _ v: Float) -> F3 {
            let phi = u * 2 * .pi, th = min(1, max(0, v)) * .pi
            let d = F3(sin(th) * cos(phi), cos(th), sin(th) * sin(phi))
            var r: Float = 1
            for (dir, amount) in dirs { r += amount * pow(max(0, simd_dot(d, dir)), sharp) }
            var p = d * (R * r)
            p.y *= squash
            if let floor { p.y = max(p.y, floor) }
            return p
        }
        return Toon.grid(seg, seg / 2) { u, v in
            let p = point(u, v)
            let e: Float = 0.003
            let du = point(u + e, v) - point(u - e, v)
            let dv = point(u, v + e) - point(u, v - e)
            var n = simd_cross(dv, du)
            if simd_length(n) < 1e-7 { n = p }
            n = simd_normalize(n)
            if simd_dot(n, p) < 0 { n = -n }
            return (p, n)
        }
    }

    static func boulder(_ r: Float, seed: Float, base: Float = 0.45) -> Mesh {
        let nu = 9, nv = 6
        func lump(_ i: Int, _ j: Int) -> Float {
            let column = (j == 0 || j == nv) ? 0 : i % nu
            let x = sin(Float(column) * 12.9898 + Float(j) * 78.233 + seed * 37.719) * 43758.547
            return x - floor(x)
        }
        let round = Toon.grid(nu, nv) { u, v in
            let i = Int((u * Float(nu)).rounded()), j = Int((v * Float(nv)).rounded())
            let th = u * .pi * 2 + (j % 2 == 0 ? 0 : .pi / Float(nu)), ph = v * .pi
            let n = F3(sin(ph) * cos(th), cos(ph), sin(ph) * sin(th))
            var p = n * (r * (0.82 + 0.34 * lump(i, j)))
            p.y = max(p.y, -base * r)
            return (p, n)
        }
        var m = Mesh()
        var k = 0
        while k + 2 < round.I.count {
            let a = round.P[round.I[k]], b = round.P[round.I[k + 1]], c = round.P[round.I[k + 2]]
            k += 3
            let cross = simd_cross(b - a, c - a)
            let area = simd_length(cross)
            guard area > 1e-6 else { continue }
            var n = cross / area
            if simd_dot(n, (a + b + c) / 3) < 0 { n = -n }
            // Softened (Dec 2026: "shading on rocks could be improved"): half
            // the facet, half the way out from the middle, so the faces still
            // break the light but the shadow side reads as one shape.
            let out = simd_normalize((a + b + c) / 3 + F3(0, 0.25 * r, 0))
            n = simd_normalize(n * 0.55 + out * 0.45)
            m.tri(a, b, c, n)
        }
        return m
    }

    // MARK: - Turrets and spike traps (Dec 2026)

    private static func darken(_ c: Col, _ a: Float) -> Col { c * (1 - a) }

    /// A turret's fixed part, 2 tiles square: a rounded base in its team's
    /// colour with two vents, a ring, and a dome.
    static func turretBase(_ team: TeamID) -> SCNNode {
        cached("turret-base-\(team.raw)", scale: 1) { addTurretBase($0, team) }
    }

    static func addTurretBase(_ g: TG, _ team: TeamID) {
        do {
            let col = Toon.col(RenderPalette.colour(for: team))
            g.add(Toon.rbox(1.72, 0.42, 1.72, 0.2), Toon.X(F3(0, 0.21, 0)), col)
            for vx: Float in [-0.35, 0.35] {
                g.add(Toon.rbox(0.36, 0.08, 0.06, 0.03), Toon.X(F3(vx, 0.2, 0.86)), darken(col, 0.55), 0)
            }
            g.add(Toon.rcyl(0.62, 0.16, 0.06), Toon.X(F3(0, 0.48, 0)), darken(col, 0.3))
            g.add(Toon.sphere(0.42), Toon.X(F3(0, 0.74, 0), F3(0, 0, 0), F3(1, 0.82, 1)), col)
        }
    }

    /// The turning part, pointing along +x from its pivot: barrel, collar, muzzle.
    static func turretHead(_ team: TeamID) -> SCNNode {
        cached("turret-head-\(team.raw)", scale: 1) { addTurretHead($0, team) }
    }

    static func addTurretHead(_ g: TG, _ team: TeamID) {
        do {
            let col = Toon.col(RenderPalette.colour(for: team))
            g.add(Toon.rcyl(0.13, 0.95, 0.05), Toon.X(F3(0.55, 0, 0), F3(0, 0, 90)), Toon.h("#7C8899"))
            g.add(Toon.rcyl(0.165, 0.1, 0.03), Toon.X(F3(0.5, 0, 0), F3(0, 0, 90)), col)
            g.add(Toon.rcyl(0.18, 0.18, 0.05), Toon.X(F3(1.02, 0, 0), F3(0, 0, 90)), Toon.h("#4A5361"))
            g.add(Toon.rcyl(0.1, 0.02, 0.005), Toon.X(F3(1.115, 0, 0), F3(0, 0, 90)), IC.ink, 0)
        }
    }

    /// A whole turret, for the hotbar, the floor and the placing ghost.
    static func turret(_ team: TeamID) -> SCNNode {
        let node = SCNNode()
        node.addChildNode(turretBase(team))
        let head = turretHead(team)
        head.position = SCNVector3(0, 0.82, 0)
        head.eulerAngles = SCNVector3(0, 0.6, 0)
        node.addChildNode(head)
        return node
    }

    /// A spike trap's holes in the ground.
    static func spikePlate(_ team: TeamID) -> SCNNode {
        cached("spike-plate-\(team.raw)", scale: 1) { addSpikePlate($0, team) }
    }

    /// No plate (Dec 2026: "more just look like spikes in the ground"): only
    /// a dark hole in the ground round each spike, which is all you see of a
    /// trap while its spikes are down.
    static func addSpikePlate(_ g: TG, _ team: TeamID) {
        for a: Float in [-0.55, 0, 0.55] {
            for b: Float in [-0.55, 0, 0.55] {
                g.add(Toon.rcyl(0.16, 0.008, 0.004, 24, 2), Toon.X(F3(a, 0.004, b)), Toon.h("#3B3A36"), 0)
            }
        }
    }

    /// The nine spikes, standing on y = 0: drop them to hide them in the plate.
    static func spikeTeeth() -> SCNNode {
        cached("spike-teeth", scale: 1) { addSpikeTeeth($0) }
    }

    static func addSpikeTeeth(_ g: TG) {
        do {
            for a: Float in [-0.55, 0, 0.55] {
                for b: Float in [-0.55, 0, 0.55] {
                    g.add(Toon.cone(0.13, 0.42, 20), Toon.X(F3(a, 0.08, b)), Toon.h("#BCC6D2"))
                }
            }
        }
    }

    // MARK: - Supply parachute and the tap pointer (Dec 2026)

    /// A parachute, its canopy 1.1 across in eight gores of the supply crate's
    /// orange and cream, on four lines down to the crate's top corners.
    /// Standing on the crate's base: canopy top at about 2.6.
    static func parachute() -> SCNNode {
        cached("parachute", scale: 1) { g in
            // Dec 2026 ("more of a thing"): bigger and puffier, ten gores in
            // orange and cream with a red band, the hem curling under, a
            // cap on the top and heavier lines.
            let R: Float = 1.55, top: Float = 2.6, rise: Float = 0.95
            let gores = 10
            for k in 0..<gores {
                let a0 = Float(k) / Float(gores) * 2 * Float.pi
                let a1 = Float(k + 1) / Float(gores) * 2 * Float.pi
                let colour = k % 2 == 0 ? Toon.h("#FFA960") : Toon.h("#FFF1D6")
                for band in 0..<3 {
                    let v0: Float = [0, 0.55, 0.72][band], v1: Float = [0.55, 0.72, 1.0][band]
                    let panel = Toon.grid(5, band == 0 ? 6 : 3) { u, v in
                        let a = a0 + (a1 - a0) * u
                        // Each gore bellies out a little between its seams.
                        let belly = 1 + 0.05 * sin(u * .pi)
                        let ph = (v0 + (v1 - v0) * v) * Float.pi * 0.58
                        let n = F3(sin(ph) * cos(a), cos(ph), sin(ph) * sin(a))
                        return (F3(n.x * R * belly, top + n.y * rise, n.z * R * belly), Toon.norm(F3(n.x, n.y * 1.6, n.z)))
                    }
                    g.add(panel, Toon.X(), band == 1 ? Toon.h("#FF5B6E") : colour)
                }
            }
            g.add(Toon.rcyl(0.22, 0.12, 0.05, 20, 4), Toon.X(F3(0, top + rise - 0.02, 0)), Toon.h("#FF5B6E"))
            // The lines.
            let corners: [F3] = [F3(0.42, 0.62, 0.26), F3(-0.42, 0.62, 0.26), F3(0.42, 0.62, -0.26), F3(-0.42, 0.62, -0.26)]
            for corner in corners {
                let rim = F3(corner.x * 3.2, top - 0.1, corner.z * 4.6)
                let d: F3 = rim - corner
                let length = simd_length(d)
                let mid: F3 = (rim + corner) / 2
                let q = simd_quatf(from: F3(0, 1, 0), to: d / length)
                var M = matrix_identity_float4x4
                M = Toon.T(mid) * float4x4(q) * Toon.S(F3(1, 1, 1))
                g.add(Toon.rcyl(0.02, length, 0.01, 8, 2), M, IC.ink, 3)
            }
        }
    }

    /// A white arrow pointing down, outlined - over something to tap.
    static func pointer() -> SCNNode {
        cached("pointer", scale: 0.35) { g in
            let pts: [F2] = [F2(0, -0.5), F2(0.42, 0.12), F2(0.16, 0.12), F2(0.16, 0.5),
                             F2(-0.16, 0.5), F2(-0.16, 0.12), F2(-0.42, 0.12)]
            g.add(Toon.extrudePoly(pts, 0.14), Toon.X(), IC.white, 1)
        }
    }

    // MARK: - Effect pieces

    private static func key(_ c: Col) -> String { "\(c.x)-\(c.y)-\(c.z)" }

    /// A four-pointed sparkle, radius 1, flat and unlit, facing +z - the disco
    /// ball's glint, and the 2D game's star.
    static func star(_ col: Col) -> SCNNode {
        cached("star-\(key(col))", scale: 1, shadow: false) { g in
            var P: [F2] = []
            for i in 0..<8 {
                let a = Float(i) * Float.pi / 4 + Float.pi / 2
                let r: Float = i % 2 == 1 ? 0.3 : 1
                P.append(F2(cos(a) * r, sin(a) * r))
            }
            g.add(Toon.extrudePoly(P, 0.05), Toon.X(), col, 3)
        }
    }

    /// A flat, unlit disc on the ground, radius 1.
    static func flatDisc(_ col: Col) -> SCNNode {
        cached("disc-\(key(col))", scale: 1, shadow: false) { g in
            g.add(Toon.rcyl(1, 0.012, 0.006, 48, 2), Toon.X(F3(0, 0.01, 0)), col, 3)
        }
    }

    /// A flat, unlit ring lying level, radius 1.
    static func flatRing(_ col: Col) -> SCNNode {
        cached("ring-flat-\(key(col))", scale: 1, shadow: false) { g in
            g.add(Toon.torus(1, 0.05, .pi * 2, 64, 6), Toon.X(F3(0, 0, 0), F3(90, 0, 0), F3(1, 1, 0.4)), col, 3)
        }
    }

    /// One of `count` equal pieces of a flat, unlit ring of radius 1 lying
    /// level, with a small gap after it - laid round one after another they
    /// make a ring that fills up piece by piece.
    static func ringPiece(_ col: Col, count: Int) -> SCNNode {
        cached("ring-piece-v2-\(count)-\(key(col))", scale: 1, shadow: false) { g in
            // A touch over its share, so neighbours overlap with no seam.
            let sweep = Float.pi * 2 / Float(count) * 1.08
            g.add(Toon.torus(1, 0.06, sweep, 3, 6), Toon.X(F3(0, 0, 0), F3(90, 0, 0), F3(1, 1, 0.4)), col, 3)
        }
    }

    private static var columnCache: [String: SCNNode] = [:]

    /// A column of see-through light, radius 0.45 and 1.2 tall, fading upward -
    /// the 2D game's light column for an upgrade or a power-up.
    static func column(_ col: Col) -> SCNNode {
        if let made = columnCache[key(col)] { return made.clone() }
        let texture = image(width: 4, height: 64) { _, y in
            let h = 1 - Float(y) / 63
            let f = 1 - h
            return (simd_mix(col, Col(1, 1, 1), Col(repeating: 0.3 * f)), 0.7 * pow(f, 1.3))
        }
        let seg = 40, R: Float = 0.45, H: Float = 1.2
        var verts: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var idx: [UInt32] = []
        for j in 0...1 {
            for i in 0...seg {
                let a = Float(i) / Float(seg) * Float.pi * 2
                verts.append(SCNVector3(R * cos(a), H * Float(j), R * sin(a)))
                uvs.append(CGPoint(x: CGFloat(i) / CGFloat(seg), y: CGFloat(1 - j)))
            }
        }
        for i in 0..<seg {
            let a = UInt32(i), b = UInt32(i + 1), c = UInt32(i + seg + 1), d = UInt32(i + seg + 2)
            idx.append(contentsOf: [a, b, d, a, d, c])
        }
        let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: verts), SCNGeometrySource(textureCoordinates: uvs)],
                                   elements: [SCNGeometryElement(indices: idx, primitiveType: .triangles)])
        geometry.materials = [glowMaterial(texture ?? UIColor.clear)]
        let node = SCNNode(geometry: geometry)
        node.castsShadow = false
        node.renderingOrder = 50
        columnCache[key(col)] = node
        return node.clone()
    }

    /// A piece of confetti: a thin card, 1 x 0.6, toon shaded so it flashes
    /// light and dark as it tumbles. No outline - too small to carry one.
    static func paper(_ col: Col) -> SCNNode {
        cached("paper-\(key(col))", scale: 1, shadow: false) { g in
            var m = Mesh()
            let x: Float = 0.5, y: Float = 0.3, z: Float = 0.03
            m.quad(F3(-x, -y, z), F3(x, -y, z), F3(x, y, z), F3(-x, y, z), F3(0, 0, 1))
            m.quad(F3(x, -y, -z), F3(-x, -y, -z), F3(-x, y, -z), F3(x, y, -z), F3(0, 0, -1))
            m.quad(F3(-x, y, z), F3(x, y, z), F3(x, y, -z), F3(-x, y, -z), F3(0, 1, 0))
            m.quad(F3(-x, -y, -z), F3(x, -y, -z), F3(x, -y, z), F3(-x, -y, z), F3(0, -1, 0))
            m.quad(F3(x, -y, z), F3(x, -y, -z), F3(x, y, -z), F3(x, y, z), F3(1, 0, 0))
            m.quad(F3(-x, -y, -z), F3(-x, -y, z), F3(-x, y, z), F3(-x, y, -z), F3(-1, 0, 0))
            g.add(m, Toon.X(), col, 0)
        }
    }

    /// A firework spark: a short glowing streak along y, unlit, length 1.
    static func spark(_ col: Col) -> SCNNode {
        cached("spark-\(key(col))", scale: 1, shadow: false) { g in
            g.add(Toon.rcyl(0.06, 1, 0.06, 12, 4), Toon.X(), col, 3)
        }
    }

    static let healGreen = Toon.h("#5BE37D")

    /// A plus sign, 1 across, outlined - what rises off somebody being healed.
    static func plus() -> SCNNode {
        cached("plus", scale: 0.22, shadow: false) { g in
            g.add(Toon.rbox(1, 0.36, 0.22, 0.1, 6), Toon.X(), healGreen)
            g.add(Toon.rbox(0.36, 1, 0.22, 0.1, 6), Toon.X(), healGreen)
        }
    }

    /// The sign of a single power-up, 1 across, outlined, in its colour - what
    /// rises round somebody while it runs, the way pluses rise off a heal: an
    /// arrow for strength, chevrons for speed, a plus for regeneration and a
    /// shield for resistance. Nil for the others.
    static func perkIcon(_ perk: Perk) -> SCNNode? {
        switch perk {
        case .strength, .speed, .regeneration, .resistance: break
        default: return nil
        }
        let colour = Toon.col(RenderPalette.colours(for: perk, at: 0).bright)
        return cached("perk-icon-\(perk)", scale: 0.22, shadow: false) { g in
            switch perk {
            case .strength:
                let head: [F2] = [F2(0, 0.5), F2(-0.42, -0.08), F2(0.42, -0.08)]
                g.add(Toon.extrudePoly(head, 0.2), Toon.X(), colour)
                g.add(Toon.rbox(0.32, 0.5, 0.2, 0.06, 4), Toon.X(F3(0, -0.27, 0)), colour)
            case .speed:
                for dx: Float in [-0.18, 0.18] {
                    g.add(Toon.rbox(0.42, 0.15, 0.18, 0.07, 4), Toon.X(F3(dx, 0.12, 0), F3(0, 0, -38)), colour)
                    g.add(Toon.rbox(0.42, 0.15, 0.18, 0.07, 4), Toon.X(F3(dx, -0.12, 0), F3(0, 0, 38)), colour)
                }
            case .resistance:
                let shield: [F2] = [F2(-0.4, 0.42), F2(-0.4, 0), F2(0, -0.5), F2(0.4, 0), F2(0.4, 0.42)]
                g.add(Toon.extrudePoly(shield, 0.2), Toon.X(), colour)
            default:
                g.add(Toon.rbox(1, 0.36, 0.22, 0.1, 6), Toon.X(), colour)
                g.add(Toon.rbox(0.36, 1, 0.22, 0.1, 6), Toon.X(), colour)
            }
        }
    }

    /// A chip knocked off something being shot: a little toon block, 1
    /// across. No outline - too small to carry one.
    static func chip(_ col: Col) -> SCNNode {
        cached("chip-\(key(col))", scale: 1, shadow: false) { g in
            g.add(Toon.rbox(1, 1, 1, 0.14, 3), Toon.X(), col, 0)
        }
    }

    /// A small toon ball for bursts and puffs.
    static func puff(_ col: Col) -> SCNNode {
        cached("puff-\(col.x)-\(col.y)-\(col.z)", scale: 1, shadow: false) { g in
            g.add(Toon.sphere(0.1, 16), Toon.X(), col)
        }
    }
}
