//
//  Party.swift
//  Skirmish
//
//  You and up to three friends, joined by a code (Dec 2026). Heath: "i want to
//  add party mode where people can join private lobbys with a code (up to 4
//  players)", then "lets just switch to Game Center for now".
//
//  Game Center finds the phones that typed the same code and carries what they
//  say to each other; it costs nothing however many people play. This looks
//  after that and who is in the party, from making or joining one until leaving
//  it - through as many matches as you like. It carries a match's messages
//  without knowing what they say; PartyHost and PartyGuest do that.
//
//  How the code works: it is a number, and Game Center only puts people
//  together who ask with the same one (GKMatchRequest.playerGroup). The host asks
//  as one half of a pair and friends as the other half (playerAttributes), so
//  two friends who are early never end up in a party with no host. With one
//  friend in, the host keeps asking for the next.
//
//  Everything here happens on the main thread.
//

import GameKit
import UIKit

final class Party {

    static let shared = Party()

    init() {
        // A search does not outlive the game being put away - to send the code
        // to somebody, as like as not.
        NotificationCenter.default.addObserver(forName: UIApplication.willEnterForegroundNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            DispatchQueue.main.async { self?.cameBack() }
        }
    }

    private func cameBack() {
        guard stage == .lobby || (stage == .joining && !code.isEmpty),
              line?.match.players.isEmpty ?? true else { return }
        lookingSince = Date()
        look()
    }

    enum Stage {
        /// Not in one.
        case none
        /// Signing in, or looking for the party with this code.
        case joining
        case lobby
        /// In a match, or on its results.
        case match
    }

    struct Member: Codable, Equatable {
        /// This phone, for as long as the game is open. Never kept.
        let id: String
        /// Nought is the host.
        var place: Int
        let name: String
        let level: Int
    }

    private(set) var stage: Stage = .none
    private(set) var code = ""
    private(set) var members: [Member] = []

    /// Your place: nought is the host.
    var place: Int { members.first { $0.id == id }?.place ?? 0 }
    var isHost: Bool { stage != .none && hosting }
    var host: Member? { members.first { $0.place == 0 } }
    /// The places of everybody but the host.
    var friends: Set<Int> { Set(members.map(\.place)).subtracting([0]) }

    /// Something above changed.
    var onChange: (() -> Void)?
    /// It is over, and why, in words for the screen. Kept in `farewell` too, for
    /// a menu that was not up to hear it.
    var onEnd: ((String) -> Void)?
    var farewell: String?
    /// The host started a match: here is the map.
    var onStart: ((PartyStart) -> Void)? {
        didSet { deliver() }
    }
    /// A match's messages, and whose they are. They wait for somebody to listen.
    var onPacket: ((_ bytes: [UInt8], _ place: Int) -> Void)? {
        didSet { deliver() }
    }

    // MARK: - The code

    /// Every letter and number a code can have: nothing that looks like another.
    static let letters = Array("ABCDEFGHJKLMNPQRSTUVWXYZ23456789")
    /// Five of the thirty-two: thirty-three million codes, so two parties
    /// picking the same one is not worth worrying about.
    static let codeLength = 5

    /// The code as the number Game Center goes by: five bits a letter, and above
    /// them the version, so that phones which could not play together never meet.
    private var group: Int {
        let number = code.reduce(0) { $0 * 32 + (Party.letters.firstIndex(of: $1) ?? 0) }
        return (PartyRules.version % 127 + 1) << 25 | number
    }

    // MARK: - Getting in and out

    func create() {
        signIn { [self] in
            hosting = true
            code = String((0..<Party.codeLength).map { _ in Party.letters.randomElement() ?? "A" })
            members = [me(at: 0)]
            stage = .lobby
            look()
        }
    }

    func join(_ code: String) {
        signIn { [self] in
            self.code = code
            look()
        }
    }

