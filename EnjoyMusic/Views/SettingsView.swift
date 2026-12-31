import PhotosUI
import SwiftUI
import UIKit

struct SettingsView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.openURL) private var openURL
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if targetEnvironment(macCatalyst)
    @State private var managingAccount = true
    #else
    @State private var managingAccount = false
    #endif
    @State private var nicknameInput = ""
    private enum Panel: String, Identifiable {
        case access, devices, equalizer, sound, diagnostics, nickname, password, accent, appearance, lyrics, transition, cache, logout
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
            EnjoyTabBackground()

            GeometryReader { bounds in
                let compact = bounds.size.width < 365 || typeSize > .xLarge
                ScrollView(showsIndicators: false) {
                    settingsBody(width: bounds.size.width, compact: compact)
                        .frame(maxWidth: .infinity)
                        .playerClearance()
                }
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

    #if targetEnvironment(macCatalyst)
    @State private var section = 0
    #endif

    @ViewBuilder
    private func settingsBody(width: CGFloat, compact: Bool) -> some View {
        #if targetEnvironment(macCatalyst)
        VStack(alignment: .leading, spacing: 22) {
            heading
            Picker("设置分类", selection: $section) {
                Text("账号").tag(0)
                Text("外观").tag(1)
                Text("播放").tag(2)
                Text("存储").tag(3)
                Text("关于").tag(4)
            }
            .labelsHidden().pickerStyle(.segmented)
            .frame(maxWidth: 550)
            .padding(.horizontal, EnjoyLayout.margin)
            Group {
                switch section {
                case 1: appearanceSection(stacked: compact)
                case 2: playbackSection
                case 3: cacheSection
                case 4: updatesSection
                default:
                    accountSection(showRecord: false)
                    logoutSection.frame(maxWidth: 226)
                }
            }
        }
        .frame(maxWidth: 810, alignment: .leading)
        #else
        VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
            heading
            accountSection(showRecord: !compact)
            appearanceSection(stacked: compact)
            playbackSection
            cacheSection
            updatesSection
            logoutSection
        }
        .frame(maxWidth: 620)
        #endif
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
        case .access: AccessEditor()
        case .devices:
            FrostedPanel(title: "登录设备") { DeviceListView() }
        case .equalizer:
            FrostedPanel(title: "均衡器") { ToneEditor() }
        case .sound:
            FrostedPanel(title: "音质与歌词") {
                PlaybackPreferences()
            }
        case .diagnostics:
            FrostedPanel(title: "本次播放诊断") {
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("仅展示本次会话最近 30 条记录，起播时间包含缓冲与手动暂停。").foregroundStyle(.secondary)
                        if player.diagnostics.isEmpty { Text("暂无记录") }
                        ForEach(Array(player.diagnostics.enumerated()), id: \.offset) { entry in
                            Text(entry.element).monospacedDigit()
                        }
                        if !player.diagnostics.isEmpty {
                            ShareLink(item: player.diagnostics.joined(separator: "\n")) { Label("分享诊断", systemImage: "square.and.arrow.up") }
                        }
                    }.font(.subheadline).padding()
                }
            }
        case .transition:
            FrostedPanel(title: "歌曲衔接") {
                ForEach(TransitionStyle.allCases, id: \.rawValue) { style in
                    PanelChoice(title: style == .blend ? "交叉淡化" : style.rawValue, selected: player.transition == style) {
                        player.transition = style
                        panel = nil
                    }
                }
                Text("无缝和淡化会提前缓冲下一首。AutoMix 优先使用曲库分析的节拍，缺少数据时分析本机文件，无法分析时使用 3 秒。")
                    .font(.footnote).foregroundStyle(.secondary).padding()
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

    // MARK: - Profile

    private var heading: some View {
        HStack(spacing: 0) {
            PageHeading(tab: .settings)
            if let user = account.user, user.isSuperAdmin {
                NavigationLink {
                    InviteManagementView(scope: account.api.baseURL + "/" + String(user.id))
                } label: {
                    Label("邀请码", systemImage: "ticket")
                        .font(EnjoyType.caption.weight(.medium))
                        .padding(.horizontal, 14).padding(.vertical, 9)
                        .enjoyGlass(cornerRadius: 20, interactive: true)
                        .frame(minHeight: EnjoyLayout.buttonSide)
                }
                .accessibilityLabel("邀请码管理")
                .buttonStyle(EnjoyPressStyle(hasGlass: true))
                .padding(.top, 8).padding(.trailing, EnjoyLayout.margin)
                .layoutPriority(1)
            }
        }
    }

    private func accountSection(showRecord: Bool) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 14) {
                avatar
                VStack(alignment: .leading, spacing: 2) {
                    Text(account.user?.displayName ?? "未登录")
                        .font(EnjoyType.detail.weight(.semibold))
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, 6)
                    Button {
                        withAnimation(reduceMotion ? nil : .snappy(duration: 0.22)) { managingAccount.toggle() }
                    } label: {
                        HStack(spacing: 6) {
                            Text(managingAccount ? "收起" : "账号管理").font(EnjoyType.caption.weight(.medium))
                            Image(systemName: "chevron.down").enjoyIcon(.small)
                                .rotationEffect(.degrees(managingAccount ? 180 : 0))
                        }
                        .foregroundStyle(managingAccount ? accentColor : secondaryInk)
                        .frame(minHeight: EnjoyLayout.buttonSide)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EnjoyPressStyle())
                    .accessibilityLabel(managingAccount ? "收起账号管理" : "展开账号管理")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.leading, 18)
            .padding(.trailing, showRecord ? 120 : 18)
            .padding(.vertical, 16)
            .background(alignment: .trailing) {
                if showRecord {
                    profileRecord.offset(x: 40, y: 9)
                }
            }
            #if targetEnvironment(macCatalyst)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .listeningPanel(account.accentPreset, scheme: colorScheme)
            #else
            .background {
                RadialGradient(colors: [account.accentPreset.swatchColor.opacity(colorScheme == .dark ? 0.21 : 0.17),
                                        .clear],
                               center: .trailing, startRadius: 42, endRadius: 245)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentSurface(colorScheme, radius: 24)
            #endif

            if managingAccount {
                settingsGroup {
                    settingsRow("昵称", icon: "person", value: account.user?.displayName ?? "设置昵称") {
                        nicknameInput = account.user?.nickname ?? ""
                        panel = .nickname
                    }
                    settingsRow("修改密码", icon: "lock") { panel = .password }
                    settingsRow("登录设备", icon: "ipad.and.iphone") { panel = .devices }
                    if account.user?.role == "superadmin" { settingsRow("曲库权限", icon: "lock.shield") { panel = .access } }
                    if account.avatarImage != nil {
                        settingsRow("移除头像", icon: "person.crop.circle.badge.minus", navigates: false) {
                            Task {
                                do { try await account.removeAvatar() }
                                catch { account.showToast(error.localizedDescription) }
                            }
                        }
                    }
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private var avatar: some View {
        let uploading = isUploadingAvatar
        let uploadColor = accentColor
        let avatarBase = EnjoyTheme.pageBase(for: colorScheme)
        let side: CGFloat = typeSize.isAccessibilitySize ? 56 : 66
        return PhotosPicker(selection: $selectedPhoto, matching: .images) {
            AccountAvatar(side: side)
                .background(avatarBase, in: Circle())
                .overlay {
                    if uploading {
                        AudioWaveView(color: uploadColor, height: 16)
                            .frame(width: side, height: side)
                            .background(.ultraThinMaterial, in: Circle())
                    }
                }
                .overlay(Circle().strokeBorder(.primary.opacity(0.07), lineWidth: 0.5))
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
        .accessibilityLabel("更换头像")
    }

    private var profileRecord: some View {
        VinylDisc()
            .frame(width: 164, height: 164)
            .overlay {
                // A pressed label in the selected accent stays put between tracks.
                Circle()
                    .fill(account.accentPreset.swatchColor.gradient)
                    .frame(width: 66, height: 66)
                    .overlay(Circle().strokeBorder(.black.opacity(0.16), lineWidth: 1).padding(4))
                    .overlay(Circle().strokeBorder(.black.opacity(0.15), lineWidth: 1).padding(21))
                    .overlay(Circle().fill(.black).frame(width: 6, height: 6))
                    .overlay(alignment: .top) {
                        Image(systemName: "music.note").font(.system(size: 12, weight: .heavy))
                            .foregroundStyle(.black.opacity(0.72)).padding(.top, 8)
                    }
            }
            .shadow(color: .black.opacity(0.16), radius: 9, y: 4)
            .accessibilityHidden(true)
            .allowsHitTesting(false)
    }

    // MARK: - Preferences

    @ScaledMetric(relativeTo: .footnote) private var valueSize: CGFloat = 14
    private var secondaryInk: Color { EnjoyTheme.secondaryInk(colorScheme) }

    private func appearanceSection(stacked: Bool) -> some View {
        sectionBlock(title: "外观") {
            let layout = stacked ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 2))
            layout {
                ForEach(AppThemePreference.allCases, id: \.rawValue) { pref in
                    themeButton(pref)
                }
            }
            .padding(4)
            .background(Color.primary.opacity(0.045),
                        in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: account.themePreference.rawValue)

            settingsRow("主题色", icon: "paintpalette", value: account.accentPreset.label, swatch: account.accentPreset.swatchColor) {
                panel = .accent
            }
        }
    }

    private var playbackSection: some View {
        sectionBlock(title: "播放") {
            settingsRow("播放页样式", icon: "rectangle.portrait.on.rectangle.portrait", value: account.playerAppearance.label) {
                panel = .appearance
            }
            settingsRow("音质与歌词", icon: "hifispeaker", value: player.networkLabel) { panel = .sound }
            settingsRow("均衡器", icon: "slider.horizontal.3", value: player.tone.label) { panel = .equalizer }
            if !player.diagnostics.isEmpty {
                settingsRow("播放诊断", icon: "waveform.path.ecg", value: "") { panel = .diagnostics }
            }
            settingsRow("歌曲衔接", icon: "waveform", value: player.transition == .blend ? "交叉淡化" : player.transition.rawValue) { panel = .transition }
            #if !targetEnvironment(macCatalyst)
            settingsRow("播放页歌词", icon: "quote.bubble", value: lyricLabel(previewLines)) { panel = .lyrics }
            #endif
            Toggle(isOn: Binding(
                get: { player.showsLockScreenLyrics },
                set: { player.showsLockScreenLyrics = $0 }
            )) {
                rowTitle("锁屏歌词", icon: "lock.display")
            }
            .frame(minHeight: EnjoyLayout.buttonSide)
            Text("在锁屏和控制中心用歌词替换歌手名，部分车载设备也会同步显示。")
                .font(EnjoyType.metadata).foregroundStyle(secondaryInk)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.leading, 34).padding(.bottom, 9)
        }
    }

    private func themeButton(_ pref: AppThemePreference) -> some View {
        let selected = account.themePreference == pref
        let symbol = switch pref {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
        return Button {
            guard !selected else { return }
            Task { await account.updateTheme(pref) }
        } label: {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    Image(systemName: symbol).enjoyIcon(.compact).accessibilityHidden(true)
                    Text(pref.label)
                }
                .fixedSize(horizontal: true, vertical: false)
                Text(pref.label)
            }
            .font(.system(size: valueSize, weight: selected ? .semibold : .medium))
            .multilineTextAlignment(.center)
            .foregroundStyle(selected ? accentColor : secondaryInk)
            .frame(maxWidth: .infinity, minHeight: EnjoyLayout.buttonSide)
            .background {
                if selected {
                    Color.clear.enjoyGlass(cornerRadius: 23, interactive: true)
                        .overlay(Capsule().strokeBorder(accentColor.opacity(0.16), lineWidth: 0.75))
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: selected))
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var cacheSection: some View {
        sectionBlock(title: "音频缓存") {
            settingsRow("缓存上限", icon: "internaldrive", value: cacheLimitMB == 0 ? "关闭" : "\(cacheLimitMB) MB") {
                panel = .cache
            }
            let used = ByteCountFormatter.string(fromByteCount: cacheUsedBytes, countStyle: .binary)
            let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(alignment: .leading)) : AnyLayout(HStackLayout())
            layout {
                Text("已使用 \(used)").font(.system(size: valueSize)).foregroundStyle(secondaryInk)
                    .padding(.leading, typeSize.isAccessibilitySize ? 0 : 34)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Button("清除缓存") {
                    Task {
                        await AudioCacheManager.shared.clearAll()
                        cacheUsedBytes = await AudioCacheManager.shared.totalBytes()
                        account.showToast("已清除本地音频缓存")
                    }
                }
                .font(EnjoyType.row)
                .foregroundStyle(cacheUsedBytes == 0 ? secondaryInk : EnjoyTheme.ink(colorScheme))
                .buttonStyle(EnjoyPressStyle(pill: true))
                .disabled(cacheUsedBytes == 0)
            }
            .padding(.vertical, 6)
        }
    }

    private var updatesSection: some View {
        sectionBlock(title: "应用与更新") {
            Button {
                Task { await checkUpdates() }
            } label: {
                rowLayout {
                    rowTitle("检查更新", icon: "arrow.triangle.2.circlepath")
                    if isCheckingUpdate {
                        AudioWaveView(color: accentColor, height: 16)
                    } else {
                        Text(updateStatus.isEmpty ? "当前 v\(AppUpdateChecker.currentVersion)" : updateStatus)
                            .font(EnjoyType.metadata).foregroundStyle(secondaryInk)
                    }
                }
            }
            .buttonStyle(EnjoyPressStyle())
            .disabled(isCheckingUpdate)

            if let update = availableUpdate {
                settingsRow("下载 v\(update.version)", icon: "arrow.down.circle") { openURL(update.sourcePageURL) }
            }
            settingsRow("轻柠音乐分发页", icon: "safari") {
                if let url = URL(string: "\(APIClient.shared.baseURL)/ios/") { openURL(url) }
            }
        }
    }

    private var logoutSection: some View {
        Button(role: .destructive) { panel = .logout } label: {
            Text("退出登录")
                .font(EnjoyType.title)
                .foregroundStyle(EnjoyTheme.destructiveInk(colorScheme))
                .frame(maxWidth: .infinity)
                .frame(minHeight: EnjoyLayout.actionHeight)
                .enjoyGlass(cornerRadius: 26, interactive: true)
        }
        .buttonStyle(EnjoyPressStyle(hasGlass: true))
        .padding(.horizontal, EnjoyLayout.margin)
    }

    // MARK: - Shared rows

    private func sectionBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ShelfHeading(title: title)
            settingsGroup(content: content)
        }
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func settingsGroup<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 0) { content() }
            .padding(.horizontal, 14).padding(.vertical, 8)
            .tint(accentColor)
            #if targetEnvironment(macCatalyst)
            .background(.primary.opacity(0.035), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            #else
            .contentSurface(colorScheme)
            #endif
    }

    private func rowTitle(_ title: String, icon: String) -> some View {
        HStack(spacing: 10) {
            Image(systemName: icon).enjoyIcon(.action)
                #if targetEnvironment(macCatalyst)
                .foregroundStyle(accentColor.opacity(0.8))
                #else
                .foregroundStyle(secondaryInk)
                #endif
                .frame(width: 24).accessibilityHidden(true)
            Text(title).font(.callout)
                .foregroundStyle(EnjoyTheme.ink(colorScheme))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: !typeSize.isAccessibilitySize, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rowLayout<Content: View>(stackValue: Bool = true, @ViewBuilder content: () -> Content) -> some View {
        let layout = typeSize.isAccessibilitySize && stackValue
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 5))
            : AnyLayout(HStackLayout(spacing: 8))
        return layout { content() }
            .padding(.vertical, 6)
            .frame(minHeight: EnjoyLayout.actionHeight)
            .contentShape(Rectangle())
    }

    private func settingsRow(_ title: String, icon: String, value: String? = nil,
                             swatch: Color? = nil, navigates: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            rowLayout(stackValue: value != nil) {
                rowTitle(title, icon: icon)
                if value != nil || navigates {
                    HStack(spacing: 7) {
                        if let swatch {
                            Circle().fill(swatch).frame(width: 14, height: 14)
                                .overlay(Circle().strokeBorder(.primary.opacity(0.09), lineWidth: 0.5))
                        }
                        if let value {
                            Text(value).font(.system(size: valueSize))
                                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                                .multilineTextAlignment(typeSize.isAccessibilitySize ? .leading : .trailing)
                        }
                        if navigates { Image(systemName: "chevron.right").enjoyIcon(.small) }
                    }
                    .foregroundStyle(secondaryInk)
                    .padding(.leading, typeSize.isAccessibilitySize && value != nil ? 34 : 0)
                }
            }
        }
        .buttonStyle(EnjoyPressStyle())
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
                    #if !targetEnvironment(macCatalyst)
                    .background(alignment: .trailing) {
                        Image(systemName: "ticket").font(.system(size: 92))
                            .foregroundStyle(accent.opacity(0.10)).rotationEffect(.degrees(-22))
                            .offset(x: 16, y: -8)
                    }
                    .listeningPanel(account.accentPreset, scheme: scheme)
                    .clipShape(RoundedRectangle(cornerRadius: 24))
                    #endif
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
            #if targetEnvironment(macCatalyst)
            .frame(maxWidth: 810)
            .frame(maxWidth: .infinity)
            #endif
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


