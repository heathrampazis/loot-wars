//
//  ToonMesh.swift
//  Loot Wars
//
//  The 3D look's geometry kit (Dec 2026), ported line for line from the HTML
//  mockups Heath signed off: the same rounded boxes, capsules, lathes and
//  extrusions, the same outline rule and the same three-tone toon light. If a
//  model here and its HTML twin ever disagree, the HTML is the reference.
//
//  Units are tiles. y is up, a model faces +z (towards the camera), and the map
//  sits on y = 0 with the world's x along x and the world's y along -z.
//
//  Nothing in here knows about the game. Models are built once, into a
//  ToonBuilder, and turned into SceneKit nodes that every entity clones.
//

import Foundation
import simd
import SceneKit
import UIKit

typealias F3 = SIMD3<Float>
typealias F2 = SIMD2<Float>

/// A colour as the HTML wrote it: sRGB, nought to one.
typealias Col = SIMD3<Float>

/// One loose mesh: positions, normals, triangle indices.
struct Mesh {
    var P: [F3] = []
    var N: [F3] = []
    var I: [Int] = []

    mutating func quad(_ a: F3, _ b: F3, _ c: F3, _ d: F3, _ n: F3) {
        let o = P.count
        P.append(contentsOf: [a, b, c, d])
        N.append(contentsOf: [n, n, n, n])
        I.append(contentsOf: [o, o + 1, o + 2, o, o + 2, o + 3])
    }

    mutating func tri(_ a: F3, _ b: F3, _ c: F3, _ n: F3) {
        let o = P.count
        P.append(contentsOf: [a, b, c])
        N.append(contentsOf: [n, n, n])
        I.append(contentsOf: [o, o + 1, o + 2])
    }

    mutating func append(_ m: Mesh) {
        let o = P.count
        P.append(contentsOf: m.P)
        N.append(contentsOf: m.N)
        I.append(contentsOf: m.I.map { $0 + o })
    }
}

enum Toon {

    // MARK: - Constants shared with the HTML

    /// Every black line is this wide, in world units - the outline and every
    /// painted joint, lock border and latch border.
    static let line: Float = 0.035

    /// How finely round shapes are cut, against the counts the HTML used. In
    /// the game a prop is a tile or so across, where half the segments look the
    /// same and cost a quarter of the triangles (Dec 2026: the first 3D build
    /// was laggy).
    static let detail: Float = 0.5

    static func cut(_ n: Int, min least: Int) -> Int {
        max(least, Int((Float(n) * detail).rounded()))
    }

    /// The light, fixed in the world: up, to the left and towards the camera.
    static let lightDirection = F3(-0.5, 1.0, 0.6)

    /// What the shadow side is multiplied by, in sRGB - a cool tint.
    static let shadowTint = F3(0.64, 0.71, 0.92)

    static let ink = h("#141518")
    static let outlineInk = Col(0.09, 0.09, 0.12)

    // MARK: - Small maths

    static func norm(_ v: F3) -> F3 {
        let l = simd_length(v)
        return l > 0 ? v / l : v
    }

    static func h(_ hex: String) -> Col {
        var s = hex
        if s.hasPrefix("#") { s.removeFirst() }
        let v = UInt32(s, radix: 16) ?? 0
        return Col(Float((v >> 16) & 0xFF) / 255, Float((v >> 8) & 0xFF) / 255, Float(v & 0xFF) / 255)
    }

    static func lighten(_ c: Col, _ a: Float) -> Col { c + (Col(1, 1, 1) - c) * a }

    static func col(_ colour: UIColor) -> Col {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        colour.getRed(&r, green: &g, blue: &b, alpha: &a)
        return Col(Float(r), Float(g), Float(b))
    }

    static func rad(_ degrees: Float) -> Float { degrees * .pi / 180 }

    // MARK: - Transforms (the HTML's X: translate, then Z, Y, X rotations, then scale)

    static func T(_ t: F3) -> float4x4 {
        var m = matrix_identity_float4x4
        m.columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
        return m
    }

    static func RX(_ d: Float) -> float4x4 {
        let c = cos(rad(d)), s = sin(rad(d))
        return float4x4(columns: (SIMD4<Float>(1, 0, 0, 0), SIMD4<Float>(0, c, s, 0),
                                  SIMD4<Float>(0, -s, c, 0), SIMD4<Float>(0, 0, 0, 1)))
    }

