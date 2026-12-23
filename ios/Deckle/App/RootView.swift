import SwiftUI
import DeckleKit

/// Somewhere a screen can lead.
enum Route: Hashable {
    case folder(String)
    case entry(UUID)
    case projects
    case project(String)
    case brief(String)
    case bin
}

/// Opens a route in whichever stack the view is in.
struct OpenRoute {
    var perform: (Route) -> Void = { _ in }
    func callAsFunction(_ route: Route) { perform(route) }
}

private struct OpenRouteKey: EnvironmentKey { static let defaultValue = OpenRoute() }

extension EnvironmentValues {
    var open: OpenRoute {
        get { self[OpenRouteKey.self] }
        set { self[OpenRouteKey.self] = newValue }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            NotesTab()
                .tabItem { Label("Notes", systemImage: "doc.text") }
                .tag(AppModel.Tab.notes)
            Stack { TasksView() }
                .tabItem { Label("Tasks", systemImage: "checklist") }
                .badge(library.planner.dueBy(Days.today()).count)
                .tag(AppModel.Tab.tasks)
            Stack(tab: .agents) { AgentsView() }
                .tabItem { Label("Agents", systemImage: "sparkles") }
                .badge(library.briefs.filter { $0.group == .needsYou }.count)
                .tag(AppModel.Tab.agents)
            Stack { BookmarksView() }
                .tabItem { Label("Saved", systemImage: "bookmark") }
                .tag(AppModel.Tab.saved)
            Stack { SearchView() }
                .tabItem { Label("Search", systemImage: "magnifyingglass") }
                .tag(AppModel.Tab.search)
        }
    }
}

/// A navigation stack that knows how to show every route.
struct Stack<Content: View>: View {
    var tab: AppModel.Tab?
    @ViewBuilder let content: Content
    @Environment(AppModel.self) private var model
    @State private var path: [Route] = []

    var body: some View {
        NavigationStack(path: $path) {
            content.navigationDestination(for: Route.self) { RouteView(route: $0) }
        }
        .environment(\.open, OpenRoute { path.append($0) })
        .onChange(of: model.opening, initial: true) {
            guard let route = model.opening, let tab, model.tab == tab else { return }
            path = [route]
            model.opening = nil
        }
    }
}

struct RouteView: View {
    let route: Route
    @Environment(Library.self) private var library

    var body: some View {
        switch route {
        case .folder(let path): FolderView(path: path)
        case .entry(let id):
            if library.entry(id)?.isNote == true { NoteView(id: id).id(id) }
            else if library.entry(id) != nil { FileView(id: id).id(id) }
            else { EmptyState(symbol: "doc.questionmark", title: "It's gone", message: "This was moved to the recycle bin, or deleted on another device.") }
        case .projects: ProjectsView()
        case .project(let path): ProjectView(path: path)
        case .brief(let id): BriefView(id: id)
        case .bin: BinView()
        }
    }
}
