import BattleCore
import BattleUI
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        @Bindable var model = model
        Group {
            switch model.phase {
            case .ready: MainView()
            case .opening: Color.canvas.ignoresSafeArea().accessibilityLabel("Opening")
            case .failed(let reason): OpenFailure(reason: reason)
            }
        }
        .tint(.brand)
        .task { await model.open() }
        .onOpenURL { model.receive($0) }
        // The app can stay in memory for days. This asks at most once a day too.
        .onChange(of: scenePhase) { if scenePhase == .active { Task { await model.refreshGameData() } } }
        .problemAlert(on: .tabs)
    }
}

private struct ProblemAlert: ViewModifier {
    @Environment(AppModel.self) private var model
    let layer: Layer

    func body(content: Content) -> some View {
        let text = [model.loss?.text, model.problem].compactMap(\.self).joined(separator: "\n\n")
        content.alert(model.loss == nil ? model.problemTitle ?? "Not done" : "Your data was damaged",
                      isPresented: Binding { !text.isEmpty && model.router.top == layer } set: { _ in }) {
            // Only here: the alert also goes away when a sheet takes its place, and then comes back in there.
            Button("OK") { model.didReadProblem() }
        } message: {
            Text(text)
        }
    }
}

extension View {
    /// Says what went wrong. For the root view and for what is in a sheet. Not for a quiz, which is not interrupted.
    fileprivate func problemAlert(on layer: Layer) -> some View { modifier(ProblemAlert(layer: layer)) }
}

private struct MainView: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var router = model.router
        TabView(selection: $router.tab) {
            Tab("Box", systemImage: "archivebox", value: AppTab.box) { TabStack(tab: .box) { BoxScreen() } }
            Tab("Targets", systemImage: "scope", value: AppTab.targets) { TabStack(tab: .targets) { TargetsScreen() } }
            Tab("Practice", systemImage: "timer", value: AppTab.practice) { TabStack(tab: .practice) { PracticeScreen() } }
            Tab(value: AppTab.search, role: .search) { TabStack(tab: .search) { SearchScreen() } }
        }
        .tabBarMinimizeBehavior(.onScrollDown)
        // Text of a colored card showed through the labels of the bar.
        .scrollEdgeEffectStyle(.hard, for: .bottom)
        .modifier(IntakeHost())
        .sheet(item: $router.sheet, onDismiss: uncovered) { sheet in
            NavigationStack {
                Group {
                    switch sheet {
                    case .settings(let page): SettingsScreen(page: page)
                    case .check(let request): CheckScreen(request: request)
                    case .importSummary: ImportSummaryScreen()
                    case .oldApp(let page): OldAppScreen(page: page)
                    case .targetEditor(let start): TargetEditor(start: start)
                    case .targetImport(let text): TargetImportScreen(text: text)
                    case .ask(let request): AskScreen(request: request)
                    }
                }
                .noticeHost(on: .sheet)  // inside the stack, or it would cover the buttons at the bottom of a page
            }
            .problemAlert(on: .sheet)
            .onAppear { router.isCovered = true }
        }
        // On dismissal, not when `quiz` becomes nil: nothing can be shown before the cover is gone.
        .fullScreenCover(item: $router.quiz, onDismiss: uncovered) { request in
            RoundCover(kind: request.kind, scheme: scheme).onAppear { router.isCovered = true }
                .modifier(QuizZoom(request: request))
        }
    }

    private func uncovered() {
        model.router.didUncover()
        Task { await model.takeWaitingFile() }
    }
}

/// A tab's root screen and everything that can be pushed over it.
private struct TabStack<Root: View>: View {
    @Environment(AppModel.self) private var model
    let tab: AppTab
    @ViewBuilder var root: Root

    var body: some View {
        NavigationStack(path: model.router.path(tab)) {
            root.noticeHost(on: .tabs).zoomScope()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { LeaguePicker() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings and help", systemImage: "gearshape") { model.router.sheet = .settings(nil) }
                            .accessibilityIdentifier("root.settings")
                    }
                }
                .navigationDestination(for: PathEntry.self) { entry in
                    Group {
                        switch entry.route {
                        case .pokemon(let id): PokemonScreen(id: id)
                        case .keep(let id): KeepScreen(id: id)
                        case .entries: EntriesScreen()
                        case .target(let ref): TargetScreen(ref: ref)
                        case .compare(let request): CompareScreen(request: request)
                        case .wall: WallScreen()
                        }
                    }
                    .noticeHost(on: .tabs)
                    .zoomScope()
                    .zoomDestination(from: entry.zoom)
                    .toolbar { if !entry.route.isAboutAllLeagues { ToolbarItem(placement: .topBarTrailing) { LeaguePicker() } } }
                }
        }
    }
}

/// The one league that everything in the app is about. Each choice says what there is for it.
struct LeaguePicker: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu {
            ForEach(League.allCases, id: \.self) { league in
                // Toggles, because a picker makes a choice of its own out of the second line.
                Toggle(isOn: Binding { model.league == league } set: { _ in
                    Task { await model.change { $0.preferences.selectedLeague = league } }
                }) {
                    Text(league.label)
                    Text(League.coverageText(model.results?.coverage[league] ?? 0))
                }
            }
        } label: {
            HStack(spacing: 6) {
                Circle().fill(model.league.accent).frame(width: 9, height: 9).accessibilityHidden(true)
                Text(model.league.label).fontWeight(.semibold)
                Image(systemName: "chevron.up.chevron.down").imageScale(.small)
            }
            .fontDesign(.rounded).foregroundStyle(.ink)
        }
        .accessibilityLabel("League")
        .accessibilityValue(model.league.label)
        .accessibilityIdentifier("root.league")
    }
}

private struct OpenFailure: View {
    @Environment(AppModel.self) private var model
    let reason: String

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Spacing.l) {
                HatchBand()
                Text("Your data could not be opened").typeRole(.section).foregroundStyle(.ink).accessibilityAddTraits(.isHeader)
                Text("Nothing was changed. \(reason)").typeRole(.body).foregroundStyle(.ink)
                Button("Try again") { Task { await model.open() } }.buttonStyle(.solid)
            }
            .card()
            .padding(Spacing.l)
        }
        .defaultScrollAnchor(.center, for: .alignment)
        .screenBackground()
        .accessibilityIdentifier("root.failure")
    }
}
