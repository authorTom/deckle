import SwiftUI
import DeckleKit

/// Work handed to agents, and what they have done.
struct AgentsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open
    @State private var section = Section.briefs
    @State private var showsFinished = false
    @State private var isWriting = false

    private enum Section: Hashable { case briefs, activity }

    var body: some View {
        VStack(spacing: 0) {
            Picker("Show", selection: $section) {
                Text("Briefs").tag(Section.briefs)
                Text(library.pendingReview.isEmpty ? "Activity" : "Activity (\(library.pendingReview.count))").tag(Section.activity)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            if section == .briefs { briefs } else { ActivityList() }
        }
        .background(palette.desk.ignoresSafeArea())
        .navigationTitle("Agents")
        .toolbar { Button("New brief", systemImage: "plus") { isWriting = true } }
        .sheet(isPresented: $isWriting) { Themed { NewBriefSheet() } }
    }

    private var briefs: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                if !library.runs.agents.isEmpty { agents }
                if library.briefs.isEmpty {
                    EmptyState(symbol: "sparkles", title: "Hand something over",
                               message: "Write a brief and an agent will pick it up, ask if it gets stuck, and bring back the work for you to approve.")
                    Button("Write a brief") { isWriting = true }.buttonStyle(PrimaryButton()).frame(maxWidth: .infinity)
                }
                ForEach(Brief.Group.allCases, id: \.self) { group in
                    let items = library.briefs.filter { $0.group == group }
                    if !items.isEmpty {
                        if group == .finished {
                            Button { withAnimation(.snappy) { showsFinished.toggle() } } label: {
                                HStack {
                                    SectionLabel(group.rawValue, count: items.count)
                                    Image(systemName: "chevron.down").font(.caption.weight(.semibold)).rotationEffect(.degrees(showsFinished ? 180 : 0)).foregroundStyle(palette.faint)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .padding(.top, 8)
                        } else { SectionLabel(group.rawValue, count: items.count).padding(.top, 8) }
                        if group != .finished || showsFinished { ForEach(items) { BriefCard(brief: $0) } }
                    }
                }
            }
            .padding(16)
            .frame(maxWidth: 720)
            .frame(maxWidth: .infinity)
        }
        .refreshable { await model.sync() }
    }

    private var agents: some View {
        Flow(spacing: 8) {
            ForEach(library.runs.agents) { agent in
                HStack(spacing: 6) {
                    Circle().fill(agent.current != nil ? Color.green : palette.faint).frame(width: 7, height: 7)
                    Text(agent.name).font(.deckle(.footnote, .semibold))
                    Text(agent.current != nil ? "working" : agent.lastSeen.map { "seen \($0.ago)" } ?? "not seen yet").foregroundStyle(palette.muted)
                }
                .font(.deckle(.footnote))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(palette.page, in: Capsule())
                .accessibilityElement(children: .combine)
            }
        }
    }
}

struct BriefCard: View {
    let brief: Brief
    var showsProject = true
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.open) private var open

    var body: some View {
        Button { open(.brief(brief.id)) } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .top) {
                    Text(brief.title).font(.deckle(.headline, .semibold)).multilineTextAlignment(.leading)
                    Spacer(minLength: 8)
                    Pill(brief.status.label, brief.group == .needsYou ? .solid : .soft)
                }
                Text(details).font(.deckle(.footnote)).foregroundStyle(palette.muted)
                if let claim = library.runs.claims[brief.id], brief.status == .running {
                    Label(claim.isStale ? "No word since \(claim.heartbeat.ago)" : claim.progress ?? "Working on it", systemImage: claim.isStale ? "exclamationmark.triangle" : "waveform")
                        .font(.deckle(.subheadline)).foregroundStyle(claim.isStale ? palette.danger : palette.text).lineLimit(3)
                }
                if !brief.output.isEmpty {
                    Label(brief.output.count == 1 ? brief.output[0].name : "\(brief.output.count) files delivered", systemImage: "tray.and.arrow.down")
                        .font(.deckle(.footnote, .medium)).foregroundStyle(palette.accent)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(palette.page, in: RoundedRectangle(cornerRadius: 20))
            .contentShape(RoundedRectangle(cornerRadius: 20))
        }
        .buttonStyle(.plain)
    }

    private var details: String {
        var parts: [String] = showsProject ? [brief.project] : []
        if let agent = library.runs.claims[brief.id]?.agent ?? brief.agent { parts.append(agent) }
        if let due = brief.due { parts.append("due \(Days.heading(due))") }
        if let repeats = brief.repeats { parts.append(Recurrence(repeats).label.lowercased()) }
        parts.append(brief.updatedAt.ago)
        return parts.joined(separator: " · ")
    }
}
