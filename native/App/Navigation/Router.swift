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

/// Where an alert or a notice has to be to be seen: one of the tabs cannot show over a sheet.
enum Layer { case tabs, sheet, quiz }

/// What is on screen. The only place that knows.
@MainActor @Observable
final class Router {
    var tab = AppTab.box
    private var paths: [AppTab: [PathEntry]] = [:]
    var sheet: Sheet?
    /// Covers everything until the user closes it. `go` leaves it alone.
    var quiz: QuizRequest?
    /// A sheet or a quiz is on screen, also while it is on its way out: what is presented then gets lost.
    var isCovered = false
    let targets = TargetsState()
    /// What is typed in the search tab.
    var searchText = ""

    /// Nil for the moment that a cover takes to go.
    var top: Layer? { quiz != nil ? .quiz : sheet != nil ? .sheet : isCovered ? nil : .tabs }

    /// Call when a cover is gone. Another may have taken its place.
    func didUncover() { isCovered = sheet != nil || quiz != nil }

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
