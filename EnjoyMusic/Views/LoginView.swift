import SwiftUI

enum LoginAlbum: String, CaseIterable {
    case lover = "002MRY88057AhY"
    case jj = "004G4ZWA180RuH"
    case thirty = "004gAmZG1Gg2YD"
    case jasmine = "003DFRzD192KKD"
    case childrenOfTheSun = "0041WVfh2vtlJE"

    var caption: String {
        switch self {
        case .lover: "Taylor Swift · Lover"
        case .jj: "林俊杰 · 光阴副本"
        case .thirty: "Adele · 30"
        case .jasmine: "周杰伦 · 七里香"
        case .childrenOfTheSun: "周杰伦 · 太阳之子"
        }
    }

    func advanced(by distance: Int) -> Self {
        let albums = Self.allCases
        let current = albums.firstIndex(of: self) ?? 0
        return albums[(current + distance + albums.count) % albums.count]
    }
}

struct LoginView: View {
    var initialAlbum: LoginAlbum?

    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Field: Hashable { case username, password, invite }
    @FocusState private var focus: Field?
    @State private var showServerSettings = false
    @State private var username = ""
    @State private var password = ""
    @State private var inviteCode = ""
    @State private var isRegistering = false
    @State private var revealPassword = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?

    private var paper: Color { EnjoyTheme.pageBase(for: scheme) }
    private var accent: Color { EnjoyTheme.accentPresets[0].color(for: scheme) }

    var body: some View {
        GeometryReader { geo in
            let top = geo.safeAreaInsets.top
            let available = geo.size.height + top
            let formHeight: CGFloat = isRegistering ? 430 : 362
            let hero = max(top + 64, min(available * 0.51, available - formHeight, geo.size.width * 1.1))
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    LoginArtwork(topInset: top, initialAlbum: initialAlbum)
                        .frame(height: hero)
                        .overlay(alignment: .topTrailing) {
                            serverButton
                                .padding(.top, top + 6)
                                .padding(.trailing, 22)
                        }

                    VStack(spacing: 0) {
                        HStack(spacing: 12) {
                            BrandMark(side: 48)
                            Text("轻柠音乐")
                                .font(.system(.title, design: .rounded, weight: .bold))
                                .accessibilityAddTraits(.isHeader)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 4)
                        .padding(.bottom, 24)

                        credentials
                        if let errorMessage {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(.red)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 12)
                        }
                        submitButton.padding(.top, 24)
                        switchMode.padding(.top, 16)
                    }
                    .frame(maxWidth: 408)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)
                    .frame(maxWidth: .infinity)
                }
                .disabled(isSubmitting)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(.container, edges: .top)
        }
        .background(paper.ignoresSafeArea())
        .tint(accent)
        .sheet(isPresented: $showServerSettings) {
            ServerSettingsView { errorMessage = nil }
        }
    }

    private var serverButton: some View {
        Button {
            focus = nil
            showServerSettings = true
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 19, weight: .medium))
                .foregroundStyle(.primary)
                .frame(width: 42, height: 42)
                .enjoyGlassCircle()
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("服务器设置")
    }

    private var credentials: some View {
        VStack(spacing: 12) {
            row("person") {
                TextField("用户名", text: $username, prompt: Text("用户名").foregroundColor(.secondary))
                    .textContentType(.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            row("lock") {
                Group {
                    if revealPassword {
                        TextField("密码", text: $password, prompt: Text("密码").foregroundColor(.secondary))
                    } else {
                        SecureField("密码", text: $password, prompt: Text("密码").foregroundColor(.secondary))
                    }
                }
                .focused($focus, equals: .password)
                .textContentType(isRegistering ? .newPassword : .password)
                .submitLabel(isRegistering ? .next : .go)
                .onSubmit {
                    if isRegistering { focus = .invite } else { submit() }
                }

                Button {
                    let wasEditing = focus == .password
                    revealPassword.toggle()
                    if wasEditing {
                        Task { @MainActor in focus = .password }
                    }
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .foregroundStyle(.secondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(revealPassword ? "隐藏密码" : "显示密码")
            }
            if isRegistering {
                row("ticket") {
                    TextField("24 位邀请码", text: $inviteCode, prompt: Text("24 位邀请码").foregroundColor(.secondary))
                        .focused($focus, equals: .invite)
                        .submitLabel(.go)
                        .onSubmit { submit() }
                }
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }

    private func row<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            content()
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(minHeight: 56)
        .enjoyGlass(cornerRadius: 28)
    }

    private var submitButton: some View {
        Button(action: submit) {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView().tint(paper)
                }
                Text(isRegistering ? "注册并登录" : "登录")
                    .font(.headline)
            }
            .foregroundStyle(paper)
            .frame(maxWidth: .infinity, minHeight: 54)
            .modifier(LoginButtonGlass())
        }
        .buttonStyle(.plain)
    }

    private var switchMode: some View {
        Button {
            focus = nil
            withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) {
                isRegistering.toggle()
                password = ""
                inviteCode = ""
                revealPassword = false
                errorMessage = nil
            }
        } label: {
            Text(isRegistering ? "已有账号？返回登录" : "使用邀请码注册")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(accent)
                .padding(.horizontal, 20)
                .frame(minHeight: 44)
                .enjoyGlass(cornerRadius: 22, interactive: true)
        }
        .buttonStyle(.plain)
    }

    private func submit() {
        guard !isSubmitting else { return }
        errorMessage = nil
        guard APIClient.shared.isConfigured else {
            focus = nil
            showServerSettings = true
            return
        }
        guard !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            focus = .username
            errorMessage = "请输入用户名"
            return
        }
        guard !password.isEmpty else {
            focus = .password
            errorMessage = "请输入密码"
            return
        }
        if isRegistering && inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            focus = .invite
            errorMessage = "请输入邀请码"
            return
        }
        focus = nil
        isSubmitting = true
        Task { @MainActor in
            defer { isSubmitting = false }
            do {
                if isRegistering {
                    try await account.register(username: username, password: password, inviteCode: inviteCode)
                } else {
                    try await account.login(username: username, password: password)
                }
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}

/// One high-resolution sleeve at a time. Swiping never interrupts typing.
private struct LoginArtwork: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selection: LoginAlbum?
    @State private var artwork: UIImage?
    @State private var caption = "海边"
    let topInset: CGFloat

    let initialAlbum: LoginAlbum?
    private var album: LoginAlbum {
        selection ?? initialAlbum ?? (scheme == .dark ? .thirty : .lover)
    }

    private var cover: Image {
        if let artwork { return Image(uiImage: artwork) }
        return Image("LoginCoast")
    }

    var body: some View {
        let paper = EnjoyTheme.pageBase(for: scheme)
        GeometryReader { geo in
            let size = geo.size
            // Extend the cover's colors behind the status bar and under the glass fields.
            cover.resizable().scaledToFill()
                .frame(width: size.width, height: size.height + 240)
                .clipped()
                .blur(radius: 44)
                .opacity(scheme == .dark ? 0.32 : 0.25)
                .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                .allowsHitTesting(false)

            cover.resizable().scaledToFill()
                .frame(width: size.width, height: max(1, size.height - topInset * 0.58))
                .clipped()
                .mask(LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black, location: 0.11),
                    .init(color: .black, location: 0.72),
                    .init(color: .clear, location: 1)
                ], startPoint: .top, endPoint: .bottom))
                .padding(.top, topInset * 0.58)
                .overlay(alignment: .top) {
                    LinearGradient(colors: [paper.opacity(0.64), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: topInset + 18)
                }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(DragGesture(minimumDistance: 24).onEnded { value in
            let delta = value.translation
            guard abs(delta.width) > max(44, abs(delta.height)) else { return }
            advance(delta.width < 0 ? 1 : -1)
        })
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("专辑封面")
        .accessibilityValue(caption)
        .accessibilityAdjustableAction { direction in
            advance(direction == .increment ? 1 : -1)
        }
        .task(id: album) { [album] in
            guard let url = URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000\(album.rawValue).jpg"),
                  let image = await ArtworkStore.shared.image(url, pixels: 1200),
                  !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
                artwork = image
                caption = album.caption
            }
        }
    }

    private func advance(_ offset: Int) {
        selection = album.advanced(by: offset)
    }
}

