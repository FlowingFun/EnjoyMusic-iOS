import SwiftUI

struct LoginView: View {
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

    private var ink: Color {
        scheme == .dark ? Color(hex: "#e7ffdb") : Color(hex: "#163d2d")
    }

    var body: some View {
        GeometryReader { geo in
            let short = geo.size.height < 550
            let gap = min(86, max(20, (geo.size.height - (isRegistering ? 584 : 524)) / 3))
            ScrollView(showsIndicators: false) {
                VStack(spacing: 0) {
                    serverButton
                        .frame(maxWidth: .infinity, alignment: .trailing)
                        .padding(.top, 8)

                    brand(compact: short)
                        .padding(.top, short ? 4 : gap)
                        .padding(.bottom, short ? 20 : gap * 0.85)

                    credentials
                    if let errorMessage {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.top, 12)
                    }

                    submitButton.padding(.top, 28)
                    switchMode.padding(.top, 14)
                }
                .disabled(isSubmitting)
                .frame(maxWidth: 396)
                .padding(.horizontal, 26)
                .padding(.bottom, 24)
                .frame(maxWidth: .infinity)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .background {
            Image("LaunchMist")
                .resizable()
                .ignoresSafeArea()
                .accessibilityHidden(true)
        }
        .tint(ink)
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
                .foregroundStyle(ink)
                .frame(width: 42, height: 42)
                .enjoyGlassCircle()
                .frame(width: 44, height: 44)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("服务器设置")
    }

    private func brand(compact: Bool) -> some View {
        let layout = compact ? AnyLayout(HStackLayout(spacing: 12)) : AnyLayout(VStackLayout(spacing: 18))
        return layout {
            BrandMark(side: compact ? 42 : 88)
            VStack(spacing: 10) {
                Image("LaunchName")
                    .resizable()
                    .scaledToFit()
                    .frame(width: compact ? 110 : 160)
                    .accessibilityLabel("轻柠音乐")
                    .accessibilityAddTraits(.isHeader)
                if !compact {
                    Text("听见自己")
                        .font(.subheadline.weight(.medium))
                        .tracking(7)
                        .padding(.leading, 7)
                        .foregroundStyle(ink.opacity(0.83))
                }
            }
        }
    }

    private var credentials: some View {
        VStack(spacing: 0) {
            row("person") {
                TextField("用户名", text: $username)
                    .textContentType(.username)
                    .focused($focus, equals: .username)
                    .submitLabel(.next)
                    .onSubmit { focus = .password }
            }
            Divider()
            row("lock") {
                Group {
                    if revealPassword {
                        TextField("密码", text: $password)
                    } else {
                        SecureField("密码", text: $password)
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
                Divider()
                row("ticket") {
                    TextField("24 位邀请码", text: $inviteCode)
                        .focused($focus, equals: .invite)
                        .submitLabel(.go)
                        .onSubmit { submit() }
                }
            }
        }
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
        .padding(.horizontal, 16)
        .enjoyGlass(cornerRadius: 26)
    }

    private func row<Content: View>(_ symbol: String, @ViewBuilder content: () -> Content) -> some View {
        HStack(spacing: 14) {
            Image(systemName: symbol)
                .foregroundStyle(.secondary)
                .frame(width: 22)
                .accessibilityHidden(true)
            content()
        }
        .frame(minHeight: 60)
    }

    private var submitButton: some View {
        Button(action: submit) {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView().tint(EnjoyTheme.pageBase(for: scheme))
                }
                Text(isRegistering ? "注册并登录" : "登录")
                    .font(.headline)
            }
            .foregroundStyle(EnjoyTheme.pageBase(for: scheme))
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(ink, in: Capsule())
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
                .foregroundStyle(ink)
                .frame(minHeight: 44)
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
