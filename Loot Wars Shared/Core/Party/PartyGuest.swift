//
//  PartyGuest.swift
//  Loot Wars
//
//  A friend's side of a party match (Dec 2026): a copy of the host's World.
//
//  Your own figure answers your stick straight away. Each step of it is
//  numbered, and when the host says "this is where you were after step 412"
//  that is checked against where step 412 left you here, and any difference
//  eased out. Everybody else walks on the way they were last going between one
//  word from the host and the next.
//

import Foundation

final class PartyGuest {

    let world: World
    let me: ActorID
    /// To the host.
    var send: (_ bytes: [UInt8]) -> Void = { _ in }
    /// The host says the match is on.
    var onGo: () -> Void = {}

    private let place: Int
    private var number = 0
    private var unsent: [PartyInput] = []
    /// Where each recent step left you.
    private var trail: [(number: Int, spot: Vec2)] = []
    /// Steps since the host was last heard from.
    private(set) var quietFor = 0

    init?(start: PartyStart, place: Int) {
        guard let me = start.figure(at: place) else { return nil }
        var generated = start.generated
        // One figure a team, numbered alike - see World.init.
        generated.localTeam = TeamID(me.raw)
        world = World(generated: generated)
        world.unlocks = start.unlocks
        world.difficulty = start.difficulty
        world.duration = start.duration
        world.wallsCostItems = start.wallsCostItems
        world.isParty = true
        world.sprinting = true
        world.emptyHanded = GameConfig.Blaster.startsEmptyHanded
        world.isMirror = true
        self.me = me
        self.place = place
    }

    func ready(screen: Vec2) { send(PartyHost.message(.ready, PartyReady(screen: screen))) }

    // MARK: - Playing

    /// One step here. `commands` are this step's, just as they would go to
    /// World.step.
    func step(_ commands: [Command], dt: Double) {
        var move = Vec2.zero, aim: Vec2?
        var orders: [Command] = []
        for command in commands {
            switch command {
            case .move(let way): move = way.clampedToUnit()
            case .shoot(let way): aim = way.clampedToUnit()
            default: orders.append(command)
            }
        }
        number += 1
        let input = PartyInput(number: number, move: move, aim: aim)
        unsent.append(input)
        if unsent.count >= PartyRules.stepsPerInput || !orders.isEmpty {
            send(PartyHost.message(.input, unsent))
            unsent = []
        }
        if !orders.isEmpty { send(PartyHost.message(.orders, orders)) }

        if var actor = world.actors[me] {
            // The same as the host will do with it, rounding and all - see
            // World.applyMovementInput.
            let walked = input.move
            actor.moveInput = walked
            if walked.length > 0.01 { actor.aim = walked.normalized() }
            if abs(walked.x) > 0.01 { actor.facesLeft = walked.x < 0 }
            if let shot = input.aim, shot.length > 0.01, world.isArmed(actor) {
                actor.aim = shot.normalized()
                actor.holdSprint(GameConfig.Player.sprintAfterShot)
            }
            world.actors[me] = actor
        }
        // Nobody walks on for ever on the strength of old news.
        quietFor += 1
        if quietFor == 30 {
            for id in Array(world.actors.keys) where id != me { world.actors[id]?.moveInput = .zero }
        }
        world.coast(dt: dt)
        if let spot = world.actors[me]?.position {
            trail.append((number, spot))
            if trail.count > 180 { trail.removeFirst(trail.count - 180) }
        }
    }

    // MARK: - Listening

    func receive(_ bytes: [UInt8]) {
        guard let first = bytes.first, let kind = PartyKind(rawValue: first) else { return }
        switch kind {
        case .go:
            onGo()
        case .frame:
            guard let news = try? Wire.unpack(PartyFrame.self, from: Array(bytes.dropFirst())) else { return }
            quietFor = 0
            take(news)
        case .part:
            guard bytes.count > 1, let part = World.Part(rawValue: bytes[1]) else { return }
            try? world.take(part, Array(bytes.dropFirst(2)))
        case .events:
            guard let events = try? Wire.unpack([WorldEvent].self, from: Array(bytes.dropFirst())) else { return }
            events.forEach(world.record)
        case .start, .ready, .input, .orders:
            break
        }
    }

    private func take(_ news: PartyFrame) {
        world.take(tick: news.frame.tick, elapsed: news.frame.elapsed)

        var actors: [ActorID: Actor] = [:]
        for var actor in news.frame.actors {
            if let here = world.actors[actor.id], here.isAlive == actor.isAlive {
                if actor.id == me {
                    let spot = settled(here.position, against: actor.position,
                                       heard: news.heard.indices.contains(place) ? news.heard[place] : 0)
                    actor.position = open(spot, else: actor.position, for: actor.team)
                    // Put straight where the host has you: start again from there.
                    if actor.position != spot { trail = [] }
                    actor.moveInput = here.moveInput
                    actor.aim = here.aim
                    actor.facesLeft = here.facesLeft
                    // Your own run too, except where the host knows of something
                    // that stops it: a hit, or a wall going up.
                    // Their word is a moment old, so only a good bit more counts.
                    actor.sprint = here.sprint
                    actor.sprintFor = here.sprintFor
                    if actor.sprintWait < here.sprintWait + 0.35 { actor.sprintWait = here.sprintWait }
                } else {
                    let off = actor.position - here.position
                    // A long way out is a respawn or a bad line: go straight there.
                    if off.length < 2 { actor.position = open(here.position + off * 0.35, else: actor.position, for: actor.team) }
                }
            } else if actor.id == me {
                trail = []
            }
            actors[actor.id] = actor
        }
        world.actors = actors

        let before = Dictionary(world.projectiles.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
        world.projectiles = news.frame.projectiles.map { shot in
            guard let here = before[shot.id], (shot.position - here).length < 1.5 else { return shot }
            var shot = shot
            shot.position = here + (shot.position - here) * 0.4
            return shot
        }
        let thrown = Dictionary(world.bombs.map { ($0.id, $0.position) }, uniquingKeysWith: { a, _ in a })
        world.bombs = news.frame.bombs.map { bomb in
            guard let here = thrown[bomb.id], (bomb.position - here).length < 1.5 else { return bomb }
            var bomb = bomb
            bomb.position = here + (bomb.position - here) * 0.4
            return bomb
        }
    }

    /// Easing somebody over can leave them inside a wall that went up a moment
    /// ago, and from inside a wall you can walk on through it. Then it is where
    /// the host has them.
    private func open(_ spot: Vec2, else host: Vec2, for team: TeamID) -> Vec2 {
        MovementSystem.overlapsWall(at: spot, for: team, in: world.map) ? host : spot
    }

    /// Where you are, put right by where the host had you after a step you have
    /// since walked on from.
    private func settled(_ here: Vec2, against host: Vec2, heard: Int) -> Vec2 {
        trail.removeAll { $0.number < heard }
        guard let then = trail.first, then.number == heard else {
            // Nothing to check it against: only a big difference is worth a jump.
            return (host - here).length > 2 ? host : here
        }
        let off = host - then.spot
        guard off.length > 0.01 else { return here }
        let share: Double = off.length > 1.5 ? 1 : 0.2
        let nudge = off * share
        for index in trail.indices { trail[index].spot = trail[index].spot + nudge }
        return here + nudge
    }
}
