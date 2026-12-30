import BattleCore
import BattleUI
import SwiftUI

/// Every target of the league, by species: the user's own, the simulated ones and those written by hand.
struct TargetsScreen: View {
    @Environment(AppModel.self) private var model
    /// Nil until it is worked out for the first time.
    @State private var targets: [LibraryTarget]?
    @State private var shown: League?
    @State private var search = ""

    private struct Request: Equatable {
        let own: [UserTarget]
        let preferences: Preferences
        /// For new game data.
        let results: UUID?
    }

    var body: some View {
        Group {
            if let targets, let shown {
                TargetList(league: shown, targets: targets, search: search.trimmingCharacters(in: .whitespaces))
            } else {
                Color.canvas
            }
        }
        .screenBackground(model.league.accent)
        .navigationTitle("Targets")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Pokemon or target name")
        .autocorrectionDisabled()
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu("Add a target", systemImage: "plus") { AddButtons() }.accessibilityIdentifier("targets.add")
            }
        }
        .accessibilityIdentifier("targets")
        .holdsReadiness(while: targets == nil || shown != model.league)
        .task(id: Request(own: model.data.targets, preferences: model.data.preferences, results: model.results?.id)) {
            guard let library = model.targetLibrary else { return }
            let league = model.league
            let targets = await Task.detached { library.targets(in: league) }.value
            guard !Task.isCancelled else { return }
            (self.targets, shown) = (targets, league)
        }
    }
}

private struct AddButtons: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("New target", systemImage: "square.and.pencil") { model.router.sheet = .targetEditor(.new(species: nil)) }
            .accessibilityIdentifier("targets.new")
        Button("Import", systemImage: "square.and.arrow.down") { model.router.sheet = .targetImport("") }
            .accessibilityIdentifier("targets.import")
    }
}

