import PhotosUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.openURL) private var openURL

    @State private var nicknameInput = ""
    @State private var showNicknameSheet = false

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var showPasswordSheet = false

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isUploadingAvatar = false

    @State private var generatedInvite: String?
    @State private var isGeneratingInvite = false

    @State private var cacheLimitMB = 100
    @State private var cacheUsedBytes: Int64 = 0

    @State private var availableUpdate: AvailableUpdate?
    @State private var updateStatus = ""
    @State private var isCheckingUpdate = false

    @State private var showLogoutConfirm = false

    private let cacheOptions = [0, 50, 100, 200, 500]

    var body: some View {
        List {
            // Account Card
            Section("账号") {
                HStack(spacing: 14) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        ZStack(alignment: .bottomTrailing) {
                            if let img = account.avatarImage {
                                Image(uiImage: img)
                                    .resizable()
                                    .scaledToFill()
                                    .frame(width: 54, height: 54)
                                    .clipShape(Circle())
                            } else {
                                Text(account.user?.initial ?? "乐")
                                    .font(.title2.weight(.bold))
                                    .foregroundStyle(Color.accentColor)
                                    .frame(width: 54, height: 54)
                                    .background(Color.accentColor.opacity(0.15), in: Circle())
                            }
                            if isUploadingAvatar {
                                ProgressView()
                                    .frame(width: 54, height: 54)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                    }

                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.user?.displayName ?? "未登录")
                            .font(.headline)
                        Text("@\(account.user?.username ?? "")")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(.vertical, 4)

                Button {
                    nicknameInput = account.user?.nickname ?? ""
                    showNicknameSheet = true
                } label: {
                    LabeledContent("昵称", value: account.user?.displayName ?? "设置昵称")
                }

                if account.avatarImage != nil {
                    Button("移除头像", role: .destructive) {
                        Task {
                            do {
                                try await account.removeAvatar()
                            } catch {
                                account.showToast(error.localizedDescription)
                            }
                        }
                    }
                }

                Button("修改密码") {
                    currentPassword = ""
                    newPassword = ""
                    showPasswordSheet = true
                }
            }

            // Superadmin Invite Code
            if account.user?.isSuperAdmin == true {
                Section("邀请码管理") {
                    Button {
                        Task { await createInvite() }
                    } label: {
                        HStack {
                            Label("生成 24 位邀请码", systemImage: "ticket")
                            Spacer()
                            if isGeneratingInvite { ProgressView() }
                        }
                    }
                    .disabled(isGeneratingInvite)

                    if let code = generatedInvite {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(code)
                                .font(.footnote.monospaced())
                                .textSelection(.enabled)
                            Button("复制邀请码") {
                                UIPasteboard.general.string = code
                                account.showToast("已复制邀请码")
                            }
                            .font(.footnote.weight(.semibold))
                        }
                        .padding(.vertical, 4)
                    }
                }
            }

            // Appearance & Theme
            Section("外观") {
                Picker("主题模式", selection: Binding(
                    get: { account.themePreference },
                    set: { val in Task { await account.updateTheme(val) } }
                )) {
                    ForEach(AppThemePreference.allCases, id: \.rawValue) { pref in
                        Text(pref.label).tag(pref)
                    }
                }

                Picker("播放页样式", selection: Binding(
                    get: { account.playerAppearance },
                    set: { val in Task { await account.updatePlayerAppearance(val) } }
                )) {
                    ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                        Text(style.label).tag(style)
                    }
                }

                NavigationLink {
                    AccentColorPickerView()
                        .environment(account)
                } label: {
                    HStack {
                        Text("主题色")
                        Spacer()
                        Circle()
                            .fill(account.accentPreset.swatchColor)
                            .frame(width: 16, height: 16)
                        Text(account.accentPreset.label)
                            .foregroundStyle(.secondary)
                    }
                }
            }

            // Local Audio Cache
            Section("音频缓存") {
                Picker("标准 MP3 缓存上限", selection: $cacheLimitMB) {
                    ForEach(cacheOptions, id: \.self) { mb in
                        Text(mb == 0 ? "关闭缓存" : "\(mb) MB").tag(mb)
                    }
                }
                .onChange(of: cacheLimitMB) { _, newValue in
                    Task {
                        await AudioCacheManager.shared.setLimitMB(newValue)
                        cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                    }
                }

                HStack {
                    Text("已占用空间")
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: cacheUsedBytes, countStyle: .file))
                        .foregroundStyle(.secondary)
                }

                Button("清除本地音频缓存", role: .destructive) {
                    Task {
                        await AudioCacheManager.shared.clearAll()
                        cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                        account.showToast("已清除本地音频缓存")
                    }
                }
                .disabled(cacheUsedBytes == 0)
            }

            // App Version, Updates & Sideload Renewal
            Section("应用与续签") {
                LabeledContent("当前版本", value: "v\(AppUpdateChecker.currentVersion)")

                Button {
                    Task { await checkUpdates() }
                } label: {
                    HStack {
                        Text("检查新版本 IPA")
                        Spacer()
                        if isCheckingUpdate {
                            ProgressView()
                        } else if !updateStatus.isEmpty {
                            Text(updateStatus)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .disabled(isCheckingUpdate)

                if let update = availableUpdate {
                    Button {
                        openURL(update.sourcePageURL)
                    } label: {
                        Label("发现 v\(update.version)，前往下载页更新", systemImage: "arrow.down.circle.fill")
                    }
                }

                Button {
                    if let url = URL(string: "\(APIClient.shared.baseURL)/ios/") {
                        openURL(url)
                    }
                } label: {
                    Label("打开乐己 iOS 分发页（BariStore / SideStore）", systemImage: "safari")
                }
            }

            Section {
                Button("退出登录", role: .destructive) {
                    showLogoutConfirm = true
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .safeAreaInset(edge: .bottom) {
            Color.clear.frame(height: player.currentTrack != nil ? 76 : 0)
        }
        .navigationTitle("设置")
        .task {
            cacheLimitMB = await AudioCacheManager.shared.limitMB
            cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await handlePhotoPick(item) }
        }
        .alert("修改昵称", isPresented: $showNicknameSheet) {
            TextField("最多 24 个字符", text: $nicknameInput)
            Button("取消", role: .cancel) {}
            Button("保存") {
                Task {
                    do {
                        try await account.updateNickname(nicknameInput)
                    } catch {
                        account.showToast(error.localizedDescription)
                    }
                }
            }
        }
        .sheet(isPresented: $showPasswordSheet) {
            NavigationStack {
                Form {
                    SecureField("当前密码", text: $currentPassword)
                    SecureField("新密码（至少 8 位）", text: $newPassword)
                }
                .navigationTitle("修改密码")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showPasswordSheet = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存") {
                            Task {
                                do {
                                    try await account.changePassword(current: currentPassword, next: newPassword)
                                    showPasswordSheet = false
                                } catch {
                                    account.showToast(error.localizedDescription)
                                }
                            }
                        }
                        .disabled(currentPassword.isEmpty || newPassword.count < 8)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .confirmationDialog("确定退出当前账号？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录", role: .destructive) {
                Task { await account.logout() }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private func handlePhotoPick(_ item: PhotosPickerItem) async {
        isUploadingAvatar = true
        defer {
            isUploadingAvatar = false
            selectedPhoto = nil
        }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let image = UIImage(data: raw),
                  let jpeg = image.jpegData(compressionQuality: 0.85) else {
                account.showToast("无法读取所选图片")
                return
            }
            try await account.uploadAvatar(jpeg)
        } catch {
            account.showToast(error.localizedDescription)
        }
    }

    private func createInvite() async {
        isGeneratingInvite = true
        defer { isGeneratingInvite = false }
        do {
            let res = try await account.generateInvite()
            generatedInvite = res.code
            UIPasteboard.general.string = res.code
            account.showToast("邀请码已生成并复制")
        } catch {
            account.showToast(error.localizedDescription)
        }
    }

    private func checkUpdates() async {
        isCheckingUpdate = true
        updateStatus = ""
        defer { isCheckingUpdate = false }
        do {
            if let update = try await AppUpdateChecker.check() {
                availableUpdate = update
                updateStatus = "有新版本 v\(update.version)"
            } else {
                availableUpdate = nil
                updateStatus = "已是最新版"
            }
        } catch {
            updateStatus = "检查失败"
        }
    }
}

private struct AccentColorPickerView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            ForEach(EnjoyTheme.accentPresets) { preset in
                Button {
                    Task {
                        await account.updateAccentColor(preset.id)
                        dismiss()
                    }
                } label: {
                    HStack(spacing: 12) {
                        Circle()
                            .fill(preset.swatchColor)
                            .frame(width: 22, height: 22)
                        Text(preset.label)
                            .foregroundStyle(.primary)
                        Spacer()
                        if account.accentPreset.id == preset.id {
                            Image(systemName: "checkmark")
                                .foregroundStyle(Color.accentColor)
                        }
                    }
                }
            }
        }
        .navigationTitle("主题色")
        .navigationBarTitleDisplayMode(.inline)
    }
}
