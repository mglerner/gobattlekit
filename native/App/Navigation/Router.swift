import Observation
import SwiftUI

/// Where a zoom starts: a view marked with `zoomSource`.
struct ZoomSource: Hashable {
    let id: String
    let namespace: Namespace.ID
}

/// One pushed screen.
struct PathEntry: Hashable {
    let route: Route
    var zoom: ZoomSource?
}

/// What is on screen. The only place that knows.
@MainActor @Observable
final class Router {
    var tab = AppTab.box
    private var paths: [AppTab: [PathEntry]] = [:]
    var sheet: Sheet?
    /// Covers everything until the user closes it. `go` leaves it alone.
    var quiz: QuizRequest?
    let targets = TargetsState()
    /// What is typed in the search tab.
    var searchText = ""

    func path(_ tab: AppTab) -> Binding<[PathEntry]> {
        Binding { self.paths[tab, default: []] } set: { new in
            // The second tap of a double tap on a row is not a wish for a second page.
            let isRepeat = new.count > 1 && new[new.count - 1].route == new[new.count - 2].route
            self.paths[tab] = isRepeat ? new.dropLast() : new
        }
    }

    /// Goes to a place from anywhere, closing a sheet that covers it.
    func go(_ destination: Destination) {
        sheet = nil
        switch destination {
        case .tab(let tab): self.tab = tab
        case .push(let tab, let routes):
            self.tab = tab
            paths[tab] = routes.map { PathEntry(route: $0) }
        case .sheet(let sheet): self.sheet = sheet
        case .quiz(let request):
            tab = .practice
            quiz = request
        case .targets(let filter):
            tab = .targets
            targets.filter = filter
        case .search(let text): (tab, searchText) = (.search, text)
        }
    }
}