private struct PlaybackPreferences: View {
    @Environment(PlaybackEngine.self) private var player
    @AppStorage("lyricTranslation") private var translation = true
    @AppStorage("lyricRoman") private var roman = true
    @AppStorage("lyricSize") private var size = 22.0
    @AppStorage("lyricSpacing") private var spacing = 6.0
    var body: some View {
        @Bindable var prefs = player
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Toggle("Wi-Fi 优先无损", isOn: $prefs.wifiLossless)
                Toggle("蜂窝与热点优先无损", isOn: $prefs.cellularLossless)
                Text("下一首生效。低数据模式和离线歌曲使用标准音质。").font(.footnote).foregroundStyle(.secondary)
                Stepper("交叉淡化  \(Int(player.fadeLength == 0 ? 4 : player.fadeLength)) 秒",
                        value: Binding(get: { player.fadeLength == 0 ? 4 : player.fadeLength },
                                       set: { player.fadeLength = $0 }), in: 1...10)
                Divider()
                Toggle("响度均衡", isOn: $prefs.normalize)
                Text("已分析的歌曲以 −16 LUFS 为目标降低过大音量，不放大安静录音。").font(.footnote).foregroundStyle(.secondary)
                Toggle("显示翻译", isOn: $translation)
                Toggle("显示罗马音", isOn: $roman)
                Stepper("歌词字号  \(Int(size))", value: $size, in: 16...36)
                Stepper("行间距  \(Int(spacing))", value: $spacing, in: 2...18, step: 2)
            }.padding()
        }
    }
}

