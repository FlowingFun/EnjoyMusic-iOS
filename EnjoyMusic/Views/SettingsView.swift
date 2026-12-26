import PhotosUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var nicknameInput = ""
    @State private var showNicknameSheet = false

    @State private var showPasswordSheet = false

    @State private var selectedPhoto: PhotosPickerItem?
    @State private var isUploadingAvatar = false

    @State private var cacheLimitMB = 50
    @State private var cacheUsedBytes: Int64 = 0
    @State private var showCacheSheet = false

    @State private var availableUpdate: AvailableUpdate?
    @State private var updateStatus = ""
    @State private var isCheckingUpdate = false

    @AppStorage(PlayerPreview.key) private var previewLines = PlayerPreview.defaultCount
    @State private var showLogoutConfirm = false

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
                .padding(.bottom, 32)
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
        .sheet(isPresented: $showNicknameSheet) {
            NameEditorSheet(title: "修改昵称", value: $nicknameInput, nickname: true) { name in
                try await account.updateNickname(name)
            }
        }
        .sheet(isPresented: $showPasswordSheet) {
            PasswordSheet()
        }
        .confirmationDialog("确定退出当前账号？", isPresented: $showLogoutConfirm, titleVisibility: .visible) {
            Button("退出登录") {
                Task { await account.logout() }
            }
            Button("取消", role: .cancel) {}
        }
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
                    .accessibilityLabel("更换头像")

                    VStack(alignment: .leading, spacing: 3) {
                        Text(account.user?.displayName ?? "未登录")
                            .font(EnjoyType.section)
                        Text("@\(account.user?.username ?? "")")
                            .font(EnjoyType.metadata)
                            .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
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
                        .font(EnjoyType.caption)
                        .foregroundStyle(accentColor)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 7)
                        .background(accentColor.opacity(0.12), in: Capsule())
                        .buttonStyle(EnjoyPressStyle())
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)

                settingsRow(title: "昵称", icon: "person", value: account.user?.displayName ?? "设置昵称") {
                    nicknameInput = account.user?.nickname ?? ""
                    showNicknameSheet = true
                }

                settingsRow(title: "修改密码", icon: "lock") {
                    showPasswordSheet = true
                }
                if let user = account.user, user.isSuperAdmin {
                    Divider().padding(.leading, 50)
                    NavigationLink {
                        InviteManagementView(scope: account.api.baseURL + "/" + String(user.id))
                    } label: {
                        settingsLabel(title: "邀请码管理", icon: "ticket", value: nil)
                    }
                    .buttonStyle(EnjoyPressStyle())
                }
            }
            .paperPanel(colorScheme)
            .padding(.horizontal, EnjoyLayout.margin)
        }
    }

    private var appearanceSection: some View {
        sectionBlock(title: "外观") {
            VStack(spacing: 12) {
                HStack(spacing: 8) {
                    ForEach(AppThemePreference.allCases, id: \.rawValue) { pref in
                        themePreviewCard(pref)
                    }
                }
                .padding(5)
                .paperPanel(colorScheme)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: account.themePreference.rawValue)

                VStack(spacing: 0) {
                    NavigationLink {
                        AccentColorPickerView()
                            .environment(account)
                    } label: {
                        HStack(spacing: 8) {
                            Text("主题色")
                                .font(EnjoyType.row)
                                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                            Spacer()
                            Circle()
                                .fill(account.accentPreset.swatchColor)
                                .frame(width: 14, height: 14)
                            Text(account.accentPreset.label)
                                .font(EnjoyType.metadata)
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                            Image(systemName: "chevron.right")
                                .enjoyIcon(.small)
                                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                        }
                        .padding(.horizontal, 16)
                        .frame(minHeight: EnjoyLayout.actionHeight)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EnjoyPressStyle())

                    HStack {
                        Text("播放页样式")
                            .font(EnjoyType.row)
                            .foregroundStyle(EnjoyTheme.ink(colorScheme))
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
                        .tint(accentColor)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: EnjoyLayout.actionHeight)

                    HStack {
                        Text("播放页歌词")
                            .font(EnjoyType.row)
                            .foregroundStyle(EnjoyTheme.ink(colorScheme))
                        Spacer()
                        Picker("播放页歌词", selection: $previewLines) {
                            ForEach(PlayerPreview.choices, id: \.self) { count in
                                Text(count == 0 ? "不显示" : "\(count) 行").tag(count)
                            }
                        }
                        .pickerStyle(.menu)
                        .tint(accentColor)
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: EnjoyLayout.actionHeight)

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
                    .padding(.horizontal, 16)
                    .padding(.vertical, 12)
                }
                .paperPanel(colorScheme)
            }
        }
    }

    private var cacheSection: some View {
        sectionBlock(title: "音频缓存") {
            VStack(spacing: 0) {
                settingsRow(title: "缓存上限", icon: "internaldrive", value: cacheLimitMB == 0 ? "关闭" : "\(cacheLimitMB) MB") {
                    showCacheSheet = true
                }

                HStack {
                    Text("已占用空间")
                        .font(EnjoyType.row)
                    Spacer()
                    Text(ByteCountFormatter.string(fromByteCount: cacheUsedBytes, countStyle: .file))
                        .font(EnjoyType.metadata)
                        .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
                }
                .padding(.horizontal, 16)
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
                    .padding(.horizontal, 16)
                    .frame(minHeight: EnjoyLayout.actionHeight)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle())
                .disabled(cacheUsedBytes == 0)
            }
            .paperPanel(colorScheme)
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
                .padding(.horizontal, 16)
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
                    .padding(.horizontal, 16)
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
            .paperPanel(colorScheme)
        }
    }

    private var logoutSection: some View {
        Button {
            showLogoutConfirm = true
        } label: {
            Text("退出登录")
                .font(EnjoyType.row)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .frame(maxWidth: .infinity)
                .frame(minHeight: EnjoyLayout.actionHeight)
                .paperPanel(colorScheme)
        }
        .buttonStyle(EnjoyPressStyle())
        .padding(.horizontal, EnjoyLayout.margin)
    }

    // MARK: - Helpers

    @ViewBuilder
    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .font(EnjoyType.row.weight(.medium))
                .foregroundStyle(EnjoyTheme.secondaryInk(colorScheme))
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
            Image(systemName: icon)
                .enjoyIcon(.action)
                .foregroundStyle(accentColor)
                .frame(width: 22)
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
        .padding(.horizontal, 16)
        .frame(minHeight: EnjoyLayout.actionHeight)
        .contentShape(Rectangle())
    }

    private func themePreviewCard(_ pref: AppThemePreference) -> some View {
        let selected = account.themePreference == pref
        return Button {
            Task { await account.updateTheme(pref) }
        } label: {
            VStack(spacing: 9) {
                Image(systemName: pref == .system ? "circle.lefthalf.filled" : pref == .light ? "sun.max" : "moon.stars")
                    .enjoyIcon(.category)
                Text(pref.label).font(EnjoyType.caption)
            }
            .foregroundStyle(selected ? accentColor : Color.secondary)
            .frame(maxWidth: .infinity, minHeight: 78)
            .background {
                if selected {
                    Color.clear
                        .enjoyGlass(cornerRadius: 18, interactive: true)
                        .transition(.opacity)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle())
        .accessibilityAddTraits(selected ? .isSelected : [])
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
            EnjoyPageBackground()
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
                                    .font(EnjoyType.row)
                                    .foregroundStyle(EnjoyTheme.ink(colorScheme))
                                Spacer()
                                if account.accentPreset.id == preset.id {
                                    Image(systemName: "checkmark")
                                        .enjoyIcon(.compact)
                                        .foregroundStyle(account.accentPreset.color(for: colorScheme))
                                }
                            }
                            .padding(.horizontal, 16)
                            .frame(minHeight: EnjoyLayout.actionHeight)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(EnjoyPressStyle())
                    }
                }
                .paperPanel(colorScheme)
                .padding(16)
            }
        }
        .navigationTitle("主题色")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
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
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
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
                }
                .padding(20)
            }
            .background(EnjoyPageBackground())
            .onChange(of: current) { _, _ in errorText = nil }
            .onChange(of: next) { _, _ in errorText = nil }
            .navigationTitle("修改密码")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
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
                    } label: {
                        if saving { AudioWaveView() } else { Text("保存") }
                    }
                    .disabled(saving || current.isEmpty || next.count < 8 || current == next)
                }
            }
        }
        .interactiveDismissDisabled(saving)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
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
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Button {
                    Task { await generate() }
                } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "ticket").enjoyIcon(.action).foregroundStyle(accent)
                        VStack(alignment: .leading, spacing: 4) {
                            Text("生成邀请码").font(EnjoyType.title)
                            Text("每个邀请码可使用一次，7 天内有效").font(EnjoyType.metadata).foregroundStyle(muted)
                        }
                        Spacer(minLength: 0)
                        if generating {
                            AudioWaveView(color: accent, height: 16)
                        } else {
                            Image(systemName: "plus").enjoyIcon(.action)
                                .frame(width: 40, height: 40)
                                .background(accent.opacity(0.12), in: Circle())
                        }
                    }
                    .padding(16)
                    .enjoyGlass(cornerRadius: 24, interactive: true)
                    .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle())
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
                        AudioWaveView(color: accent, height: 20)
                            .frame(maxWidth: .infinity).padding(.top, 48)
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
            .padding(.bottom, 20)
        }
        .background(EnjoyPageBackground())
        .foregroundStyle(ink)
        .navigationTitle("邀请码管理")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task { await refresh() }
        .refreshable { await refresh() }
        .onChange(of: phase) { _, next in
            if next == .active { Task { await refresh() } }
        }
        .alert("撤销邀请码？", isPresented: Binding(
            get: { pending != nil }, set: { if !$0 { pending = nil } }
        ), presenting: pending) { item in
            Button("取消", role: .cancel) {}
            Button("确认撤销") { Task { await revoke(item) } }
        } message: { item in
            Text("撤销后，编号 \(reference(item)) 的邀请码将无法再用于注册。")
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
            VStack(alignment: .leading, spacing: 5) {
                Text("生成于 " + dateText(item.createdAt))
                if let used = item.usedAt {
                    Text((item.usedBy.map { "@" + $0 + "  " } ?? "") + "使用于 " + dateText(used))
                } else if item.expiresAt > 0 && status != .revoked {
                    Text("到期于 " + dateText(item.expiresAt))
                }
                if active && code == nil { Text("本机未保存此码，仍可撤销。") }
            }
            .font(EnjoyType.metadata).foregroundStyle(muted)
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
        .paperPanel(scheme)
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