private struct TargetList: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var type
    let league: League
    let targets: [LibraryTarget]
    let search: String

    private struct Group: Identifiable {
        let species: String
        var targets: [LibraryTarget]
        let copies: Int
        var id: String { species }
    }

    private var filter: TargetFilter { model.router.targets.filter }
    private var isSimulatedOff: Bool { !model.data.preferences.showGeneratedTargets }

    var body: some View {
        let ofFilter = targets.filter(filter.includes)
        let found = search.isEmpty ? ofFilter : ofFilter.filter {
            $0.speciesName.localizedStandardContains(search) || $0.checked.name.localizedStandardContains(search)
        }
        let groups = groups(found), met = met(ofFilter), owned = groups.filter { $0.copies > 0 }, others = groups.filter { $0.copies == 0 }
        List {
            Rows {
                Section {
                    picker.listRowBackground(Color.clear).listRowInsets(.horizontal, 0)
                }
                .listRowSeparator(.hidden)
                Section {
                    if ofFilter.isEmpty { empty } else { summary(ofFilter) }
                } footer: {
                    if let reach = reach(ofFilter) { Text(reach).typeRole(.note).foregroundStyle(.inkSoft).accessibilityIdentifier("targets.reach") }
                }
                .listRowSeparator(.hidden)
                if isSimulatedOff || filter == .simulated { Section { simulatedSwitch }.listRowSeparator(.hidden) }
                sections(owned, met, title: "In your Box")
                sections(others, met, title: owned.isEmpty ? nil : "Others")
                if found.isEmpty && !ofFilter.isEmpty {
                    Text("No target here matches \"\(search)\".").typeRole(.body).foregroundStyle(.ink)
                        .listRowSeparator(.hidden)
                        .accessibilityIdentifier("targets.nomatch")
                }
                if filter == .mine, search.isEmpty, let text = model.setAsideText { setAside(text) }
            }
        }
        .groupedLook(league.accent)
        .listSectionSpacing(Spacing.m)
    }

    /// - Parameter title: Over the first of them.
    private func sections(_ groups: [Group], _ met: TargetsMet?, title: String?) -> some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.targets) { target in
                    RouteLink(route: .target(target.ref)) { TargetRow(target: target, met: met?.sentence(target.ref), saysOrigin: filter == .all) }
                        .accessibilityIdentifier("targets.row.\(group.species).\(target.checked.name)")
                        .swipeActions { if case .mine(let uid) = target.ref { ownActions(uid) } }
                        .contextMenu { TargetActions(target: target) }
                }
            } header: {
                VStack(alignment: .leading, spacing: Spacing.m) {
                    if let title, group.id == groups.first?.id { Text(title).typeRole(.section).foregroundStyle(.ink) }
                    HStack(spacing: Spacing.s) {
                        if let types = group.targets.first?.species?.types, !type.isAccessibilitySize { TypeTile(types, size: 30) }
                        Text(group.species).typeRole(.rowName).foregroundStyle(.ink)
                        if group.copies > 0 {
                            Spacer(minLength: 0)
                            Text(group.copies == 1 ? "1 copy" : "\(group.copies) copies").typeRole(.note).foregroundStyle(.inkSoft)
                        }
                    }
                }
                .textCase(nil)
                .accessibilityElement(children: .combine)
            }
        }
    }

    private func groups(_ targets: [LibraryTarget]) -> [Group] {
        let copies = Dictionary((model.results?.box.all ?? []).map { ($0.id, $0.copies.count) }, uniquingKeysWith: { first, _ in first })
        return targets.reduce(into: []) { groups, target in
            if groups.last?.species == target.speciesName {
                groups[groups.count - 1].targets.append(target)
            } else {
                groups.append(Group(species: target.speciesName, targets: [target], copies: target.species.flatMap { copies[$0.id] } ?? 0))
            }
        }
    }

    // MARK: The top

    @ViewBuilder private var picker: some View {
        let picker = Picker("Show", selection: Bindable(model.router.targets).filter) {
            ForEach(TargetFilter.allCases, id: \.self) { Text($0.label).tag($0) }
        }
        .accessibilityIdentifier("targets.filter")
        // Segments do not grow with the text size.
        if type.isAccessibilitySize { picker.pickerStyle(.menu).typeRole(.body) } else { picker.pickerStyle(.segmented).labelsHidden() }
    }

    private func summary(_ targets: [LibraryTarget]) -> some View {
        let count = "\(targets.count) \(targets.count == 1 ? "target" : "targets") for \(Set(targets.map(\.speciesName)).count) Pokemon in \(league.label) League"
        let met = met(targets), notes = [met == nil ? nil : count, met?.doubt].compactMap(\.self)
        return HStack(spacing: Spacing.l) {
            if let met, !type.isAccessibilitySize {
                Ring(met.share, tint: .gold, line: 9) { Image(systemName: "scope").font(.system(size: 26, weight: .bold)) }
                    .frame(width: 78, height: 78)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(met?.figure ?? "\(targets.count)").typeRole(.hero)
                Text((met?.text ?? String(count.drop { $0 != " " }.dropFirst())).tidy).typeRole(.rowName)
                ForEach(notes, id: \.self) { Text($0.tidy).typeRole(.detail) }
            }
        }
        .heroCard(.hero(league), symbol: met == nil ? "scope" : nil)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(([met.map { "\($0.figure) \($0.text)" } ?? count] + notes).map { $0 + "." }.joined(separator: " "))
        .accessibilityIdentifier("targets.summary")
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
    }

    /// Nil without a Pokemon to check.
    private func met(_ targets: [LibraryTarget]) -> TargetsMet? {
        guard let box = model.results?.box, box.league == league, box.copyCount > 0 else { return nil }
        let met = TargetsMet(targets, in: box)
        return met.checkable == 0 ? nil : met
    }

    /// How far out of reach the simulated ones are, counted from the same numbers as in the rows.
    private func reach(_ targets: [LibraryTarget]) -> String? {
        let counts = targets.filter { $0.label?.tier == .strict }.compactMap(\.qualifying)
        guard filter != .mine, !counts.isEmpty else { return nil }
        let few = counts.count { $0 <= 10 }
        let date = targets.lazy.compactMap { $0.checked.provenance == .generated ? $0.checked.vintage?.blobDate : nil }.first
        return "\(few) of the \(counts.count) strict stat floors are met by 10 or fewer of the 4096 IV spreads. Expect most of your copies to miss them."
            + (date.map { " Simulated \(dateText($0))\(model.outdatedTargets(in: league) == nil ? "" : ", from older game data than the app now uses")." } ?? "")
    }

    private var simulatedSwitch: some View {
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Toggle("Use simulated targets", isOn: Binding { !isSimulatedOff } set: { value in
                Task { await model.change { $0.preferences.showGeneratedTargets = value } }
            })
            .typeRole(.body)
            .accessibilityIdentifier("targets.simulated")
            Text(isSimulatedOff ? "Off: they are not listed, checked or counted anywhere in the app."
                : "Off also takes them out of the Box and every count.")
                .typeRole(.detail).foregroundStyle(.inkSoft)
        }
    }

    private var empty: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            VStack(alignment: .leading, spacing: Spacing.s) {
                switch filter {
                case .mine:
                    emptyTitle("What must your Pokemon have?")
                    Text("You have no targets of your own in \(league.label) League. \(elsewhere ?? "")").typeRole(.body)
                case .simulated where isSimulatedOff: emptyTitle("Simulated targets are off")
                case .simulated:
                    emptyTitle("No simulated targets in \(league.label) League")
                    Text("The simulations that come with this app are for Great League.").typeRole(.body)
                case .handwritten:
                    emptyTitle("No hand-picked targets in \(league.label) League")
                    Text("Those that come with the app are for Ultra and Master League.").typeRole(.body)
                case .all: emptyTitle("No targets in \(league.label) League")
                }
            }
            .heroCard(.hero(league), symbol: "scope")
            if filter == .mine {
                VStack(alignment: .leading, spacing: Spacing.m) { emptyButtons }
                VStack(alignment: .leading, spacing: Spacing.m) {
                    Text("A target says what a Pokemon needs, such as Defense 137.50 or more. Your copies are then checked against it, next to the targets that come with the app.")
                        .foregroundStyle(.ink)
                    Text("To import: \"Copy for IV scanner\" on pogodives.com copies targets, and so does Share in this app. To start from a target that is here already, open it and copy it to your own.")
                        .foregroundStyle(.inkSoft)
                }
                .typeRole(.body)
                .card()
            }
        }
        .listRowBackground(Color.clear).listRowInsets(EdgeInsets())
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("targets.empty.\(filter.rawValue)")
    }

    private func emptyTitle(_ text: String) -> some View { Text(text).typeRole(.hero).accessibilityAddTraits(.isHeader) }

    /// "You have 1 in Ultra League."
    private var elsewhere: String? {
        let counts = League.allCases.map { league in (league, model.data.targets.count { $0.league == league }) }.filter { $0.1 > 0 }
        return counts.isEmpty ? nil : "You have " + counts.map { "\($0.1) in \($0.0.label) League" }.joined(separator: " and ") + "."
    }

    @ViewBuilder private var emptyButtons: some View {
        Button("New target") { model.router.sheet = .targetEditor(.new(species: nil)) }
            .accessibilityIdentifier("targets.empty.new")
            .buttonStyle(.solid)
        Button("Import") { model.router.sheet = .targetImport("") }
            .accessibilityIdentifier("targets.empty.import")
            .buttonStyle(.outlined)
    }

    // MARK: Rows

    /// Of any league: some have none that is known.
    private func setAside(_ text: String) -> some View {
        Section {
            Button { model.router.sheet = .oldApp(.unreadable) } label: {
                HStack(spacing: Spacing.s) { LinkText(title: "Set aside from the older app", detail: text) }
                .frame(minHeight: minimumTouchSize)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("targets.setaside")
        }
    }

    @ViewBuilder private func ownActions(_ uid: UUID) -> some View {
        Button("Delete", systemImage: "trash", role: .destructive) { Task { await model.deleteTarget(uid) } }
        Button("Edit", systemImage: "pencil") { model.router.sheet = .targetEditor(.edit(uid)) }.tint(.inkSoft)
    }
}

