import SwiftUI
import DeckleKit

/// The first screen: where is your Deckle?
struct ConnectView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.palette) private var palette
    @AppStorage("lastAddress") private var typed = ""
    @State private var password = ""
    @State private var error: String?
    @State private var isConnecting = false
    @FocusState private var focus: Field?

    private enum Field { case address, password }
    private var address: URL? { DeckleServer.address(from: typed) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 28) {
                    HStack(spacing: 10) {
                        DeckleMark().fill(.white).frame(width: 26, height: 28)
                        Text("Deckle").font(.deckle(.title2, .semibold)).kerning(-0.6)
                    }
                    Text("Your notes,\nwherever you are.")
                        .font(.custom(Face.semibold.rawValue, size: 42, relativeTo: .largeTitle))
                        .kerning(-1.8)
                        .lineSpacing(-4)
                        .accessibilityAddTraits(.isHeader)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 24)
                .padding(.top, 36)
                .padding(.bottom, 96)
                .frame(maxWidth: .infinity, alignment: .leading)

                form
                    .padding(.horizontal, 16)
                    .offset(y: -44)
            }
            .frame(maxWidth: 560)
            .frame(maxWidth: .infinity)
            .background(alignment: .top) {
                TornEdge().fill(Color(hex: 0x4C47E4)).frame(height: 1000).offset(y: -680).ignoresSafeArea()
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .background(palette.desk.ignoresSafeArea())
        // Black figures on indigo can't be read.
        .statusBarHidden()
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Connect to your server").font(.deckle(.title3, .semibold))
                Text("Your library is copied to this device, so you can read and write with no connection. Changes sync when you're back.")
                    .font(.deckle(.subheadline)).foregroundStyle(palette.muted)
            }
            field("Server address") {
                TextField("deckle.example.com", text: $typed)
                    .keyboardType(.URL)
                    .textContentType(.URL)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($focus, equals: .address)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
                    .accessibilityIdentifier("address")
            }
            field("Library password") {
                SecureField("Leave empty if there isn't one", text: $password)
                    .textContentType(.password)
                    .focused($focus, equals: .password)
                    .submitLabel(.go)
                    .onSubmit(connect)
                    .accessibilityIdentifier("password")
            }
            if address?.scheme == "http" {
                Label("This address isn't encrypted. That's fine on your own network or a VPN such as Tailscale. Anywhere else, use HTTPS.", systemImage: "lock.open")
                    .font(.deckle(.footnote)).foregroundStyle(palette.muted)
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle")
                    .font(.deckle(.subheadline, .medium)).foregroundStyle(palette.danger)
            }
            Button(action: connect) {
                if isConnecting { ProgressView().tint(palette.onFill) } else { Text("Connect") }
            }
            .buttonStyle(PrimaryButton(isWide: true))
            .disabled(address == nil || isConnecting)
        }
        .padding(22)
        .background {
            // On the card alone, or everything inside would cast one too.
            RoundedRectangle(cornerRadius: 26).fill(palette.page).shadow(color: Color(hex: 0x2F2882).opacity(0.18), radius: 28, y: 14)
        }
    }

    private func field(_ label: String, @ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.deckle(.footnote, .semibold)).foregroundStyle(palette.muted)
            content()
                .padding(.horizontal, 14)
                .frame(minHeight: 48)
                .background(palette.raised, in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(palette.line) }
        }
    }

    private func connect() {
        guard let address, !isConnecting else { return }
        focus = nil
        isConnecting = true
        error = nil
        Task {
            do { try await model.connect(to: address, password: password) }
            catch { self.error = error.localizedDescription }
            isConnecting = false
        }
    }
}

/// Deckle's mark: a sheet of paper, trimmed top and bottom, torn at the sides.
struct DeckleMark: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: r.minX + (x - 3.4) / 17 * r.width, y: r.minY + (y - 2.5) / 19 * r.height)
        }
        var path = Path()
        path.move(to: p(4.6, 2.5))
        path.addLine(to: p(19.4, 2.5))
        path.addQuadCurve(to: p(19.2, 8.8), control: p(21.3, 5.6))
        path.addQuadCurve(to: p(19.5, 15.2), control: p(17.4, 12))
        path.addQuadCurve(to: p(19.2, 21.5), control: p(21.2, 18.3))
        path.addLine(to: p(4.6, 21.5))
        path.addQuadCurve(to: p(4.9, 12.8), control: p(2.6, 17.2))
        path.addQuadCurve(to: p(4.6, 2.5), control: p(6.6, 7.5))
        return path
    }
}

/// A block of colour whose lower edge is torn like handmade paper.
struct TornEdge: Shape {
    func path(in r: CGRect) -> Path {
        var path = Path()
        path.move(to: r.origin)
        path.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        for x in stride(from: r.maxX, through: r.minX, by: -3) {
            let t = Double(x)
            let y = sin(t * 0.021) * 4 + sin(t * 0.058 + 1.3) * 2.2 + sin(t * 0.13 + 0.4) * 1.1
            path.addLine(to: CGPoint(x: x, y: r.maxY - 8 + y))
        }
        path.addLine(to: CGPoint(x: r.minX, y: r.maxY - 8))
        path.closeSubpath()
        return path
    }
}
