import BattleUI
import SwiftUI

/// A page inside the settings: `-route settings:data`, `-route settings:help.targets`.
enum SettingsPage: Hashable {
    case data, backup, help, credits, legal, about
    case topic(HelpTopic)

    init?(_ text: String) {
        switch text {
        case "data": self = .data
        case "backup": self = .backup
        case "help": self = .help
        case "credits": self = .credits
        case "legal": self = .legal
        case "about": self = .about
        default:
            guard text.hasPrefix("help."), let topic = HelpTopic(rawValue: String(text.dropFirst(5))) else { return nil }
            self = .topic(topic)
        }
    }
}

struct SettingsPageView: View {
    let page: SettingsPage

    var body: some View {
        switch page {
        case .data: DataPage()
        case .backup: BackupPage()
        case .help: HelpPage()
        case .topic(let topic): HelpTopicPage(topic: topic)
        case .credits: CreditsPage()
        case .legal: LegalPage()
        case .about: AboutPage()
        }
    }
}

/// A form with a title. The harness can show its end.
struct SettingsForm<Content: View>: View {
    let title: String
    let id: String
    @ViewBuilder let content: Content

    init(_ title: String, id: String, @ViewBuilder content: () -> Content) {
        (self.title, self.id) = (title, id)
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { scroll in
            Form {
                Rows { content }
                Color.clear.frame(height: 1).listRowBackground(Color.clear).listRowSeparator(.hidden)
                    .accessibilityHidden(true).id("end")
            }
            .groupedLook()
            #if DEBUG
            .task { Harness.scrollToEnd { scroll.scrollTo("end", anchor: .bottom) } }
            #endif
        }
        .settingsPage(title, id: id)
    }
}

extension View {
    /// The bar of every page in the sheet. "Done" closes the sheet from any depth.
    func settingsPage(_ title: String, id: String) -> some View { modifier(SettingsPageBar(title: title, id: id)) }
}

private struct SettingsPageBar: ViewModifier {
    @Environment(AppModel.self) private var model
    let title: String
    let id: String

    func body(content: Content) -> some View {
        content
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { model.router.sheet = nil }.accessibilityIdentifier("close")
                }
            }
            .accessibilityIdentifier(id)
    }
}

/// In sentence case, and dark enough to read.
struct FormHeader: View {
    let title: String
    init(_ title: String) { self.title = title }
    var body: some View { Text(title).typeRole(.chip).foregroundStyle(.inkSoft).textCase(nil) }
}

struct FormNote: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).typeRole(.note).foregroundStyle(.inkSoft) }
}

/// Opens in the browser, and says so.
struct WebLink: View {
    let title: String
    let url: String

    init(_ title: String, _ url: String) { (self.title, self.url) = (title, url) }

    var body: some View {
        Link(destination: URL(string: url)!) {
            HStack(alignment: .firstTextBaseline) {
                Text(title).foregroundStyle(.brand)
                Spacer(minLength: Spacing.s)
                Image(systemName: "arrow.up.right").imageScale(.small).foregroundStyle(.quietMark).accessibilityHidden(true)
            }
        }
        .accessibilityHint("Opens in the browser")
    }
}
