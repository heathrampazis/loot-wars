//
//  PartyHost.swift
//  Loot Wars
//
//  The host's side of a party match (Dec 2026): turns what friends send into
//  commands for the World, and tells them how it stands. Knows nothing of
//  screens or networks - it is given bytes and asks for bytes to be sent.
//

import Foundation

final class PartyHost {

    private struct Seat {
        let actor: ActorID
        var waiting: [PartyInput] = []
        var last: PartyInput?
        /// The newest step of theirs that has been played.
        var heard = 0
        /// Steps played without hearing from them, by carrying on as they were.
        /// Taken off what turns up late, so they do not fall behind for good.
        var guessed = 0
        var orders: [Command] = []
        var ready = false
    }

    let world: World
    /// To one friend, or to all of them (nil).
    var send: (_ to: Int?, _ bytes: [UInt8]) -> Void = { _, _ in }

    private var seats: [Int: Seat] = [:]
    private let start: [UInt8]
    private var steps = 0
    private var marks: [World.Part: [UInt8]] = [:]
    private var gone = false

    init(world: World, start: PartyStart, names: [Int: String]) {
        self.world = world
        self.start = PartyHost.message(.start, start)
        for (place, actor) in zip(start.places, start.figures) where place != 0 {
            seats[place] = Seat(actor: actor)
            world.seat(actor, name: names[place] ?? PlayerNames.defaultName)
        }
        world.isParty = true
    }

    static func message<T: Encodable>(_ kind: PartyKind, _ value: T) -> [UInt8] {
        [kind.rawValue] + Wire.pack(value)
    }

    // MARK: - Getting going

    func sendStart() { send(nil, start) }

    /// Whether every friend still here has built the map.
    var everyoneReady: Bool { seats.values.allSatisfy(\.ready) }

    func go() {
        gone = true
        sendEverything(to: nil)
        send(nil, [PartyKind.go.rawValue])
    }

    // MARK: - Listening

    func receive(_ bytes: [UInt8], from place: Int) {
        guard let first = bytes.first, let kind = PartyKind(rawValue: first), seats[place] != nil else { return }
        let rest = Array(bytes.dropFirst())
        switch kind {
        case .ready:
            seats[place]?.ready = true
            if let actor = seats[place]?.actor, let ready = try? Wire.unpack(PartyReady.self, from: rest) {
                world.screens[actor] = ready.screen
            }
            // Late to the start: the match is already on.
            if gone {
                sendEverything(to: place)
                send(place, [PartyKind.go.rawValue])
            }
        case .input:
            guard let inputs = try? Wire.unpack([PartyInput].self, from: rest) else { return }
            for input in inputs where input.number > (seats[place]?.waiting.last?.number ?? seats[place]?.heard ?? 0) {
                seats[place]?.waiting.append(input)
            }
            settle(place)
        case .orders:
            guard let orders = try? Wire.unpack([Command].self, from: rest) else { return }
            // Steering only ever comes as input.
            seats[place]?.orders += orders.filter {
                switch $0 {
                case .move, .shoot: return false
                default: return true
                }
            }.prefix(12)
        case .start, .go, .frame, .part, .events:
            break
        }
    }

    /// Lets go of steps already guessed at, and never lets a pile build up.
    private func settle(_ place: Int) {
        guard var seat = seats[place] else { return }
        while seat.waiting.count > 1, seat.guessed > 0 || seat.waiting.count > 10 {
            let old = seat.waiting.removeFirst()
            seat.heard = old.number
            seat.last = old
            seat.guessed = max(0, seat.guessed - 1)
        }
        seats[place] = seat
    }

    /// What every friend is doing this step.
    func commands() -> [ActorID: [Command]] {
        var all: [ActorID: [Command]] = [:]
        for place in seats.keys.sorted() {
            guard var seat = seats[place] else { continue }
            if !seat.waiting.isEmpty {
                let next = seat.waiting.removeFirst()
                seat.heard = next.number
                seat.last = next
            } else {
                seat.guessed = min(30, seat.guessed + 1)
                // Quiet for half a second: they stop where they are.
                if seat.guessed >= 30 { seat.last = nil }
            }
            all[seat.actor] = (seat.last?.commands ?? [.move(.zero)]) + seat.orders
            seat.orders = []
            seats[place] = seat
        }
        return all
    }

    /// Who is still on the line, by place. Anybody else is out of the party, and
    /// the computer plays on for them.
    func keep(_ here: Set<Int>) {
        for (place, seat) in seats where !here.contains(place) {
            seats[place] = nil
            world.seat(seat.actor, name: nil)
        }
    }

    // MARK: - Telling

    /// After every step of the world.
    func stepped() {
        steps += 1
        if steps % PartyRules.stepsPerFrame == 0 { sendFrame(to: nil) }
        if steps % PartyRules.stepsPerLook == 0 { sendChanges() }
    }

    func share(_ events: [WorldEvent]) {
        guard !events.isEmpty else { return }
        send(nil, PartyHost.message(.events, events))
    }

    /// The match as it ended.
    func finish() { sendEverything(to: nil) }

    private func sendFrame(to place: Int?) {
        let frame = PartyFrame(frame: world.frame(), heard: (0..<PartyRules.mostPlayers).map { seats[$0]?.heard ?? 0 })
        send(place, PartyHost.message(.frame, frame))
    }

    private func sendChanges() {
        for part in World.Part.allCases {
            let packed = world.pack(part)
            guard marks[part] != packed.mark else { continue }
            marks[part] = packed.mark
            send(nil, [PartyKind.part.rawValue, part.rawValue] + packed.full)
        }
    }

    private func sendEverything(to place: Int?) {
        for part in World.Part.allCases {
            let packed = world.pack(part)
            if place == nil { marks[part] = packed.mark }
            send(place, [PartyKind.part.rawValue, part.rawValue] + packed.full)
        }
        sendFrame(to: place)
    }
}
