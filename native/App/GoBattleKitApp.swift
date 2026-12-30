import SwiftUI

@main
struct GoBattleKitApp: App {
    @State private var model: AppModel

    init() {
        #if DEBUG
        _model = State(initialValue: AppModel(environment: Harness.environment))
        #else
        _model = State(initialValue: AppModel(environment: .live))
        #endif
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .environment(\.dives, model.diveProvider)
                #if DEBUG
                .task { await Harness.run(model) }
                #endif
        }
    }
}
