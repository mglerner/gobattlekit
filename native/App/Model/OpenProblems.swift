import BattleCore
import Foundation

/// What to say if not all of the user's data could be read at launch.
enum DataLoss {
    /// The last save was damaged or missing.
    case lastSave
    case everything

    init?(_ opening: UserDataStore.Opening) {
        switch opening {
        case .empty, .normal: return nil
        case .previousVersion: self = .lastSave
        case .lost: self = .everything
        }
    }

    var text: String {
        switch self {
        case .lastSave: "The last thing that was saved could not be read, so you have your data as it was before that. Your last change may be missing."
        case .everything: "Your Pokemon, targets and settings could not be read. The damaged files were set aside on this phone, not deleted, and you start with an empty Box. If you have an export, you can bring it back in Settings, under Export and import."
        }
    }
}

/// Why the app could not open, in whole sentences.
func openFailureText(_ error: any Error) -> String {
    switch error {
    case UserDataStore.StoreError.newerSchema: "The data was saved by a newer version of this app. Update the app, then open it again."
    case is GameData.Unreadable, is DecodingError: "A file that comes with the app is missing or damaged. Your own data is not affected. An update of the app should bring it back."
    case let error as CocoaError where error.code == .fileWriteOutOfSpace: "There is no space left on this phone. Free some, then try again."
    default: "The phone did not let the app read or write its files. This can happen right after a restart, before the phone is unlocked. Try again in a moment."
    }
}
