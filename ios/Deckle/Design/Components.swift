import SwiftUI
import DeckleKit

/// Applies the chosen theme to everything inside.
struct Themed<Content: View>: View {
    @AppStorage("theme") private var theme = "deckle"
    @AppStorage("appearance") private var appearance = "system"
    @Environment(\.colorScheme) private var scheme
    @ViewBuilder let content: Content

    private var palette: Palette {
        let dark = appearance == "system" ? scheme == .dark : appearance == "dark"
        return dark ? Theme.named(theme).dark : Theme.named(theme).light
    }

    var body: some View {
        content
            .environment(\.palette, palette)
            .font(.deckle())
            .foregroundStyle(palette.text)
            .tint(palette.accent)
            .preferredColorScheme(appearance == "system" ? nil : appearance == "dark" ? .dark : .light)
    }
}

extension View {
    /// A list on the desk, with its rows on paper.
    func deckleList() -> some View { modifier(DeckleList()) }

    /// An alert for something that went wrong, cleared when it is dismissed.
    func errorAlert(_ message: Binding<String?>) -> some View {
        alert("That didn't work", isPresented: Binding(get: { message.wrappedValue != nil }, set: { if !$0 { message.wrappedValue = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message.wrappedValue ?? "")
        }
    }
}

private struct DeckleList: ViewModifier {
    @Environment(\.palette) private var palette
    func body(content: Content) -> some View {
        content
            // Named, because a sidebar would otherwise choose a plainer one.
            .listStyle(.insetGrouped)
            .scrollContentBackground(.hidden)
            .background(palette.desk.ignoresSafeArea())
    }
}

struct SectionLabel: View {
    let title: String
    var count: Int?
    @Environment(\.palette) private var palette

    init(_ title: String, count: Int? = nil) {
        self.title = title
        self.count = count
    }

    var body: some View {
        HStack(spacing: 6) {
            Text(title).font(.deckle(.subheadline, .semibold)).foregroundStyle(palette.text)
            if let count { Text("\(count)").font(.deckle(.subheadline)).foregroundStyle(palette.faint) }
        }
        .textCase(nil)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
    }
}

/// A small rounded label: a tag, a status, a count.
struct Pill: View {
    enum Style { case soft, outline, solid }
    let text: String
    var style = Style.soft
    @Environment(\.palette) private var palette

    init(_ text: String, _ style: Style = .soft) {
        self.text = text
        self.style = style
    }

    var body: some View {
        Text(text)
            .font(.deckle(.caption, .medium))
            .lineLimit(1)
            .padding(.horizontal, 9)
            .padding(.vertical, 4)
            .foregroundStyle(style == .solid ? palette.onFill : style == .soft ? palette.accent : palette.text)
            .background(style == .solid ? palette.fill : style == .soft ? palette.soft : .clear, in: Capsule())
            .overlay { if style == .outline { Capsule().strokeBorder(palette.line) } }
    }
}

/// One choice in a row of filters.
struct FilterChip: View {
    let title: String
    var count = 0
    var color: Color?
    let isOn: Bool
    let action: () -> Void
    @Environment(\.palette) private var palette

    var body: some View {
        Button(action: action) {
            HStack(spacing: 6) {
                if let color { Circle().fill(color).frame(width: 8, height: 8) }
                Text(title)
                if count > 0 { Text("\(count)").opacity(0.7) }
            }
            .font(.deckle(.subheadline, .medium))
            .padding(.horizontal, 14)
            .frame(minHeight: 36)
            .foregroundStyle(isOn ? palette.onFill : palette.muted)
            .background(isOn ? palette.fill : palette.page, in: Capsule())
            .overlay { if !isOn { Capsule().strokeBorder(palette.line) } }
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

struct PrimaryButton: ButtonStyle {
    var isWide = false
    @Environment(\.palette) private var palette
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.deckle(.body, .semibold))
            .frame(maxWidth: isWide ? .infinity : nil)
            .padding(.horizontal, 20)
            .frame(minHeight: 46)
            .foregroundStyle(palette.onFill)
            .background(palette.fill.opacity(configuration.isPressed ? 0.8 : 1), in: Capsule())
            .opacity(isEnabled ? 1 : 0.4)
            .contentShape(Capsule())
    }
}

struct QuietButton: ButtonStyle {
    @Environment(\.palette) private var palette

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.deckle(.body, .medium))
            .padding(.horizontal, 18)
            .frame(minHeight: 46)
            .foregroundStyle(palette.text)
            .background(configuration.isPressed ? palette.pressed : palette.page, in: Capsule())
            .overlay { Capsule().strokeBorder(palette.line) }
            .contentShape(Capsule())
    }
}

/// A folder's initial on a colour that stays the same for that folder.
struct FolderBadge: View {
    let path: String
    var size: CGFloat = 30

    private static let colors: [UInt32] = [0x9BE4F0, 0xFBCB8B, 0xFFB3CD, 0xB9B3FF, 0xA5E3BF, 0xF7DD83]

