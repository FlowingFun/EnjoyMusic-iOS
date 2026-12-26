import SwiftUI

private struct LoginPoster: Identifiable {
    let id: Int
    let title: String
    let artist: String
    let year: String
    let tintHex: String
    let coverURL: URL
}

struct LoginView: View {
    @Environment(AccountStore.self) private var account

    @State private var serverURL = APIClient.shared.baseURL
    @State private var showServerField = !APIClient.shared.isConfigured
    @State private var username = ""
    @State private var password = ""
    @State private var inviteCode = ""
    @State private var isRegistering = false
    @State private var revealPassword = false
    @State private var isSubmitting = false
    @State private var errorMessage: String?
    @State private var selectedIndex = 0
    @State private var isPaused = false

    // Exact same 8 albums as `frontend/login-albums.js`.
    private let posters: [LoginPoster] = [
        LoginPoster(
            id: 0, title: "太阳之子", artist: "周杰伦", year: "2026", tintHex: "#f6c987",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M0000041WVfh2vtlJE.jpg")!
        ),
        LoginPoster(
            id: 1, title: "光阴副本", artist: "林俊杰", year: "2024", tintHex: "#ffb666",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004G4ZWA180RuH.jpg")!
        ),
        LoginPoster(
            id: 2, title: "黑马", artist: "李荣浩", year: "2024", tintHex: "#edb9b4",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004HaG7p4ZkhXA.jpg")!
        ),
        LoginPoster(
            id: 3, title: "天外来物", artist: "薛之谦", year: "2020", tintHex: "#ff9db9",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000000K9Zp13TZp5s.jpg")!
        ),
        LoginPoster(
            id: 4, title: "余额", artist: "孙燕姿", year: "2021", tintHex: "#b0c7ff",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000003OXqTd4DVUtn.jpg")!
        ),
        LoginPoster(
            id: 5, title: "30", artist: "Adele", year: "2021", tintHex: "#a3d5e7",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004gAmZG1Gg2YD.jpg")!
        ),
        LoginPoster(
            id: 6, title: "Lover", artist: "Taylor Swift", year: "2019", tintHex: "#f6bfd9",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000002MRY88057AhY.jpg")!
        ),
        LoginPoster(
            id: 7, title: "Voicenotes", artist: "Charlie Puth", year: "2018", tintHex: "#f3ae93",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000001v3NMj3Pi45u.jpg")!
        ),
    ]

    private var currentPoster: LoginPoster {
        posters[selectedIndex % posters.count]
    }

    private var tintColor: Color {
        Color(hex: currentPoster.tintHex)
    }

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 20) {
                PageHeading(title: "乐己", accent: .accentColor)
                VStack(spacing: 14) {
                    CoverImage(url: currentPoster.coverURL, cornerRadius: 24)
                        .frame(width: 172, height: 172)
                        .rotationEffect(.degrees(-5))
                        .shadow(color: tintColor.opacity(0.42), radius: 18, y: 10)
                        .padding(.vertical, 10)
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(currentPoster.title).font(.headline)
                            Text("\(currentPoster.artist) · \(currentPoster.year)")
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                        Spacer()
                        Button { isPaused.toggle() } label: {
                            Image(systemName: isPaused || reduceMotion ? "play.fill" : "pause.fill")
                                .frame(width: 44, height: 44)
                        }
                        .accessibilityLabel(isPaused ? "恢复轮播" : "暂停轮播")
                        .disabled(reduceMotion)
                        Button {
                            selectedIndex = (selectedIndex + 1) % posters.count
                        } label: {
                            Image(systemName: "forward.end.fill").frame(width: 44, height: 44)
                        }
                        .accessibilityLabel("下一张封面")
                    }
                    .padding(.leading, 10)
                }
                credentialCard
                if let errorMessage {
                    Text(errorMessage).font(.footnote).foregroundStyle(.red)
                }
                submitButton
                footerActions
            }
            .frame(maxWidth: 410)
            .padding(24)
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(EnjoyPageBackground(accent: tintColor))
        .task(id: isPaused || reduceMotion) {
            guard !isPaused && !reduceMotion else { return }
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                withAnimation(.easeInOut(duration: 0.4)) {
                    selectedIndex = (selectedIndex + 1) % posters.count
                }
            }
        }
    }

    private var credentialCard: some View {
        VStack(spacing: 0) {
            if showServerField {
                HStack(spacing: 12) {
                    Image(systemName: "server.rack")
                        .foregroundStyle(Color.secondary)
                        .frame(width: 20)
                    TextField("", text: $serverURL, prompt: Text("服务器地址（https://...）").foregroundStyle(.secondary))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(.primary)
                }
                .frame(height: 52)

                Divider()
            }

            HStack(spacing: 12) {
                Image(systemName: "person")
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20)
                TextField("", text: $username, prompt: Text("用户名").foregroundStyle(.secondary))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .foregroundStyle(.primary)
            }
            .frame(height: 52)

            Divider()

            HStack(spacing: 12) {
                Image(systemName: "lock")
                    .foregroundStyle(Color.secondary)
                    .frame(width: 20)
                Group {
                    if revealPassword {
                        TextField("", text: $password, prompt: Text("密码").foregroundStyle(.secondary))
                    } else {
                        SecureField("", text: $password, prompt: Text("密码").foregroundStyle(.secondary))
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(isRegistering ? .newPassword : .password)
                .foregroundStyle(.primary)

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .foregroundStyle(Color.secondary)
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
            }
            .frame(height: 52)

            if isRegistering {
                Divider()
                HStack(spacing: 12) {
                    Image(systemName: "ticket")
                        .foregroundStyle(Color.secondary)
                        .frame(width: 20)
                    TextField("", text: $inviteCode, prompt: Text("24 位邀请码").foregroundStyle(.secondary))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.primary)
                }
                .frame(height: 52)
            }
        }
        .padding(.horizontal, 16)
        .enjoyGlass(cornerRadius: 22)
    }

    private var submitButton: some View {
        Button {
            Task { await submit() }
        } label: {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView()
                        .tint(Color.white)
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .bold))
                }
                Text(isRegistering ? "注册并进入乐己" : "登录乐己")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(0.6)
            }
            .foregroundStyle(Color.white)
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(Color.accentColor.gradient, in: Capsule())
        }
        .disabled(isSubmitting || username.trimmingCharacters(in: .whitespaces).isEmpty || password.isEmpty)
        .opacity(isSubmitting ? 0.65 : 1)
    }

    private var footerActions: some View {
        HStack(spacing: 22) {
            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    isRegistering.toggle()
                    password = ""
                    errorMessage = nil
                }
            } label: {
                Text(isRegistering ? "已有账号？返回登录" : "使用邀请码注册")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)

            Button {
                withAnimation(.snappy(duration: 0.22)) {
                    showServerField.toggle()
                }
            } label: {
                Text(showServerField ? "收起服务器" : "服务器设置")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
        }
        .frame(maxWidth: .infinity)
    }

    private func submit() async {
        errorMessage = nil
        if showServerField || !APIClient.shared.isConfigured {
            APIClient.shared.baseURL = serverURL
        }
        guard APIClient.shared.isConfigured else {
            showServerField = true
            errorMessage = "请先填写有效的 HTTPS 服务器地址"
            return
        }
        isSubmitting = true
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
