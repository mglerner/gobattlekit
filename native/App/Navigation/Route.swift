import BattleCore

enum AppTab: String, Hashable, CaseIterable { case box, targets, practice, search }

/// Screens pushed on a tab's stack. Any of them can be pushed on any tab.
enum Route: Hashable {
    case pokemon(SpeciesID)
    case target(TargetRef)
}

/// One at a time, over whatever tab is showing.
enum Sheet: Hashable, Identifiable {
    case settings
    case targetEditor(TargetEditorStart)
    /// With text to read, if there is some already.
    case targetImport(String)

    var id: Self { self }
}

/// A place in the app as text: `-route pokemon:azumarill` on launch.
enum Destination: Hashable {
    case tab(AppTab)
    case push(AppTab, [Route])
    case sheet(Sheet)
    /// The targets tab with a filter.
    case targets(TargetFilter)

    /// "name" or "name:argument"; nil if it is not one of them. The list is in native/CLAUDE.md.
    init?(_ text: String) {
        if let place = Self.targetsPlace(text) {
            self = place
            return
        }
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case ("pokemon", let id?): self = .push(.box, [.pokemon(SpeciesID(rawValue: id))])
        case ("settings", nil): self = .sheet(.settings)
        case (let name?, nil):
            guard let tab = AppTab(rawValue: name) else { return nil }
            self = .tab(tab)
        default: return nil
        }
    }
}