    static func RY(_ d: Float) -> float4x4 {
        let c = cos(rad(d)), s = sin(rad(d))
        return float4x4(columns: (SIMD4<Float>(c, 0, -s, 0), SIMD4<Float>(0, 1, 0, 0),
                                  SIMD4<Float>(s, 0, c, 0), SIMD4<Float>(0, 0, 0, 1)))
    }

    static func RZ(_ d: Float) -> float4x4 {
        let c = cos(rad(d)), s = sin(rad(d))
        return float4x4(columns: (SIMD4<Float>(c, s, 0, 0), SIMD4<Float>(-s, c, 0, 0),
                                  SIMD4<Float>(0, 0, 1, 0), SIMD4<Float>(0, 0, 0, 1)))
    }

    static func S(_ s: F3) -> float4x4 {
        float4x4(diagonal: SIMD4<Float>(s.x, s.y, s.z, 1))
    }

    static func X(_ t: F3 = F3(0, 0, 0), _ r: F3 = F3(0, 0, 0), _ s: F3 = F3(1, 1, 1)) -> float4x4 {
        T(t) * RZ(r.z) * RY(r.y) * RX(r.x) * S(s)
    }

    static func X(_ t: F3, _ r: F3, _ s: Float) -> float4x4 {
        X(t, r, F3(s, s, s))
    }

    /// A mesh moved by a transform, for building one mesh out of many copies.
    static func transformed(_ m: Mesh, _ M: float4x4) -> Mesh {
        let m3 = simd_float3x3(F3(M.columns.0.x, M.columns.0.y, M.columns.0.z),
                               F3(M.columns.1.x, M.columns.1.y, M.columns.1.z),
                               F3(M.columns.2.x, M.columns.2.y, M.columns.2.z))
        let nm = m3.inverse.transpose
        var out = Mesh()
        out.P = m.P.map { p in
            let q = M * SIMD4<Float>(p.x, p.y, p.z, 1)
            return F3(q.x, q.y, q.z)
        }
        out.N = m.N.map { norm(nm * $0) }
        out.I = m.I
        return out
    }

    // MARK: - Primitives

    static func dense(_ t: Float) -> Float { 0.5 - 0.5 * cos(Float.pi * t) }

    static func grid(_ nu: Int, _ nv: Int, _ fn: (Float, Float) -> (F3, F3)) -> Mesh {
        var m = Mesh()
        for j in 0...nv {
            for i in 0...nu {
                let (p, n) = fn(Float(i) / Float(nu), Float(j) / Float(nv))
                m.P.append(p)
                m.N.append(n)
            }
        }
        for j in 0..<nv {
            for i in 0..<nu {
                let a = j * (nu + 1) + i
                let b = a + 1
                let c = a + nu + 1
                let d = c + 1
                m.I.append(contentsOf: [a, b, d, a, d, c])
            }
        }
        return m
    }

    static func rbox(_ w: Float, _ hh: Float, _ d: Float, _ r0: Float, _ n: Int = 18) -> Mesh {
        let hx = w / 2, hy = hh / 2, hz = d / 2
        let r = min(r0, hx, hy, hz)
        func proj(_ q: F3) -> (F3, F3) {
            let e = F3(hx - r, hy - r, hz - r)
            let inner: F3 = simd_clamp(q, -e, e)
            var nn = q - inner
            if simd_length(nn) < 1e-9 { nn = F3(0, 1, 0) }
            nn = norm(nn)
            return (inner + nn * r, nn)
        }
        func L(_ a: Float, _ b: Float, _ t: Float) -> Float { a + (b - a) * dense(t) }
        let faces: [(Float, Float) -> F3] = [
            { u, v in F3(hx, L(-hy, hy, v), L(-hz, hz, u)) },
            { u, v in F3(-hx, L(-hy, hy, v), L(-hz, hz, u)) },
            { u, v in F3(L(-hx, hx, u), hy, L(-hz, hz, v)) },
            { u, v in F3(L(-hx, hx, u), -hy, L(-hz, hz, v)) },
            { u, v in F3(L(-hx, hx, u), L(-hy, hy, v), hz) },
            { u, v in F3(L(-hx, hx, u), L(-hy, hy, v), -hz) }
        ]
        var m = Mesh()
        let k = cut(n, min: 4)
        for f in faces { m.append(grid(k, k) { u, v in proj(f(u, v)) }) }
        return m
    }