private struct LoginButtonGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque

    func body(content: Content) -> some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *), !opaque {
            content.glassEffect(.regular.tint(Color.primary.opacity(0.88)).interactive(), in: Capsule())
        } else {
            fallback(content)
        }
        #else
        fallback(content)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(Color.primary.opacity(opaque ? 1 : 0.88), in: Capsule())
            .background(.thinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.3), lineWidth: 0.75))
    }
}

private struct ServerSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var address = APIClient.shared.baseURL
    @State private var invalidAddress = false
    @FocusState private var editing: Bool
    let onSave: () -> Void

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://…", text: $address)
                        .accessibilityLabel("服务器地址")
                        .keyboardType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($editing)
                        .submitLabel(.done)
                        .onSubmit { save() }
                        .onChange(of: address) { _, _ in invalidAddress = false }
                } header: {
                    Text("服务器地址")
                } footer: {
                    if invalidAddress {
                        Text("请填写完整的服务器地址，例如 https://example.com/music").foregroundStyle(.red)
                    } else {
                        Text("请使用你信任的服务器地址。")
                    }
                }

                if !APIClient.bundledBaseURL.isEmpty {
                    Button("使用默认地址") { address = APIClient.bundledBaseURL }
                }
            }
            .navigationTitle("服务器设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("保存", action: save)
                }
            }
            .onAppear { editing = address.isEmpty }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func save() {
        let value = APIClient.normalizeBaseURL(address)
        guard let url = URLComponents(string: value),
              let host = url.host, !host.isEmpty, url.url != nil,
              url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else {
            invalidAddress = true
            return
        }
        APIClient.shared.baseURL = value
        onSave()
        dismiss()
    }
}
