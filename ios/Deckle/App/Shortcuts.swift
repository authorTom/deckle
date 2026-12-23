import AppIntents
import DeckleKit

/// "Add a task to Deckle", from Siri, Shortcuts or the action button. Works offline.
struct AddTaskIntent: AppIntent {
    static let title: LocalizedStringResource = "Add a task"
    static let description = IntentDescription("Adds a task to your Deckle inbox, or for today.")

    @Parameter(title: "Task", requestValueDialog: "What needs doing?") var task: String
    @Parameter(title: "Due today", default: false) var isDueToday: Bool

    @MainActor func perform() async throws -> some IntentResult & ProvidesDialog {
        guard let library = AppModel.shared.library else { return .result(dialog: "Open Deckle and connect to your server first.") }
        try library.addTask(TaskDraft(title: task, due: isDueToday ? Days.today() : nil))
        await AppModel.shared.sync()
        return .result(dialog: "Added “\(task)”.")
    }
}

struct TodaysNoteIntent: AppIntent {
    static let title: LocalizedStringResource = "Open today's note"
    static let openAppWhenRun = true

    @MainActor func perform() async throws -> some IntentResult {
        if let library = AppModel.shared.library {
            let note = try library.dailyNote()
            AppModel.shared.tab = .notes
            AppModel.shared.opening = .entry(note.id)
        }
        return .result()
    }
}

struct DeckleShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: AddTaskIntent(), phrases: ["Add a task to \(.applicationName)", "New \(.applicationName) task"], shortTitle: "Add a task", systemImageName: "checklist")
        AppShortcut(intent: TodaysNoteIntent(), phrases: ["Open today's note in \(.applicationName)"], shortTitle: "Today's note", systemImageName: "calendar")
    }
}