private struct DeviceListView: View {
    @Environment(AccountStore.self) private var account
    @State private var devices: [ListeningDevice] = []
    @State private var removing: ListeningDevice?
    @State private var message = ""
    private let path = "/api/account/devices"

    private func load() async {
        do {
            let value: [ListeningDevice] = try await account.api.send(path: path)
            if !Task.isCancelled { devices = value }
        } catch { if !Task.isCancelled { message = error.localizedDescription } }
    }

    private func revoke(_ device: ListeningDevice) async {
        do {
            try await account.api.sendNoContent(path: path + "/" + device.id,
                                               method: "DELETE")
            message = "已退出该设备"
            await load()
        } catch { message = error.localizedDescription }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("退出其他设备的登录后，该设备需要重新登录。")
                    .font(.footnote).foregroundStyle(.secondary)
                if !message.isEmpty { Text(message).font(.subheadline) }
                ForEach(devices) { device in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(device.label).font(.headline)
                            Spacer()
                            if device.current { Text("本机") }
                            else { Button("退出登录") { removing = device }.frame(minHeight: 45) }
                        }
                        Text(device.online ? (device.title.isEmpty ? "在线" : device.title) : "离线或未报告状态")
                            .lineLimit(1).foregroundStyle(.secondary)
                    }.padding(14).enjoyGlass(cornerRadius: 18)
                }
            }.padding()
        }
        .task {
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(5))
            }
        }
        .confirmationDialog("退出这台设备？", isPresented: Binding(get: { removing != nil },
            set: { if !$0 { removing = nil } }), presenting: removing) { device in
            Button("退出 " + device.label, role: .destructive) { Task { await revoke(device) } }
        }
    }

}

