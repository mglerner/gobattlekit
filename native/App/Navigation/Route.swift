import BattleCore

enum AppTab: String, Hashable, CaseIterable { case box, targets, practice, search }

/// Screens pushed on a tab's stack. Any of them can be pushed on any tab.
enum Route: Hashable {
    case pokemon(SpeciesID)
    /// Which copies of its whole line to keep, over all leagues.
    case keep(SpeciesID)
    /// What is in the box and where it came from.
    case entries
    case target(TargetRef)
    case compare(CompareRequest)
    /// How far the user is with each of the top 100 of the league.
    case wall

    /// Then it has no picker of a league.
    var isAboutAllLeagues: Bool { if case .keep = self { true } else { false } }
}

/// One at a time, over whatever tab is showing.
enum Sheet: Hashable, Identifiable {
    /// Opened at once at a page, if there is one.
    case settings(SettingsPage?)
    case check(CheckRequest)
    case importSummary
    case oldApp(OldAppPage)
    case targetEditor(TargetEditorStart)
    /// With text to read, if there is some already.
    case targetImport(String)
    case ask(AskRequest)

    var id: Self { self }

    /// Whether closing it would lose something: what the user entered, or a question.
    var holdsInput: Bool {
        switch self {
        case .check, .targetEditor, .targetImport, .oldApp(.question): true
        case .settings, .importSummary, .oldApp(.receipt), .oldApp(.unreadable), .ask: false
        }
    }
}

/// A place in the app as text: `-route pokemon:azumarill` on launch.
enum Destination: Hashable {
    case tab(AppTab)
    case push(AppTab, [Route])
    case sheet(Sheet)
    case quiz(QuizRequest)
    /// The targets tab with a filter.
    case targets(TargetFilter)
    case search(String)

    /// "name" or "name:argument"; nil if it is not one of them. The list is in native/CLAUDE.md.
    init?(_ text: String) {
        if let place = Self.targetsPlace(text) {
            self = place
            return
        }
        let parts = text.split(separator: ":", maxSplits: 1).map(String.init)
        switch (parts.first, parts.count > 1 ? parts[1] : nil) {
        case ("pokemon", let id?): self = .push(.box, [.pokemon(SpeciesID(rawValue: id))])
        case ("keep", let id?): self = .push(.box, [.pokemon(SpeciesID(rawValue: id)), .keep(SpeciesID(rawValue: id))])
        case ("compare", let copies?):
            guard let request = CompareRequest(copies) else { return nil }
            self = .push(.box, [.pokemon(request.species), .compare(request)])
        case ("settings", nil): self = .sheet(.settings(nil))
        case ("quiz", let name?):
            if name == "team" {
                self = .quiz(QuizRequest(kind: .team))
            } else {
                guard let drill = Round.Drill(rawValue: name) else { return nil }
                self = .quiz(QuizRequest(kind: .drill(drill)))
            }
        case ("wall", nil): self = .push(.practice, [.wall])
        case ("entries", nil): self = .push(.box, [.entries])
        case ("check", let pin): self = .sheet(.check(CheckRequest(pin ?? "")))
        case ("import", nil): self = .sheet(.importSummary)
        case ("receipt", nil): self = .sheet(.oldApp(.receipt))
        case ("unreadable", nil): self = .sheet(.oldApp(.unreadable))
        case ("oldapp", nil): self = .sheet(.oldApp(.question))
        case ("settings", let page?):
            guard let page = SettingsPage(page) else { return nil }
            self = .sheet(.settings(page))
        case ("ask", let text?): self = .sheet(.ask(AskRequest(text)))
        case ("search", let text?): self = .search(text)
        case (let name?, nil):
            guard let tab = AppTab(rawValue: name) else { return nil }
            self = .tab(tab)
        default: return nil
        }
    }
}