    /// A rounded cylinder, axis y.
    static func rcyl(_ R: Float, _ H: Float, _ r0: Float, _ seg: Int = 40, _ n: Int = 14) -> Mesh {
        let hy = H / 2
        let r = min(r0, R, hy)
        func proj(_ q: F3) -> (F3, F3) {
            let l = (q.x * q.x + q.z * q.z).squareRoot()
            let il = min(l, R - r)
            let ey: Float = hy - r
            let iy: Float = max(-ey, min(ey, q.y))
            let inner = l > 1e-9 ? F3(q.x / l * il, iy, q.z / l * il) : F3(0, iy, 0)
            var nn = q - inner
            if simd_length(nn) < 1e-9 { nn = F3(0, q.y >= 0 ? 1 : -1, 0) }
            nn = norm(nn)
            return (inner + nn * r, nn)
        }
        func A(_ u: Float) -> Float { u * .pi * 2 }
        let segs = cut(seg, min: 12), rings = cut(n, min: 4)
        var m = grid(segs, rings) { u, v in
            let a: Float = A(u)
            let y: Float = 2 * hy * dense(v) - hy
            return proj(F3(R * cos(a), y, R * sin(a)))
        }
        m.append(grid(segs, rings) { u, v in
            let rr = R * sin(v * .pi / 2)
            return proj(F3(rr * cos(A(u)), hy, rr * sin(A(u))))
        })
        m.append(grid(segs, rings) { u, v in
            let rr = R * sin(v * .pi / 2)
            return proj(F3(rr * cos(A(u)), -hy, rr * sin(A(u))))
        })
        return m
    }

    static func sphere(_ r: Float, _ seg: Int = 40) -> Mesh {
        let segs = cut(seg, min: 12) / 2 * 2
        return grid(segs, segs / 2) { u, v in
            let th = u * .pi * 2, ph = v * .pi
            let n = F3(sin(ph) * cos(th), cos(ph), sin(ph) * sin(th))
            return (n * r, n)
        }
    }

    /// Base at y = 0, tip at y = H.
    static func cone(_ R: Float, _ H: Float, _ seg: Int = 32) -> Mesh {
        let sl = norm(F3(H, R, 0))
        let segs = cut(seg, min: 12)
        var m = grid(segs, 4) { u, v in
            let th = u * .pi * 2, rr = R * (1 - v)
            return (F3(rr * cos(th), H * v, rr * sin(th)), F3(sl.x * cos(th), sl.y, sl.x * sin(th)))
        }
        m.append(grid(segs, 2) { u, v in
            let th = u * .pi * 2, rr = R * v
            return (F3(rr * cos(th), 0, rr * sin(th)), F3(0, -1, 0))
        })
        return m
    }

    /// In the XY plane, axis z.
    static func torus(_ R: Float, _ r: Float, _ arcAngle: Float = .pi * 2, _ su: Int = 48, _ sv: Int = 20) -> Mesh {
        grid(cut(su, min: 12), cut(sv, min: 6)) { u, v in
            let a = u * arcAngle, b = v * .pi * 2
            let n = F3(cos(b) * cos(a), cos(b) * sin(a), sin(b))
            let ring: Float = R + r * cos(b)
            let p = F3(ring * cos(a), ring * sin(a), r * sin(b))
            return (p, n)
        }
    }

    /// prof: (r, y) from the bottom centre round to the top centre.
    static func lathe(_ prof: [F2], _ seg: Int = 64) -> Mesh {
        let n = prof.count
        var N: [F2] = []
        for i in 0..<n {
            let a = prof[max(0, i - 1)], b = prof[min(n - 1, i + 1)]
            let t = b - a
            var nn = F2(t.y, -t.x)
            let l = simd_length(nn)
            nn = l > 0 ? nn / l : nn
            N.append(nn)
        }
        return grid(cut(seg, min: 24), n - 1) { u, v in
            let i = Int((v * Float(n - 1)).rounded())
            let th = u * .pi * 2
            let p = prof[i], nr = N[i]
            return (F3(p.x * cos(th), p.y, p.x * sin(th)), norm(F3(nr.x * cos(th), nr.y, nr.x * sin(th))))
        }
    }

