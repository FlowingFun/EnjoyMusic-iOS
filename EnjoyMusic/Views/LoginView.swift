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
    @State private var loginCover: UIImage?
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
            #if targetEnvironment(macCatalyst)
            HStack(spacing: 0) {
                LoginArtwork(artwork: $loginCover, statusHeight: 0, formDepth: 0, initialAlbum: initialAlbum)
                    .frame(width: max(1, geo.size.width * 0.5), height: max(1, geo.size.height - 32))
                    .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .padding(.leading, 16)
                    .onTapGesture { focus = nil }
                ScrollView {
                    VStack(alignment: .leading, spacing: 38) {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 12) {
                                Image("EnjoyNote").renderingMode(.template).resizable().scaledToFit()
                                    .frame(width: 35, height: 35).foregroundStyle(accent)
                                Text("轻柠音乐").font(.system(size: 28, weight: .semibold))
                            }
                            Text("听见自己").font(.system(size: 16)).tracking(3).foregroundStyle(.secondary).padding(.leading, 47)
                        }
                        loginForm
                    }
                    .disabled(isSubmitting)
                    .frame(maxWidth: 360)
                    .padding(.horizontal, 32)
                    .padding(.vertical, 76)
                    .frame(maxWidth: .infinity, minHeight: geo.size.height)
                }
                .scrollBounceBehavior(.basedOnSize)
                .overlay(alignment: .topTrailing) { serverButton.padding(20) }
            }
            .background(MacWindowSetup())
            #else
            let top = geo.safeAreaInsets.top
            let available = geo.size.height + top
            let bottom = geo.safeAreaInsets.bottom
            // Reserve just the controls and bottom breathing room for the form.
            // Registration adds one 56 pt field and 12 pt of spacing.
            let formHeight: CGFloat = isRegistering ? 366 : 298
            let hero = max(top + 64, available - formHeight)
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    LoginArtwork(artwork: $loginCover, statusHeight: top, formDepth: formHeight + bottom, initialAlbum: initialAlbum)
                        .frame(height: hero)
                        .contentShape(Rectangle())
                        .onTapGesture { focus = nil }
                        .overlay(alignment: .topTrailing) {
                            serverButton
                                .padding(.top, top + 6)
                                .padding(.trailing, EnjoyLayout.margin)
                        }

                    loginForm
                    .frame(maxWidth: 408)
                    .padding(.horizontal, EnjoyLayout.margin)
                    .padding(.bottom, 24 + bottom)
                    .frame(maxWidth: .infinity)
                }
                .keyboardBackdrop(active: focus != nil) { focus = nil }
                .disabled(isSubmitting)
                .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: errorMessage)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea(.container, edges: .vertical)
            #endif
        }
        .background(paper.ignoresSafeArea())
        .tint(accent)
        .sheet(isPresented: $showServerSettings) {
            ServerSettingsView(cover: loginCover) { errorMessage = nil }
        }
    }

    private var loginForm: some View {
        VStack(spacing: 0) {
            credentials
            if let errorMessage {
                Text(errorMessage)
                    .font(.footnote)
                    .foregroundStyle(.red)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.top, 12)
            }
            submitButton.padding(.top, 26)
            switchMode.padding(.top, 18)
        }
    }

    private var serverButton: some View {
        Button {
            focus = nil
            showServerSettings = true
        } label: {
            Image(systemName: "gearshape")
                .enjoyIcon(.action)
                .foregroundStyle(.primary)
                .mediaDisc()
        }
        .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
        .accessibilityLabel("服务器设置")
    }

    private var credentials: some View {
        VStack(spacing: 12) {
            row("person") {
                TextField("用户名", text: $username, prompt: Text("用户名").foregroundColor(.primary.opacity(0.68)))
                    .textContentType(.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            row("lock") {
                Group {
                    if revealPassword {
                        TextField("密码", text: $password, prompt: Text("密码").foregroundColor(.primary.opacity(0.68)))
                    } else {
                        SecureField("密码", text: $password, prompt: Text("密码").foregroundColor(.primary.opacity(0.68)))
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
                        .enjoyIcon(.action)
                        .foregroundStyle(.secondary)
                        .enjoyButtonTarget()
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .accessibilityLabel(revealPassword ? "隐藏密码" : "显示密码")
            }
            if isRegistering {
                row("ticket") {
                    TextField("24 位邀请码", text: $inviteCode, prompt: Text("24 位邀请码").foregroundColor(.primary.opacity(0.68)))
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
        HStack(spacing: EnjoyLayout.rowGap) {
            Image(systemName: symbol)
                .enjoyIcon(.action)
                .foregroundStyle(.secondary)
                .frame(width: 24)
                .accessibilityHidden(true)
            content()
                .font(.callout)
        }
        .padding(.leading, 18)
        .padding(.trailing, 10)
        .frame(minHeight: 56)
        .modifier(LoginGlass())
    }

    private var submitButton: some View {
        Button(action: submit) {
            HStack(spacing: 10) {
                if isSubmitting {
                    AudioWaveView(color: accent, height: 16).frame(width: 25, height: 25)
                } else {
                    BrandMark(side: 25).accessibilityHidden(true)
                }
                Text(isRegistering ? "注册并登录轻柠音乐" : "登录轻柠音乐")
                    .font(EnjoyType.section)
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 56)
            .contentShape(Capsule())
            .modifier(LoginGlass(prominent: true))
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: true))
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
                .font(EnjoyType.row)
                .foregroundStyle(.primary.opacity(0.82))
                .padding(.horizontal, 20)
                .frame(minHeight: EnjoyLayout.buttonSide)
                .modifier(LoginGlass())
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: true))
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
    @Binding var artwork: UIImage?
    @State private var displayedAlbum: LoginAlbum?
    let statusHeight: CGFloat
    let formDepth: CGFloat
    let initialAlbum: LoginAlbum?
    private var album: LoginAlbum {
        selection ?? initialAlbum ?? (scheme == .dark ? .thirty : .lover)
    }

    // Some sleeves have lettering under the clock, or artwork that matches
    // the status icons. Only soften the top strip for those combinations.
    private var needsStatusContrast: Bool {
        switch displayedAlbum {
        case .jj, .jasmine: true
        case .lover, nil: scheme == .dark
        case .thirty, .childrenOfTheSun: scheme == .light
        }
    }

    private var cover: Image {
        if let artwork { return Image(uiImage: artwork) }
        return Image("LoginCoast")
    }

    var body: some View {
        let paper = EnjoyTheme.pageBase(for: scheme)
        GeometryReader { geo in
            let size = geo.size
            #if targetEnvironment(macCatalyst)
            cover.resizable().scaledToFill().frame(width: size.width, height: size.height).clipped()
            #else
            // Keep the actual cover flush with the top. Only its lower edge
            // dissolves into an enlarged, defocused copy beneath the controls.
            let blend = min(116, size.height * 0.32)
            let depth = formDepth + 100
            cover.resizable().scaledToFill()
                .frame(width: size.width, height: depth + blend)
                .clipped()
                .blur(radius: 32, opaque: true)
                .saturation(1.20)
                .overlay {
                    // Preserve the album color through the home indicator.
                    LinearGradient(colors: [paper.opacity(0.14), paper.opacity(0.42)],
                                   startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.30))
                }
                .offset(y: size.height - blend)
                .allowsHitTesting(false)

            let poster = cover.resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .clipped()
            poster
                .overlay(alignment: .top) {
                    if needsStatusContrast && statusHeight > 0 {
                        poster
                            .frame(height: statusHeight + 22, alignment: .top)
                            .clipped()
                            .blur(radius: 12, opaque: true)
                            .overlay(paper.opacity(0.32))
                            .mask(LinearGradient(stops: [
                                .init(color: .black, location: 0.56),
                                .init(color: .clear, location: 1)
                            ], startPoint: .top, endPoint: .bottom))
                            .allowsHitTesting(false)
                    }
                }
                .mask(alignment: .bottom) {
                    VStack(spacing: 0) {
                        Color.black
                        LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom)
                            .frame(height: blend)
                    }
                }
            #endif
        }
        #if targetEnvironment(macCatalyst)
        .overlay(alignment: .bottomTrailing) {
            HStack {
                ForEach([-1, 1], id: \.self) { step in
                    Button { advance(step) } label: {
                        Image(systemName: step < 0 ? "chevron.left" : "chevron.right").mediaDisc()
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true, hasGlass: true))
                    .accessibilityLabel(step < 0 ? "上一张" : "下一张")
                }
            }.padding(14)
        }
        #endif
        .overlay(alignment: .bottomLeading) {
            if let displayedAlbum {
                Label(displayedAlbum.caption, systemImage: "opticaldisc")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.primary)
                    .padding(.vertical, 6).padding(.horizontal, 11)
                    .background(.thinMaterial, in: Capsule())
                    .padding(.horizontal, EnjoyLayout.margin).padding(.bottom, 14)
                    .allowsHitTesting(false)
            }
        }
        .contentShape(Rectangle())
        .simultaneousGesture(
            DragGesture(minimumDistance: 24, coordinateSpace: .global)
                .onEnded { value in
                    // Use the completed gesture; GestureState may already have reset.
                    let delta = value.translation
                    guard abs(delta.width) > max(44, abs(delta.height) * 1.5) else { return }
                    advance(delta.width < 0 ? 1 : -1)
                }
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("专辑封面")
        .accessibilityValue(displayedAlbum?.caption ?? "海边")
        .accessibilityAdjustableAction { direction in
            advance(direction == .increment ? 1 : -1)
        }
        .task(id: album) { [album] in
            guard let url = URL(string: "https://y.gtimg.cn/music/photo_new/T002R500x500M000\(album.rawValue).jpg"),
                  let image = await ArtworkStore.shared.image(url),
                  !Task.isCancelled else { return }
            withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.32)) {
                artwork = image
                displayedAlbum = album
            }
        }
    }

    private func advance(_ offset: Int) {
        selection = album.advanced(by: offset)
    }
}