    private func signIn(then go: @escaping () -> Void) {
        reset()
        stage = .joining
        onChange?()
        let visit = self.visit
        GameCenter.signIn { [weak self] trouble in
            guard let self, self.visit == visit else { return }
            if let trouble { return self.end(trouble) }
            self.lookingSince = Date()
            self.beat = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                DispatchQueue.main.async { self?.tick() }
            }
            go()
            self.onChange?()
        }
    }

    /// Leaves for good. The host leaving ends the party.
    func leave() {
        guard stage != .none else { return }
        tell(Note(kind: .bye, why: hosting ? .closed : .left))
        // A moment for that to go before the line does.
        let old = line
        line = nil
        old?.close(after: 0.5)
        reset()
        onChange?()
    }

    /// The host's: no more joining, a match is on.
    func startMatch() {
        guard hosting, let line else { return }
        stage = .match
        GKMatchmaker.shared().finishMatchmaking(for: line.match)
        tellRoom()
    }

    /// A friend's match has begun on this phone.
    func enterMatch() { stage = .match }

    /// Back to the lobby after a match.
    func returnToLobby() {
        guard stage == .match else { return }
        stage = .lobby
        onPacket = nil
        if hosting {
            tellRoom()
            openDoor()
        }
        onChange?()
    }

    /// The host has gone without saying so. In a match that is the end of it;
    /// in the lobby they may only have looked away, so look for them again.
    func loseHost() {
        guard !hosting, stage != .none else { return }
        guard stage != .match else { return end("Lost the connection to the host, so the party has ended.") }
        stage = .joining
        members = []
        lookingSince = Date()
        look()
        onChange?()
    }

    // MARK: - Finding each other

    /// This phone, to the others.
    private let id = UUID().uuidString
    private var hosting = false
    private var line: PartyLine?
    /// Whose phone is whose. A friend only knows the host's.
    private var phones: [String: GKPlayer] = [:]
    /// Goes up when a party is left or joined, and with every look, so that
    /// answers to an old question are ignored.
    private var visit = 0
    private var question = 0
    private var failures = 0
    private var lookingSince = Date()
    private var roomHeard = Date()
    private var beat: Timer?

    /// How long a friend looks for a party before giving up.
    private static let patience: TimeInterval = 45
    /// How long a friend waits to hear from the host before looking again.
    private static let silence: TimeInterval = 10

    private func reset() {
        visit += 1
        question += 1
        GKMatchmaker.shared().cancel()
        line?.close()
        line = nil
        beat?.invalidate()
        beat = nil
        stage = .none
        code = ""
        hosting = false
        members = []
        phones = [:]
        failures = 0
        waiting = []
        onPacket = nil
    }

    private func me(at place: Int) -> Member {
        Member(id: id, place: place, name: Party.shown(Prefs.playerName), level: Progress.level)
    }

    private func request() -> GKMatchRequest {
        let request = GKMatchRequest()
        request.minPlayers = 2
        request.maxPlayers = PartyRules.mostPlayers
        request.playerGroup = group
        // The two halves of a whole - see the top of this file.
        request.playerAttributes = hosting ? 0xFFFF_0000 : 0x0000_FFFF
        return request
    }

    /// Asks Game Center for whoever else has this code.
    private func look() {
        question += 1
        let question = self.question
        GKMatchmaker.shared().cancel()
        line?.close()
        line = nil
        phones = [:]
        GKMatchmaker.shared().findMatch(for: request()) { [weak self] match, error in
            DispatchQueue.main.async {
                guard let self, self.question == question, self.stage != .none else {
                    match?.disconnect()
                    return
                }
                if let match {
                    self.found(match)
                } else {
                    self.failed(error) { $0.look() }
                }
            }
        }
    }

    private func found(_ match: GKMatch) {
        failures = 0
        roomHeard = Date()
        let line = PartyLine(match)
        self.line = line
        line.onData = { [weak self, weak line] data, player in
            guard let self, let line, self.line === line else { return }
            self.took(data, from: player)
        }
        line.onDrop = { [weak self, weak line] player in
            guard let self, let line, self.line === line else { return }
            self.dropped(player)
        }
        tick()
        if hosting { openDoor() }
    }

    /// The host's: asks for one more, over and over until the party is full or
    /// playing. Game Center only takes one such question at a time, and says so
    /// by failing the next.
    private func openDoor() {
        guard hosting, stage == .lobby, members.count < PartyRules.mostPlayers else { return }
        guard let line else { return look() }
        question += 1
        let question = self.question
        GKMatchmaker.shared().addPlayers(to: line.match, matchRequest: request()) { [weak self] error in
            DispatchQueue.main.async {
                guard let self, self.question == question, self.stage == .lobby else { return }
                guard error != nil else {
                    self.failures = 0
                    return self.again(in: 2) { $0.openDoor() }
                }
                // With nobody left in it the old line may be past adding to.
                if self.friends.isEmpty, self.failures >= 2 {
                    self.failures = 0
                    return self.look()
                }
                self.failures += 1
                self.again(in: 3) { $0.openDoor() }
            }
        }
    }

    private func failed(_ error: Error?, then retry: @escaping (Party) -> Void) {
        if let error { print("[party] looking for \(code): \(error)") }
        failures += 1
        // A friend gives up on the clock - see tick.
        guard !hosting || failures < 8 else {
            return end("Couldn't reach Game Center. Check your internet and try again.")
        }
        again(in: 3, retry)
    }

    /// Does something in a moment, unless something else has been asked since.
    private func again(in seconds: TimeInterval, _ act: @escaping (Party) -> Void) {
        let question = self.question
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self, self.question == question, self.stage != .none else { return }
            act(self)
        }
    }

    /// Every second. The host says who is in, match or no match, so that nobody
    /// can miss it; a friend says hello until they are on that list.
    private func tick() {
        if hosting { return tellRoom() }
        guard stage == .lobby || stage == .joining else { return }
        if line == nil {
            if Date().timeIntervalSince(lookingSince) > Party.patience {
                end("Couldn't find that party. Check the code, and that you both have the same version of Skirmish.")
            }
        } else if Date().timeIntervalSince(roomHeard) > Party.silence {
            if stage == .lobby { loseHost() } else { look() }
        } else if !members.contains(where: { $0.id == id }) {
            tell(Note(kind: .hello, person: me(at: 1)))
        }
    }

    // MARK: - Talking

    /// The first byte of everything sent: about the party, or a match's.
    private enum Kind { static let note: UInt8 = 0, match: UInt8 = 1 }

    private struct Note: Codable {
        enum Kind: String, Codable { case hello, room, bye }
        enum Why: String, Codable { case left, closed, full, started }
        var kind: Kind
        var person: Member?
        var room: [Member]?
        var why: Why?
    }

    /// A match's: to one friend, or to everybody (nil). A friend's go to the host.
    func send(_ bytes: [UInt8], to place: Int?) {
        let to: [GKPlayer]
        if let place {
            to = members.filter { $0.place == place }.compactMap { phones[$0.id] }
        } else {
            to = Array(phones.values)
        }
        line?.send([Kind.match] + bytes, to: to)
    }

    /// To everybody on the line, or to one.
    private func tell(_ note: Note, only player: GKPlayer? = nil) {
        guard let line, let data = try? JSONEncoder().encode(note) else { return }
        line.send([Kind.note] + data, to: player.map { [$0] } ?? line.match.players)
    }

    private func tellRoom() { tell(Note(kind: .room, room: members)) }

    private func took(_ data: Data, from player: GKPlayer) {
        guard data.count > 1, let kind = data.first else { return }
        guard kind == Kind.note else {
            // Only from people in the party.
            guard let id = phones.first(where: { $0.value == player })?.key,
                  let place = members.first(where: { $0.id == id })?.place else { return }
            waiting.append((Array(data.dropFirst()), place))
            return deliver()
        }
        guard let note = try? JSONDecoder().decode(Note.self, from: data.dropFirst()) else { return }
        switch note.kind {
        case .hello:
            if hosting, let person = note.person { welcome(person, on: player) }
        case .room:
            guard !hosting, let room = note.room, let host = room.first(where: { $0.place == 0 }) else { return }
            roomHeard = Date()
            phones = [host.id: player]
            let shown = room.map { Member(id: $0.id, place: $0.place, name: Party.shown($0.name), level: $0.level) }
            let isIn = shown.contains { $0.id == id }
            guard members != shown || (isIn && stage == .joining) else { return }
            members = shown
            if isIn, stage == .joining { stage = .lobby }
            onChange?()
        case .bye:
            if hosting { return dropped(player) }
            // From the host, or from the phone that would have been.
            guard note.why != .left else { return }
            end(Party.words(for: note.why))
        }
    }

    /// The host's: somebody is at the door.
    private func welcome(_ person: Member, on player: GKPlayer) {
        if members.contains(where: { $0.id == person.id }) {
            phones[person.id] = player
            return
        }
        guard stage == .lobby else { return tell(Note(kind: .bye, why: .started), only: player) }
        guard let free = (1..<PartyRules.mostPlayers).first(where: { !friends.contains($0) }) else {
            return tell(Note(kind: .bye, why: .full), only: player)
        }
        phones[person.id] = player
        members.append(Member(id: person.id, place: free, name: Party.shown(person.name),
                              level: max(1, min(999, person.level))))
        members.sort { $0.place < $1.place }
        tellRoom()
        onChange?()
    }

    /// Somebody's line has gone for good, or they said goodbye.
    private func dropped(_ player: GKPlayer?) {
        guard hosting else {
            // Only the host matters to a friend. No player is this phone's own.
            if player == nil || phones.values.contains(where: { $0 == player }) { loseHost() }
            return
        }
        let gone = player == nil ? Array(phones.keys) : phones.filter { $0.value == player }.map(\.key)
        if player == nil {
            line?.close()
            line = nil
        }
        guard !gone.isEmpty || player == nil else { return }
        for id in gone { phones[id] = nil }
        members.removeAll { gone.contains($0.id) }
        if stage == .lobby {
            tellRoom()
            openDoor()
        }
        onChange?()
    }

    private var waiting: [(bytes: [UInt8], place: Int)] = []

    /// Hands on what has arrived, in order, as far as anybody is listening. The
    /// map waits for a screen that can start a match, and what follows it for
    /// that match.
    private func deliver() {
        while let next = waiting.first {
            if next.bytes.first == PartyKind.start.rawValue {
                guard let onStart else { return }
                waiting.removeFirst()
                guard let start = try? Wire.unpack(PartyStart.self, from: Array(next.bytes.dropFirst())) else { continue }
                // Whatever was listening was for the last match.
                onPacket = nil
                onStart(start)
            } else {
                guard let onPacket else {
                    // Nobody will want more than this.
                    if waiting.count > 2000 { waiting.removeFirst(waiting.count - 2000) }
                    return
                }
                waiting.removeFirst()
                onPacket(next.bytes, next.place)
            }
        }
    }

    // MARK: - Words

    /// A name as friends see it. "You" is what somebody is called who has not
    /// picked one, which is no use to anybody else.
    static func shown(_ name: String) -> String {
        let clean = PlayerNames.clean(name)
        return clean == PlayerNames.defaultName ? "Player" : clean
    }

    private func end(_ words: String) {
        reset()
        farewell = words
        onChange?()
        onEnd?(words)
    }

    private static func words(for why: Note.Why?) -> String {
        switch why {
        case .full?:    return "That party is full."
        case .started?: return "That party is in the middle of a match. Try again when it's finished."
        case .closed?:  return "The host left, so the party has ended."
        case .left?, nil: return "The party has ended."
        }
    }
}

