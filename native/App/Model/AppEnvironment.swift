import BattleCore
import Foundation

/// Where the user's data comes from, so that a fixture can stand in for it.
struct AppEnvironment: Sendable {
    /// The folder of the `UserDataStore`.
    var folder: @Sendable () -> URL
    /// Where the Python app kept its files, and where iOS puts files that other apps share.
    var documents: @Sendable () -> URL = { .documentsDirectory }
    /// Runs once, before the data is first read.
    var prepare: @Sendable (UserDataStore) async throws -> Void
    var downloads = DownloadEnvironment.none
    /// The day that practice counts for, by the phone's clock.
    var today: @Sendable () -> PracticeDay = { PracticeDay(.now, in: .current) }

    static let live = AppEnvironment(folder: { URL.applicationSupportDirectory.appending(path: "GoBattleKit") },
                                     prepare: { _ in }, downloads: .live)
}

/// The app's name as the user sees it. It comes from Config/App.xcconfig: never write it out.
let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? ProcessInfo.processInfo.processName
