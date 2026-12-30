@testable import BattleCore
import Foundation
import Testing

@Suite struct PreferencesTests {
    @Test func dataFromBeforeOfflineOnlyAndPlayStillReads() throws {
        let old = #"{"showGeneratedTargets":true,"skippedIntros":[],"selectedLeague":"great","bestBuddy":false}"#
        let read = try JSONDecoder().decode(Preferences.self, from: Data(old.utf8))
        #expect(read == Preferences() && !read.offlineOnly && read.play == .pogodives)
    }

    @Test func offlineOnlyAndPlayAreKept() throws {
        var preferences = Preferences()
        preferences.offlineOnly = true
        preferences.play = .pvpoke
        var read = try JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences))
        #expect(read == preferences && read.offlineOnly && read.play == .pvpoke)
        read.offlineOnly = false
        read.play = .pogodives
        #expect(read == Preferences())
    }

    @Test func theAskSwitchIsOnUntilTurnedOff() throws {
        var preferences = Preferences()
        #expect(preferences.asksModel)
        preferences.asksModel = false
        #expect(try !JSONDecoder().decode(Preferences.self, from: JSONEncoder().encode(preferences)).asksModel)
        preferences.asksModel = true
        #expect(preferences == Preferences())
    }
}
