import SwiftUI
import DeckleKit

/// One brief: what was asked, what came back, and what to do about it.
struct BriefView: View {
    let id: String
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var actions = ItemActions()
    @State private var writing: Writing?
    @State private var isAttaching = false
    @State private var isCancelling = false

    private enum Writing: String, Identifiable {
        case answer = "Answer", changes = "Request changes", rerun = "Run again"
        var id: Self { self }
        var prompt: String {
            switch self {
            case .answer: return "Your answer"
            case .changes: return "What should be different?"
            case .rerun: return "Anything to do differently? (optional)"
            }
        }
        func action(_ text: String) -> BriefAction {
            switch self {
            case .answer: return .answer(text)
            case .changes: return .requestChanges(text)
            case .rerun: return .rerun(text)
            }
        }
    }

    var body: some View {
        Group {
            if let brief = library.briefs.first(where: { $0.id == id }) { content(brief) } else {
                EmptyState(symbol: "questionmark.folder", title: "This brief has gone", message: "It was moved or deleted.").frame(maxHeight: .infinity)
            }
        }
        .background(palette.desk.ignoresSafeArea())
        .navigationBarTitleDisplayMode(.inline)
        .itemActions(actions)
    }

    private func content(_ brief: Brief) -> some View {
        let log = library.entry(at: brief.runPath).flatMap { library.text($0.id) } ?? ""
        let text = library.entry(at: brief.briefPath).flatMap { library.text($0.id) } ?? ""
        return ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(brief.title).font(.deckle(.title, .semibold)).kerning(-0.8).accessibilityAddTraits(.isHeader)
                    Flow(spacing: 6) {
                        Pill(brief.status.label, .solid)
                        Pill(brief.project, .outline)
                        if let agent = brief.agent { Pill(agent, .outline) }
                        if brief.priority < 3 { Pill(brief.priority == 1 ? "Urgent" : "High priority", .outline) }
                        if let start = brief.start { Pill("From \(Days.heading(start))", .outline) }
                        if let due = brief.due { Pill("Due \(Days.heading(due))", .outline) }
                        if let repeats = brief.repeats { Pill(Recurrence(repeats).label, .outline) }
                    }
                }
                if brief.status == .running, let claim = library.runs.claims[brief.id] {
                    tile(palette.page) {
                        Text("\(claim.agent) is on it").font(.deckle(.subheadline, .semibold))
                        Text(claim.progress ?? "No progress reported yet.")
                        Text(claim.isStale ? "No word since \(claim.heartbeat.ago)" : "Updated \(claim.heartbeat.ago)")
                            .font(.deckle(.footnote)).foregroundStyle(claim.isStale ? palette.danger : palette.muted)
                    }
                }
                if brief.status == .blocked {
                    tile(palette.ask) {
                        Text("\(brief.agent ?? "The agent") needs an answer").font(.deckle(.subheadline, .semibold)).foregroundStyle(palette.accent)
                        InlineText(RunLog.openQuestion(log) ?? "It didn't say what it needs. The run log may help.", path: brief.runPath, style: .title3, face: .medium)
                    }
                }
                buttons(brief)
                if !brief.output.isEmpty { files("Delivered", brief.output) }
                section("What was asked") {
                    let body = FrontMatter.split(text).body
                    // The title is already at the top of the screen.
                    MarkdownView(blocks: MarkdownBlock.parse(body).filter { if case .heading(1, _) = $0 { return false } else { return true } }, path: brief.briefPath)
                    if !brief.outputs.isEmpty {
                        Text("Wants back: \(brief.outputs.joined(separator: ", "))").font(.deckle(.footnote)).foregroundStyle(palette.muted)
                    }
                }
                if !brief.context.isEmpty { files("To work from", brief.context) }
                let items = RunLog.items(log)
                if !items.isEmpty { runLog(items.reversed(), brief) }
            }
            .padding(16)
            .frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
        .toolbar {
            Menu("More", systemImage: "ellipsis.circle") {
                if let entry = library.entry(at: brief.briefPath) { OpenButton(title: "Open the brief as a note", route: .entry(entry.id), symbol: "doc.text") }
                Button("Attach files", systemImage: "paperclip") { isAttaching = true }
                if BriefAction.toDraft.applies(to: brief.status) { Button("Back to draft", systemImage: "tray.and.arrow.up") { perform(.toDraft, brief) } }
                if BriefAction.cancel.applies(to: brief.status) {
                    Button(brief.status == .running ? "Stop" : "Cancel brief", systemImage: "xmark.circle", role: .destructive) { isCancelling = true }
                }
            }
        }
        .sheet(item: $writing) { kind in
            Themed { ComposeSheet(title: kind.rawValue, prompt: kind.prompt, needsText: kind != .rerun) { perform(kind.action($0), brief) } }
        }
        .confirmationDialog(brief.status == .running ? "Stop this brief?" : "Cancel this brief?", isPresented: $isCancelling, titleVisibility: .visible) {
            Button(brief.status == .running ? "Stop it" : "Cancel it", role: .destructive) { perform(.cancel, brief) }
            Button("Keep it", role: .cancel) {}
        } message: { Text("You can run it again later.") }
        .fileImporter(isPresented: $isAttaching, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
            actions.attempt { try library.attachContext(Import.read(try result.get()), to: brief) }
        }
    }

    @ViewBuilder private func buttons(_ brief: Brief) -> some View {
        switch brief.status {
        case .review:
            HStack(spacing: 10) {
                Button("Approve") { perform(.approve, brief) }.buttonStyle(PrimaryButton())
                Button("Request changes") { writing = .changes }.buttonStyle(QuietButton())
            }
        case .blocked: Button("Answer") { writing = .answer }.buttonStyle(PrimaryButton())
        case .draft: Button("Queue it") { perform(.queue, brief) }.buttonStyle(PrimaryButton())
        case .done, .cancelled: Button("Run again") { writing = .rerun }.buttonStyle(QuietButton())
        case .queued, .running, .changesRequested: EmptyView()
        }
    }

    private func perform(_ action: BriefAction, _ brief: Brief) {
        actions.attempt { try library.perform(action, on: brief) }
    }

    private func tile(_ color: Color, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8, content: content)
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(color, in: RoundedRectangle(cornerRadius: 20))
    }

    private func section(_ title: String, count: Int? = nil, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            SectionLabel(title, count: count)
            tile(palette.page, content)
        }
    }

    private func files(_ title: String, _ files: [Entry]) -> some View {
        section(title, count: files.count) {
            ForEach(files) { file in FileButton(entry: file) }
        }
    }

    private func runLog(_ items: [RunLog.Item], _ brief: Brief) -> some View {
        section("Run log") {
            ForEach(items) { item in
                VStack(alignment: .leading, spacing: 3) {
                    if !item.when.isEmpty { Text("\(item.who) · \(item.when)").font(.deckle(.footnote)).foregroundStyle(palette.muted) }
                    InlineText(item.text, path: brief.runPath, style: .subheadline)
                }
                if item.id != items.last?.id { Rectangle().fill(palette.line).frame(height: 1) }
            }
        }
    }
}

