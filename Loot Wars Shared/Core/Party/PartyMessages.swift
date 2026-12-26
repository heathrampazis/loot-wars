//
//  PartyMessages.swift
//  Loot Wars
//
//  What the phones in a party say to each other during a match (Dec 2026).
//
//  The host's phone runs the World, bots and all. Friends send it what their
//  sticks are doing and what they tap, and it sends back how the match stands.
//  So there is only ever one answer to what happened, and a friend's phone can
//  not decide it won.
//
//  Every message is a kind and then its contents, packed by Wire.
//

/// The first byte of every message.
enum PartyKind: UInt8 {
    // From the host.
    case start, go, frame, part, events
    // From a friend.
    case ready, input, orders
}

enum PartyRules {
    /// Raise this whenever anything sent between phones changes shape - a new
    /// field on Actor is enough. Phones on different numbers never find each
    /// other - see Party.group.
    static let version = 4   // 2: sprinting, 3: in bursts, 4: empty hands

    static let mostPlayers = 4

    /// Simulation steps between frames, and between looks for changed parts.
    /// Sixty steps a second, so twenty frames and seven looks.
    static let stepsPerFrame = 3
    static let stepsPerLook = 9
    /// Steps of input a friend saves up before sending.
    static let stepsPerInput = 2
}

/// Everything a friend's phone needs to build the same match.
struct PartyStart: Codable {
    /// The whole map rather than its seed: worked out again on another phone it
    /// could come out a hair different.
    var generated: GeneratedMap
    /// Whose figure is whose, by place in the party. Only the places
    /// somebody has.
    var places: [Int]
    var figures: [ActorID]
    var unlocks: Unlocks
    var difficulty: Difficulty
    var duration: Double
    var wallsCostItems: Bool
    /// The light, by name - see Stage3D.TimeOfDay.
    var light: String

    func figure(at place: Int) -> ActorID? { places.firstIndex(of: place).map { figures[$0] } }
}

/// Who, and everything in the air, plus how much of each friend's input is in it.
struct PartyFrame: Codable {
    var frame: World.Frame
    /// By place; nought for one nobody has.
    var heard: [Int]
}

/// One step of somebody's sticks. A stick is a direction and how far over, to
/// about a hundredth, in two bytes.
struct PartyInput: Codable, Equatable {
    var number: Int
    var moveX: UInt8 = 127, moveY: UInt8 = 127
    var aimX: UInt8 = 127, aimY: UInt8 = 127

    init(number: Int, move: Vec2, aim: Vec2?) {
        self.number = number
        moveX = PartyInput.packed(move.x)
        moveY = PartyInput.packed(move.y)
        aimX = PartyInput.packed(aim?.x ?? 0)
        aimY = PartyInput.packed(aim?.y ?? 0)
    }

    var move: Vec2 { Vec2(x: PartyInput.unpacked(moveX), y: PartyInput.unpacked(moveY)) }
    var aim: Vec2? {
        guard aimX != 127 || aimY != 127 else { return nil }
        return Vec2(x: PartyInput.unpacked(aimX), y: PartyInput.unpacked(aimY))
    }

    var commands: [Command] {
        var list: [Command] = [.move(move)]
        if let aim { list.append(.shoot(aim)) }
        return list
    }

    private static func packed(_ value: Double) -> UInt8 {
        UInt8(max(0, min(254, (max(-1, min(1, value)) * 127).rounded() + 127)))
    }
    private static func unpacked(_ value: UInt8) -> Double { (Double(value) - 127) / 127 }
}

struct PartyReady: Codable {
    /// How far this phone's screen shows - see World.screens.
    var screen: Vec2
}
