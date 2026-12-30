import BattleCore
import BattleUI
import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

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
        .alert("Not done", isPresented: Binding { model.problem != nil } set: { if !$0 { model.problem = nil } }) {
            Button("OK") {}
        } message: {
            Text(model.problem ?? "")
        }
    }
}

private struct MainView: View {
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
        .modifier(IntakeHost())
        .sheet(item: $router.sheet, onDismiss: { Task { await model.takeWaitingFile() } }) { sheet in
            NavigationStack {
                switch sheet {
                case .settings: SettingsScreen()
                case .check(let request): CheckScreen(request: request)
                case .importSummary: ImportSummaryScreen()
                case .oldApp(let page): OldAppScreen(page: page)
                case .targetEditor(let start): TargetEditor(start: start)
                case .targetImport(let text): TargetImportScreen(text: text)
                case .settingsPage(let page): SettingsScreen(page: page)
                }
            }
        }
        // On dismissal, not when `quiz` becomes nil: nothing can be shown before the cover is gone.
        .fullScreenCover(item: $router.quiz, onDismiss: { Task { await model.takeWaitingFile() } }) { QuizCover(request: $0) }
    }
}

/// A tab's root screen and everything that can be pushed over it.
private struct TabStack<Root: View>: View {
    @Environment(AppModel.self) private var model
    let tab: AppTab
    @ViewBuilder var root: Root

    var body: some View {
        NavigationStack(path: model.router.path(tab)) {
            root.noticeHost().zoomScope()
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) { LeaguePicker() }
                    ToolbarItem(placement: .topBarTrailing) {
                        Button("Settings and help", systemImage: "gearshape") { model.router.sheet = .settings }
                            .accessibilityIdentifier("root.settings")
                    }
                }
                .navigationDestination(for: PathEntry.self) { entry in
                    Group {
                        switch entry.route {
                        case .pokemon(let id): PokemonScreen(id: id)
                        case .entries: EntriesScreen()
                        case .target(let ref): TargetScreen(ref: ref)
                        case .compare(let request): CompareScreen(request: request)
                        }
                    }
                    .noticeHost()
                    .zoomScope()
                    .zoomDestination(from: entry.zoom)
                    .toolbar { ToolbarItem(placement: .topBarTrailing) { LeaguePicker() } }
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
        ContentUnavailableView {
            Text("Your data could not be opened")
        } description: {
            Text("Nothing was changed. \(reason)")
        } actions: {
            Button("Try again") { Task { await model.open() } }
        }
        .accessibilityIdentifier("root.failure")
    }
}
