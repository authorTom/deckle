import SwiftUI
import DeckleKit

/// What agents have done, newest first. New work waits to be looked at.
struct ActivityList: View {
    /// Only this project's, when it is shown inside one.
    var project: String?
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var showsAll = false
    @State private var actor: String?
    @State private var comparing: ActivityEvent?
    @State private var error: String?

    private struct Day: Identifiable {
        let id: String
        var events: [ActivityEvent]
    }

    private var days: [Day] {
        let source = showsAll ? library.activity : library.pendingReview
        var out: [Day] = []
        for event in source.filter({ (project == nil || $0.project == project) && (actor == nil || $0.actor == actor) }).prefix(300) {
            let day = Days.string(event.at)
            if out.last?.id == day { out[out.count - 1].events.append(event) } else { out.append(Day(id: day, events: [event])) }
        }
        return out
    }

    var body: some View {
        VStack(spacing: 0) {
            chips
            list
        }
        .background(palette.desk.ignoresSafeArea())
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                FilterChip(title: "To review", count: library.pendingReview.count, isOn: !showsAll) { showsAll = false }
                FilterChip(title: "Everything", isOn: showsAll) { showsAll = true }
                let actors = Set(library.activity.map(\.actor)).sorted()
                if actors.count > 1 {
                    ForEach(actors, id: \.self) { name in FilterChip(title: name, isOn: actor == name) { actor = actor == name ? nil : name } }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private var list: some View {
        List {
            ForEach(days) { day in
                Section { ForEach(day.events) { row($0) } } header: { SectionLabel(Days.heading(day.id)) }
            }
            if days.isEmpty {
                EmptyState(symbol: showsAll ? "clock" : "checkmark.seal", title: showsAll ? "Nothing yet" : "You're all caught up",
                           message: showsAll ? "What agents do in your library is listed here." : "New work from agents waits here until you've looked at it.")
                    .listRowBackground(Color.clear)
            } else if !showsAll, project == nil {
                Button("Mark everything reviewed") { attempt { try library.reviewAll() } }.listRowBackground(palette.page)
            }
        }
        .deckleList()
        .contentMargins(.top, 8, for: .scrollContent)
        .refreshable { await model.sync() }
        .sheet(item: $comparing) { event in
            if let entry = event.target.flatMap(library.entry(at:)) {
                Themed {
                    NavigationStack {
                        CompareView(title: entry.title, id: entry.id) { try await library.text(before: event) }
                            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close") { comparing = nil } } }
                    }
                }
            }
        }
        .errorAlert($error)
        .onAppear { if library.pendingReview.isEmpty { showsAll = true } }
    }

    private func row(_ event: ActivityEvent) -> some View {
        EventRow(event: event, compare: event.before != nil && event.target.flatMap(library.entry(at:)) != nil ? { comparing = event } : nil,
                 review: event.isReviewable ? { attempt { try library.setReviewed(event, !library.review.isReviewed(event)) } } : nil)
            .listRowBackground(palette.page)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try withAnimation(.snappy) { try work() } } catch { self.error = error.localizedDescription }
    }
}

private struct EventRow: View {
    let event: ActivityEvent
    let compare: (() -> Void)?
    let review: (() -> Void)?
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open

    private var route: Route? {
        guard let target = event.target else { return nil }
        if let entry = library.entry(at: target) { return .entry(entry.id) }
        if library.briefs.contains(where: { $0.id == target }) { return .brief(target) }
        if library.projects.contains(where: { $0.path == target }) { return .project(target) }
        return library.hasFolder(target) ? .folder(target) : nil
    }

    private var symbol: String {
        switch event.kind {
        case "folder": return "folder"
        case "project": return "square.grid.2x2"
        case "task": return "checklist"
        case "bookmark": return "bookmark"
        case "brief": return "sparkles"
        case "note", "file": return FileIcon.symbol(event.target ?? "")
        default: return "clock"
        }
    }

    var body: some View {
        let isReviewed = library.review.isReviewed(event)
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).foregroundStyle(palette.accent).frame(width: 26)
            VStack(alignment: .leading, spacing: 5) {
                Button { if let route { open(route) } } label: {
                    VStack(alignment: .leading, spacing: 3) {
                        (Text(event.actor).font(.deckle(.subheadline, .semibold))
                            + Text(" \(event.action) ").font(.deckle(.subheadline)).foregroundColor(palette.muted)
                            + Text(event.target.map(Paths.title) ?? "").font(.deckle(.subheadline, .medium))
                            + Text(event.count > 1 ? " (\(event.count) times)" : "").font(.deckle(.subheadline)).foregroundColor(palette.muted))
                            .multilineTextAlignment(.leading)
                        if let message = event.message { Text(Inline.plain(message)).font(.deckle(.subheadline)).foregroundStyle(palette.muted).multilineTextAlignment(.leading) }
                        Text([event.project, event.at.formatted(date: .omitted, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                            .font(.deckle(.footnote)).foregroundStyle(palette.faint)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .foregroundStyle(palette.text)
                .disabled(route == nil)
                if compare != nil || (review != nil && !isReviewed) {
                    HStack(spacing: 18) {
                        if let review, !isReviewed { Button("Mark reviewed", action: review) }
                        if let compare { Button("Compare", action: compare) }
                    }
                    .font(.deckle(.subheadline, .semibold))
                    .foregroundStyle(palette.accent)
                    .buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contextMenu { if let review, isReviewed { Button("Mark as not reviewed", systemImage: "arrow.uturn.backward", action: review) } }
    }
}
