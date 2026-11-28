// Personal "Wind Waker HD" edition of EspressU.
//
// This build is meant for one game, played from your own dump. It ships no game files. Turn
// `isEnabled` off to get the normal multi-game EspressU back.

import Foundation

enum SingleGameEdition {
    /// Master switch for the one-game behaviour.
    static let isEnabled = true

    /// Base title IDs of The Legend of Zelda: The Wind Waker HD (USA and Europe).
    private static let baseTitleIds: Set<UInt64> = [0x0005_0000_1014_3500, 0x0005_0000_1014_3600]

    /// True when `game` is the one game this edition plays. Falls back to the title text when the
    /// title ID is not known yet, so a fresh import is never hidden by mistake.
    static func allows(_ game: GameMetadata) -> Bool {
        guard isEnabled else { return true }
        if let titleId = game.titleId, baseTitleIds.contains(cemu_bridge_derive_base_title_id(titleId)) {
            return true
        }
        let names = [game.title, game.displayTitle ?? ""]
        return names.contains { $0.range(of: "wind waker", options: .caseInsensitive) != nil }
    }

    /// Lets the app start the game by itself once per launch, and never again until the app is reopened.
    private final class OnceFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var used = false

        func take() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            if used { return false }
            used = true
            return true
        }
    }

    private static let autoLaunchFlag = OnceFlag()

    /// Returns true the first time it is called in a run of the app.
    static func takeAutoLaunch() -> Bool { autoLaunchFlag.take() }
}
