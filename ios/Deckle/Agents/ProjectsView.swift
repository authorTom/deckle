import SwiftUI
import DeckleKit

struct ProjectsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var isMaking = false
    @State private var name = ""
    @State private var summary = ""
    @State private var error: String?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 12)], spacing: 12) {
                ForEach(library.projects.filter { $0.status != "archived" } + library.projects.filter { $0.status == "archived" }) { card($0) }
            }
            .padding(16)
            if library.projects.isEmpty {
                EmptyState(symbol: "square.grid.2x2", title: "No projects yet", message: "A project is a folder with an overview, notes, files and briefs of its own.")
            }
        }
        .refreshable { await model.sync() }
        .background(palette.desk.ignoresSafeArea())
        .navigationTitle("Projects")
        .toolbar { Button("New project", systemImage: "plus") { name = ""; summary = ""; isMaking = true } }
        .alert("New project", isPresented: $isMaking) {
            TextField("Name", text: $name)
            TextField("In a sentence (optional)", text: $summary)
            Button("Create") {
                do { open(.project(try library.createProject(name, summary: summary).folder)) } catch { self.error = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
        .errorAlert($error)
    }

    private func card(_ project: Project) -> some View {
        Button { open(.project(project.path)) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 10) {
                    FolderBadge(path: project.path)
                    Text(project.name).font(.deckle(.headline, .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                    if let status = project.status { Pill(status.capitalized, status == "active" ? .soft : .outline) }
                }
                if !project.summary.isEmpty { Text(project.summary).font(.deckle(.subheadline)).foregroundStyle(palette.muted).lineLimit(3).multilineTextAlignment(.leading) }
                Text(ProjectView.counts(project) + " · " + project.updatedAt.ago).font(.deckle(.footnote)).foregroundStyle(palette.faint)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.page, in: RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }
}

struct ProjectView: View {
    let path: String
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var actions = ItemActions()
    @State private var isWriting = false

    static func counts(_ project: Project) -> String {
        "\(project.notes) \(project.notes == 1 ? "note" : "notes"), \(project.files) \(project.files == 1 ? "file" : "files")"
    }

    var body: some View {
        let project = library.projects.first { $0.path == path }
        List {
            if let project {
                Section {
                    VStack(alignment: .leading, spacing: 12) {
                        if !project.summary.isEmpty { Text(project.summary) }
                        Flow(spacing: 6) {
                            Menu {
                                Picker("Status", selection: Binding(get: { project.status ?? "" }, set: { status in actions.attempt { try library.setStatus(status, of: project) } })) {
                                    ForEach(Project.statuses, id: \.self) { Text($0.capitalized).tag($0) }
                                }
                            } label: { Pill((project.status ?? "Set a status").capitalized + " ▾", .solid) }
                            ForEach(project.tags, id: \.self) { Pill("#\($0)") }
                        }
                        Text(Self.counts(project)).font(.deckle(.footnote)).foregroundStyle(palette.faint)
                    }
                    if let overview = project.overview.flatMap(library.entry(at:)) { link("Overview", "doc.text", .entry(overview.id)) }
                    if let log = project.log.flatMap(library.entry(at:)) { link("Progress log", "list.bullet.rectangle", .entry(log.id)) }
                }
                .listRowBackground(palette.page)
                let briefs = library.briefs.filter { $0.project == project.name }
                Section {
                    ForEach(briefs) { BriefCard(brief: $0, showsProject: false).listRowInsets(EdgeInsets()).alignmentGuide(.listRowSeparatorLeading) { _ in 16 } }
                    Button("Write a brief", systemImage: "plus") { isWriting = true }
                } header: { SectionLabel("Briefs", count: briefs.isEmpty ? nil : briefs.count) }
                .listRowBackground(palette.page)
                if let node = library.root.folder(path), node.path == path {
                    Section {
                        ForEach(node.folders.filter { $0.name != "Briefs" }) { FolderLink(folder: $0) }
                        ForEach(node.files.filter { $0.path != project.overview && $0.path != project.log }) { EntryLink(entry: $0) }
                    } header: { SectionLabel("Files") }
                }
                let events = library.activity.filter { $0.project == project.name && !$0.isChatter }.prefix(5)
                if !events.isEmpty {
                    Section {
                        ForEach(events) { event in
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(event.actor) \(event.action) \(event.target.map(Paths.title) ?? "")").font(.deckle(.subheadline, .medium))
                                Text(event.at.ago).font(.deckle(.footnote)).foregroundStyle(palette.faint)
                            }
                            .listRowBackground(palette.page)
                        }
                    } header: { SectionLabel("Lately") }
                }
            }
        }
        .deckleList()
        .overlay { if project == nil { EmptyState(symbol: "square.grid.2x2", title: "This project has gone", message: "It was moved, renamed or deleted.") } }
        .refreshable { await model.sync() }
        .navigationTitle(Paths.name(path))
        .toolbar { NewMenu(folder: path) }
        .itemActions(actions)
        .sheet(isPresented: $isWriting) { Themed { NewBriefSheet(project: Paths.name(path)) } }
    }

    private func link(_ title: String, _ symbol: String, _ route: Route) -> some View {
        Button { open(route) } label: {
            HStack { Label(title, systemImage: symbol); Spacer(); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(palette.faint) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}
