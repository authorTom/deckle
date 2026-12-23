import SwiftUI
import DeckleKit

/// Makes a task, or changes one.
struct TaskSheet: View {
    var task: TaskItem?
    @State var draft: TaskDraft
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var comment = ""
    @State private var editingComment: TaskItem.Comment?
    @State private var commentText = ""
    @State private var error: String?
    @FocusState private var isNaming: Bool

    init(task: TaskItem? = nil, draft: TaskDraft) {
        self.task = task
        _draft = State(initialValue: draft)
    }

    private var comments: [TaskItem.Comment] {
        library.planner.tasks.first { $0.id == task?.id }?.comments ?? []
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What needs doing?", text: $draft.title, axis: .vertical)
                        .font(.deckle(.title3, .medium))
                        .focused($isNaming)
                        .accessibilityIdentifier("task-title")
                }
                .listRowBackground(palette.page)
                Section {
                    OptionalDay(title: "Due", symbol: "calendar", day: $draft.due)
                    if draft.due != nil { repeats }
                    Picker(selection: $draft.priority) {
                        Text("Urgent").tag(1); Text("High").tag(2); Text("Medium").tag(3); Text("None").tag(4)
                    } label: { Label("Priority", systemImage: "flag") }
                    Picker(selection: $draft.projectID) {
                        Text("Inbox").tag(String?.none)
                        ForEach(library.planner.projects) { Text($0.name).tag(String?.some($0.id)) }
                    } label: { Label("Project", systemImage: "tray") }
                }
                .listRowBackground(palette.page)
                if let source = draft.sourceNote, let entry = library.entry(at: source) {
                    Section {
                        Button {
                            dismiss()
                            model.tab = .notes
                            model.opening = .entry(entry.id)
                        } label: { Label(entry.title, systemImage: "doc.text") }
                    } header: { SectionLabel("From") }
                    .listRowBackground(palette.page)
                }
                if let task { commentSection(task) }
            }
            .deckleList()
            .navigationTitle(task == nil ? "New task" : "Task")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(task == nil ? "Add" : "Save", action: save).disabled(draft.title.allSatisfy(\.isWhitespace))
                }
            }
            .alert("Edit comment", isPresented: Binding(get: { editingComment != nil }, set: { if !$0 { editingComment = nil } }), presenting: editingComment) { item in
                TextField("Comment", text: $commentText)
                Button("Save") { attempt { try library.updateComment(item.id, in: task?.id ?? "", to: commentText) } }
                Button("Cancel", role: .cancel) {}
            }
            .errorAlert($error)
        }
        .onAppear { if task == nil && draft.title.isEmpty { isNaming = true } }
        .presentationDetents(task == nil ? [.medium, .large] : [.large])
    }

    @ViewBuilder private var repeats: some View {
        Picker(selection: Binding(get: { draft.recurrence?.frequency }, set: { draft.recurrence = $0.map { Recurrence($0, every: draft.recurrence?.interval ?? 1) } })) {
            Text("Never").tag(Recurrence.Frequency?.none)
            Text("Daily").tag(Recurrence.Frequency?.some(.daily))
            Text("Weekly").tag(Recurrence.Frequency?.some(.weekly))
            Text("Monthly").tag(Recurrence.Frequency?.some(.monthly))
            Text("Yearly").tag(Recurrence.Frequency?.some(.yearly))
        } label: { Label("Repeat", systemImage: "repeat") }
        if let recurrence = draft.recurrence {
            Stepper(recurrence.label, value: Binding(get: { recurrence.interval }, set: { draft.recurrence = Recurrence(recurrence.frequency, every: $0) }), in: 1...99)
        }
    }

    private func commentSection(_ task: TaskItem) -> some View {
        Section {
            ForEach(comments) { item in
                VStack(alignment: .leading, spacing: 3) {
                    Text(item.body)
                    Text(item.createdAt.ago).font(.deckle(.footnote)).foregroundStyle(palette.faint)
                }
                .swipeActions {
                    Button("Delete", systemImage: "trash", role: .destructive) { attempt { try library.deleteComment(item.id, in: task.id) } }
                    Button("Edit", systemImage: "pencil") { commentText = item.body; editingComment = item }.tint(palette.accent)
                }
            }
            HStack {
                TextField("Add a comment", text: $comment, axis: .vertical)
                if !comment.allSatisfy(\.isWhitespace) {
                    Button("Add") { attempt { try library.addComment(comment, to: task.id); comment = "" } }
                        .font(.deckle(.body, .semibold)).buttonStyle(.borderless)
                }
            }
        } header: { SectionLabel("Comments", count: comments.isEmpty ? nil : comments.count) }
        .listRowBackground(palette.page)
    }

    private func save() {
        attempt {
            if draft.due == nil { draft.recurrence = nil }
            if let task { try library.updateTask(task.id, draft) } else { try library.addTask(draft) }
            dismiss()
        }
    }

    private func attempt(_ work: () throws -> Void) {
        do { try work() } catch { self.error = error.localizedDescription }
    }
}

/// A date that can be left out, with the likely ones a tap away.
struct OptionalDay: View {
    let title: String
    let symbol: String
    @Binding var day: String?
    @State private var isPicking = false
    @Environment(\.palette) private var palette

    var body: some View {
        HStack {
            Label(title, systemImage: symbol)
            Spacer()
            Menu {
                Button("Today") { day = Days.today() }
                Button("Tomorrow") { day = Days.adding(1, to: Days.today()) }
                Button("In a week") { day = Days.adding(7, to: Days.today()) }
                Button("Choose a date…", systemImage: "calendar") { day = day ?? Days.today(); isPicking = true }
                if day != nil { Button("No date", systemImage: "xmark", role: .destructive) { day = nil; isPicking = false } }
            } label: {
                Text(day.map { Days.heading($0) } ?? "No date").foregroundStyle(day == nil ? palette.muted : palette.accent)
            }
            .accessibilityLabel("\(title): \(day.map { Days.heading($0) } ?? "no date")")
        }
        if isPicking, day != nil {
            DatePicker(title, selection: Binding(get: { day.flatMap(Days.date) ?? Date() }, set: { day = Days.string($0) }), displayedComponents: .date)
                .datePickerStyle(.graphical)
        }
    }
}
