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
        .accessibilityIdentifier("targets")  // before the overlay, or it would replace the identifiers in there
        .overlay(alignment: .bottom) { NoticeBar() }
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
        let groups = groups(found), owned = groups.filter { $0.copies > 0 }, others = groups.filter { $0.copies == 0 }
        List {
            Rows {
                Section {
                    picker.listRowBackground(Color.clear).listRowInsets(.horizontal, 0)
                }
                .listRowSeparator(.hidden)
                Section {
                    if ofFilter.isEmpty { empty } else { summary(ofFilter) }
                    if isSimulatedOff || filter == .simulated { simulatedSwitch }
                }
                .listRowSeparator(.hidden)
                sections(owned, title: "In your Box")
                sections(others, title: owned.isEmpty ? nil : "Others")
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
    private func sections(_ groups: [Group], title: String?) -> some View {
        ForEach(groups) { group in
            Section {
                ForEach(group.targets) { target in
                    RouteLink(route: .target(target.ref)) { TargetRow(target: target) }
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
        VStack(alignment: .leading, spacing: Spacing.xs) {
            Text("\(targets.count) \(targets.count == 1 ? "target" : "targets") for \(Set(targets.map(\.speciesName)).count) Pokemon in \(league.label) League")
                .typeRole(.rowName).foregroundStyle(.ink)
            if let reach = reach(targets) { Text(reach).typeRole(.detail).foregroundStyle(.inkSoft) }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("targets.summary")
    }

    /// How far out of reach the simulated ones are, counted from the same numbers as in the rows.
    private func reach(_ targets: [LibraryTarget]) -> String? {
        let counts = targets.filter { $0.label?.tier == .strict }.compactMap(\.qualifying)
        guard filter != .mine, !counts.isEmpty else { return nil }
        let few = counts.count { $0 <= 10 }
        let date = targets.lazy.compactMap { $0.checked.provenance == .generated ? $0.checked.vintage?.blobDate : nil }.first
        return (date.map { "Simulated \(dateText($0)). " } ?? "")
            + "\(few) of the \(counts.count) strict stat floors are met by 10 or fewer of the 4096 IV spreads. Expect most of your copies to miss them."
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

    @ViewBuilder private var empty: some View {
        VStack(alignment: .leading, spacing: Spacing.m) {
            switch filter {
            case .mine:
                Text("No targets of your own in \(league.label) League").typeRole(.section).foregroundStyle(.ink)
                if let elsewhere { Text(elsewhere).typeRole(.body).foregroundStyle(.ink) }
                Text("A target says what a Pokemon needs, such as Defense 137.50 or more. Your copies are then checked against it, next to the targets that come with the app.")
                    .typeRole(.body).foregroundStyle(.ink)
                Text("Write one yourself, or import one: \"Copy for IV scanner\" on pogodives.com copies targets, and so does Share in this app. To start from a target that is here already, open it and copy it to your own.")
                    .typeRole(.body).foregroundStyle(.inkSoft)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.m) { emptyButtons }
                    VStack(alignment: .leading, spacing: Spacing.m) { emptyButtons }
                }
            case .simulated where isSimulatedOff:
                Text("Simulated targets are off").typeRole(.section).foregroundStyle(.ink)
            case .simulated:
                Text("No simulated targets in \(league.label) League").typeRole(.section).foregroundStyle(.ink)
                Text("The simulations that come with this app are for Great League.").typeRole(.body).foregroundStyle(.ink)
            case .handwritten:
                Text("No hand-picked targets in \(league.label) League").typeRole(.section).foregroundStyle(.ink)
                Text("Those that come with the app are for Ultra and Master League.").typeRole(.body).foregroundStyle(.ink)
            case .all:
                Text("No targets in \(league.label) League").typeRole(.section).foregroundStyle(.ink)
            }
        }
        .padding(.vertical, Spacing.s)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("targets.empty.\(filter.rawValue)")
    }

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

    private var name: some View { Text(target.checked.name).typeRole(.rowName).foregroundStyle(.ink) }

    /// The date of the simulated ones is over the list and on their pages.
    private var origin: some View {
        let text = switch target.checked.provenance {
        case .generated: "Simulated"
        case .expert: "Hand-picked"
        case .user: "Your own"
        }
        return Text(text).typeRole(.note).foregroundStyle(.inkSoft).fixedSize()
            .padding(.horizontal, Spacing.s).padding(.vertical, 2)
            .background(.well, in: .capsule)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: Spacing.s) {
                    name
                    Spacer(minLength: 0)
                    origin
                }
                VStack(alignment: .leading, spacing: Spacing.xs) {
                    name
                    origin
                }
            }
            if target.checked.target != nil { Text(target.checked.asks).typeRole(.detail).foregroundStyle(.ink) }
            if let rarity = target.rarity { Text(rarity).typeRole(.detail).foregroundStyle(.inkSoft) }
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

/// What was just done, with a way back from a deletion.
private struct NoticeBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        let notice = model.router.targets.notice
        ZStack {
            if let notice {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Spacing.m) { content(notice) }
                    VStack(alignment: .leading, spacing: Spacing.s) { content(notice) }
                }
                .padding(.horizontal, Spacing.l)
                .padding(.vertical, Spacing.s)
                .background(.well, in: .rect(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(.hairline) }
                .padding(Spacing.l)
                .transition(reduceMotion ? .opacity : .move(edge: .bottom).combined(with: .opacity))
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("targets.notice")
            }
        }
        .animation(.snappy, value: notice)
        .task(id: notice) {
            guard let notice else { return }
            AccessibilityNotification.Announcement(text(notice)).post()
            // With VoiceOver it takes longer to get to the button, so it stays.
            if voiceOver, case .deleted = notice { return }
            try? await Task.sleep(for: .seconds(8))
            if !Task.isCancelled { model.router.targets.notice = nil }
        }
    }

    private func text(_ notice: TargetsState.Notice) -> String {
        switch notice {
        case .deleted(let target, _): "Deleted \"\(target.name)\"."
        case .saved(let text): text
        }
    }

    @ViewBuilder private func content(_ notice: TargetsState.Notice) -> some View {
        Text(text(notice)).typeRole(.detail).foregroundStyle(.ink).frame(minHeight: minimumTouchSize)
            .accessibilityIdentifier("targets.notice.text")
        if case .deleted(let target, let position) = notice {
            Button("Undo") { Task { await model.restore(target, at: position) } }
                .typeRole(.rowName)
                .frame(minHeight: minimumTouchSize)
                .accessibilityIdentifier("targets.undo")
        }
    }
}
