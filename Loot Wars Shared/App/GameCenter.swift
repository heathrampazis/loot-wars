//
//  GameCenter.swift
//  Skirmish
//
//  Signing in to Game Center (Dec 2026), which party mode goes through. Only
//  asked for when somebody opens a party: playing alone needs nothing.
//

import GameKit
import UIKit

enum GameCenter {

    /// What to do once the player has signed in, or has not.
    private static var waiting: ((_ trouble: String?) -> Void)?

    /// Signs in, showing Apple's own screen if it is needed. `done` is told what
    /// went wrong, in words for the player, or nil.
    static func signIn(then done: @escaping (_ trouble: String?) -> Void) {
        guard !GKLocalPlayer.local.isAuthenticated else { return done(trouble(after: nil)) }
        waiting = done
        GKLocalPlayer.local.authenticateHandler = { screen, error in
            DispatchQueue.main.async {
                // Asked again whenever the game comes back to the front: only
                // of any interest while somebody is waiting on it.
                guard waiting != nil else { return }
                if let screen {
                    top?.present(screen, animated: true)
                } else {
                    let done = waiting
                    waiting = nil
                    done?(trouble(after: error))
                }
            }
        }
    }

    private static func trouble(after error: Error?) -> String? {
        let player = GKLocalPlayer.local
        if player.isAuthenticated {
            return player.isMultiplayerGamingRestricted
                ? "Multiplayer games are turned off on this iPhone. You can change it in Settings > Screen Time."
                : nil
        }
        if let error { print("[party] Game Center sign-in: \(error)") }
        if (error as? GKError)?.code == .gameUnrecognized {
            return "Game Center doesn't know this game yet. Try again later."
        }
        return "Sign in to Game Center to play with friends. You'll find it in the Settings app."
    }

    /// Whatever is on top of the screen, to show Apple's over.
    private static var top: UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        var screen = scenes.flatMap(\.windows).first(where: \.isKeyWindow)?.rootViewController
        while let over = screen?.presentedViewController { screen = over }
        return screen
    }
}
