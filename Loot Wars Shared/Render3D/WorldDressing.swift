//
//  WorldDressing.swift
//  Loot Wars
//
//  What a round map is set in (Dec 2026): the sea round the edge with its beach
//  and lighthouse, the mountain, the river, and the jetty and rowing boat on the
//  pond. There was a fog to choose instead of the sea; it went ("always ocean").
//
//  Stage3D owns one, builds it at the start of a match and calls sync every
//  frame. A map without a rim (How to Play) gets none of it.
//
//  Flowers, reeds, pink trees and hot air balloons were here for a day and went:
//  "its too much".
//

import SceneKit
import simd
import UIKit

/// A material that colours itself with one of the mockup's shaders. The light is
/// in the shader (dayTint), so SceneKit's own lighting is off, as it is for the
/// toon materials.
enum DressingMaterial {

    /// A plain picture, so a model's texture coordinates reach its shader.
    private static let blank: UIImage = {
        UIGraphicsImageRenderer(size: CGSize(width: 2, height: 2)).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 2, height: 2))
        }
    }()

    static func make(_ shader: String, seeThrough: Bool) -> SCNMaterial {
        let material = SCNMaterial()
        material.lightingModel = .constant
        material.isDoubleSided = true
        material.diffuse.contents = blank
        if seeThrough {
            material.blendMode = .alpha
            material.writesToDepthBuffer = false
            // SceneKit only blends a material it can tell is see-through, and it
            // cannot tell from the shader: without this (and the shader's
            // #pragma transparent) every clear part is drawn solid black.
            material.transparency = 0.99
        }
        material.shaderModifiers = [.fragment: shader]
        material.setValue(SCNVector3(1, 1, 1), forKey: "dayTint")
        material.setValue(Float(0), forKey: "flowTime")
        return material
    }
}

final class WorldDressing {

    let root = SCNNode()

    /// The sea at its deepest - also what shows past everything.
    static let seaColour = F3(0.221, 0.549, 0.726)

    private(set) var isOn = false

    // MARK: - State

    /// Materials lit by the time of day, and the ones that also flow.
    private var lit: [SCNMaterial] = []
    private var flowing: [SCNMaterial] = []
    private var boat: SCNNode?
    private var boatTurn: Float = 0
    private var sail: SCNNode?

    // MARK: - Building

    func clear() {
        for child in root.childNodes { child.removeFromParentNode() }
        lit = []
        flowing = []
        boat = nil
        sail = nil
        isOn = false
    }

    /// `shore`: where the sea starts, and the beach - every round map has one.
    /// `shade` makes a soft dark patch for things to stand on.
    func build(map: TileMap, river: River?, shore: ToonIsland.Shore?, shade: () -> SCNNode) {
        clear()
        guard let rim = map.rim, let shore else { return }
        isOn = true

        if let water = ToonModels.water(river, width: map.width, height: map.height, island: shore) {
            root.addChildNode(water.node)
            lit.append(water.material)
            flowing.append(water.material)
        }
        if let river { moor(river) }
        if let mountain = rim.mountain { raise(mountain) }
        root.addChildNode(ToonIsland.spot(shore, shade: shade))
        let light = ToonIsland.lighthouse()
        // South of the map it stands further off, or it would lean over the
        // beach on the screen.
        let turn = shore.cove.angle + shore.cove.side * Cove.lightTurn
        let spot = rim.centre + Vec2.fromAngle(turn) * (rim.radius + (sin(turn) < -0.3 ? 6.4 : 5.2))
        light.position = SCNVector3(Float(spot.x), 0, -Float(spot.y))
        root.addChildNode(light)

        let sailing = ToonIsland.sailingBoat()
        let mooring = shore.spot(out: 7.6, along: -0.8)
        sailing.position = SCNVector3(Float(mooring.x), 0, -Float(mooring.y))
        root.addChildNode(sailing)
        sail = sailing
    }

    /// What shows past everything: the deep sea, in this light.
    func backdrop(_ tint: F3) -> UIColor {
        WorldDressing.colour(WorldDressing.seaColour * tint)
    }

    private func raise(_ mountain: Mountain) {
        let model = ToonMountain.model
        let spot = SCNVector3(Float(mountain.centre.x), 0, -Float(mountain.centre.y))
        model.node.position = spot
        root.addChildNode(model.node)
        for material in model.materials { material.setValue(spot, forKey: "turfOrigin") }
        lit += model.materials
    }

    /// The jetty, and a rowing boat tied up just off the end of it.
    private func moor(_ river: River) {
        guard let jetty = river.jetty, let lake = river.shape.lake else { return }
        let out = jetty.along, side = Vec2(x: -out.y, y: out.x)
        let deck = ToonModels.jetty(length: jetty.length)
        deck.position = SCNVector3(Float(jetty.centre.x), 0, -Float(jetty.centre.y))
        // Its local x runs out over the water.
        deck.eulerAngles = SCNVector3(0, Float(atan2(out.y, out.x)), 0)
        root.addChildNode(deck)

        // Off to whichever side has the most water, a little past the end.
        let choices = [side, side * -1].map { way in lake + out * 0.7 + way * 1.5 }
        guard let spot = choices.min(by: { river.shape.depth(at: $0) < river.shape.depth(at: $1) }) else { return }
        let model = ToonModels.rowingBoat()
        model.position = SCNVector3(Float(spot.x), 0.02, -Float(spot.y))
        boatTurn = Float(atan2(out.y, out.x)) + 0.5
        model.eulerAngles = SCNVector3(0, boatTurn, 0)
        root.addChildNode(model)
        boat = model
    }

    static func colour(_ c: F3) -> UIColor {
        let held = simd_clamp(c, F3(0, 0, 0), F3(1, 1, 1))
        return UIColor(red: CGFloat(held.x), green: CGFloat(held.y), blue: CGFloat(held.z), alpha: 1)
    }

    // MARK: - Every frame

    func sync(time: Double) {
        guard isOn else { return }
        let clock = Float(time.truncatingRemainder(dividingBy: 2000))
        for material in flowing { material.setValue(clock, forKey: "flowTime") }
        if let sail {
            sail.position.y = 0.04 * sin(clock * 1.1)
            sail.eulerAngles = SCNVector3(0.05 * sin(clock * 0.9), 0.5 + 0.12 * sin(clock * 0.2), 0.02 * sin(clock * 0.7))
        }
        // Bobbing, and swinging a little on its rope.
        if let boat {
            boat.position.y = 0.02 + 0.025 * sin(clock * 1.1)
            boat.eulerAngles = SCNVector3(0.045 * sin(clock * 0.9), boatTurn + 0.1 * sin(clock * 0.35), 0.02 * sin(clock * 0.7))
        }
    }

    // MARK: - Light

    /// The time of day's light.
    func setLight(_ tint: F3) {
        let day = SCNVector3(tint.x, tint.y, tint.z)
        for material in lit { material.setValue(day, forKey: "dayTint") }
    }
}