    static func arc(_ cx: Float, _ cy: Float, _ r: Float, _ a0: Float, _ a1: Float, _ k: Int) -> [F2] {
        (0...k).map { i in
            let a = rad(a0 + (a1 - a0) * Float(i) / Float(k))
            return F2(cx + r * cos(a), cy + r * sin(a))
        }
    }

    /// pts in xy (anticlockwise), extruded along z from -t/2 to t/2.
    static func extrudePoly(_ pts: [F2], _ t: Float) -> Mesh {
        var m = Mesh()
        let n = pts.count, zf = t / 2, zb = -t / 2
        var c = F2(0, 0)
        for p in pts { c += p }
        c /= Float(n)
        for i in 0..<n {
            let a = pts[i], b = pts[(i + 1) % n]
            m.tri(F3(c.x, c.y, zf), F3(a.x, a.y, zf), F3(b.x, b.y, zf), F3(0, 0, 1))
            m.tri(F3(c.x, c.y, zb), F3(b.x, b.y, zb), F3(a.x, a.y, zb), F3(0, 0, -1))
            let nn = norm(F3(b.y - a.y, -(b.x - a.x), 0))
            m.quad(F3(a.x, a.y, zb), F3(b.x, b.y, zb), F3(b.x, b.y, zf), F3(a.x, a.y, zf), nn)
        }
        return m
    }

    static func heartPts(_ s: Float, _ n: Int = 48) -> [F2] {
        var P: [F2] = []
        for i in 0..<n {
            let t = Float(i) / Float(n) * .pi * 2
            let x = s * 16 * pow(sin(t), 3) / 17
            let c1: Float = 13 * cos(t)
            let c2: Float = 5 * cos(2 * t)
            let c3: Float = 2 * cos(3 * t)
            let c4: Float = cos(4 * t)
            let y: Float = s * (c1 - c2 - c3 - c4) / 17
            P.append(F2(x, y))
        }
        return P.reversed()
    }

    static func starPts(_ R: Float, _ r: Float) -> [F2] {
        (0..<10).map { i in
            let a = Float.pi / 2 + Float(i) * .pi / 5
            let q = i % 2 == 1 ? r : R
            return F2(cos(a) * q, sin(a) * q)
        }
    }
}

// MARK: - Building a model

/// Collects a model the way the HTML's add() did, then hands it to SceneKit.
///
/// Flags, exactly as the HTML used them:
///   0   - toon shaded, no outline (flush paint)
///   1   - toon shaded, outlined
///   1.25- the same (the three-tone wall flag; the toon shader replaced it)
///   2   - eyes: mostly lit, no outline
///   3   - unlit, no outline (ink lines, sparkles, screens)
///
/// Built for speed (Dec 2026, performance pass 2): colours are not materials.
/// Every vertex carries a texture coordinate into ONE shared palette image, so
/// the whole game has four materials (three shading modes and the outline) and
/// a model is at most three draw calls plus its outline, however many colours
/// it has. Vertices are shared between triangles (indexed).
final class ToonBuilder {

    private final class Group {
        var P: [SCNVector3] = []
        var N: [SCNVector3] = []
        var T: [CGPoint] = []
        var I: [UInt32] = []
    }

    private var groups: [Int: Group] = [:]
    private var hullP: [SCNVector3] = []
    private var hullI: [UInt32] = []

    /// The outline's width in this model's own units: Toon.line over the scale
    /// the model will be shown at, so it is the same width on screen for all.
    let lineWidth: Float

    init(scale: Float = 1) {
        lineWidth = Toon.line / scale
    }

    var root: TG { TG(builder: self, M: matrix_identity_float4x4) }

