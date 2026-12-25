import PhotosUI
import SwiftUI
import UIKit

/// Matches Web App mobile Settings page (`frontend/mobile.css` lines 641-680):
/// No redundant large nav title; top section heading aligns with Home "精选";
/// 21pt rounded glass cards on EnjoyPageBackground; 3-column visual theme preview cards;
/// cache limit options matching DESIGN.md (Off / 50 / 100 / 150 MB).
struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme

    @State private var nicknameInput = ""
    @State private var showNicknameSheet = false

    @State private var currentPassword = ""
    @State private var newPassword = ""
    @State private var showPasswordSheet = false

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isUploadingAvatar = false

    @State private var generatedInvite: String?
    @State private var isGeneratingInvite = false

    @State private var cacheLimitMB = 50
    @State private var cacheUsedBytes: Int64 = 0
    @State private var showCacheSheet = false

    @State private var availableUpdate: AvailableUpdate?
    @State private var updateStatus = ""
    @State private var isCheckingUpdate = false

    @State private var showLogoutConfirm = false

    private let cacheOptions = [0, 50, 100, 150]

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground(accent: accentColor)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 24) {
                    // Account Section
                    sectionBlock(title: "账号") {
                        VStack(spacing: 0) {
                            HStack(spacing: 12) {
                                PhotosPicker(selection: $selectedPhoto, matching: .images) {
                                    ZStack {
                                        if let img = account.avatarImage {
                                            Image(uiImage: img)
                                                .resizable()
                                                .scaledToFill()
                                                .frame(width: 52, height: 52)
                                                .clipShape(Circle())
                                        } else {
                                            Text(account.user?.initial ?? "乐")
                                                .font(.title3.weight(.bold))
                                                .foregroundStyle(accentColor)
                                                .frame(width: 52, height: 52)
                                                .background(accentColor.opacity(0.15), in: Circle())
                                        }
                                        if isUploadingAvatar {
                                            ProgressView()
                                                .frame(width: 52, height: 52)
                                                .background(.ultraThinMaterial, in: Circle())
                                        }
                                    }
                                }

                                VStack(alignment: .leading, spacing: 3) {
                                    Text(account.user?.displayName ?? "未登录")
                                        .font(.system(size: 16, weight: .semibold))
                                    Text("@\(account.user?.username ?? "")")
                                        .font(.system(size: 13))
                                        .foregroundStyle(.secondary)
                                }

                                Spacer()

                                if account.avatarImage != nil {
                                    Button("移除头像") {
                                        Task {
                                            do {
                                                try await account.removeAvatar()
                                            } catch {
                                                account.showToast(error.localizedDescription)
                                            }
                                        }
                                    }
                                    .font(.system(size: 13, weight: .semibold))
                                    .foregroundStyle(accentColor)
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(accentColor.opacity(0.12), in: Capsule())
                                    .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 16)
                            .padding(.vertical, 12)

                            settingsRow(title: "昵称", value: account.user?.displayName ?? "设置昵称") {
                                nicknameInput = account.user?.nickname ?? ""
                                showNicknameSheet = true
                            }

                            settingsRow(title: "修改密码") {
                                currentPassword = ""
                                newPassword = ""
                                showPasswordSheet = true
                            }
                        }
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                        )
                    }

                    // Superadmin Invite Section
                    if account.user?.isSuperAdmin == true {
                        sectionBlock(title: "邀请码管理") {
                            VStack(alignment: .leading, spacing: 0) {
                                Button {
                                    Task { await createInvite() }
                                } label: {
                                    HStack {
                                        Text("生成 24 位邀请码")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        if isGeneratingInvite {
                                            ProgressView()
                                        } else {
                                            Text("生成")
                                                .font(.system(size: 13, weight: .semibold))
                                                .foregroundStyle(accentColor)
                                                .padding(.horizontal, 12)
                                                .padding(.vertical, 6)
                                                .background(accentColor.opacity(0.12), in: Capsule())
                                        }
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 52)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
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
                                        .font(.system(size: 13, weight: .semibold))
                                        .foregroundStyle(accentColor)
                                    }
                                    .padding(.horizontal, 16)
                                    .padding(.bottom, 14)
                                }
                            }
                            .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                            )
                        }
                    }

                    // Appearance Section matching `.theme-options`
                    sectionBlock(title: "外观") {
                        VStack(spacing: 12) {
                            HStack(spacing: 8) {
                                ForEach(AppThemePreference.allCases, id: \.rawValue) { pref in
                                    themePreviewCard(pref)
                                }
                            }

                            VStack(spacing: 0) {
                                NavigationLink {
                                    AccentColorPickerView()
                                        .environment(account)
                                } label: {
                                    HStack(spacing: 8) {
                                        Text("主题色")
                                            .font(.system(size: 15, weight: .medium))
                                            .foregroundStyle(.primary)
                                        Spacer()
                                        Circle()
                                            .fill(account.accentPreset.swatchColor)
                                            .frame(width: 14, height: 14)
                                        Text(account.accentPreset.label)
                                            .font(.system(size: 14))
                                            .foregroundStyle(.secondary)
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.secondary.opacity(0.6))
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 52)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)

                                HStack {
                                    Text("播放页样式")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    Picker("播放页样式", selection: Binding(
                                        get: { account.playerAppearance },
                                        set: { val in Task { await account.updatePlayerAppearance(val) } }
                                    )) {
                                        ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                                            Text(style.label).tag(style)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .tint(.secondary)
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 52)
                            }
                            .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                            )
                        }
                    }

                    // Audio Cache Section
                    sectionBlock(title: "音频缓存") {
                        VStack(spacing: 0) {
                            settingsRow(title: "缓存上限", value: cacheLimitMB == 0 ? "关闭" : "\(cacheLimitMB) MB") {
                                showCacheSheet = true
                            }

                            HStack {
                                Text("已占用空间")
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                Text(ByteCountFormatter.string(fromByteCount: cacheUsedBytes, countStyle: .file))
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)

                            Button {
                                Task {
                                    await AudioCacheManager.shared.clearAll()
                                    cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                                    account.showToast("已清除本地音频缓存")
                                }
                            } label: {
                                HStack {
                                    Text("清除本地音频缓存")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(cacheUsedBytes == 0 ? .secondary : .red)
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundStyle(.secondary.opacity(0.6))
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(cacheUsedBytes == 0)
                        }
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                        )
                    }

                    // App Version & Updates
                    sectionBlock(title: "应用与更新") {
                        VStack(spacing: 0) {
                            HStack {
                                Text("当前版本")
                                    .font(.system(size: 15, weight: .medium))
                                Spacer()
                                Text("v\(AppUpdateChecker.currentVersion)")
                                    .font(.system(size: 14))
                                    .foregroundStyle(.secondary)
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)

                            Button {
                                Task { await checkUpdates() }
                            } label: {
                                HStack {
                                    Text("检查新版本 IPA")
                                        .font(.system(size: 15, weight: .medium))
                                        .foregroundStyle(.primary)
                                    Spacer()
                                    if isCheckingUpdate {
                                        ProgressView()
                                    } else if !updateStatus.isEmpty {
                                        Text(updateStatus)
                                            .font(.system(size: 13))
                                            .foregroundStyle(.secondary)
                                    } else {
                                        Image(systemName: "chevron.right")
                                            .font(.system(size: 12, weight: .semibold))
                                            .foregroundStyle(.secondary.opacity(0.6))
                                    }
                                }
                                .padding(.horizontal, 16)
                                .frame(minHeight: 52)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .disabled(isCheckingUpdate)

                            if let update = availableUpdate {
                                settingsRow(title: "发现 v\(update.version)，前往下载页") {
                                    openURL(update.sourcePageURL)
                                }
                            }

                            settingsRow(title: "打开乐己 iOS 分发页") {
                                if let url = URL(string: "\(APIClient.shared.baseURL)/ios/") {
                                    openURL(url)
                                }
                            }
                        }
                        .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                        .overlay(
                            RoundedRectangle(cornerRadius: 21, style: .continuous)
                                .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                        )
                    }

                    // Logout Card
                    Button {
                        showLogoutConfirm = true
                    } label: {
                        Text("退出登录")
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.red)
                            .frame(maxWidth: .infinity)
                            .frame(minHeight: 52)
                            .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 21, style: .continuous)
                                    .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                }
                .padding(.top, 10)
                .padding(.bottom, player.currentTrack != nil ? 112 : 36)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .task {
            cacheLimitMB = await AudioCacheManager.shared.limitMB
            cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
        }
        .onChange(of: selectedPhoto) { _, item in
            guard let item else { return }
            Task { await handlePhotoPick(item) }
        }
        .confirmationDialog("标准 MP3 缓存上限", isPresented: $showCacheSheet, titleVisibility: .visible) {
            ForEach(cacheOptions, id: \.self) { mb in
                Button(mb == 0 ? "关闭缓存" : "\(mb) MB") {
                    cacheLimitMB = mb
                    Task {
                        await AudioCacheManager.shared.setLimitMB(mb)
                        cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                    }
                }
            }
            Button("取消", role: .cancel) {}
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

    // MARK: - Helpers

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(.primary)
                .padding(.horizontal, 18)
            content()
                .padding(.horizontal, 16)
        }
    }

    private func settingsRow(title: String, value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Text(title)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.primary)
                Spacer()
                if let value {
                    Text(value)
                        .font(.system(size: 14))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary.opacity(0.6))
            }
            .padding(.horizontal, 16)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    /// Visual 3-column theme selector matching Web App `.theme-options` (`frontend/mobile.css` lines 644-654).
    private func themePreviewCard(_ pref: AppThemePreference) -> some View {
        let selected = account.themePreference == pref
        return Button {
            Task { await account.updateTheme(pref) }
        } label: {
            VStack(spacing: 8) {
                ZStack {
                    switch pref {
                    case .light:
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color.white)
                    case .dark:
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(hex: "#222222"))
                    case .system:
                        HStack(spacing: 0) {
                            Color.white
                            Color(hex: "#222222")
                        }
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    }
                    VStack(spacing: 4) {
                        Capsule().fill(accentColor.opacity(0.75)).frame(width: 28, height: 2.2)
                        Capsule().fill(accentColor.opacity(0.55)).frame(width: 28, height: 2.2)
                        Capsule().fill(accentColor.opacity(0.40)).frame(width: 22, height: 2.2)
                    }
                }
                .frame(width: 48, height: 28)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(pref == .dark ? Color(hex: "#4d505b") : Color(hex: "#d5d7df"), lineWidth: 1)
                )

                Text(pref.label)
                    .font(.system(size: 12, weight: selected ? .bold : .medium))
                    .foregroundStyle(selected ? accentColor : .primary)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 10)
            .background(
                selected ? accentColor.opacity(0.12) : EnjoyTheme.cardSurface(for: colorScheme),
                in: RoundedRectangle(cornerRadius: 14, style: .continuous)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(selected ? accentColor.opacity(0.55) : EnjoyTheme.cardBorder(for: colorScheme), lineWidth: selected ? 1.2 : 0.6)
            )
        }
        .buttonStyle(.plain)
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
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        ZStack {
            EnjoyPageBackground(accent: account.accentPreset.color(for: colorScheme))
            ScrollView {
                VStack(spacing: 0) {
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
                                    .font(.system(size: 15, weight: .medium))
                                    .foregroundStyle(.primary)
                                Spacer()
                                if account.accentPreset.id == preset.id {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 14, weight: .bold))
                                        .foregroundStyle(account.accentPreset.color(for: colorScheme))
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: 52)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .background(EnjoyTheme.cardSurface(for: colorScheme), in: RoundedRectangle(cornerRadius: 21, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 21, style: .continuous)
                        .strokeBorder(EnjoyTheme.cardBorder(for: colorScheme), lineWidth: 0.6)
                )
                .padding(16)
            }
        }
        .navigationTitle("主题色")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
    }
}