    var body: some View {
        // String.hashValue changes between launches; this doesn't.
        let hash = path.unicodeScalars.reduce(UInt32(0)) { $0 &* 31 &+ $1.value }
        Text(Paths.name(path).prefix(1).uppercased())
            .font(.custom(Face.bold.rawValue, fixedSize: size * 0.5))
            .foregroundStyle(Color(hex: 0x0E253E))
            .frame(width: size, height: size)
            .background(Color(hex: Self.colors[Int(hash % 6)]), in: RoundedRectangle(cornerRadius: size * 0.3))
            .accessibilityHidden(true)
    }
}

struct FileIcon: View {
    let path: String
    @Environment(\.palette) private var palette

    static func symbol(_ path: String) -> String {
        if Library.isImage(path) { return "photo" }
        switch Paths.ext(path) {
        case "md": return "doc.text"
        case "pdf": return "doc.richtext"
        case "xls", "xlsx", "csv", "ods", "tsv", "numbers": return "tablecells"
        case "ppt", "pptx", "odp", "key": return "rectangle.on.rectangle.angled"
        case "doc", "docx", "odt", "rtf", "pages": return "doc.plaintext"
        case "mp3", "m4a", "wav", "aac", "flac", "ogg": return "waveform"
        case "mp4", "mov", "m4v", "webm": return "film"
        case "zip", "gz", "tar", "7z": return "doc.zipper"
        case "json", "js", "ts", "py", "swift", "html", "css", "sh", "yml", "yaml", "xml", "sql", "go", "rs": return "chevron.left.forwardslash.chevron.right"
        default: return "doc"
        }
    }

    var body: some View {
        Image(systemName: Self.symbol(path))
            .font(.system(size: 17))
            .foregroundStyle(palette.accent)
            .frame(width: 30, height: 30)
            .accessibilityHidden(true)
    }
}

/// A note or file as a row: its icon, its name, where it is and how it stands.
struct EntryRow: View {
    let entry: Entry
    var showsFolder = false
    var snippet = ""
    @Environment(\.palette) private var palette

    var body: some View {
        HStack(spacing: 12) {
            FileIcon(path: entry.path)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.title).font(.deckle(.body, .medium)).lineLimit(2)
                if !snippet.isEmpty {
                    Text(snippet).font(.deckle(.subheadline)).foregroundStyle(palette.muted).lineLimit(2)
                }
                HStack(spacing: 5) {
                    if showsFolder, !entry.folder.isEmpty { Text(Paths.name(entry.folder)).lineLimit(1); Text("·") }
                    Text(entry.updatedAt.ago)
                    if let size = entry.size { Text("·"); Text(Int64(size), format: .byteCount(style: .file)) }
                }
                .font(.deckle(.footnote))
                .foregroundStyle(palette.faint)
                .lineLimit(1)
            }
            Spacer(minLength: 0)
            if entry.isDirty {
                Image(systemName: "arrow.up.circle").foregroundStyle(palette.faint).accessibilityLabel("Waiting to sync")
            } else if !entry.isOnDevice {
                Image(systemName: "icloud.and.arrow.down").foregroundStyle(palette.faint).accessibilityLabel("Not on this device")
            }
        }
        .padding(.vertical, 2)
        .contentShape(Rectangle())
    }
}

struct EmptyState: View {
    let symbol: String
    let title: String
    let message: String
    @Environment(\.palette) private var palette

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol)
                .font(.system(size: 26))
                .foregroundStyle(palette.accent)
                .frame(width: 60, height: 60)
                .background(palette.soft, in: RoundedRectangle(cornerRadius: 18))
                .accessibilityHidden(true)
            Text(title).font(.deckle(.title3, .semibold))
            Text(message).font(.deckle(.subheadline)).foregroundStyle(palette.muted).multilineTextAlignment(.center)
        }
        .padding(32)
        .frame(maxWidth: 420)
        .frame(maxWidth: .infinity)
    }
}

/// Lays small things out in rows, wrapping like words.
struct Flow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(subviews, proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? rows.width, height: rows.height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (view, frame) in zip(subviews, arrange(subviews, bounds.width).frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY), proposal: ProposedViewSize(frame.size))
        }
    }

    private func arrange(_ views: Subviews, _ width: CGFloat) -> (frames: [CGRect], width: CGFloat, height: CGFloat) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, widest: CGFloat = 0
        var frames: [CGRect] = []
        for view in views {
            var size = view.sizeThatFits(.unspecified)
            size.width = min(size.width, width)
            if x > 0, x + size.width > width { x = 0; y += row + spacing; row = 0 }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            row = max(row, size.height)
            widest = max(widest, x - spacing)
        }
        return (frames, widest, y + row)
    }
}

extension Date {
    /// "just now", "5 min ago", "yesterday", or the date once it is older than a week.
    var ago: String {
        let gone = Date().timeIntervalSince(self)
        if gone < 60 { return "just now" }
        if gone < 7 * 86_400 { return formatted(.relative(presentation: .named, unitsStyle: .abbreviated)) }
        return formatted(date: .abbreviated, time: .omitted)
    }
}