    func add(_ m: Mesh, _ M: float4x4, _ col: Col, _ flag: Float = 1) {
        // 5: the outline shell only, nothing drawn (Dec 2026) - one clean line
        // round something made of loose pieces, like a disco ball's tiles.
        let hullOnly = flag > 4.5 && flag < 5.5
        if flag > 3.5 && !hullOnly { return }
        let mode: Int = flag > 2.5 ? 3 : (flag > 1.5 ? 2 : 0)
        let outlined = (flag > 0.5 && flag < 1.5) || hullOnly

        let P: [F3] = m.P.map { p in
            let q = M * SIMD4<Float>(p.x, p.y, p.z, 1)
            return F3(q.x, q.y, q.z)
        }
        let m3 = simd_float3x3(F3(M.columns.0.x, M.columns.0.y, M.columns.0.z),
                               F3(M.columns.1.x, M.columns.1.y, M.columns.1.z),
                               F3(M.columns.2.x, M.columns.2.y, M.columns.2.z))
        let nm = m3.inverse.transpose
        let N: [F3] = m.N.map { Toon.norm(nm * $0) }

        let group: Group
        if let held = groups[mode] {
            group = held
        } else {
            group = Group()
            groups[mode] = group
        }
        let uv = ToonPalette.uv(col)
        let base = UInt32(group.P.count)
        if !hullOnly {
            for i in 0..<P.count {
                group.P.append(SCNVector3(P[i].x, P[i].y, P[i].z))
                group.N.append(SCNVector3(N[i].x, N[i].y, N[i].z))
                group.T.append(uv)
            }
        }

        // Smooth normals merged by position, for the outline shell only, so a
        // hard-edged mesh is wrapped in one unbroken line.
        let hullBase = UInt32(hullP.count)
        if outlined {
            var sums: [SIMD3<Int32>: F3] = [:]
            func key(_ p: F3) -> SIMD3<Int32> {
                SIMD3<Int32>(Int32((p.x * 2e4).rounded()), Int32((p.y * 2e4).rounded()), Int32((p.z * 2e4).rounded()))
            }
            for i in 0..<P.count { sums[key(P[i]), default: F3(0, 0, 0)] += N[i] }
            let w: Float = lineWidth
            for i in 0..<P.count {
                let sn: F3 = Toon.norm(sums[key(P[i])] ?? F3(0, 1, 0))
                let h: F3 = P[i] + sn * w
                hullP.append(SCNVector3(h.x, h.y, h.z))
            }
        }

        var idx = 0
        while idx + 2 < m.I.count {
            var t = (m.I[idx], m.I[idx + 1], m.I[idx + 2])
            idx += 3
            let fn = simd_cross(P[t.1] - P[t.0], P[t.2] - P[t.0])
            if simd_length(fn) < 1e-12 { continue }
            let an: F3 = N[t.0] + N[t.1] + N[t.2]
            if simd_dot(fn, an) < 0 { t = (t.0, t.2, t.1) }
            if !hullOnly {
                group.I.append(base + UInt32(t.0))
                group.I.append(base + UInt32(t.1))
                group.I.append(base + UInt32(t.2))
            }
            if outlined {
                hullI.append(hullBase + UInt32(t.0))
                hullI.append(hullBase + UInt32(t.1))
                hullI.append(hullBase + UInt32(t.2))
            }
        }
    }

    /// The finished model: the toon body, and its outline shell as a child.
    func node(castsShadow: Bool = true) -> SCNNode {
        ToonPalette.publish()
        let node = SCNNode()

        var verts: [SCNVector3] = []
        var norms: [SCNVector3] = []
        var uvs: [CGPoint] = []
        var elements: [SCNGeometryElement] = []
        var materials: [SCNMaterial] = []
        for mode in [0, 2, 3] {
            guard let g = groups[mode], !g.I.isEmpty else { continue }
            let start = UInt32(verts.count)
            verts.append(contentsOf: g.P)
            norms.append(contentsOf: g.N)
            uvs.append(contentsOf: g.T)
            let indices: [UInt32] = g.I.map { $0 + start }
            elements.append(SCNGeometryElement(indices: indices, primitiveType: .triangles))
            materials.append(ToonMaterials.shared(mode))
        }
        if !elements.isEmpty {
            let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: verts),
                                                 SCNGeometrySource(normals: norms),
                                                 SCNGeometrySource(textureCoordinates: uvs)],
                                       elements: elements)
            geometry.materials = materials
            node.geometry = geometry
            node.castsShadow = castsShadow
        }

        if !hullI.isEmpty {
            let hn = [SCNVector3](repeating: SCNVector3(0, 1, 0), count: hullP.count)
            let geometry = SCNGeometry(sources: [SCNGeometrySource(vertices: hullP), SCNGeometrySource(normals: hn)],
                                       elements: [SCNGeometryElement(indices: hullI, primitiveType: .triangles)])
            geometry.materials = [ToonMaterials.outline]
            let shell = SCNNode(geometry: geometry)
            shell.name = "outline"
            shell.castsShadow = false
            node.addChildNode(shell)
        }
        return node
    }
}

