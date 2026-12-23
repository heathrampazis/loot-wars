//
//  PartyServer.swift
//  Skirmish
//
//  Where the party server lives (Dec 2026). Setting it up is a one-off - the
//  steps are in party-server/README.md - and the address it gives you goes here.
//

import Foundation

enum PartyServer {

    /// For example "https://skirmish-party.yourname.workers.dev", with no slash
    /// on the end. Empty: the Party button says party mode is not ready yet.
    static let address = ""

    static var isSetUp: Bool { !address.isEmpty }

    static var newParty: URL? { URL(string: address + "/new") }

    /// The line to a party, saying who is on it.
    static func line(to code: String, id: String, name: String, level: Int, key: String?) -> URL? {
        guard var parts = URLComponents(string: address + "/party/" + code) else { return nil }
        parts.scheme = parts.scheme == "http" ? "ws" : "wss"
        parts.queryItems = [
            URLQueryItem(name: "id", value: id),
            URLQueryItem(name: "name", value: name),
            URLQueryItem(name: "level", value: String(level)),
            URLQueryItem(name: "v", value: String(PartyRules.version))
        ]
        if let key { parts.queryItems?.append(URLQueryItem(name: "key", value: key)) }
        return parts.url
    }
}
