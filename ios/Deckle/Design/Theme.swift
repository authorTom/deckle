import SwiftUI

/// The colours of one theme in one mode. The same palettes as the web app
/// (`src/styles/theme.css` and `themes.css`), so the two look like one product.
struct Palette: Equatable {
    /// The sheet that notes and cards sit on, and the desk behind it.
    let page, desk: Color
    let raised, pressed, line: Color
    let text, muted, faint: Color
    let accent, onAccent, soft: Color
    let danger, urgent, high, medium: Color
    /// A solid control, such as the main button.
    let fill, onFill: Color
    /// Tiles for quotes, and for an agent waiting on an answer.
    let quote, ask: Color
    let codeBackground, codeText: Color

    init(page: UInt32, desk: UInt32, raised: UInt32, pressed: UInt32, line: UInt32, text: UInt32, muted: UInt32, faint: UInt32,
         accent: UInt32, onAccent: UInt32, soft: UInt32, danger: UInt32, urgent: UInt32, high: UInt32, medium: UInt32,
         fill: UInt32, onFill: UInt32, quote: UInt32, ask: UInt32, codeBackground: UInt32, codeText: UInt32) {
        self.page = Color(hex: page); self.desk = Color(hex: desk)
        self.raised = Color(hex: raised); self.pressed = Color(hex: pressed); self.line = Color(hex: line)
        self.text = Color(hex: text); self.muted = Color(hex: muted); self.faint = Color(hex: faint)
        self.accent = Color(hex: accent); self.onAccent = Color(hex: onAccent); self.soft = Color(hex: soft)
        self.danger = Color(hex: danger); self.urgent = Color(hex: urgent); self.high = Color(hex: high); self.medium = Color(hex: medium)
        self.fill = Color(hex: fill); self.onFill = Color(hex: onFill)
        self.quote = Color(hex: quote); self.ask = Color(hex: ask)
        self.codeBackground = Color(hex: codeBackground); self.codeText = Color(hex: codeText)
    }

    func priority(_ p: Int) -> Color {
        switch p {
        case 1: return urgent
        case 2: return high
        case 3: return medium
        default: return faint
        }
    }
}

struct Theme: Identifiable, Equatable {
    let id: String
    let name: String
    let summary: String
    let light: Palette
    let dark: Palette

