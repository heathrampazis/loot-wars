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
    static func cached(_ key: String, scale: Float, _ build: (TG) -> Void) -> SCNNode {
        if let made = cache[key] { return made.clone() }
        let builder = ToonBuilder(scale: scale)
        build(builder.root)
        let node = builder.node()
        cache[key] = node
        return node.clone()
    }

    static func clearCache() { cache.removeAll() }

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

    // MARK: - Blasters (pointing +x, standing on y = 0)

    static func gunItem(_ tier: BlasterTier, _ root: TG) {
        switch tier {
        case .one:
            let g = root.sub(Toon.X(F3(-0.1, 0.55, 0)))
            capX(g, 0.95, 0.15, Toon.X(), IC.yellow)
            nozzle(g, 0.55, 0.0)
            handle(g, -0.18, -0.12, IC.teal)
            knob(g, -0.38, 0.13)
        case .two:
            let g = root.sub(Toon.X(F3(-0.05, 0.5, 0)))
            capX(g, 1.0, 0.13, Toon.X(), IC.teal)
            capX(g, 0.62, 0.08, Toon.X(F3(-0.12, 0.23, 0)), IC.yellow)
            for px: Float in [-0.3, 0.05] {
                g.add(Toon.rcyl(0.025, 0.14, 0.01, 12, 4), Toon.X(F3(px, 0.13, 0)), IC.ink, 0)
            }
            nozzle(g, 0.57, 0)
            handle(g, -0.25, -0.1, IC.teal)
            knob(g, -0.43, 0.27)
        case .three:
            let g = root.sub(Toon.X(F3(0, 0.5, 0)))
            g.add(Toon.sphere(0.24, 32), Toon.X(F3(-0.38, 0, 0)), IC.orange)
            capX(g, 0.72, 0.09, Toon.X(F3(0.12, 0.14, 0)), IC.teal)
            capX(g, 0.62, 0.09, Toon.X(F3(0.07, -0.14, 0)), IC.teal)
            g.add(Toon.rcyl(0.035, 0.32, 0.03, 16, 4), Toon.X(F3(0.06, 0, 0), F3(0, 0, -35)), IC.teal)
            g.add(Toon.rcyl(0.035, 0.32, 0.03, 16, 4), Toon.X(F3(0.2, 0, 0), F3(0, 0, -35)), IC.teal)
            nozzle(g, 0.52, 0.14, IC.blue, 0.05)
        case .four:
            let g = root.sub(Toon.X(F3(0, 0.55, 0)))
            g.add(Toon.rbox(0.5, 0.22, 0.22, 0.06, 8), Toon.X(), IC.teal)
            capX(g, 0.4, 0.07, Toon.X(F3(0.42, 0.02, 0)), IC.lblue)
            capX(g, 0.36, 0.08, Toon.X(F3(-0.05, 0.2, 0)), IC.yellow)
            knob(g, -0.22, 0.27)
            g.add(Toon.rcyl(0.06, 0.34, 0.06, 20, 6), Toon.X(F3(-0.16, -0.26, 0), F3(0, 0, 18)), IC.teal)
            g.add(Toon.rcyl(0.06, 0.34, 0.06, 20, 6), Toon.X(F3(0.14, -0.26, 0), F3(0, 0, -12)), IC.lblue)
        case .five:
            let g = root.sub(Toon.X(F3(0, 0.55, 0)))
            g.add(Toon.rbox(0.22, 0.24, 0.22, 0.06, 8), Toon.X(F3(-0.46, 0, 0)), IC.lilac)
            capX(g, 0.2, 0.04, Toon.X(F3(-0.3, 0, 0)), IC.ink)
            g.add(Toon.rbox(0.36, 0.2, 0.2, 0.06, 8), Toon.X(F3(-0.08, 0, 0)), IC.teal)
            capX(g, 0.14, 0.04, Toon.X(F3(0.17, 0, 0)), IC.ink)
            g.add(Toon.sphere(0.15, 28), Toon.X(F3(0.33, 0, 0)), IC.orange)
            nozzle(g, 0.5, 0, IC.blue, 0.045)
            g.add(Toon.torus(0.09, 0.025, .pi, 24, 8), Toon.X(F3(-0.08, 0.1, 0)), IC.ink, 1)
            g.add(Toon.rcyl(0.055, 0.3, 0.055, 20, 6), Toon.X(F3(-0.18, -0.22, 0), F3(0, 0, 10)), IC.teal)
            g.add(Toon.rcyl(0.055, 0.3, 0.055, 20, 6), Toon.X(F3(0.06, -0.22, 0), F3(0, 0, -10)), IC.lblue)
        case .six:
            let g = root.sub(Toon.X(F3(0, 0.55, 0)))
            capX(g, 0.5, 0.1, Toon.X(F3(-0.18, 0.12, 0)), IC.lblue)
            capX(g, 0.62, 0.1, Toon.X(F3(0.18, 0.1, 0)), IC.indigo)
            capX(g, 0.4, 0.07, Toon.X(F3(0.18, -0.07, 0)), IC.indigo)
            nozzle(g, 0.55, 0.1, IC.pink, 0.045)
            knob(g, -0.42, 0.2)
            g.add(Toon.rcyl(0.06, 0.34, 0.06, 20, 6), Toon.X(F3(-0.02, -0.2, 0), F3(0, 0, 18)), IC.indigo)
        }
    }

    // MARK: - Helmet item: the figure's head wearing it, tipped over

    static func helmetItem(_ col: Col, _ root: TG) {
        let g = root.sub(Toon.X(F3(0, 0.5, 0), F3(0, 0, -14)))
        g.add(Toon.lathe([F2(0, -0.62), F2(0.5, -0.62), F2(0.52, -0.6), F2(0.52, 0.05), F2(0, 0.05)], 48),
              Toon.X(), IC.teal)
        var top: [F2] = [F2(0, 0), F2(0.6, 0)]
        top.append(contentsOf: Toon.arc(0, 0, 0.6, 0, 90, 24).dropFirst())
        g.add(Toon.lathe(top, 48), Toon.X(), col)
        g.add(Toon.torus(0.585, 0.035, .pi * 2, 64, 10), Toon.X(F3(0, 0, 0), F3(90, 0, 0)), IC.ink, 3)
        for ex: Float in [-0.2, 0.2] {
            g.add(Toon.sphere(0.13, 24), Toon.X(F3(ex, -0.26, 0.47), F3(0, ex * 90, 0), F3(1, 1, 0.4)), IC.white, 0)
            g.add(Toon.sphere(0.05, 16), Toon.X(F3(ex + 0.03, -0.26, 0.52), F3(0, ex * 90, 0), F3(1, 1, 0.4)), IC.ink, 0)
        }
    }

    // MARK: - Bombs

    static func bombItem(_ root: TG) {
        let g = root
        g.add(Toon.sphere(0.42, 40), Toon.X(F3(0, 0.44, 0)), IC.bomb)
        g.add(Toon.rcyl(0.1, 0.12, 0.03, 24, 6), Toon.X(F3(0.2, 0.83, 0), F3(0, 0, -30)), IC.bombCap)
        fuse(g, F3(0.27, 0.9, 0), F3(0.4, 0.9, 0), 8, 0.26, 0.03)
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

    static func candy(_ col: Col, _ root: TG) {
        let g = root.sub(Toon.X(F3(0, 0.5, 0), F3(-20, 0, -18)))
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

    static func discoItem(_ pal: [Col], _ cap: Col, _ grout: Col, _ root: TG) {
        let g = root.sub(Toon.X(F3(0, 0.5, 0)))
        let R: Float = 0.42
        g.add(Toon.sphere(R * 0.95, 40), Toon.X(), grout)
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
        sparkle(g, F3(-0.5, 0.35, 0.15), 0.12)
        sparkle(g, F3(0.48, 0.5, 0.05), 0.08)
    }

    // MARK: - Ticket (a token on the ground), centred on its origin

    static func ticket(_ g: TG) {
        let W: Float = 0.56, H: Float = 0.3, T: Float = 0.07
        let red = Toon.h("#FF517B"), dot = Toon.h("#C23A5C")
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
        addSplit(g, chestShape(W, H, D, AH, 0.08, BEV), Toon.X(), H, Toon.h("#A97962"), Toon.h("#B4836A"))
        for bx: Float in [-0.25, 0.25] {
            g.add(chestShape(0.085, H, D, AH, 0.08, 0, 0.006), Toon.X(F3(bx, 0, 0)), Toon.h("#4A4F5C"), 0)
        }
        g.add(ringBand(octagon(W, D, BEV), H, L, 0.012), Toon.X(), IC.ink, 0)
        platePainted(g, 0.15, 0.17, 0, H, D / 2 + 0.01, 0.045, Toon.h("#C4DBFF"), L)
        g.add(Toon.rbox(0.032, 0.065, 0.01, 0.016, 4), Toon.X(F3(0, H - 0.012, D / 2 + 0.026)), IC.ink, 0)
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
        g.add(Toon.rbox(W - 0.3, 0.006, D - 0.28, 0.06, 6), Toon.X(F3(0, H + 0.002, 0)), Toon.h("#E4E9F1"), 0)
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

    /// Body, helmet and its rim: the part of the figure that never animates apart.
    static func figureBody(_ tier: HelmetTier) -> SCNNode {
        cached("figure-\(tier)", scale: figureScale) { root in
            root.add(Toon.lathe(bodyProfile(), 64), Toon.X(), Toon.col(PlayerArt.bodyColour))
            if tier != .none {
                root.add(Toon.lathe(helmetProfile(), 64), Toon.X(), Toon.col(PlayerArt.colour(of: tier)))
                root.add(Toon.torus(helmetR - 0.01, 0.075, .pi * 2, 64, 12),
                         Toon.X(F3(0, helmetY, 0), F3(90, 0, 0)), Toon.h("#111214"), 3)
            }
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

    /// The pupils, looking left or right as the 2D figure does, centred on the eye height.
    static func pupils(helmet: Bool, lookRight: Bool) -> SCNNode {
        let ey = eyeY(helmet: helmet)
        let look: Float = lookRight ? 1 : -1
        return cached("pupils-\(helmet)-\(lookRight)", scale: figureScale) { root in
            for sx in [-eyeX, eyeX] {
                root.add(decal(sx + look * pupilRest, ey, pupilR, 0.009, 0.012), Toon.X(F3(0, -ey, 0)),
                         Toon.h("#111214"), 2)
            }
        }
    }

    /// The blaster in the hand: the pickup model, centred on its grip.
    static let heldGunScale: Float = 0.38

    static func heldGun(_ tier: BlasterTier) -> SCNNode {
        cached("held-\(tier)", scale: heldGunScale) { root in
            gunItem(tier, root.sub(Toon.X(F3(0, -0.55, 0))))
        }
    }

    // MARK: - Pickups on the ground

    /// The model for a pickup and the size the HTML showed it at.
    static func pickup(_ type: ItemType) -> (node: SCNNode, scale: Float) {
        let key = "item-\(type)"
        switch type {
        case .helmet(let tier):
            let s: Float = 0.53
            let shown = tier == .none ? HelmetTier.common : tier
            return (cached(key, scale: s) { helmetItem(Toon.col(PlayerArt.colour(of: shown)), $0) }, s)
        case .blaster(let tier):
            let s: Float = 0.9
            return (cached(key, scale: s) { gunItem(tier, $0) }, s)
        case .bomb:
            return (cached(key, scale: 0.66) { bombItem($0) }, 0.66)
        case .fireworks:
            return (cached(key, scale: 0.7) { fireworkItem($0) }, 0.7)
        case .bandage:
            return (cached(key, scale: 0.6) { bandageItem($0) }, 0.6)
        case .medkit:
            return (cached(key, scale: 0.56) { medkitItem($0) }, 0.56)
        case .perk(.overdrive):
            return (cached(key, scale: 0.78) { discoItem(discoSilver, IC.grey, Toon.h("#3C4252"), $0) }, 0.78)
        case .perk(.ultimate):
            return (cached(key, scale: 0.85) { discoItem(discoMythic, IC.yellow, Toon.h("#3E2C72"), $0) }, 0.85)
        case .perk(let perk):
            return (cached(key, scale: 0.62) { candy(candyColour(perk), $0) }, 0.62)
        case .chest:
            return (cached(key, scale: 0.6) { chest($0, scale: 0.6) }, 0.6)
        case .arcade:
            return (cached(key, scale: 0.45) { arcade($0, scale: 0.45) }, 0.45)
        default:
            // Withheld in 3D (stink, foam, poppers, spikes, turrets); a bomb if one turns up.
            return (cached("item-bomb", scale: 0.66) { bombItem($0) }, 0.66)
        }
    }

    static func ticketNode() -> SCNNode {
        cached("ticket", scale: 1) { ticket($0) }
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

    /// A bullet: a small pale ball, outlined like everything else.
    static func projectileNode() -> SCNNode {
        cached("projectile", scale: 1) { g in
            g.add(Toon.sphere(0.09, 20), Toon.X(), Toon.col(RenderPalette.projectile))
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
        let w: Float = 0.68, h: Float = 0.44, notch: Float = 0.16
        let pennant = cached("flag-pennant-\(team.raw)", scale: 1) { g in
            let hh: Float = h / 2
            let pts: [F2] = [F2(0, -hh), F2(w, -hh), F2(w - notch, 0), F2(w, hh), F2(0, hh)]
            g.add(Toon.extrudePoly(pts, 0.04), Toon.X(), Toon.col(RenderPalette.vibrantColour(for: team)))
        }
        let swing = SCNNode()
        swing.position = SCNVector3(0.03, 1.02, 0)
        swing.addChildNode(pennant)
        holder.addChildNode(swing)
        return (holder, swing)
    }

    // MARK: - Walls

    /// Every block a team owns as ONE model: tops, exposed sides, and ink along
    /// the exposed edges and up the corners - the HTML's ringWall and ringInk,
    /// made from tiles instead of a rectangle. Rebuilt when the map changes.
    static func walls(of team: TeamID, in map: TileMap) -> SCNNode? {
        let h: Float = 0.9
        let w: Float = 0.045
        func mine(_ c: Int, _ r: Int) -> Bool {
            map[GridPoint(col: c, row: r)].blockOwner == team
        }
        var body = Mesh()
        var ink = Mesh()
        func inkBox(_ cx: Float, _ cy: Float, _ cz: Float, _ sx: Float, _ sy: Float, _ sz: Float) {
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
        for row in 0..<map.height {
            for col in 0..<map.width where mine(col, row) {
                any = true
                // Tile (col, row) covers x col...col+1 and z -(row+1)...-row.
                let x0 = Float(col), x1 = Float(col + 1)
                let zN = -Float(row + 1), zS = -Float(row)
                body.quad(F3(x0, h, zS), F3(x1, h, zS), F3(x1, h, zN), F3(x0, h, zN), F3(0, 1, 0))
                let west = !mine(col - 1, row), east = !mine(col + 1, row)
                let north = !mine(col, row + 1), south = !mine(col, row - 1)
                if south {
                    body.quad(F3(x0, 0, zS), F3(x1, 0, zS), F3(x1, h, zS), F3(x0, h, zS), F3(0, 0, 1))
                    inkBox((x0 + x1) / 2, h - 0.02, zS, 1 + w, w, w)
                    inkBox((x0 + x1) / 2, 0.012, zS, 1 + w, w, w)
                }
                if north {
                    body.quad(F3(x1, 0, zN), F3(x0, 0, zN), F3(x0, h, zN), F3(x1, h, zN), F3(0, 0, -1))
                    inkBox((x0 + x1) / 2, h - 0.02, zN, 1 + w, w, w)
                    inkBox((x0 + x1) / 2, 0.012, zN, 1 + w, w, w)
                }
                if east {
                    body.quad(F3(x1, 0, zS), F3(x1, 0, zN), F3(x1, h, zN), F3(x1, h, zS), F3(1, 0, 0))
                    inkBox(x1, h - 0.02, (zN + zS) / 2, w, w, 1 + w)
                    inkBox(x1, 0.012, (zN + zS) / 2, w, w, 1 + w)
                }
                if west {
                    body.quad(F3(x0, 0, zN), F3(x0, 0, zS), F3(x0, h, zS), F3(x0, h, zN), F3(-1, 0, 0))
                    inkBox(x0, h - 0.02, (zN + zS) / 2, w, w, 1 + w)
                    inkBox(x0, 0.012, (zN + zS) / 2, w, w, 1 + w)
                }
                // Corner posts: where two exposed sides meet, and in the inside of a bend.
                let corners: [(Bool, Bool, Int, Int, Float, Float)] = [
                    (south, west, -1, -1, x0, zS), (south, east, 1, -1, x1, zS),
                    (north, west, -1, 1, x0, zN), (north, east, 1, 1, x1, zN)
                ]
                for (a, b, dc, dr, x, z) in corners {
                    let convex = a && b
                    let concave = !a && !b && !mine(col + dc, row + dr)
                    if convex || concave {
                        inkBox(x, h / 2, z, w, h, w)
                    }
                }
            }
        }
        guard any else { return nil }
        let builder = ToonBuilder(scale: 1)
        builder.add(body, Toon.X(), Toon.col(RenderPalette.colour(for: team)), 1.25)
        builder.add(ink, Toon.X(), IC.ink, 3)
        return builder.node()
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

    /// A small toon ball for bursts and puffs.
    static func puff(_ col: Col) -> SCNNode {
        cached("puff-\(col.x)-\(col.y)-\(col.z)", scale: 1) { g in
            g.add(Toon.sphere(0.1, 16), Toon.X(), col)
        }
    }
}