/// The HTML's G(M): a transform the next adds are made under.
struct TG {
    let builder: ToonBuilder
    let M: float4x4

    func add(_ m: Mesh, _ M2: float4x4 = matrix_identity_float4x4, _ col: Col, _ flag: Float = 1) {
        builder.add(m, M * M2, col, flag)
    }

    func sub(_ M2: float4x4) -> TG { TG(builder: builder, M: M * M2) }
}

// MARK: - Palette

/// Every colour any model uses, one pixel each in a 512 x 1 sRGB image. A
/// vertex points at its colour's pixel, so colours cost no materials and no
/// draw calls. The image is sRGB, as a UIColor is, so SceneKit turns it into
/// the same linear value the shader then takes back out.
enum ToonPalette {

    static let width = 512

    private static var colours: [UInt32] = []
    private static var slots: [UInt32: Int] = [:]
    private static var dirty = true
    private(set) static var image: UIImage?

    private static func pack(_ c: Col) -> UInt32 {
        func byte(_ v: Float) -> UInt32 { UInt32(max(0, min(255, (v * 255).rounded()))) }
        return (byte(c.x) << 16) | (byte(c.y) << 8) | byte(c.z)
    }

    /// The texture coordinate of a colour, adding it the first time it is seen.
    static func uv(_ c: Col) -> CGPoint {
        let key = pack(c)
        let slot: Int
        if let held = slots[key] {
            slot = held
        } else if colours.count < width {
            slot = colours.count
            colours.append(key)
            slots[key] = slot
            dirty = true
        } else {
            slot = 0    // full - never expected; the first colour rather than a crash
        }
        return CGPoint(x: (CGFloat(slot) + 0.5) / CGFloat(width), y: 0.5)
    }

    /// Redraws the image if a colour was added, and hands it to the materials.
    static func publish() {
        guard dirty else { return }
        dirty = false
        var data = [UInt8](repeating: 255, count: width * 4)
        for (i, c) in colours.enumerated() {
            data[i * 4] = UInt8((c >> 16) & 0xFF)
            data[i * 4 + 1] = UInt8((c >> 8) & 0xFF)
            data[i * 4 + 2] = UInt8(c & 0xFF)
            data[i * 4 + 3] = 255
        }
        let space = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let provider = CGDataProvider(data: Data(data) as CFData),
              let cg = CGImage(width: width, height: 1, bitsPerComponent: 8, bitsPerPixel: 32,
                               bytesPerRow: width * 4, space: space,
                               bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipLast.rawValue),
                               provider: provider, decode: nil, shouldInterpolate: false, intent: .defaultIntent)
        else { return }
        let made = UIImage(cgImage: cg)
        image = made
        ToonMaterials.usePalette(made)
    }
}

// MARK: - Materials

/// The toon light, written once as a fragment shader modifier.
///
/// Everything is done in sRGB, as the HTML did it: the colour is taken back out
/// of SceneKit's linear space, shaded, and put back. The light is fixed in the
/// world, objects never take shadows (only the ground does), and there is no
/// shine.
enum ToonMaterials {

    /// Objects skip SceneKit's own lighting: the shader modifier does all of it,
    /// and only the ground shows shadows, so SceneKit's light loop and shadow
    /// lookups on every object pixel were pure waste. If objects ever look flat
    /// (all one tone, no light and shadow side), set this to false.
    static let cheapLighting = true

    private static var modes: [Int: SCNMaterial] = [:]
    private static var darkModes: [Int: SCNMaterial] = [:]
    private static var healModes: [Int: SCNMaterial] = [:]
    private static var sickModes: [Int: SCNMaterial] = [:]
    private static var smoothModes: [Int: SCNMaterial] = [:]

