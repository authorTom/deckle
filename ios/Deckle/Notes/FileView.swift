import QuickLook
import SwiftUI
import DeckleKit

/// Any file that isn't a note: a PDF, a photo, a spreadsheet an agent made.
struct FileView: View {
    let id: UUID
    @Environment(Library.self) private var library
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var actions = ItemActions()
    @State private var url: URL?
    @State private var text: String?
    @State private var error: String?

    /// Files that are really text, which the system previewer mostly won't show.
    private static let code: Set<String> = ["txt", "json", "yaml", "yml", "toml", "xml", "js", "mjs", "ts", "tsx", "jsx", "py", "rb", "go", "rs", "swift",
                                            "java", "kt", "c", "h", "cpp", "cs", "php", "sh", "sql", "css", "scss", "ini", "conf", "env", "log", "markdown", "r"]

    private var savedBy: ActivityEvent? {
        guard let path = library.entry(id)?.path else { return nil }
        return library.activity.first { $0.target == path && $0.isReviewable }
    }

    var body: some View {
        let entry = library.entry(id)
        Group {
            if let error {
                VStack(spacing: 8) {
                    EmptyState(symbol: "icloud.slash", title: "Can't open this yet", message: error)
                    Button("Try again") { self.error = nil }.buttonStyle(QuietButton())
                }
                .frame(maxHeight: .infinity)
            } else if let text {
                ScrollView([.vertical, .horizontal]) {
                    Text(text).font(.deckle(.footnote, .mono)).textSelection(.enabled).padding(18)
                }
            } else if let url {
                Preview(url: url).ignoresSafeArea(edges: .bottom)
            } else {
                ProgressView("Fetching…").frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.desk.ignoresSafeArea())
        .safeAreaInset(edge: .bottom) { if let entry { details(entry) } }
        .navigationTitle(entry?.title ?? "")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let entry {
                ToolbarItemGroup(placement: .primaryAction) {
                    Button("Share", systemImage: "square.and.arrow.up") { actions.share(entry, from: library) }
                    Menu("More", systemImage: "ellipsis.circle") {
                        Button("Rename", systemImage: "pencil") { actions.rename(entry) }
                        Button("Move to folder…", systemImage: "folder") { actions.moving = .entry(id) }
                        Button("Move to recycle bin", systemImage: "trash", role: .destructive) {
                            actions.attempt { try library.trash(id) }
                            dismiss()
                        }
                    }
                }
            }
        }
        .itemActions(actions)
        .task(id: "\(library.contentVersion[id] ?? 0) \(error == nil)") {
            guard error == nil, let entry = library.entry(id) else { return }
            do {
                if Self.code.contains(entry.ext) {
                    text = String(decoding: try await library.contents(id).prefix(400_000), as: UTF8.self)
                } else {
                    url = try await library.export(id)
                }
            } catch { self.error = error.localizedDescription }
        }
    }

    private func details(_ entry: Entry) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 5) {
                if let size = entry.size { Text(Int64(size), format: .byteCount(style: .file)); Text("·") }
                Text(entry.updatedAt.ago)
                if let savedBy { Text("·"); Text("saved by \(savedBy.actor)") }
            }
            if let message = savedBy?.message { Text(message).foregroundStyle(palette.text).lineLimit(3) }
            let links = library.backlinks(to: id)
            if !links.isEmpty { Text("Linked from " + links.map(\.entry.title).formatted(.list(type: .and))).lineLimit(2) }
        }
        .font(.deckle(.footnote))
        .foregroundStyle(palette.muted)
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(palette.page)
        .overlay(alignment: .top) { Rectangle().fill(palette.line).frame(height: 1) }
    }
}

private struct Preview: UIViewControllerRepresentable {
    let url: URL

    func makeCoordinator() -> Source { Source(url: url) }

    func makeUIViewController(context: Context) -> QLPreviewController {
        let controller = QLPreviewController()
        controller.dataSource = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: QLPreviewController, context: Context) {
        guard context.coordinator.url != url else { return }
        context.coordinator.url = url
        controller.reloadData()
    }

    final class Source: NSObject, QLPreviewControllerDataSource {
        var url: URL
        init(url: URL) { self.url = url }
        func numberOfPreviewItems(in controller: QLPreviewController) -> Int { 1 }
        func previewController(_ controller: QLPreviewController, previewItemAt index: Int) -> QLPreviewItem { url as NSURL }
    }
}
