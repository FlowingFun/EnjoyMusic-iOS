import PhotosUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var managingAccount = false
    @State private var nicknameInput = ""
    private enum Panel: String, Identifiable {
        case nickname, password, accent, appearance, lyrics, cache, logout
        var id: String { rawValue }
    }
    @State private var panel: Panel?
    @Environment(\.dynamicTypeSize) private var typeSize

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isUploadingAvatar = false

    @State private var cacheLimitMB = 50
    @State private var cacheUsedBytes: Int64 = 0

    @State private var availableUpdate: AvailableUpdate?
    @State private var updateStatus = ""
    @State private var isCheckingUpdate = false

    @AppStorage(PlayerPreview.key) private var previewLines = PlayerPreview.defaultCount

    private let cacheOptions = [0, 50, 100, 150]

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            EnjoyPageBackground()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    PageHeading(tab: .settings)
                    accountSection
                    appearanceSection
                    cacheSection
                    updatesSection
                    logoutSection
                }
                .playerClearance()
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
        .sheet(item: $panel) { selection in
            settingsPanel(selection)
        }
    }

    @ViewBuilder
    private func settingsPanel(_ selection: Panel) -> some View {
        switch selection {
        case .nickname:
            NameEditorSheet(title: "修改昵称", value: $nicknameInput, nickname: true) { name in
                try await account.updateNickname(name)
            }
        case .password:
            PasswordSheet()
        case .accent:
            FrostedPanel(title: "主题色") {
                let columns = Array(repeating: GridItem(.flexible(), spacing: 8),
                                    count: typeSize > .large ? 1 : 2)
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(EnjoyTheme.accentPresets) { preset in
                        PanelChoice(title: preset.label, swatch: preset.swatchColor,
                                    selected: account.accentPreset.id == preset.id) {
                            panel = nil
                            if account.accentPreset.id != preset.id {
                                Task { await account.updateAccentColor(preset.id) }
                            }
                        }
                    }
                }
            }
        case .appearance:
            FrostedPanel(title: "播放页样式") {
                ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                    PanelChoice(title: style.label, selected: account.playerAppearance == style) {
                        panel = nil
                        if account.playerAppearance != style {
                            Task { await account.updatePlayerAppearance(style) }
                        }
                    }
                }
            }
        case .lyrics:
            FrostedPanel(title: "播放页歌词") {
                ForEach(PlayerPreview.choices, id: \.self) { count in
                    PanelChoice(title: lyricLabel(count), selected: previewLines == count) {
                        previewLines = count
                        panel = nil
                    }
                }
            }
        case .cache:
            FrostedPanel(title: "标准 MP3 缓存上限") {
                ForEach(cacheOptions, id: \.self) { mb in
                    PanelChoice(title: mb == 0 ? "关闭缓存" : "\(mb) MB", selected: cacheLimitMB == mb) {
                        panel = nil
                        cacheLimitMB = mb
                        Task {
                            await AudioCacheManager.shared.setLimitMB(mb)
                            cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                        }
                    }
                }
            }
        case .logout:
            PanelConfirmation(title: "退出登录？", message: "下次使用轻柠音乐时需要重新登录。", confirm: "退出登录") {
                Task { await account.logout() }
            }
        }
    }

    private func lyricLabel(_ count: Int) -> String {
        count == 0 ? "不显示" : "\(count) 行"
    }

    // MARK: - Sections

    private var accountSection: some View {
        let uploading = isUploadingAvatar
        let uploadColor = accentColor

        return Group {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    PhotosPicker(selection: $selectedPhoto, matching: .images) {
                        ZStack {
                            AccountAvatar(side: 60)
                            if uploading {
                                AudioWaveView(color: uploadColor, height: 16)
                                    .frame(width: 60, height: 60)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                        }
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                    .accessibilityLabel("更换头像")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.user?.displayName ?? "未登录")
                            .font(EnjoyType.section)
                        Text("@\(account.user?.username ?? "")")
                            .font(EnjoyType.metadata)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                    }

                    Spacer()

                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { managingAccount.toggle() }
                    } label: {
                        Text(managingAccount ? "完成" : "账号管理")
                            .font(EnjoyType.caption)
                            .padding(.horizontal, 14).padding(.vertical, 9)
                            .enjoyGlass(cornerRadius: 19, interactive: true)
                            .frame(minHeight: EnjoyLayout.buttonSide)
                    }
                    .buttonStyle(EnjoyPressStyle(hasGlass: true))
                }
                .padding(.vertical, 6)
                if managingAccount {
                    VStack(spacing: 0) {
                        settingsRow(title: "昵称", icon: "person", value: account.user?.displayName ?? "设置昵称") {
                            nicknameInput = account.user?.nickname ?? ""
                            panel = .nickname
                        }
                        settingsRow(title: "修改密码", icon: "lock") { panel = .password }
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
                        .font(EnjoyType.caption)
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(accentColor.opacity(0.12), in: Capsule())
                        .buttonStyle(EnjoyPressStyle())
                    }
                    }
                    .transition(.opacity)
                }
                if let user = account.user, user.isSuperAdmin {
                    Divider().padding(.top, 10)
                    NavigationLink {
                        InviteManagementView(scope: account.api.baseURL + "/" + String(user.id))
                    } label: {
                        settingsLabel(title: "邀请码管理", icon: "ticket", value: nil)
                    }
                    .buttonStyle(EnjoyPressStyle())
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)
        }
    }

    @ViewBuilder private var appearanceSection: some View {
        sectionBlock(title: "外观") {
            VStack(spacing: 12) {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12),
                                         count: typeSize.isAccessibilitySize ? 1 : 3), spacing: 12) {
                    ForEach(AppThemePreference.allCases, id: \.rawValue) { pref in
                        themePreviewCard(pref)
                    }
                }
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: account.themePreference.rawValue)
                selectionRow("主题色", value: account.accentPreset.label, panel: .accent)
            }
        }
        sectionBlock(title: "播放") {
            VStack(spacing: 0) {
                    selectionRow("播放页样式", value: account.playerAppearance.label, panel: .appearance)
                    selectionRow("播放页歌词", value: lyricLabel(previewLines), panel: .lyrics)

                    Toggle(isOn: Binding(
                        get: { player.showsLockScreenLyrics },
                        set: { player.showsLockScreenLyrics = $0 }
                    )) {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("锁屏歌词").font(EnjoyType.row)
                            Text("用当前歌词替换锁屏和控制中心的歌手名，部分车载设备也会同步显示。")
                                .font(EnjoyType.metadata)
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .tint(accentColor)
                    .padding(.vertical, 12)
            }
        }
    }

    private func selectionRow(_ title: String, value: String, panel selection: Panel) -> some View {
        Button {
            panel = selection
        } label: {
            HStack(spacing: 8) {
                Text(title).font(EnjoyType.row).foregroundStyle(EnjoyTheme.ink(colorScheme))
                Spacer()
                if selection == .accent {
                    HStack(spacing: 5) {
                        Circle().fill(account.accentPreset.swatchColor).frame(width: 14, height: 14)
                        if typeSize <= .large {
                            ForEach(EnjoyTheme.accentPresets.filter { $0.id != account.accentPreset.id }.prefix(4)) { preset in
                                Circle().fill(preset.swatchColor).frame(width: 10, height: 10)
                            }
                        }
                    }.accessibilityHidden(true)
                }
                Text(value).font(EnjoyType.metadata)
                Image(systemName: "chevron.right").enjoyIcon(.small)
            }
            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
            .frame(minHeight: EnjoyLayout.actionHeight)
            .overlay(alignment: .bottom) { Divider() }
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
    }

    private var cacheSection: some View {
        sectionBlock(title: "音频缓存") {
            VStack(spacing: 0) {
                settingsRow(title: "缓存上限", icon: "internaldrive", value: cacheLimitMB == 0 ? "关闭" : "\(cacheLimitMB) MB") {
                    panel = .cache
                }

                HStack {
                    Text("已占用空间")
                        .font(EnjoyType.row)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: cacheUsedBytes, countStyle: .file))
                        .font(EnjoyType.metadata)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                }
                .frame(minHeight: EnjoyLayout.actionHeight)

                Button {
                    Task {
                        await AudioCacheManager.shared.clearAll()
                        cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                        account.showToast("已清除本地音频缓存")
                    }
                } label: {
                    HStack {
                        Text("清除本地音频缓存")
                            .font(EnjoyType.row)
                            .foregroundStyle(cacheUsedBytes == 0 ? Color.secondary : EnjoyTheme.ink(colorScheme))
                        Spacer()
                        Image(systemName: "chevron.right")
                            .enjoyIcon(.small)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                    }
                    .frame(minHeight: EnjoyLayout.actionHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle())
                .disabled(cacheUsedBytes == 0)
            }
            .overlay(alignment: .top) { Divider() }
        }
    }

    private var updatesSection: some View {
        sectionBlock(title: "应用与更新") {
            VStack(spacing: 0) {
                HStack {
                    Text("当前版本")
                        .font(EnjoyType.row)
                    Spacer()
                    Text("v\(AppUpdateChecker.currentVersion)")
                        .font(EnjoyType.metadata)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                }
                .frame(minHeight: EnjoyLayout.actionHeight)

                Button {
                    Task { await checkUpdates() }
                } label: {
                    HStack {
                        Text("检查新版本 IPA")
                            .font(EnjoyType.row)
                            .foregroundStyle(EnjoyTheme.ink(colorScheme))
                        Spacer()
                        if isCheckingUpdate {
                            AudioWaveView(color: accentColor, height: 16)
                        } else if !updateStatus.isEmpty {
                            Text(updateStatus)
                                .font(EnjoyType.metadata)
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        } else {
                            Image(systemName: "chevron.right")
                                .enjoyIcon(.small)
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        }
                    }
                    .frame(minHeight: EnjoyLayout.actionHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle())
                .disabled(isCheckingUpdate)

                if let update = availableUpdate {
                    settingsRow(title: "发现 v\(update.version)，前往下载页") {
                        openURL(update.sourcePageURL)
                    }
                }

                settingsRow(title: "打开轻柠音乐 iOS 分发页") {
                    if let url = URL(string: "\(APIClient.shared.baseURL)/ios/") {
                        openURL(url)
                    }
                }
            }
            .overlay(alignment: .top) { Divider() }
        }
    }

    private var logoutSection: some View {
        Button {
            panel = .logout
        } label: {
            Text("退出登录")
                .font(EnjoyType.row)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .frame(maxWidth: .infinity)
                .frame(minHeight: EnjoyLayout.actionHeight)
                .enjoyGlass(cornerRadius: 24, interactive: true)
        }
        .buttonStyle(EnjoyPressStyle())
        .padding(.horizontal, EnjoyLayout.margin)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(.headline)
                .accessibilityAddTraits(.isHeader)
            content()
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func settingsRow(title: String, icon: String = "arrow.up.right", value: String? = nil, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            settingsLabel(title: title, icon: icon, value: value)
        }
        .buttonStyle(EnjoyPressStyle())
    }

    private func settingsLabel(title: String, icon: String, value: String?) -> some View {
        HStack(spacing: 12) {

            Text(title)
                .font(EnjoyType.row)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
            Spacer()
            if let value {
                Text(value)
                    .font(EnjoyType.metadata)
                    .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                    .lineLimit(1)
            }
            Image(systemName: "chevron.right")
                .enjoyIcon(.small)
                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
        }
        .frame(minHeight: EnjoyLayout.actionHeight)
        .contentShape(Rectangle())
    }

    private func themePreviewCard(_ pref: AppThemePreference) -> some View {
        let selected = account.themePreference == pref
        let light = Color(hex: "#F2F3EF")
        let dark = Color(hex: "#292D2D")
        let shape = RoundedRectangle(cornerRadius: 16, style: .continuous)
        return Button {
            Task { await account.updateTheme(pref) }
        } label: {
            VStack(spacing: 8) {
                VStack(spacing: 7) {
                    Group {
                        if let artwork = player.currentCoverImage {
                            Image(uiImage: artwork).resizable().scaledToFill()
                        } else {
                            Image("LoginCoast").resizable().scaledToFill()
                        }
                    }
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 9))
                    Capsule().fill(Color.gray.opacity(0.48)).frame(width: 56, height: 4)
                }
                .frame(maxWidth: .infinity, minHeight: 90)
                .background {
                    if pref == .system {
                        LinearGradient(stops: [.init(color: light, location: 0.5), .init(color: dark, location: 0.5)],
                                       startPoint: .leading, endPoint: UnitPoint(x: 1, y: 0.70))
                    } else {
                        pref == .light ? light : dark
                    }
                }
                .clipShape(shape)
                .overlay(shape.strokeBorder(selected ? accentColor : .secondary.opacity(0.14), lineWidth: selected ? 2 : 1))
                Text(pref.label).font(EnjoyType.caption.weight(selected ? .medium : .regular))
            }
            .foregroundStyle(selected ? accentColor : EnjoyTheme.secondaryInk(colorScheme))
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    // The account service stores a centered 256px square. Avoid decoding a
    // full camera photo on the main thread or uploading its original bytes.
    private nonisolated static func avatarJPEG(_ data: Data) async -> Data? {
        guard let bitmap = ArtworkSizing.thumbnail(data, pixels: 768) else { return nil }
        let side = min(bitmap.width, bitmap.height)
        let square = CGRect(x: (bitmap.width - side) / 2, y: (bitmap.height - side) / 2,
                            width: side, height: side)
        guard let cropped = bitmap.cropping(to: square) else { return nil }
        return UIImage(cgImage: cropped).jpegData(compressionQuality: 0.9)
    }

    private func handlePhotoPick(_ item: PhotosPickerItem) async {
        isUploadingAvatar = true
        defer {
            isUploadingAvatar = false
            selectedPhoto = nil
        }
        do {
            guard let raw = try await item.loadTransferable(type: Data.self),
                  let jpeg = await Self.avatarJPEG(raw) else {
                account.showToast("无法读取所选图片")
                return
            }
            try await account.uploadAvatar(jpeg)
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

private struct PasswordSheet: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss
    @State private var current = ""
    @State private var next = ""
    @State private var saving = false
    @State private var errorText: String?
    private enum Field { case current, next }
    @FocusState private var focus: Field?

    var body: some View {
        FrostedPanel(title: "修改密码", busy: saving, endEditing: { focus = nil }) {
            VStack(spacing: 0) {
                SecureField("当前密码", text: $current)
                    .textContentType(.password)
                    .focused($focus, equals: .current)
                    .submitLabel(.next)
                    .onSubmit { focus = .next }
                    .frame(minHeight: 54)
                Divider()
                SecureField("新密码", text: $next)
                    .textContentType(.newPassword)
                    .focused($focus, equals: .next)
                    .submitLabel(.done)
                    .onSubmit(save)
                    .frame(minHeight: 54)
            }
            .font(EnjoyType.row)
            .padding(.horizontal, 18)
            .enjoyGlass(cornerRadius: 22)
            .disabled(saving)
            Text(errorText ?? "新密码至少 8 个字符，不能与当前密码相同。")
                .font(EnjoyType.metadata)
                .foregroundStyle(errorText == nil ? Color.secondary : EnjoyTheme.ink(colorScheme))
                .padding(.horizontal, 6)
                .padding(.bottom, 8)
            PanelAction(title: "保存", busy: saving, enabled: valid, action: save)
        }
        .onChange(of: current) { _, _ in errorText = nil }
        .onChange(of: next) { _, _ in errorText = nil }
    }

    private var valid: Bool { !current.isEmpty && next.count >= 8 && current != next }

    private func save() {
        guard valid, !saving else { return }
        focus = nil
        saving = true
        Task {
            defer { saving = false }
            do {
                try await account.changePassword(current: current, next: next)
                dismiss()
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}

struct InviteManagementView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.scenePhase) private var phase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let scope: String

    @State private var records: [InviteRecord] = []
    @State private var codes: [String: String] = [:]
    @State private var pending: InviteRecord?
    @State private var loading = false
    @State private var generating = false
    @State private var revoking: String?
    @State private var errorMessage: String?
    @State private var copiedID: String?

    private var busy: Bool { generating || loading || revoking != nil }
    private var ink: Color { EnjoyTheme.ink(scheme) }
    private var muted: Color { EnjoyTheme.secondaryInk(scheme) }
    private var accent: Color { account.accentPreset.color(for: scheme) }

    var body: some View {
        WaveRefreshScrollView(showsIndicators: true, onRefresh: { await refresh() }) {
            LazyVStack(alignment: .leading, spacing: 16) {
                Button {
                    Task { await generate() }
                } label: {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            if generating { AudioWaveView(color: accent, height: 16).frame(width: 24) }
                            else { Image(systemName: "plus").enjoyIcon(.compact) }
                            Text("生成邀请码").font(EnjoyType.title)
                        }
                        .padding(.horizontal, 16).frame(minHeight: EnjoyLayout.buttonSide)
                        .enjoyGlass(cornerRadius: 23, interactive: true)
                        Text("每个邀请码可使用一次，7 天内有效").font(EnjoyType.metadata).foregroundStyle(muted)
                    }
                    .padding(20).frame(maxWidth: .infinity, alignment: .leading)
                    .background(alignment: .trailing) {
                        Image(systemName: "ticket").font(.system(size: 92))
                            .foregroundStyle(accent.opacity(0.10)).rotationEffect(.degrees(-22))
                            .offset(x: 16, y: -8)
                    }
                    .listeningPanel(account.accentPreset, scheme: scheme)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle(hasGlass: true))
                .disabled(busy)

                if let errorMessage {
                    HStack {
                        Text(errorMessage).font(EnjoyType.row)
                        Spacer()
                        Button("重试") { Task { await refresh() } }
                            .font(EnjoyType.row.weight(.medium))
                            .frame(minHeight: EnjoyLayout.buttonSide)
                            .buttonStyle(EnjoyPressStyle())
                    }
                }
                if records.isEmpty {
                    if loading {
                        LoadingRows(count: 3, covers: false)
                    } else if errorMessage == nil {
                        ContentUnavailableView("暂无邀请记录", systemImage: "ticket",
                                               description: Text("生成后可在这里复制邀请码或查看使用状态。"))
                    }
                } else {
                    Text("邀请记录").font(EnjoyType.section).padding(.top, 6)
                    ForEach(records) { record in
                        TimelineView(.explicit([Date(), Date(timeIntervalSince1970: Double(record.expiresAt))].sorted())) { context in
                            inviteCard(record, now: context.date)
                        }
                    }
                }
            }
            .padding(EnjoyLayout.margin)
            .playerClearance()
        }
        .background(EnjoyPageBackground())
        .foregroundStyle(ink)
        .navigationTitle("邀请码管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await refresh() }
        .onChange(of: phase) { _, next in
            if next == .active { Task { await refresh() } }
        }
        .sheet(item: $pending) { item in
            PanelConfirmation(title: "撤销邀请码？",
                              message: "撤销后，编号 \(reference(item)) 的邀请码将无法再用于注册。",
                              confirm: "确认撤销") {
                Task { await revoke(item) }
            }
        }
    }

    private func reference(_ item: InviteRecord) -> String { String(item.id.prefix(6)) }

    private func dateText(_ seconds: Int64) -> String {
        Date(timeIntervalSince1970: Double(seconds)).formatted(.dateTime.year().month().day().hour().minute())
    }

    private func inviteCard(_ item: InviteRecord, now: Date) -> some View {
        let status = item.state(at: now)
        let active = status == .active
        let code = active ? codes[item.id] : nil
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("编号 " + reference(item)).font(.footnote.monospaced()).foregroundStyle(muted)
                Spacer()
                Text(status.label)
                    .font(EnjoyType.metadata.weight(.medium))
                    .foregroundStyle(active ? accent : muted)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background((active ? accent : muted).opacity(0.09), in: Capsule())
            }
            if let code {
                Text(code)
                    .font(.system(.body, design: .monospaced, weight: .medium))
                    .lineLimit(1).minimumScaleFactor(0.65)
                    .privacySensitive()
            }
            if let used = item.usedAt {
                Text((item.usedBy.map { "@" + $0 + " · " } ?? "") + "使用于 " + dateText(used))
                    .font(EnjoyType.metadata).foregroundStyle(muted)
            } else if item.expiresAt > 0 && status != .revoked {
                Text("到期于 " + dateText(item.expiresAt))
                    .font(EnjoyType.metadata).foregroundStyle(muted)
            }
            if active && code == nil {
                Text("本机未保存此码，仍可撤销。").font(EnjoyType.metadata).foregroundStyle(muted)
            }
            if active {
                Divider()
                HStack {
                    if let code {
                        Button {
                            guard item.state(at: Date()) == .active else { return }
                            UIPasteboard.general.string = code
                            copiedID = item.id
                            account.showToast("已复制邀请码")
                        } label: {
                            Label(copiedID == item.id ? "已复制" : "复制邀请码",
                                  systemImage: copiedID == item.id ? "checkmark" : "doc.on.doc")
                                .frame(minHeight: EnjoyLayout.buttonSide)
                        }
                        .task(id: copiedID) {
                            guard copiedID == item.id else { return }
                            try? await Task.sleep(for: .seconds(2))
                            if !Task.isCancelled { copiedID = nil }
                        }
                    }
                    Spacer()
                    Button { pending = item } label: {
                        if revoking == item.id { AudioWaveView(color: ink, height: 16) }
                        else { Text("撤销").frame(minWidth: EnjoyLayout.buttonSide, minHeight: EnjoyLayout.buttonSide) }
                    }
                }
                .font(EnjoyType.row.weight(.medium))
                .buttonStyle(EnjoyPressStyle())
                .disabled(busy)
            }
        }
        .padding(.horizontal, 18).padding(.top, 16).padding(.bottom, active ? 6 : 18)
        .background {
            if active {
                RoundedRectangle(cornerRadius: 20).fill(accent.opacity(0.035))
                    .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(accent.opacity(0.21)))
            }
        }
        .overlay(alignment: .bottom) { if !active { Divider() } }
    }

    private func refresh() async {
        guard !busy else { return }
        loading = true
        defer { loading = false }
        do {
            let history = try await account.api.inviteHistory()
            guard !Task.isCancelled else { return }
            let active = Set(history.invites.filter { $0.state(at: Date()) == .active }.map(\.id))
            let saved = KeychainStore.inviteCodes(scope: scope)
            codes = saved.filter { active.contains($0.key) }
            if codes.count != saved.count { KeychainStore.saveInviteCodes(codes, scope: scope) }
            records = history.invites
            errorMessage = nil
        } catch {
            if !Task.isCancelled { errorMessage = error.localizedDescription }
        }
    }

    private func generate() async {
        guard !busy else { return }
        generating = true
        defer { generating = false }
        do {
            let result = try await account.generateInvite()
            let record = InviteRecord(id: result.id, createdAt: result.createdAt, expiresAt: result.expiresAt,
                                      usedAt: nil, usedBy: nil, status: .active)
            var saved = KeychainStore.inviteCodes(scope: scope)
            saved[result.id] = result.code
            KeychainStore.saveInviteCodes(saved, scope: scope)
            codes = saved
            errorMessage = nil
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.22)) { records.insert(record, at: 0) }
        } catch { errorMessage = error.localizedDescription }
    }

    private func revoke(_ item: InviteRecord) async {
        guard !busy else { return }
        revoking = item.id
        do {
            try await account.api.revokeInvite(id: item.id)
            codes.removeValue(forKey: item.id)
            KeychainStore.saveInviteCodes(codes, scope: scope)
            if let index = records.firstIndex(where: { $0.id == item.id }) {
                withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) { records[index].status = .revoked }
            }
            errorMessage = nil
            account.showToast("邀请码已撤销")
        } catch {
            revoking = nil
            await refresh()
            errorMessage = error.localizedDescription
        }
        revoking = nil
    }
}