    private static func make(_ mode: Int, dark: Bool = false, heal: Bool = false, sick: Bool = false,
                             smooth: Bool = false) -> SCNMaterial {
        let m = SCNMaterial()
        m.lightingModel = cheapLighting ? .constant : .lambert
        m.diffuse.contents = ToonPalette.image ?? UIColor.white
        m.diffuse.magnificationFilter = .nearest
        m.diffuse.minificationFilter = .nearest
        m.diffuse.mipFilter = .none
        m.diffuse.wrapS = .clamp
        m.diffuse.wrapT = .clamp
        m.shaderModifiers = [.fragment: fragment(mode, dark: dark, heal: heal, sick: sick, smooth: smooth)]
        // The time of day's light (Dec 2026) - see setTint. Item pictures
        // (smooth) are always in daylight.
        let t = smooth ? F3(1, 1, 1) : tint
        m.setValue(SCNVector3(t.x, t.y, t.z), forKey: "dayTint")
        m.isDoubleSided = false
        // Fading figures (invisibility, foam) draw only their front-most
        // surface, so no part shows through another and flickers as the
        // sort order shifts (Dec 2026: "jittery").
        m.transparencyMode = .singleLayer
        m.name = dark ? "toon-dark" : (heal ? "toon-heal" : "toon-\(mode)")
        return m
    }

    /// Toon materials that take their colour from a picture rather than the
    /// palette (Dec 2026: the cans' brushed aluminium, "it should be more a
    /// texture"). Lit exactly like everything else: banded in the world, soft
    /// in the item pictures - see smoothed.
    private static var picturedMade: [String: (world: SCNMaterial, smooth: SCNMaterial)] = [:]

    static func pictured(_ name: String, _ image: () -> UIImage) -> SCNMaterial {
        if let made = picturedMade[name] { return made.world }
        let picture = image()
        func dress(_ m: SCNMaterial) -> SCNMaterial {
            m.diffuse.contents = picture
            m.diffuse.magnificationFilter = .linear
            m.diffuse.minificationFilter = .linear
            m.diffuse.mipFilter = .linear
            m.diffuse.wrapS = .repeat
            m.diffuse.wrapT = .clamp
            m.name = "toon-picture-\(name)"
            return m
        }
        let pair = (world: dress(make(0)), smooth: dress(make(0, smooth: true)))
        picturedMade[name] = pair
        return pair.world
    }

    static func shared(_ mode: Int) -> SCNMaterial {
        if let made = modes[mode] { return made }
        let m = make(mode)
        modes[mode] = m
        return m
    }

    /// The same material 35% darker - a figure just hit, as the 2D figure darkens.
    static func darkened(_ material: SCNMaterial) -> SCNMaterial {
        guard let mode = modes.first(where: { $0.value === material })?.key else { return material }
        if let made = darkModes[mode] { return made }
        let m = make(mode, dark: true)
        darkModes[mode] = m
        return m
    }

    /// The same material washed green - a figure being healed, as the 2D one is.
    static func healed(_ material: SCNMaterial) -> SCNMaterial {
        guard let mode = modes.first(where: { $0.value === material })?.key else { return material }
        if let made = healModes[mode] { return made }
        let m = make(mode, heal: true)
        healModes[mode] = m
        return m
    }

    /// The same material gone a sickly olive green - poisoned (Dec 2026).
    static func sickened(_ material: SCNMaterial) -> SCNMaterial {
        guard let mode = modes.first(where: { $0.value === material })?.key else { return material }
        if let made = sickModes[mode] { return made }
        let m = make(mode, sick: true)
        sickModes[mode] = m
        return m
    }

    /// The same material softly shaded rather than banded - for the item
    /// pictures on cards (shop, hotbar, chest), after Brawl Stars' renders
    /// (Dec 2026: "more smooth shading ... still happy for the black outline").
    static func smoothed(_ material: SCNMaterial) -> SCNMaterial {
        if let pair = picturedMade.values.first(where: { $0.world === material }) { return pair.smooth }
        guard let mode = modes.first(where: { $0.value === material })?.key else { return material }
        if let made = smoothModes[mode] { return made }
        let m = make(mode, smooth: true)
        smoothModes[mode] = m
        return m
    }

