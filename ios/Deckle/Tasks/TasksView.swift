import SwiftUI
import DeckleKit

struct TasksView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @State private var filter = Filter.today
    @State private var editing: Editing?
    @State private var quick = ""
    @State private var name = ""
    @State private var renaming: String?
    @State private var isNaming = false
    @State private var isConfirming = false
    @State private var error: String?
    @FocusState private var isTyping: Bool

    enum Filter: Hashable { case today, upcoming, inbox, project(String), completed, bin }

    private struct Editing: Identifiable {
        let id = UUID()
        let task: TaskItem?
        let draft: TaskDraft
    }

    private var planner: Planner { library.planner }
    private var today: String { Days.today() }

    var body: some View {
        VStack(spacing: 0) {
            chips
            list
        }
        .background(palette.desk.ignoresSafeArea())
        .navigationTitle("Tasks")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New task", systemImage: "plus") { editing = Editing(task: nil, draft: draft()) }
            }
            ToolbarItem(placement: .topBarLeading) { menu }
        }
        .sheet(item: $editing) { item in Themed { TaskSheet(task: item.task, draft: item.draft) } }
        .alert(renaming == nil ? "New project" : "Rename project", isPresented: $isNaming) {
            TextField("Name", text: $name)
            Button(renaming == nil ? "Create" : "Rename") {
                attempt {
                    if let renaming { try library.renameTaskProject(renaming, to: name) } else { filter = .project(try library.addTaskProject(name)) }
                }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog(filter == .bin ? "Delete every task in the bin?" : "Delete this project?", isPresented: $isConfirming, titleVisibility: .visible) {
            if case .project(let id) = filter {
                Button("Delete project", role: .destructive) { attempt { try library.deleteTaskProject(id); filter = .inbox } }
            } else {
                Button("Delete forever", role: .destructive) { attempt { try library.eraseTasks(planner.binned.map(\.id)) } }
            }
        } message: {
            Text(filter == .bin ? "This can't be undone." : "Its tasks go back to the inbox.")
        }
        .errorAlert($error)
    }

    // MARK: Filters

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip("Today", .today, planner.dueBy(today).count)
                chip("Upcoming", .upcoming, planner.after(today).count)
                chip("Inbox", .inbox, planner.inbox.count)
                ForEach(planner.projects) { project in
                    chip(project.name, .project(project.id), planner.open.filter { $0.projectID == project.id }.count, Color(label: project.color))
                }
                chip("Completed", .completed, 0)
                if !planner.binned.isEmpty { chip("Bin", .bin, planner.binned.count) }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
        }
    }

    private func chip(_ title: String, _ value: Filter, _ count: Int, _ color: Color? = nil) -> some View {
        FilterChip(title: title, count: count, color: color, isOn: filter == value) { withAnimation(.snappy) { filter = value } }
    }

    @ViewBuilder private var menu: some View {
        Menu("Projects", systemImage: "ellipsis.circle") {
            Button("New project", systemImage: "folder.badge.plus") { name = ""; renaming = nil; isNaming = true }
            if case .project(let id) = filter, let project = planner.project(id) {
                Button("Rename “\(project.name)”", systemImage: "pencil") { name = project.name; renaming = id; isNaming = true }
                Button("Delete “\(project.name)”", systemImage: "trash", role: .destructive) { isConfirming = true }
            }
            if filter == .completed, !planner.completed.isEmpty {
                Button("Move completed to the bin", systemImage: "trash") { attempt { try library.clearCompletedTasks() } }
            }
            if filter == .bin { Button("Empty the bin", systemImage: "trash", role: .destructive) { isConfirming = true } }
        }
    }

    // MARK: List

    private var list: some View {
        List {
            if filter != .completed, filter != .bin { quickAdd }
            switch filter {
            case .today:
                let overdue = planner.dueBy(Days.adding(-1, to: today)), due = planner.dueBy(today).filter { $0.due == today }
                section("Overdue", overdue)
                section(overdue.isEmpty ? nil : "Today", due)
                section("Done today", planner.finished(on: today))
                if overdue.isEmpty && due.isEmpty { empty("sun.max", "Nothing due today", "Add something above, or enjoy it.") }
            case .upcoming:
                let days = Dictionary(grouping: planner.after(today)) { $0.due! }
                ForEach(days.keys.sorted(), id: \.self) { section(Days.heading($0), days[$0]!) }
                if days.isEmpty { empty("calendar", "Nothing coming up", "Tasks with a later date show here.") }
            case .inbox:
                section(nil, planner.inbox)
                if planner.inbox.isEmpty { empty("tray", "The inbox is clear", "Tasks without a project land here.") }
            case .project(let id):
                let tasks = planner.open.filter { $0.projectID == id }
                section(nil, tasks)
                if tasks.isEmpty { empty("checklist", "No open tasks", "Add the first one above.") }
            case .completed:
                section(nil, planner.completed)
                if planner.completed.isEmpty { empty("checkmark.circle", "Nothing finished yet", "Ticked tasks are kept here.") }
            case .bin:
                Section {
                    ForEach(planner.binned) { task in
                        HStack {
                            Text(task.title).lineLimit(2)
                            Spacer()
                            Button("Restore") { attempt { try library.restoreTask(task.id) } }
                                .font(.deckle(.subheadline, .semibold)).foregroundStyle(palette.accent).buttonStyle(.borderless)
                        }
                        .listRowBackground(palette.page)
                        .swipeActions { Button("Delete forever", systemImage: "trash", role: .destructive) { attempt { try library.eraseTasks([task.id]) } } }
                    }
                } footer: { Text("Deleted tasks are cleared after 30 days.").font(.deckle(.footnote)) }
            }
        }
        .deckleList()
        .contentMargins(.top, 8, for: .scrollContent)
        .refreshable { await model.sync() }
        .scrollDismissesKeyboard(.immediately)
    }

    private var quickAdd: some View {
        HStack(spacing: 12) {
            Image(systemName: "plus.circle").font(.system(size: 21)).foregroundStyle(palette.accent)
            TextField("Add a task", text: $quick)
                .focused($isTyping)
                .submitLabel(.done)
                .onSubmit {
                    // Return on an empty line is how to stop.
                    guard !quick.trimmingCharacters(in: .whitespaces).isEmpty else { return }
                    attempt { try library.addTask(draft(quick)); quick = "" }
                    // Straight on to the next one.
                    isTyping = true
                }
                .accessibilityIdentifier("quick-add")
        }
        .listRowBackground(palette.page)
    }

    /// A new task belongs to whatever is being looked at.
    private func draft(_ title: String = "") -> TaskDraft {
        var draft = TaskDraft(title: title)
        switch filter {
        case .today: draft.due = today
        case .upcoming: draft.due = Days.adding(1, to: today)
        case .project(let id): draft.projectID = id
        default: break
        }
        return draft
    }

    @ViewBuilder private func section(_ title: String?, _ tasks: [TaskItem]) -> some View {
        if !tasks.isEmpty {
            Section {
                ForEach(tasks) { task in
                    TaskRow(task: task, showsProject: { if case .project = filter { return false } else { return true } }()) {
                        attempt { try library.toggleTask(task) }
                    }
                    .onTapGesture { editing = Editing(task: task, draft: TaskDraft(task)) }
                    .listRowBackground(palette.page)
                    .swipeActions(edge: .trailing) {
                        Button("Delete", systemImage: "trash", role: .destructive) { attempt { try library.trashTask(task.id) } }
                        if task.isOpen {
                            Button("Tomorrow", systemImage: "arrow.turn.up.right") { attempt { try library.setDue(task.id, Days.adding(1, to: today)) } }.tint(palette.accent)
                        }
                    }
                }
            } header: { if let title { SectionLabel(title, count: tasks.count) } }
        }
    }

    private func empty(_ symbol: String, _ title: String, _ message: String) -> some View {
        EmptyState(symbol: symbol, title: title, message: message).listRowBackground(Color.clear).listRowSeparator(.hidden)
    }

    private func attempt(_ work: () throws -> Void) {
        do { try withAnimation(.snappy) { try work() } } catch { self.error = error.localizedDescription }
    }
}