/// Clear glass keeps the changing artwork visible. The rim is drawn inside
/// the control so the native lens can still refract the album at its edges.
private struct LoginGlass: ViewModifier {
    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme
    var prominent = false
    private var ink: Color { Color(hex: "#233E41") }

    func body(content: Content) -> some View {
        if opaque {
            content.background(prominent ? ink : EnjoyTheme.cardSurface(for: scheme), in: Capsule())
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if prominent {
                    content.glassEffect(.regular.tint(ink.opacity(0.90)).interactive(), in: Capsule())
                } else {
                    content.glassEffect(.clear.tint(EnjoyTheme.pageBase(for: scheme).opacity(0.28)).interactive(), in: Capsule())
                }
            } else {
                material(content)
            }
            #else
            material(content)
            #endif
        }
    }

    private func material(_ content: Content) -> some View {
        content
            .background(prominent ? ink.opacity(0.90) : Color.clear, in: Capsule())
            .background(.thinMaterial, in: Capsule())
            .overlay(Capsule().strokeBorder(.white.opacity(0.28), lineWidth: 0.75).allowsHitTesting(false))
            .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
    }
}

private struct ServerSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var address = APIClient.shared.baseURL
    @State private var invalidAddress = false
    @FocusState private var editing: Bool
    let cover: UIImage?
    let onSave: () -> Void

    var body: some View {
        FrostedPanel(title: "服务器设置", cover: cover ?? UIImage(named: "LoginCoast"),
                     endEditing: { editing = false }) {
            TextField("https://…", text: $address)
                .accessibilityLabel("服务器地址")
                .font(EnjoyType.row)
                .keyboardType(.URL)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .focused($editing)
                .submitLabel(.done)
                .onSubmit(save)
                .onChange(of: address) { _, _ in invalidAddress = false }
                .padding(.horizontal, 18)
                .frame(minHeight: 54)
                .enjoyGlass(cornerRadius: 22)
            Text(invalidAddress ? "请填写完整的服务器地址，例如 https://example.com/music" : "请使用你信任的服务器地址。")
                .font(EnjoyType.metadata)
                .foregroundStyle(invalidAddress ? Color.primary : Color.secondary)
                .padding(.horizontal, 6)
            if !APIClient.bundledBaseURL.isEmpty {
                Button {
                    editing = false
                    address = APIClient.bundledBaseURL
                } label: {
                    Text("使用默认地址").font(EnjoyType.row).frame(minHeight: EnjoyLayout.buttonSide)
                }
                .buttonStyle(EnjoyPressStyle())
            }
            PanelAction(title: "保存", action: save).padding(.top, 8)
        }
        .onAppear { editing = address.isEmpty }
    }

    private func save() {
        let value = APIClient.normalizeBaseURL(address)
        guard let url = URLComponents(string: value),
              let host = url.host, !host.isEmpty, url.url != nil,
              url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else {
            editing = true
            invalidAddress = true
            return
        }
        editing = false
        APIClient.shared.baseURL = value
        onSave()
        dismiss()
    }
}