private struct FileButton: View {
    let entry: Entry
    @Environment(\.open) private var open
    @Environment(ItemActions.self) private var actions
    @Environment(Library.self) private var library

    var body: some View {
        Button { open(.entry(entry.id)) } label: { EntryRow(entry: entry) }
            .buttonStyle(.plain)
            .contextMenu { Button("Share", systemImage: "square.and.arrow.up") { actions.share(entry, from: library) } }
    }
}

private struct OpenButton: View {
    let title: String
    let route: Route
    let symbol: String
    @Environment(\.open) private var open
    var body: some View { Button(title, systemImage: symbol) { open(route) } }
}

/// A box to write a few lines in.
struct ComposeSheet: View {
    let title: String
    let prompt: String
    let needsText: Bool
    let send: (String) -> Void
    @State private var text = ""
    @FocusState private var isFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    var body: some View {
        NavigationStack {
            TextField(prompt, text: $text, axis: .vertical)
                .focused($isFocused)
                .frame(maxHeight: .infinity, alignment: .topLeading)
                .padding(20)
                .background(palette.page.ignoresSafeArea())
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Send") { send(text.trimmingCharacters(in: .whitespacesAndNewlines)); dismiss() }
                            .disabled(needsText && text.allSatisfy(\.isWhitespace))
                    }
                }
        }
        .presentationDetents([.medium, .large])
        .onAppear { isFocused = true }
    }
}