    static let all: [Theme] = [
        Theme(id: "deckle", name: "Deckle", summary: "Navy ink, indigo and lilac",
              light: Palette(page: 0xFFFFFF, desk: 0xF8FBFE, raised: 0xF5F7FC, pressed: 0xEEF1F9, line: 0xD8DFE7, text: 0x0E253E, muted: 0x4C5C71, faint: 0x5E6D83, accent: 0x4C47E4, onAccent: 0xFFFFFF, soft: 0xE5E2FF, danger: 0xC81E3F, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x4C47E4, onFill: 0xFFFFFF, quote: 0xE6F8FB, ask: 0xFCEACE, codeBackground: 0x09182F, codeText: 0xD6DEEF),
              dark: Palette(page: 0x09182F, desk: 0x040F23, raised: 0x12223D, pressed: 0x1A2B49, line: 0x243554, text: 0xEEF2FB, muted: 0xB4C0D8, faint: 0x8C98B2, accent: 0xB7B5FC, onAccent: 0x09182F, soft: 0x2D2E6F, danger: 0xFF8096, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0x5A55EA, onFill: 0xFFFFFF, quote: 0x0E2F42, ask: 0x3A2D1D, codeBackground: 0x040F23, codeText: 0xD6DEEF)),
        Theme(id: "slate", name: "Slate", summary: "Cool greys with a clear blue",
              light: Palette(page: 0xFFFFFF, desk: 0xF1F5F9, raised: 0xF8FAFC, pressed: 0xEEF2F7, line: 0xE2E8F0, text: 0x0F172A, muted: 0x475569, faint: 0x5C6E8A, accent: 0x1557E6, onAccent: 0xFFFFFF, soft: 0xD8E3FB, danger: 0xDC2626, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x1557E6, onFill: 0xFFFFFF, quote: 0xF8FAFC, ask: 0xD8E3FB, codeBackground: 0xF8FAFC, codeText: 0x0F172A),
              dark: Palette(page: 0x0F172A, desk: 0x0A1120, raised: 0x16213A, pressed: 0x1E293B, line: 0x24304A, text: 0xE2E8F0, muted: 0x9BA9BD, faint: 0x8492A6, accent: 0x63A7FA, onAccent: 0x0F172A, soft: 0x1E3A5F, danger: 0xF87171, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0x63A7FA, onFill: 0x0F172A, quote: 0x16213A, ask: 0x1E3A5F, codeBackground: 0x16213A, codeText: 0xE2E8F0)),
        Theme(id: "nord", name: "Nord", summary: "Arctic blues, low glare",
              light: Palette(page: 0xECEFF4, desk: 0xDDE2EA, raised: 0xE5E9F0, pressed: 0xDBE1EA, line: 0xD3DAE6, text: 0x2E3440, muted: 0x475063, faint: 0x576379, accent: 0x3E5777, onAccent: 0xECEFF4, soft: 0xC4CDDA, danger: 0xB04751, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x3E5777, onFill: 0xECEFF4, quote: 0xE5E9F0, ask: 0xC4CDDA, codeBackground: 0xE5E9F0, codeText: 0x2E3440),
              dark: Palette(page: 0x2E3440, desk: 0x272C36, raised: 0x343B48, pressed: 0x3B4252, line: 0x3B4252, text: 0xECEFF4, muted: 0xCBD3E1, faint: 0xA6B0C1, accent: 0xB0D5E0, onAccent: 0x2E3440, soft: 0x465A67, danger: 0xD18D93, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0xB0D5E0, onFill: 0x2E3440, quote: 0x343B48, ask: 0x465A67, codeBackground: 0x343B48, codeText: 0xECEFF4)),
        Theme(id: "rose", name: "Rosé", summary: "Warm mauve, easy after dark",
              light: Palette(page: 0xFAF4ED, desk: 0xF4ECE4, raised: 0xFFFAF3, pressed: 0xF2E9E1, line: 0xE6DAD0, text: 0x494263, muted: 0x57536C, faint: 0x6B667A, accent: 0x8A4257, onAccent: 0xFFFFFF, soft: 0xE4CDCD, danger: 0xB4404F, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x8A4257, onFill: 0xFFFFFF, quote: 0xFFFAF3, ask: 0xE4CDCD, codeBackground: 0xFFFAF3, codeText: 0x494263),
              dark: Palette(page: 0x191724, desk: 0x14121D, raised: 0x1F1D2E, pressed: 0x26233A, line: 0x2A2739, text: 0xE0DEF4, muted: 0xA5A1C0, faint: 0x8E8BA3, accent: 0xEBBCBA, onAccent: 0x191724, soft: 0x3B313C, danger: 0xEB6F92, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0xEBBCBA, onFill: 0x191724, quote: 0x1F1D2E, ask: 0x3B313C, codeBackground: 0x1F1D2E, codeText: 0xE0DEF4)),
        Theme(id: "forest", name: "Forest", summary: "Deep greens and quiet contrast",
              light: Palette(page: 0xFBFDFB, desk: 0xEEF4EF, raised: 0xF1F6F1, pressed: 0xE5EEE6, line: 0xDBE7DC, text: 0x16251B, muted: 0x465B4B, faint: 0x5B6E60, accent: 0x276945, onAccent: 0xFFFFFF, soft: 0xC8DDD1, danger: 0xB53225, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x276945, onFill: 0xFFFFFF, quote: 0xF1F6F1, ask: 0xC8DDD1, codeBackground: 0xF1F6F1, codeText: 0x16251B),
              dark: Palette(page: 0x0E1712, desk: 0x09110D, raised: 0x131E18, pressed: 0x1A291F, line: 0x1F3227, text: 0xE3EFE6, muted: 0xA3B9AA, faint: 0x7B9385, accent: 0x5FD39A, onAccent: 0x0E1712, soft: 0x224634, danger: 0xF0766A, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0x5FD39A, onFill: 0x0E1712, quote: 0x131E18, ask: 0x224634, codeBackground: 0x131E18, codeText: 0xE3EFE6)),
        Theme(id: "mono", name: "Mono", summary: "Greyscale. Nothing competes with the text",
              light: Palette(page: 0xFFFFFF, desk: 0xF2F2F2, raised: 0xF6F6F6, pressed: 0xEDEDED, line: 0xE3E3E3, text: 0x111111, muted: 0x575757, faint: 0x6A6A6A, accent: 0x000000, onAccent: 0xFFFFFF, soft: 0xD0D0D0, danger: 0xB00020, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x000000, onFill: 0xFFFFFF, quote: 0xF6F6F6, ask: 0xD0D0D0, codeBackground: 0xF6F6F6, codeText: 0x111111),
              dark: Palette(page: 0x0B0B0B, desk: 0x050505, raised: 0x141414, pressed: 0x1E1E1E, line: 0x262626, text: 0xF2F2F2, muted: 0xA6A6A6, faint: 0x8A8A8A, accent: 0xFFFFFF, onAccent: 0x0B0B0B, soft: 0x3A3A3A, danger: 0xFF6B6B, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0xFFFFFF, onFill: 0x0B0B0B, quote: 0x141414, ask: 0x3A3A3A, codeBackground: 0x141414, codeText: 0xF2F2F2)),
        Theme(id: "springfield", name: "Springfield", summary: "Mmm… donuts",
              light: Palette(page: 0xFFFDF2, desk: 0xFFF4C7, raised: 0xFFE98A, pressed: 0xFFDF5C, line: 0xE8CD55, text: 0x2B2410, muted: 0x5D4F16, faint: 0x6F622E, accent: 0x18669C, onAccent: 0xFFFFFF, soft: 0xD3E9F8, danger: 0xD33D29, urgent: 0xBF1D60, high: 0xB5590B, medium: 0x0570DE, fill: 0x18669C, onFill: 0xFFFFFF, quote: 0xFFE98A, ask: 0xD3E9F8, codeBackground: 0xFFE98A, codeText: 0x2B2410),
              dark: Palette(page: 0x1B1710, desk: 0x15120C, raised: 0x241F15, pressed: 0x2F2818, line: 0x3D3520, text: 0xF7EDD0, muted: 0xCBBC8E, faint: 0x9D906F, accent: 0xFFD90F, onAccent: 0x1B1710, soft: 0x423810, danger: 0xFF7A5C, urgent: 0xFF8CB8, high: 0xFFB86B, medium: 0x80E9FF, fill: 0xFFD90F, onFill: 0x1B1710, quote: 0x241F15, ask: 0x423810, codeBackground: 0x241F15, codeText: 0xF7EDD0)),
    ]