struct TaskRow: View {
    let task: TaskItem
    var showsProject = true
    let toggle: () -> Void
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Button(action: toggle) {
                Image(systemName: task.completedAt != nil ? "checkmark.circle.fill" : "circle")
                    .font(.system(size: 22))
                    .foregroundStyle(task.completedAt != nil ? palette.accent : palette.priority(task.priority))
                    .contentShape(Rectangle().inset(by: -10))
            }
            .buttonStyle(.borderless)
            .sensoryFeedback(.success, trigger: task.completedAt != nil) { _, done in done }
            .accessibilityLabel(task.completedAt != nil ? "Mark as not done" : "Mark as done")
            VStack(alignment: .leading, spacing: 4) {
                Text(task.title)
                    .strikethrough(task.completedAt != nil)
                    .foregroundStyle(task.completedAt != nil ? palette.muted : palette.text)
                Flow(spacing: 10) {
                    if let due = task.due, task.completedAt == nil {
                        meta("calendar", Days.heading(due), due < Days.today() ? palette.danger : palette.muted)
                    }
                    if let repeats = task.recurrence { meta("repeat", repeats.label, palette.muted) }
                    if showsProject, let project = library.planner.project(task.projectID) {
                        HStack(spacing: 5) { Circle().fill(Color(label: project.color)).frame(width: 7, height: 7); Text(project.name) }
                    }
                    if !task.comments.isEmpty { meta("text.bubble", "\(task.comments.count)", palette.muted) }
                    if let note = task.sourceNote { meta("doc.text", Paths.title(note), palette.muted) }
                }
                .font(.deckle(.footnote))
                .foregroundStyle(palette.muted)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 3)
        .contentShape(Rectangle())
    }

    private func meta(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) { Image(systemName: symbol).imageScale(.small); Text(text).lineLimit(1) }.foregroundStyle(color)
    }
}