private struct TargetRow: View {
    let target: LibraryTarget
    /// Which of the user's copies meet it, if any does.
    let met: String?
    /// Not where the filter says it.
    let saysOrigin: Bool

    private var name: some View { Text(target.checked.name).typeRole(.rowName).foregroundStyle(.ink) }

    /// The date of the simulated ones is over the list and on their pages.
    private var origin: String {
        switch target.checked.provenance {
        case .generated: "Simulated"
        case .expert: "Hand-picked"
        case .user: "Your own"
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let pills = target.checked.pills {
                let pills = StatPills(pills, spoken: target.checked.asks)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.s) {
                        name
                        Spacer(minLength: 0)
                        pills
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        name
                        pills
                    }
                }
            } else {
                name
                Text(target.checked.asks).typeRole(.detail).foregroundStyle(.ink)
            }
            let facts = [saysOrigin ? origin + "." : nil, target.rarity].compactMap(\.self)
            if !facts.isEmpty { Text(facts.joined(separator: " ")).typeRole(.note).foregroundStyle(.inkSoft) }
            if let met {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    VerdictMark(.met, size: 14).alignmentGuide(.firstTextBaseline) { $0[.bottom] - 2 }
                    Text(met).typeRole(.detail).foregroundStyle(.ink)
                }
            }
            if let disuse = target.disuse { Text(disuse).typeRole(.detail).foregroundStyle(.ink) }
            if let warning = target.warning { Text(warning).typeRole(.note).foregroundStyle(.inkSoft) }
        }
        .padding(.vertical, Spacing.xs)
        .frame(maxWidth: .infinity, minHeight: minimumTouchSize, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// What can be done with a target, for menus.
struct TargetActions: View {
    @Environment(AppModel.self) private var model
    let target: LibraryTarget
    /// Runs after a deletion.
    var didDelete: () -> Void = {}

    var body: some View {
        if case .mine(let uid) = target.ref {
            Button("Edit", systemImage: "pencil") { model.router.sheet = .targetEditor(.edit(uid)) }
                .accessibilityIdentifier("target.edit")
        }
        Button(target.isMine ? "Duplicate" : "Copy to my targets", systemImage: "plus.square.on.square") {
            model.router.sheet = .targetEditor(.copy(target.ref))
        }
        .accessibilityIdentifier("target.copy")
        if let shared = target.shared {
            ShareLink(item: shared.text, subject: Text(shared.name)) { Label("Share", systemImage: "square.and.arrow.up") }
                .accessibilityIdentifier("target.share")
        }
        if case .mine(let uid) = target.ref {
            Button("Delete", systemImage: "trash", role: .destructive) {
                Task {
                    await model.deleteTarget(uid)
                    didDelete()
                }
            }
            .accessibilityIdentifier("target.delete")
        }
    }
}
