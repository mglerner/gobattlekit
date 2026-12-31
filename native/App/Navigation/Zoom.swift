import SwiftUI

// The one designed motion: a row grows into the page it opens. Under Reduce Motion it is a cross-fade.

extension EnvironmentValues {
    @Entry var zoomNamespace: Namespace.ID?
}

/// A row that opens a page. `section` keeps the zoom ids apart if one screen lists a place twice.
struct RouteLink<Label: View>: View {
    let route: Route
    var section = ""
    @ViewBuilder var label: Label
    @Environment(\.zoomNamespace) private var namespace

    var body: some View {
        let zoom = namespace.map { ZoomSource(id: "\(section)/\(route)", namespace: $0) }
        NavigationLink(value: PathEntry(route: route, zoom: zoom)) {
            if let zoom { label.matchedTransitionSource(id: zoom.id, in: zoom.namespace) } else { label }
        }
    }
}

/// A card that opens rounds, which grow out of it.
struct QuizSource: ViewModifier {
    let id: String
    let namespace: Namespace.ID?

    func body(content: Content) -> some View {
        if let namespace { content.matchedTransitionSource(id: id, in: namespace) } else { content }
    }
}

/// Gives a screen its namespace. The root view applies it to every screen.
private struct ZoomScope: ViewModifier {
    @Namespace private var namespace
    func body(content: Content) -> some View { content.environment(\.zoomNamespace, namespace) }
}

private struct ZoomDestination: ViewModifier {
    let source: ZoomSource?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        if reduceMotion {
            content.navigationTransition(.crossFade)
        } else if let source {
            content.navigationTransition(.zoom(sourceID: source.id, in: source.namespace))
        } else {
            content
        }
    }
}

/// A round grows out of its card. It must not be pulled away by a swipe: only its own buttons close it.
struct QuizZoom: ViewModifier {
    let request: QuizRequest

    func body(content: Content) -> some View {
        content.zoomDestination(from: request.source).interactiveDismissDisabled()
    }
}

extension View {
    func zoomScope() -> some View { modifier(ZoomScope()) }
    func zoomDestination(from source: ZoomSource?) -> some View { modifier(ZoomDestination(source: source)) }
}
