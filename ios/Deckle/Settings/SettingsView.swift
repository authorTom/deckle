import SwiftUI
import DeckleKit

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @AppStorage("appearance") private var appearance = "system"
    @AppStorage("theme") private var theme = "deckle"
    @AppStorage("notifications") private var notifications = false
    @State private var limit = AppModel.offlineLimit
    @State private var isSigningOut = false
    @State private var isSigningIn = false
    @State private var export: SharedFile?
    @State private var isExporting = false
    @State private var taps = 0
    @State private var error: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    LabeledContent("Server", value: model.address?.host() ?? "")
                    LabeledContent("Last synced", value: library.lastSync?.ago ?? "Not yet")
                    if library.pendingChanges > 0 { LabeledContent("Waiting to sync", value: "\(library.pendingChanges)") }
                    status
                    Button("Sync now", systemImage: "arrow.triangle.2.circlepath") { Task { await model.sync() } }.disabled(library.status == .syncing)
                } header: { SectionLabel(library.name.isEmpty ? "Library" : library.name) }
                .listRowBackground(palette.page)

                Section {
                    Picker("Keep files up to", selection: $limit) {
                        Text("5 MB").tag(5_000_000); Text("20 MB").tag(20_000_000); Text("100 MB").tag(100_000_000); Text("Any size").tag(Int.max)
                    }
                    .onChange(of: limit) { AppModel.offlineLimit = limit; Task { await model.sync() } }
                } header: { SectionLabel("Offline") } footer: {
                    Text("Notes are always kept on this device. Bigger files are fetched when you open them.").font(.deckle(.footnote))
                }
                .listRowBackground(palette.page)

                Section {
                    Picker("Mode", selection: $appearance) { Text("System").tag("system"); Text("Light").tag("light"); Text("Dark").tag("dark") }.pickerStyle(.segmented)
                    ForEach(Theme.all.filter { $0.id != "springfield" || taps >= 7 || theme == "springfield" }) { item in themeRow(item) }
                } header: { SectionLabel("Appearance") }
                .listRowBackground(palette.page)

                Section {
                    Toggle("Tell me when an agent needs me", isOn: Binding(get: { notifications }, set: { on in
                        if on { Task { if await !model.enableNotifications() { error = "Turn on notifications for Deckle in the Settings app first." } } } else { model.disableNotifications() }
                    }))
                } footer: {
                    Text("Deckle checks in the background when iOS lets it, so these can be a while behind.").font(.deckle(.footnote))
                }
                .listRowBackground(palette.page)

                Section {
                    Button(isExporting ? "Preparing the ZIP…" : "Export the library as a ZIP", systemImage: "archivebox", action: exportLibrary).disabled(isExporting)
                    if let address = model.address { Link(destination: address) { Label("Open Deckle on the web", systemImage: "safari") } }
                    Button("Sign out", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive) { isSigningOut = true }.foregroundStyle(palette.danger)
                } footer: {
                    Text("Deckle \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                        .font(.deckle(.footnote)).frame(maxWidth: .infinity).padding(.top, 12)
                        .onTapGesture { taps += 1 }
                }
                .listRowBackground(palette.page)
            }
            .deckleList()
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .sheet(item: $export) { ShareSheet(items: [$0.url]) }
            .sheet(isPresented: $isSigningIn) { Themed { PasswordSheet() } }
            .confirmationDialog("Sign out of this library?", isPresented: $isSigningOut, titleVisibility: .visible) {
                Button(library.pendingChanges > 0 ? "Sign out and lose them" : "Sign out", role: .destructive) { dismiss(); Task { await model.disconnect() } }
            } message: {
                Text(library.pendingChanges > 0
                     ? "\(library.pendingChanges) \(library.pendingChanges == 1 ? "change hasn't" : "changes haven't") reached your server yet, and would be lost."
                     : "The copy on this device is removed. Your server keeps everything.")
            }
            .errorAlert($error)
        }
    }

    @ViewBuilder private var status: some View {
        switch library.status {
        case .idle: EmptyView()
        case .syncing: Label("Syncing…", systemImage: "arrow.triangle.2.circlepath").foregroundStyle(palette.muted)
        case .offline(let message): Label(message, systemImage: "wifi.slash").foregroundStyle(palette.muted)
        case .needsPassword(let message): Button(message, systemImage: "lock") { isSigningIn = true }
        }
    }

    private func themeRow(_ item: Theme) -> some View {
        Button { theme = item.id } label: {
            HStack(spacing: 14) {
                HStack(spacing: -8) {
                    ForEach([item.light.fill, item.light.soft, item.dark.page], id: \.self) { color in
                        Circle().fill(color).frame(width: 24, height: 24).overlay { Circle().strokeBorder(palette.line) }
                    }
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.name).font(.deckle(.body, .medium))
                    Text(item.summary).font(.deckle(.footnote)).foregroundStyle(palette.muted)
                }
                Spacer()
                if theme == item.id { Image(systemName: "checkmark").foregroundStyle(palette.accent) }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(theme == item.id ? .isSelected : [])
    }

    private func exportLibrary() {
        isExporting = true
        Task {
            do { export = SharedFile(url: try await LibraryExport.zip(library)) } catch { self.error = error.localizedDescription }
            isExporting = false
        }
    }
}

/// The whole library as a ZIP of ordinary files, the same as the web app's.
enum LibraryExport {
    @MainActor static func zip(_ library: Library) async throws -> URL {
        let name = library.name.isEmpty ? "Deckle" : library.name.replacingOccurrences(of: "/", with: "-")
        let base = FileManager.default.temporaryDirectory.appending(path: "Export")
        try? FileManager.default.removeItem(at: base)
        let folder = base.appending(path: name)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for path in library.folders { try FileManager.default.createDirectory(at: folder.appending(path: path), withIntermediateDirectories: true) }
        for entry in library.files {
            let file = folder.appending(path: entry.path)
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try await library.contents(entry.id).write(to: file)
        }
        return try await Task.detached {
            // Asking to read a folder "for uploading" is how the system makes a ZIP.
            var problem: NSError?
            var result: Result<URL, Error> = .failure(CocoaError(.fileReadUnknown))
            NSFileCoordinator().coordinate(readingItemAt: folder, options: .forUploading, error: &problem) { zipped in
                result = Result {
                    let out = base.appending(path: "\(name) \(Days.today()).zip")
                    try FileManager.default.copyItem(at: zipped, to: out)
                    return out
                }
            }
            if let problem { throw problem }
            return try result.get()
        }.value
    }
}

/// The server's password changed, or was never saved.
struct PasswordSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var password = ""
    @State private var error: String?
    @State private var isWorking = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Library password", text: $password).textContentType(.password).onSubmit(signIn)
                } footer: {
                    Text(error ?? "Everything you've written here is safe. It syncs once you're signed in.")
                        .font(.deckle(.footnote)).foregroundStyle(error == nil ? palette.muted : palette.danger)
                }
                .listRowBackground(palette.page)
            }
            .deckleList()
            .navigationTitle("Sign in again")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Sign in", action: signIn).disabled(password.isEmpty || isWorking) }
            }
        }
        .presentationDetents([.medium])
    }

    private func signIn() {
        guard let address = model.address else { return }
        isWorking = true
        Task {
            do { try await model.connect(to: address, password: password); dismiss() } catch { self.error = error.localizedDescription }
            isWorking = false
        }
    }
}