    static func named(_ id: String) -> Theme { all.first { $0.id == id } ?? all[0] }
}

extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double(hex >> 16 & 0xFF) / 255, green: Double(hex >> 8 & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }

    /// A label colour out of tasks.json or bookmarks.json, such as "#ef4444".
    init(label: String) {
        self.init(hex: UInt32(label.trimmingCharacters(in: CharacterSet(charactersIn: "#")), radix: 16) ?? 0x3B82F6)
    }
}

private struct PaletteKey: EnvironmentKey {
    static let defaultValue = Theme.all[0].light
}

extension EnvironmentValues {
    var palette: Palette {
        get { self[PaletteKey.self] }
        set { self[PaletteKey.self] = newValue }
    }
}

// MARK: - Type

/// Hanken Grotesk and DM Mono, as on the web, scaling with the reader's text size.
enum Face: String {
    case regular = "HankenGrotesk-Regular"
    case italic = "HankenGrotesk-Italic"
    case medium = "HankenGrotesk-Medium"
    case semibold = "HankenGrotesk-SemiBold"
    case bold = "HankenGrotesk-Bold"
    case mono = "DMMono-Regular"
}

extension Font {
    static func deckle(_ style: TextStyle = .body, _ face: Face = .regular) -> Font {
        .custom(face.rawValue, size: UIFont.deckleSize(style), relativeTo: style)
    }
}

extension UIFont {
    fileprivate static func deckleSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: return 34
        case .title: return 28
        case .title2: return 22
        case .title3: return 20
        case .headline, .body: return 17
        case .callout: return 16
        case .subheadline: return 15
        case .footnote: return 13
        case .caption: return 12
        case .caption2: return 11
        default: return 17
        }
    }

    static func deckle(_ size: CGFloat, _ face: Face = .regular, _ style: UIFont.TextStyle = .body) -> UIFont {
        let font = UIFont(name: face.rawValue, size: size) ?? .systemFont(ofSize: size)
        return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
    }
}

/// Navigation bars are UIKit's, so they take their type from here.
@MainActor
func styleNavigationBars() {
    let bar = UINavigationBar.appearance()
    let ink = UIColor { traits in
        let theme = Theme.named(UserDefaults.standard.string(forKey: "theme") ?? "")
        return UIColor(traits.userInterfaceStyle == .dark ? theme.dark.text : theme.light.text)
    }
    bar.largeTitleTextAttributes = [.font: UIFont.deckle(33, .semibold, .largeTitle), .kern: -1.0, .foregroundColor: ink]
    bar.titleTextAttributes = [.font: UIFont.deckle(17, .semibold, .headline), .foregroundColor: ink]
}