/// One of Game Center's matches, which is only a line between phones. Hands on
/// what comes down it on the main thread, whichever thread that came in on.
private nonisolated final class PartyLine: NSObject, GKMatchDelegate, @unchecked Sendable {

    let match: GKMatch
    var onData: ((Data, GKPlayer) -> Void)?
    /// Somebody's line went, or this phone's own (nil).
    var onDrop: ((GKPlayer?) -> Void)?

    init(_ match: GKMatch) {
        self.match = match
        super.init()
        match.delegate = self
    }

    /// Everything goes the careful way: sent again until it gets there, and in
    /// order, which is what PartyHost and PartyGuest count on.
    func send(_ bytes: [UInt8], to players: [GKPlayer]) {
        guard !players.isEmpty else { return }
        try? match.send(Data(bytes), to: players, dataMode: .reliable)
    }

    func close(after wait: TimeInterval = 0) {
        onData = nil
        onDrop = nil
        let match = self.match
        guard wait > 0 else {
            match.delegate = nil
            match.disconnect()
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + wait) {
            match.delegate = nil
            match.disconnect()
        }
    }

    func match(_ match: GKMatch, didReceive data: Data, fromRemotePlayer player: GKPlayer) {
        DispatchQueue.main.async { self.onData?(data, player) }
    }

    func match(_ match: GKMatch, player: GKPlayer, didChange state: GKPlayerConnectionState) {
        guard state == .disconnected else { return }
        DispatchQueue.main.async { self.onDrop?(player) }
    }

    func match(_ match: GKMatch, didFailWithError error: Error?) {
        DispatchQueue.main.async { self.onDrop?(nil) }
    }
}