private struct AccessEditor: View {
    @Environment(AccountStore.self) private var account
    @State private var users: [AudioAccess] = []
    @State private var message = ""
    @State private var saving = false
    private let path = "/api/account/audio-access"

    var body: some View {
        FrostedPanel(title: "曲库权限") {
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 14) {
                    Text("按账号设置。每日限额为 0 时关闭离线权限。已下载的设备在下次校验时生效。")
                        .font(.footnote).foregroundStyle(.secondary)
                    if !message.isEmpty { Text(message).font(.subheadline) }
                    ForEach($users) { $user in
                        VStack(alignment: .leading, spacing: 10) {
                            Text(user.name).font(.headline)
                            Text("今日已下载 \(user.used) 首 · 音频流量 " + ByteCountFormatter.string(fromByteCount: user.bytes, countStyle: .file))
                                .font(.footnote).foregroundStyle(.secondary)
                            Toggle("允许无损", isOn: $user.original)
                            Stepper("每日离线 \(user.limit) 首", value: $user.limit, in: 0...100)
                            Button("保存此账号") {
                                let snapshot = user
                                Task {
                                    saving = true
                                    defer { saving = false }
                                    do {
                                        try await account.api.sendNoContent(path: path, method: "PUT", body: AudioAccessUpdate(id: snapshot.id, limit: snapshot.limit, original: snapshot.original))
                                        message = snapshot.name + " 已更新"
                                    } catch { message = error.localizedDescription }
                                }
                            }.frame(minHeight: 45)
                        }.disabled(saving).padding().enjoyGlass(cornerRadius: 20)
                    }
                }.padding()
            }.task {
                do { users = try await account.api.send(path: path, query: [URLQueryItem(name: "all", value: "1")]) }
                catch { message = error.localizedDescription }
            }
        }
    }
}