    /// The colour the world's light has: white by day, warm at sunset, a
    /// dim blue at night (Dec 2026) - see Stage3D.TimeOfDay. Multiplies every
    /// toon material but the item pictures'.
    private(set) static var tint = F3(1, 1, 1)

    static func setTint(_ value: F3) {
        tint = value
        let v = SCNVector3(value.x, value.y, value.z)
        for group in [modes, darkModes, healModes, sickModes] {
            for (_, m) in group { m.setValue(v, forKey: "dayTint") }
        }
        for (_, pair) in picturedMade { pair.world.setValue(v, forKey: "dayTint") }
    }

    static func usePalette(_ image: UIImage) {
        for (_, m) in smoothModes { m.diffuse.contents = image }
        for (_, m) in sickModes { m.diffuse.contents = image }
        for (_, m) in modes { m.diffuse.contents = image }
        for (_, m) in darkModes { m.diffuse.contents = image }
        for (_, m) in healModes { m.diffuse.contents = image }
    }

    static let outline: SCNMaterial = {
        let c = Toon.outlineInk
        let m = SCNMaterial()
        m.lightingModel = .constant
        m.diffuse.contents = UIColor(red: CGFloat(c.x), green: CGFloat(c.y), blue: CGFloat(c.z), alpha: 1)
        m.cullMode = .front
        m.transparencyMode = .singleLayer
        return m
    }()

    /// Soft shading for item pictures: a wide wrapped gradient from the cool
    /// shadow tint into the full colour - no hard bands - and a soft sheen
    /// where the light catches, as a Brawl Stars render has.
    private static var smoothLight: String {
        let L = Toon.norm(Toon.lightDirection)
        return """
        float wrapL = clamp((ndl + 0.6) / 1.6, 0.0, 1.0);
        lit = 0.12 + 0.88 * smoothstep(0.0, 1.0, wrapL);
        float3 vW = normalize((scn_frame.inverseViewTransform * float4(_surface.view, 0.0)).xyz);
        float3 hW = normalize(vW + float3(\(L.x), \(L.y), \(L.z)));
        float sheen = pow(max(dot(nW, hW), 0.0), 24.0) * 0.06;   // 0.16 was "too much white shine"
        """
    }

    private static func fragment(_ mode: Int, dark: Bool = false, heal: Bool = false, sick: Bool = false,
                                 smooth: Bool = false) -> String {
        let L = Toon.norm(Toon.lightDirection)
        let tint = Toon.shadowTint
        var body = """
        #pragma arguments
        float3 dayTint;
        #pragma body
        float3 lin = clamp(_surface.diffuse.rgb, float3(0.0), float3(1.0));
        float3 s = mix(lin * 12.92, 1.055 * pow(lin, float3(1.0 / 2.4)) - 0.055, step(float3(0.0031308), lin));
        float lit = 1.0;

        """
        if mode != 3 {
            body += """
            float3 nW = normalize((scn_frame.inverseViewTransform * float4(_surface.normal, 0.0)).xyz);
            float ndl = dot(nW, float3(\(L.x), \(L.y), \(L.z)));
            float t1 = smoothstep(-0.03, 0.03, ndl);
            float t2 = smoothstep(0.55, 0.60, ndl);
            lit = t1 * (0.62 + 0.38 * t2);
            \(smooth ? smoothLight : "")

            """
        }
        if mode == 2 {
            body += "lit = mix(lit, 1.0, 0.75);\n"
        }
        body += """
        float3 o = mix(s * float3(\(tint.x), \(tint.y), \(tint.z)), s, lit);
        \(smooth && mode != 3 ? "o += sheen;" : "")
        o *= dayTint;
        \(dark ? "o *= 0.65;" : "")
        \(heal ? "o = mix(o, float3(0.42, 0.9, 0.5), 0.45);" : "")
        \(sick ? "o = mix(o, float3(0.62, 0.78, 0.3), 0.42) * 0.88;" : "")
        float3 outL = mix(o / 12.92, pow((o + 0.055) / 1.055, float3(2.4)), step(float3(0.04045), o));
        _output.color.rgb = outL * _output.color.a;

        """
        return body
    }
}
