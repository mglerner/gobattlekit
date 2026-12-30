import BattleCore
import Foundation
import Testing

@Suite struct OpenProblemsTests {
    @Test func onlyALossIsSaid() {
        #expect(DataLoss(.empty) == nil && DataLoss(.normal) == nil)
        #expect(DataLoss(.previousVersion)?.text.contains("Your last change may be missing.") == true)
        #expect(DataLoss(.lost)?.text.contains("not deleted") == true)
    }

    /// Sentences, never the name of an error.
    @Test func failuresAreSentences() {
        #expect(openFailureText(UserDataStore.StoreError.newerSchema(3)).hasPrefix("The data was saved by a newer version of this app."))
        #expect(openFailureText(GameData.Unreadable(file: "gamemaster")).hasPrefix("A file that comes with the app"))
        #expect(openFailureText(CocoaError(.fileWriteOutOfSpace)).hasPrefix("There is no space left"))
        for error in [CocoaError(.fileReadNoPermission), UserDataStore.StoreError.newerSchema(3), GameData.Unreadable(file: "x")] as [any Error] {
            let text = openFailureText(error)
            #expect(text.hasSuffix(".") && !text.contains("(") && !text.contains("Error"))
        }
    }
}
