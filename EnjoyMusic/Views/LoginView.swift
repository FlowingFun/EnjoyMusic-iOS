import SwiftUI

private struct LoginPoster: Identifiable {
    let id: Int
    let title: String
    let artist: String
    let year: String
    let tintHex: String
    let topHex: String
    let coverURL: URL
}

/// Matches the Web App mobile standalone login layout (`frontend/login.css` + `frontend/login-albums.js`):
/// full-bleed top square poster fading smoothly into blurred artwork wash, credit & switcher strip,
/// dark translucent glass credential card, gradient pill CTA, and bottom mode switcher.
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
            id: 0, title: "太阳之子", artist: "周杰伦", year: "2026", tintHex: "#f6c987", topHex: "#463322",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M0000041WVfh2vtlJE.jpg")!
        ),
        LoginPoster(
            id: 1, title: "光阴副本", artist: "林俊杰", year: "2024", tintHex: "#ffb666", topHex: "#5c5749",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004G4ZWA180RuH.jpg")!
        ),
        LoginPoster(
            id: 2, title: "黑马", artist: "李荣浩", year: "2024", tintHex: "#edb9b4", topHex: "#7e6764",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004HaG7p4ZkhXA.jpg")!
        ),
        LoginPoster(
            id: 3, title: "天外来物", artist: "薛之谦", year: "2020", tintHex: "#ff9db9", topHex: "#a5587d",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000000K9Zp13TZp5s.jpg")!
        ),
        LoginPoster(
            id: 4, title: "余额", artist: "孙燕姿", year: "2021", tintHex: "#b0c7ff", topHex: "#2a3249",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000003OXqTd4DVUtn.jpg")!
        ),
        LoginPoster(
            id: 5, title: "30", artist: "Adele", year: "2021", tintHex: "#a3d5e7", topHex: "#203d46",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000004gAmZG1Gg2YD.jpg")!
        ),
        LoginPoster(
            id: 6, title: "Lover", artist: "Taylor Swift", year: "2019", tintHex: "#f6bfd9", topHex: "#c8accf",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000002MRY88057AhY.jpg")!
        ),
        LoginPoster(
            id: 7, title: "Voicenotes", artist: "Charlie Puth", year: "2018", tintHex: "#f3ae93", topHex: "#291b1b",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R1200x1200M000001v3NMj3Pi45u.jpg")!
        ),
    ]

    private var currentPoster: LoginPoster {
        posters[selectedIndex % posters.count]
    }

    private var tintColor: Color {
        Color(hex: currentPoster.tintHex)
    }

    var body: some View {
        GeometryReader { proxy in
            let fullWidth = max(proxy.size.width, 320)
            let fullHeight = max(proxy.size.height + proxy.safeAreaInsets.top + proxy.safeAreaInsets.bottom, 640)
            // Exact Web CSS: --poster-height: min(100vw, 55svh); full uncropped 1:1 square on standard iPhones
            let posterHeight = min(fullWidth, fullHeight * 0.52)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 0) {
                    // Top edge-to-edge uncropped square poster + album credit overlaid at the fade bottom
                    ZStack(alignment: .bottomLeading) {
                        Color(hex: currentPoster.topHex)
                            .frame(width: fullWidth, height: posterHeight)
                            .overlay {
                                AsyncImage(url: currentPoster.coverURL) { phase in
                                    if case .success(let img) = phase {
                                        img
                                            .resizable()
                                            .scaledToFill()
                                    }
                                }
                            }
                            .clipped()
                            .mask(
                                LinearGradient(
                                    stops: [
                                        .init(color: .black, location: 0.0),
                                        .init(color: .black, location: 0.65),
                                        .init(color: .black.opacity(0.92), location: 0.71),
                                        .init(color: .black.opacity(0.40), location: 0.84),
                                        .init(color: .clear, location: 0.98),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .overlay {
                                LinearGradient(
                                    stops: [
                                        .init(color: .clear, location: 0.48),
                                        .init(color: Color(hex: "#0c0a10").opacity(0.22), location: 0.68),
                                        .init(color: Color(hex: "#0c0a10").opacity(0.46), location: 0.95),
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(currentPoster.title)
                                .font(.system(size: 34, weight: .bold))
                                .foregroundStyle(.white)
                                .lineLimit(2)
                                .shadow(color: .black.opacity(0.42), radius: 12, y: 2)
                            Text("\(currentPoster.artist) · \(currentPoster.year)")
                                .font(.system(size: 14, weight: .medium))
                                .tracking(0.35)
                                .foregroundStyle(Color(hex: "#f8f6fa").opacity(0.88))
                                .lineLimit(1)
                        }
                        .padding(.horizontal, 24)
                        .padding(.bottom, 6)
                    }
                    .frame(width: fullWidth, height: posterHeight)

                    // Album switcher strip matching `.album-strip`
                    HStack(spacing: 12) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(posters) { item in
                                    Button {
                                        withAnimation(.easeInOut(duration: 0.35)) {
                                            selectedIndex = item.id
                                            isPaused = true
                                        }
                                    } label: {
                                        CoverImage(url: item.coverURL, cornerRadius: 9)
                                            .frame(width: 48, height: 48)
                                            .opacity(item.id == selectedIndex ? 1.0 : 0.62)
                                            .overlay(
                                                RoundedRectangle(cornerRadius: 9, style: .continuous)
                                                    .strokeBorder(item.id == selectedIndex ? tintColor : .clear, lineWidth: 2)
                                            )
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.vertical, 3)
                            .padding(.horizontal, 2)
                        }

                        Button {
                            isPaused.toggle()
                        } label: {
                            Image(systemName: isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white.opacity(0.92))
                                .frame(width: 44, height: 44)
                                .background(.white.opacity(0.08), in: Circle())
                                .overlay(
                                    Circle().strokeBorder(.white.opacity(0.22), lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isPaused ? "恢复轮播" : "暂停轮播")
                    }
                    .padding(.horizontal, 24)
                    .padding(.top, 14)

                    Spacer(minLength: 20)

                    // Form section matching `.gate-inputs` + `#playback-login-submit`
                    VStack(spacing: 0) {
                        credentialCard
                        if let errorMessage, !errorMessage.isEmpty {
                            Text(errorMessage)
                                .font(.footnote)
                                .foregroundStyle(Color(hex: "#ffabab"))
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.top, 12)
                                .padding(.horizontal, 4)
                        }
                        submitButton
                            .padding(.top, 18)
                        footerActions
                            .padding(.top, 8)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, max(24, proxy.safeAreaInsets.bottom + 12))
                }
                .frame(width: fullWidth)
                .frame(minHeight: fullHeight)
            }
            .scrollDismissesKeyboard(.interactively)
            .ignoresSafeArea()
        }
        .background {
            Color(hex: "#23212a")
                .overlay {
                    AsyncImage(url: currentPoster.coverURL) { phase in
                        if case .success(let img) = phase {
                            img
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 44)
                                .saturation(1.5)
                                .brightness(-0.32)
                        }
                    }
                }
                .clipped()
                .ignoresSafeArea()
                .animation(.easeInOut(duration: 0.65), value: selectedIndex)
        }
        .preferredColorScheme(.dark)
        .task(id: isPaused) {
            guard !isPaused else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(8))
                guard !Task.isCancelled, !isPaused else { return }
                withAnimation(.easeInOut(duration: 0.6)) {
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
                        .foregroundStyle(Color(hex: "#e7e5e7").opacity(0.75))
                        .frame(width: 20)
                    TextField("", text: $serverURL, prompt: Text("服务器地址（https://...）").foregroundStyle(.white.opacity(0.72)))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)
                        .foregroundStyle(.white)
                }
                .frame(height: 52)

                Divider().overlay(.white.opacity(0.13))
            }

            HStack(spacing: 12) {
                Image(systemName: "person")
                    .foregroundStyle(Color(hex: "#e7e5e7").opacity(0.75))
                    .frame(width: 20)
                TextField("", text: $username, prompt: Text("用户名").foregroundStyle(.white.opacity(0.72)))
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .textContentType(.username)
                    .foregroundStyle(.white)
            }
            .frame(height: 52)

            Divider().overlay(.white.opacity(0.13))

            HStack(spacing: 12) {
                Image(systemName: "lock")
                    .foregroundStyle(Color(hex: "#e7e5e7").opacity(0.75))
                    .frame(width: 20)
                Group {
                    if revealPassword {
                        TextField("", text: $password, prompt: Text("密码").foregroundStyle(.white.opacity(0.72)))
                    } else {
                        SecureField("", text: $password, prompt: Text("密码").foregroundStyle(.white.opacity(0.72)))
                    }
                }
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .textContentType(isRegistering ? .newPassword : .password)
                .foregroundStyle(.white)

                Button {
                    revealPassword.toggle()
                } label: {
                    Image(systemName: revealPassword ? "eye.slash" : "eye")
                        .foregroundStyle(Color(hex: "#e7e5e7").opacity(0.75))
                        .frame(width: 38, height: 38)
                }
                .buttonStyle(.plain)
            }
            .frame(height: 52)

            if isRegistering {
                Divider().overlay(.white.opacity(0.13))
                HStack(spacing: 12) {
                    Image(systemName: "ticket")
                        .foregroundStyle(Color(hex: "#e7e5e7").opacity(0.75))
                        .frame(width: 20)
                    TextField("", text: $inviteCode, prompt: Text("24 位邀请码").foregroundStyle(.white.opacity(0.72)))
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .foregroundStyle(.white)
                }
                .frame(height: 52)
            }
        }
        .padding(.horizontal, 16)
        .background(.white.opacity(0.085), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .strokeBorder(.white.opacity(0.10), lineWidth: 1)
        )
    }

    private var submitButton: some View {
        Button {
            Task { await submit() }
        } label: {
            HStack(spacing: 8) {
                if isSubmitting {
                    ProgressView()
                        .tint(Color(hex: "#101015"))
                } else {
                    Image(systemName: "music.note")
                        .font(.system(size: 16, weight: .bold))
                }
                Text(isRegistering ? "注册并进入乐己" : "登录乐己")
                    .font(.system(size: 16, weight: .bold))
                    .tracking(0.6)
            }
            .foregroundStyle(Color(hex: "#101015"))
            .frame(maxWidth: .infinity)
            .frame(height: 50)
            .background(
                LinearGradient(
                    colors: [.white.opacity(0.55), tintColor],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                ),
                in: Capsule()
            )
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
                    .foregroundStyle(.white.opacity(0.80))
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
                    .foregroundStyle(.white.opacity(0.55))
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
