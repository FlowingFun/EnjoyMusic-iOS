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

    private let posters: [LoginPoster] = [
        LoginPoster(
            id: 0, title: "十一月的萧邦", artist: "周杰伦", year: "2005", tintHex: "#f6c987",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R800x800M0000024bjiL2aocxT.jpg")!
        ),
        LoginPoster(
            id: 1, title: "因你 而在", artist: "林俊杰", year: "2013", tintHex: "#f2b880",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R800x800M000001gqOnU3DTg2S.jpg")!
        ),
        LoginPoster(
            id: 2, title: "绅士", artist: "薛之谦", year: "2015", tintHex: "#a7c8ff",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R800x800M000003y8dsH2wBHlo.jpg")!
        ),
        LoginPoster(
            id: 3, title: "黑白灰", artist: "陈奕迅", year: "2003", tintHex: "#c9d4e8",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R800x800M000000GDz8k03UOaI.jpg")!
        ),
        LoginPoster(
            id: 4, title: "T.I.M.E.", artist: "G.E.M.邓紫棋", year: "2023", tintHex: "#f5b0c6",
            coverURL: URL(string: "https://y.gtimg.cn/music/photo_new/T002R800x800M000002d6m7k0xCbSv.jpg")!
        ),
    ]

    private var currentPoster: LoginPoster {
        posters[selectedIndex % posters.count]
    }

    private var tintColor: Color {
        Color(hex: currentPoster.tintHex)
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 18) {
                // Top poster hero with soft bottom fade (strictly viewport-bounded)
                ZStack(alignment: .bottomLeading) {
                    Color.white.opacity(0.06)
                        .frame(height: 310)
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
                                    .init(color: .black, location: 0),
                                    .init(color: .black, location: 0.62),
                                    .init(color: .black.opacity(0.45), location: 0.84),
                                    .init(color: .clear, location: 1.0),
                                ],
                                startPoint: .top,
                                endPoint: .bottom
                            )
                        )

                    VStack(alignment: .leading, spacing: 6) {
                        Text(currentPoster.title)
                            .font(.system(size: 30, weight: .bold))
                            .foregroundStyle(.white)
                            .lineLimit(2)
                            .shadow(color: .black.opacity(0.4), radius: 10, y: 2)
                        Text("\(currentPoster.artist) · \(currentPoster.year)")
                            .font(.subheadline.weight(.medium))
                            .foregroundStyle(.white.opacity(0.88))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 24)
                    .padding(.bottom, 10)
                }
                .frame(maxWidth: .infinity)

                    // Album switcher strip
                    HStack(spacing: 10) {
                        ScrollView(.horizontal, showsIndicators: false) {
                            HStack(spacing: 10) {
                                ForEach(posters) { item in
                                    Button {
                                        selectedIndex = item.id
                                        isPaused = true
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
                            .padding(.vertical, 2)
                        }

                        Button {
                            isPaused.toggle()
                        } label: {
                            Image(systemName: isPaused ? "play.fill" : "pause.fill")
                                .font(.system(size: 14, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 42, height: 42)
                                .enjoyGlassCircle()
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(isPaused ? "恢复轮播" : "暂停轮播")
                    }
                    .padding(.horizontal, 24)

                    // Glass credential card
                    VStack(spacing: 0) {
                        if showServerField {
                            HStack(spacing: 12) {
                                Image(systemName: "server.rack")
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(width: 22)
                                TextField("", text: $serverURL, prompt: Text("服务器地址（https://...）").foregroundStyle(.white.opacity(0.65)))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.URL)
                                    .foregroundStyle(.white)
                            }
                            .frame(height: 52)

                            Divider().overlay(.white.opacity(0.16))
                        }

                        HStack(spacing: 12) {
                            Image(systemName: "person")
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 22)
                            TextField("", text: $username, prompt: Text("用户名").foregroundStyle(.white.opacity(0.65)))
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(.username)
                                .foregroundStyle(.white)
                        }
                        .frame(height: 52)

                        Divider().overlay(.white.opacity(0.16))

                        HStack(spacing: 12) {
                            Image(systemName: "lock")
                                .foregroundStyle(.white.opacity(0.75))
                                .frame(width: 22)
                            Group {
                                if revealPassword {
                                    TextField("", text: $password, prompt: Text("密码").foregroundStyle(.white.opacity(0.65)))
                                } else {
                                    SecureField("", text: $password, prompt: Text("密码").foregroundStyle(.white.opacity(0.65)))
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
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(width: 36, height: 36)
                            }
                            .buttonStyle(.plain)
                        }
                        .frame(height: 52)

                        if isRegistering {
                            Divider().overlay(.white.opacity(0.16))
                            HStack(spacing: 12) {
                                Image(systemName: "ticket")
                                    .foregroundStyle(.white.opacity(0.75))
                                    .frame(width: 22)
                                TextField("", text: $inviteCode, prompt: Text("24 位邀请码").foregroundStyle(.white.opacity(0.65)))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .foregroundStyle(.white)
                            }
                            .frame(height: 52)
                        }
                    }
                    .padding(.horizontal, 16)
                    .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(.white.opacity(0.22), lineWidth: 0.75)
                    )
                    .padding(.horizontal, 24)

                    if let errorMessage, !errorMessage.isEmpty {
                        Text(errorMessage)
                            .font(.footnote)
                            .foregroundStyle(Color(hex: "#ffabab"))
                            .padding(.horizontal, 26)
                    }

                    Button {
                        Task { await submit() }
                    } label: {
                        HStack(spacing: 8) {
                            if isSubmitting {
                                ProgressView()
                                    .tint(.black)
                            } else {
                                Image(systemName: "music.note")
                                    .font(.headline.bold())
                            }
                            Text(isRegistering ? "注册并进入乐己" : "登录乐己")
                                .font(.headline.weight(.bold))
                        }
                        .foregroundStyle(Color(hex: "#101015"))
                        .frame(maxWidth: .infinity)
                        .frame(height: 52)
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
                    .opacity(isSubmitting ? 0.7 : 1)
                    .padding(.horizontal, 24)

                    HStack(spacing: 18) {
                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                isRegistering.toggle()
                                password = ""
                                errorMessage = nil
                            }
                        } label: {
                            Text(isRegistering ? "已有账号？返回登录" : "使用邀请码注册")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.86))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)

                        Button {
                            withAnimation(.snappy(duration: 0.22)) {
                                showServerField.toggle()
                            }
                        } label: {
                            Text(showServerField ? "收起服务器" : "服务器设置")
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(.white.opacity(0.65))
                                .frame(minHeight: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    .frame(maxWidth: .infinity)
                .padding(.bottom, 32)
            }
            .frame(maxWidth: .infinity)
        }
        .scrollDismissesKeyboard(.interactively)
        .ignoresSafeArea(edges: .top)
        .background {
            Color(hex: "#1c1a24")
                .overlay {
                    AsyncImage(url: currentPoster.coverURL) { phase in
                        if case .success(let img) = phase {
                            img
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 44)
                                .brightness(-0.38)
                                .saturation(1.35)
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
