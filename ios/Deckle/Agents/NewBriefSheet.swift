import SwiftUI
import DeckleKit

struct NewBriefSheet: View {
    @State private var brief = NewBrief()
    @State private var template = "Blank"
    @State private var isPicking = false
    @State private var isNaming = false
    @State private var name = ""
    @State private var error: String?
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss

    init(project: String = "") {
        var brief = NewBrief()
        brief.project = project
        _brief = State(initialValue: brief)
    }

    private var isReady: Bool { !brief.project.isEmpty && !brief.title.allSatisfy(\.isWhitespace) && !brief.instructions.allSatisfy(\.isWhitespace) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("What do you want done?", text: $brief.title, axis: .vertical).font(.deckle(.title3, .medium)).accessibilityIdentifier("brief-title")
                    Picker("Project", selection: $brief.project) {
                        if brief.project.isEmpty { Text("Choose…").tag("") }
                        ForEach(library.projects.sorted { $0.name < $1.name }) { Text($0.name).tag($0.name) }
                    }
                    Button("New project", systemImage: "plus") { name = ""; isNaming = true }
                }
                .listRowBackground(palette.page)
                Section {
                    Picker("Start from", selection: $template) { ForEach(NewBrief.templates) { Text($0.label).tag($0.label) } }
                    TextField("Instructions, in Markdown if you like", text: $brief.instructions, axis: .vertical).lineLimit(6...).accessibilityIdentifier("brief-instructions")
                } header: { SectionLabel("Instructions") }
                .listRowBackground(palette.page)
                Section {
                    ForEach(brief.files) { file in
                        Label(file.path, systemImage: FileIcon.symbol(file.path)).lineLimit(1)
                    }
                    .onDelete { brief.files.remove(atOffsets: $0) }
                    Button("Attach files, folders or ZIPs", systemImage: "paperclip") { isPicking = true }
                } header: { SectionLabel("To work from") }
                .listRowBackground(palette.page)
                Section {
                    Flow(spacing: 8) {
                        ForEach(NewBrief.outputTypes, id: \.self) { type in
                            FilterChip(title: type, isOn: brief.outputs.contains(type)) {
                                if brief.outputs.contains(type) { brief.outputs.removeAll { $0 == type } } else { brief.outputs.append(type) }
                            }
                        }
                    }
                    .padding(.vertical, 4)
                } header: { SectionLabel("What you want back") }
                .listRowBackground(palette.page)
                Section {
                    HStack {
                        Text("Agent")
                        TextField("Whoever is free", text: $brief.agent).multilineTextAlignment(.trailing).textInputAutocapitalization(.never).autocorrectionDisabled()
                        if !library.runs.agents.isEmpty {
                            Menu("Choose", systemImage: "chevron.up.chevron.down") {
                                Button("Whoever is free") { brief.agent = "" }
                                ForEach(library.runs.agents) { agent in Button(agent.name) { brief.agent = agent.name } }
                            }
                            .labelStyle(.iconOnly)
                        }
                    }
                    Picker("Priority", selection: $brief.priority) {
                        Text("Urgent").tag(1); Text("High").tag(2); Text("Normal").tag(3); Text("Low").tag(4)
                    }
                    OptionalDay(title: "Start", symbol: "play", day: $brief.start)
                    OptionalDay(title: "Due", symbol: "calendar", day: $brief.due)
                    Picker("Repeat", selection: $brief.repeats) {
                        Text("Never").tag(Recurrence.Frequency?.none)
                        Text("Daily").tag(Recurrence.Frequency?.some(.daily))
                        Text("Weekly").tag(Recurrence.Frequency?.some(.weekly))
                        Text("Monthly").tag(Recurrence.Frequency?.some(.monthly))
                    }
                }
                .listRowBackground(palette.page)
            }
            .deckleList()
            .navigationTitle("New brief")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Queue") {
                        do { try library.createBrief(brief); dismiss() } catch { self.error = error.localizedDescription }
                    }
                    .disabled(!isReady)
                }
            }
            .onChange(of: template) { old, new in
                // Only over a blank page, or the template it replaces.
                func text(_ label: String) -> String { NewBrief.templates.first { $0.label == label }?.instructions ?? "" }
                guard brief.instructions.allSatisfy(\.isWhitespace) || brief.instructions == text(old) else { return }
                brief.instructions = text(new)
                brief.outputs = NewBrief.templates.first { $0.label == new }?.outputs ?? []
            }
            .fileImporter(isPresented: $isPicking, allowedContentTypes: [.item, .folder], allowsMultipleSelection: true) { result in
                do { brief.files += try Import.read(try result.get()) } catch { self.error = error.localizedDescription }
            }
            .alert("New project", isPresented: $isNaming) {
                TextField("Name", text: $name)
                Button("Create") {
                    do { brief.project = Paths.name(try library.createProject(name, summary: "").folder) } catch { self.error = error.localizedDescription }
                }
                Button("Cancel", role: .cancel) {}
            }
            .errorAlert($error)
        }
        .onAppear { if brief.project.isEmpty, library.projects.count == 1 { brief.project = library.projects[0].name } }
        .interactiveDismissDisabled(!brief.title.isEmpty || !brief.instructions.isEmpty)
    }
}