private struct ToneEditor: View {
    @Environment(PlaybackEngine.self) private var player

    var body: some View {
        @Bindable var prefs = player
        Toggle("启用均衡器", isOn: $prefs.tone.enabled)
            .frame(minHeight: EnjoyLayout.buttonSide)
        HStack {
            Text("预设")
            Spacer()
            Menu(player.tone.label) {
                ForEach(ToneSettings.presets.indices, id: \.self) { index in
                    Button(ToneSettings.presets[index].name) {
                        player.tone = ToneSettings(enabled: true, gains: ToneSettings.presets[index].values)
                    }
                }
            }.frame(minHeight: EnjoyLayout.buttonSide)
        }
        Text("调节范围 ±9 dB。提升频段时会预留音量余量，减少失真。")
            .font(.footnote).foregroundStyle(.secondary)
        ForEach(ToneSettings.labels.indices, id: \.self) { index in
            HStack(spacing: 12) {
                Text(ToneSettings.labels[index]).frame(width: 42, alignment: .leading)
                Slider(value: $prefs.tone.gains[index], in: -9...9, step: 0.5)
                    .accessibilityLabel(ToneSettings.labels[index] + " Hz")
                    .accessibilityValue(String(format: "%+.1f dB", player.tone.gains[index]))
                Text(String(format: "%+.1f", player.tone.gains[index])).frame(width: 48, alignment: .trailing)
            }
            .monospacedDigit().font(.subheadline)
            .frame(minHeight: EnjoyLayout.buttonSide)
            .disabled(!player.tone.enabled)
        }
    }
}
