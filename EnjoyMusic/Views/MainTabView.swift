import SwiftUI

enum MainTab: String, CaseIterable, Hashable {
    case home
    case explore
    case library
    case settings

    var title: String {
        switch self {
        case .home: return "推荐"
        case .explore: return "发现"
        case .library: return "音乐库"
        case .settings: return "设置"
        }
    }

    @ViewBuilder var tabLabel: some View {
        switch self {
        case .home: Label(title, image: "EnjoyNote")
        case .explore: Label(title, systemImage: "safari")
        case .library: Label(title, systemImage: "square.stack.fill")
        case .settings: Label(title, systemImage: "gearshape")
        }
    }
}

struct MainTabView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var selectedTab: MainTab
    private let initialHome: HomeResponse?

    init(initialTab: MainTab = .home, initialHome: HomeResponse? = nil) {
        _selectedTab = State(initialValue: initialTab)
        self.initialHome = initialHome
    }

    // A dismissal removes PlayerView. Keep the selected surface for this song
    // alongside the tab stacks, without retaining a hidden lyrics scroll view.
    #if DEBUG && targetEnvironment(simulator)
    @State private var showFullLyrics = ProcessInfo.processInfo.environment["GALLERY_SCREEN"] == "lyrics"
    #else
    @State private var showFullLyrics = false
    #endif

    // Directory and artist-list links share the same path as detail pushes.
    // Appending a value would otherwise pop intervening view-based links.
    @State private var homeRoutes = NavigationPath()
    @State private var exploreRoutes = NavigationPath()
    @State private var libraryRoutes = NavigationPath()
    @State private var playlistPickerTrack: Track?
    private func openCollection(_ route: CollectionRoute) {
        switch selectedTab {
        case .home: homeRoutes.append(route)
        case .explore: exploreRoutes.append(route)
        case .library: libraryRoutes.append(route)
        case .settings:
            selectedTab = .home
            homeRoutes.append(route)
        }
    }

    var body: some View {
        ZStack {
            tabs
                .allowsHitTesting(!player.isPlayerPresented)
                .accessibilityHidden(player.isPlayerPresented)

            // Full-screen player overlay keeps the browsing canvas & scroll position mounted underneath
            // so pulling down or edge-swiping smoothly reveals the exact page behind it, matching Web App.
            if player.isPlayerPresented && player.currentTrack != nil {
                PlayerView(
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onDismiss: { route in
                        // PlayerView has already finished the exit on the chosen axis.
                        player.isPlayerPresented = false
                        guard let route else { return }
                        openCollection(route)
                    },
                    showFullLyrics: $showFullLyrics
                )
                .environment(account)
                .environment(player)
                .environment(\.colorScheme, account.playerAppearance == .immersive ? .dark : colorScheme)
                .transition(.asymmetric(
                    insertion: reduceMotion ? .opacity : .move(edge: .bottom),
                    removal: .identity
                ))
                .zIndex(20)
            }
        }
        .animation(player.isPlayerPresented ? playerEntrance : nil, value: player.isPlayerPresented)
        .sheet(item: $playlistPickerTrack) { track in
            PlaylistPickerSheet(track: track)
                .environment(account)
        }
        .onChange(of: player.currentTrack?.id) { _, id in
            if id == nil || !player.isPlayerPresented { showFullLyrics = false }
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .library || tab == .settings {
                Task { await account.refreshStateIfStale() }
            }
        }
    }

    private var playerEntrance: Animation {
        reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.22, 0.74, 0.26, 1, duration: 0.34)
    }

    #if targetEnvironment(macCatalyst)
    @State private var visited: Set<MainTab> = []
    @State private var shortcut: LibraryView.Destination?
    @State private var settingsRoutes = NavigationPath()
    @State private var searchRequested = false

    @AppStorage("macSidebarCollapsed") private var collapsed = false
    @State private var queueOpen = false

    private func search() {
        exploreRoutes = NavigationPath()
        selectedTab = .explore
        searchRequested = true
    }

    private var tabs: some View {
        GeometryReader { proxy in
            let showingQueue = queueOpen && player.currentTrack != nil
            let floating = proxy.size.width < 1020
            let available = proxy.size.width - (showingQueue && !floating ? 304 : 0)
            HStack(spacing: 0) {
                MacSidebar(compact: collapsed || available < 900, tab: selectedTab, shortcut: shortcut,
                           select: selectTab, library: openShortcut, search: search,
                           toggle: { collapsed.toggle() }, canExpand: available >= 900)
                browser
                if showingQueue && !floating { queueInspector }
            }
            .overlay(alignment: .trailing) {
                if showingQueue && floating {
                    Color.black.opacity(0.12).onTapGesture { queueOpen = false }
                    queueInspector.shadow(color: .black.opacity(0.12), radius: 18)
                }
            }
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: showingQueue)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.22), value: collapsed)
            .disabled(player.isPlayerPresented)
        }
        .background(EnjoyTheme.pageBase(for: colorScheme))
        .background(MacWindowSetup())
        .tint(account.accentPreset.color(for: colorScheme))
        .onAppear { visited.insert(selectedTab) }
        .onChange(of: selectedTab) { _, tab in
            visited.insert(tab)
            if tab != .explore { searchRequested = false }
        }
        .onChange(of: player.currentTrack?.id) { if player.currentTrack == nil { queueOpen = false } }
        .onChange(of: libraryRoutes.count) { _, count in if count == 0 { shortcut = nil } }
    }

    private var browser: some View {
        VStack(spacing: 0) {
            ZStack {
                ForEach(MainTab.allCases, id: \.self) { tab in
                    if selectedTab == tab || visited.contains(tab) {
                        stack(tab)
                            .opacity(selectedTab == tab ? 1 : 0)
                            .allowsHitTesting(selectedTab == tab)
                            .accessibilityHidden(selectedTab != tab)
                            .disabled(selectedTab != tab)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()
            if let track = player.currentTrack {
                MacTransport(track: track, showLyrics: $showFullLyrics, queue: $queueOpen)
                    .padding(.horizontal, 18).padding(.bottom, 14).padding(.top, 6)
            }
        }
    }

    private var queueInspector: some View {
        PlaybackQueueContent { queueOpen = false }
            .padding(.vertical, 16)
            .frame(width: 304)
            .frame(maxHeight: .infinity, alignment: .top)
            .background(.regularMaterial)
            .overlay(alignment: .leading) { Divider() }
            .transition(.move(edge: .trailing).combined(with: .opacity))
    }

    private func selectTab(_ tab: MainTab) {
        if selectedTab == tab || (tab == .library && shortcut != nil) {
            switch tab {
            case .home: homeRoutes = NavigationPath()
            case .explore: exploreRoutes = NavigationPath()
            case .library: libraryRoutes = NavigationPath(); shortcut = nil
            case .settings: settingsRoutes = NavigationPath()
            }
        }
        selectedTab = tab
    }

    private func openShortcut(_ destination: LibraryView.Destination) {
        selectedTab = .library
        shortcut = destination
        libraryRoutes = NavigationPath([destination])
    }
    #else
    @ViewBuilder private var tabs: some View {
        if #available(iOS 18, *), UIDevice.current.userInterfaceIdiom == .pad {
            tabContent.tabViewStyle(.sidebarAdaptable)
        } else {
            tabContent
        }
    }

    // Fade scrolling text beneath the gap between the two glass controls.
    // Drawing outside the inset keeps the reserved space and hit targets intact.
    private var playerEdge: some View {
        Rectangle()
            .fill(.regularMaterial)
            .overlay(EnjoyTheme.pageBase(for: colorScheme).opacity(0.32))
            .mask {
                LinearGradient(stops: [
                    .init(color: .clear, location: 0),
                    .init(color: .black.opacity(0.14), location: 0.12),
                    .init(color: .black.opacity(0.78), location: 0.36),
                    .init(color: .black, location: 0.46),
                    .init(color: .black.opacity(0.80), location: 1)
                ], startPoint: .top, endPoint: .bottom)
            }
            .padding(.top, -18)
            .padding(.bottom, -96)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var tabContent: some View {
        TabView(selection: $selectedTab) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                stack(tab)
                    // The system tab accessory has a fixed, separate glass shell.
                    // Reserve the bar's actual height on every navigation stack.
                    .safeAreaInset(edge: .bottom, spacing: 8) {
                        if player.currentTrack != nil {
                            FloatingMiniPlayer(onOpenCollection: openCollection)
                                .frame(maxWidth: 500)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 6)
                                .frame(maxWidth: .infinity)
                                .background { playerEdge }
                        }
                    }
                    .tabItem { tab.tabLabel }
                    .tag(tab)
            }
        }
        .tint(account.accentPreset.color(for: colorScheme))
    }

    #endif

    @ViewBuilder
    private func stack(_ tab: MainTab) -> some View {
        switch tab {
        case .home:
            NavigationStack(path: $homeRoutes) {
                HomeView(
                    home: initialHome,
                    onOpenProfile: { selectedTab = .settings },
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { homeRoutes.append($0) }
                )
                #if targetEnvironment(macCatalyst)
                .environment(\.openMacSearch, search)
                #endif
                .collectionDestinations(add: { playlistPickerTrack = $0 }, open: { homeRoutes.append($0) })
            }
        case .explore:
            NavigationStack(path: $exploreRoutes) {
                ExploreView(
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { exploreRoutes.append($0) }
                )
                #if targetEnvironment(macCatalyst)
                .environment(\.desktopSearch, $searchRequested)
                #endif
                .collectionDestinations(add: { playlistPickerTrack = $0 }, open: { exploreRoutes.append($0) })
            }
        case .library:
            NavigationStack(path: $libraryRoutes) {
                LibraryView(
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { libraryRoutes.append($0) }
                )
                .collectionDestinations(add: { playlistPickerTrack = $0 }, open: { libraryRoutes.append($0) })
            }
        case .settings:
            #if targetEnvironment(macCatalyst)
            NavigationStack(path: $settingsRoutes) { SettingsView() }
            #else
            NavigationStack { SettingsView() }
            #endif
        }
    }
}

private extension View {
    func collectionDestinations(add: @escaping (Track) -> Void,
                                open: @escaping (CollectionRoute) -> Void) -> some View {
        navigationDestination(for: CollectionRoute.self) { route in
            CollectionDetailView(route: route, onAddToPlaylist: add, onOpenCollection: open)
        }
        .navigationDestination(for: ArtistListRoute.self) { list in
            CollectionDetailView(route: list.artist, onAddToPlaylist: add, onOpenCollection: open, list: list)
        }
    }
}


// Keep the final action clear of the floating player even when the system
// tab bar collapses. Only apply this to the end of vertical page content.
private struct PlayerClearance: ViewModifier {
    @Environment(PlaybackEngine.self) private var player: PlaybackEngine?

    func body(content: Content) -> some View {
        #if targetEnvironment(macCatalyst)
        content.padding(.bottom, 32)
        #else
        content.padding(.bottom, player?.currentTrack == nil ? 32 : 84)
        #endif
    }
}

extension View {
    func playerClearance() -> some View { modifier(PlayerClearance()) }
}

#if targetEnvironment(macCatalyst)
private struct MacSearchAction: EnvironmentKey {
    static let defaultValue: @MainActor @Sendable () -> Void = {}
}

private struct DesktopSearchKey: EnvironmentKey {
    static let defaultValue = Binding.constant(false)
}

extension EnvironmentValues {
    var openMacSearch: @MainActor @Sendable () -> Void {
        get { self[MacSearchAction.self] }
        set { self[MacSearchAction.self] = newValue }
    }

    var desktopSearch: Binding<Bool> {
        get { self[DesktopSearchKey.self] }
        set { self[DesktopSearchKey.self] = newValue }
    }
}

struct MacWindowSetup: UIViewRepresentable {
    final class Probe: UIView {
        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard let scene = window?.windowScene else { return }
            scene.titlebar?.titleVisibility = .hidden
            scene.sizeRestrictions?.minimumSize = CGSize(width: 760, height: 610)
        }
    }

    func makeUIView(context: Context) -> Probe { Probe() }
    func updateUIView(_ uiView: Probe, context: Context) {}
}

struct DesktopPress: ButtonStyle {
    var selected = false
    var radius: CGFloat = 10

    func makeBody(configuration: Configuration) -> some View {
        Feedback(label: configuration.label, selected: selected, pressed: configuration.isPressed, radius: radius)
    }

    private struct Feedback: View {
        let label: ButtonStyleConfiguration.Label
        let selected: Bool
        let pressed: Bool
        let radius: CGFloat
        @State private var hovering = false

        var body: some View {
            label.contentShape(Rectangle())
                .background {
                    // Selected destinations already sit on the sidebar's glass.
                    if selected {
                        RoundedRectangle(cornerRadius: radius, style: .continuous)
                            .fill(.primary.opacity(0.045))
                    }
                    if pressed {
                        Color.clear.enjoyGlass(cornerRadius: radius, interactive: true)
                            .allowsHitTesting(false)
                    }
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.primary.opacity(pressed ? 0.10 : hovering ? 0.05 : 0))
                }
                .accessibilityAddTraits(selected ? .isSelected : [])
                .onHover { hovering = $0 }
        }
    }
}

/// Keep one stationary pane behind the scrolling shelves and pinned controls.
/// Drawing the edge separately keeps it visible even on a plain white page.
private struct MacSidebarSurface: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast
    @Environment(\.accessibilityReduceTransparency) private var opaque
    let compact: Bool

    var body: some View {
        let radius: CGFloat = compact ? 21 : 24
        let pane = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let dark = scheme == .dark
        let edge = contrast == .increased ? 0.42 : (dark ? 0.19 : 0.13)
        ZStack {
            if opaque {
                pane.fill(EnjoyTheme.pageBase(for: scheme))
            } else {
                Color.clear.enjoyGlass(cornerRadius: radius)
            }
        }
        .overlay { pane.strokeBorder(Color.primary.opacity(edge), lineWidth: 1) }
        .shadow(color: .black.opacity(dark ? 0.22 : 0.075), radius: 12, y: 3)
    }
}

private struct MacSidebar: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @AppStorage("macSidebarPlaylistList") private var listMode = false

    let compact: Bool
    let tab: MainTab
    let shortcut: LibraryView.Destination?
    let select: (MainTab) -> Void
    let library: (LibraryView.Destination) -> Void
    let search: () -> Void
    let toggle: () -> Void
    let canExpand: Bool
    private var accent: Color { account.accentPreset.color(for: scheme) }
    private var ink: Color { EnjoyTheme.ink(scheme) }
    private var secondary: Color { EnjoyTheme.secondaryInk(scheme) }
    private var showGrid: Bool { !compact && !listMode }

    var body: some View {
        VStack(spacing: 0) {
            header
            primaryNavigation
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    if !compact { heading("我的音乐") }
                    link("收藏歌曲", "heart", .favorites)
                    link("最近播放", "clock", .recent)
                    link("离线音乐", "arrow.down.circle", .offline)
                    link("听歌统计", "chart.bar", .report)
                    if !account.library.playlists.isEmpty {
                        playlists
                    }
                }
                .padding(.vertical, compact ? 12 : 20)
            }
            .scrollIndicators(.hidden)
            profile
        }
        .padding(.horizontal, compact ? 12 : 18)
        .frame(width: compact ? 72 : 234)
        .background {
            MacSidebarSurface(compact: compact)
                .padding(compact ? 6 : 8)
                .allowsHitTesting(false)
        }
    }

    private var header: some View {
        HStack(spacing: 2) {
            if !compact {
                Image("EnjoyNote").renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 26, height: 26).foregroundStyle(accent)
                    .padding(.trailing, 6)
                Text("轻柠音乐").font(.system(size: 17, weight: .semibold)).fixedSize()
                Spacer(minLength: 0)
            }
            if !compact || !canExpand { searchButton }
            if canExpand {
                Button(action: toggle) {
                    Image(systemName: "sidebar.left").frame(width: 32, height: 32)
                }
                .buttonStyle(DesktopPress())
                .help(compact ? "展开侧栏" : "收起侧栏")
                .accessibilityLabel(compact ? "展开侧栏" : "收起侧栏")
            }
        }
        .font(.system(size: 15, weight: .medium))
        .foregroundStyle(ink)
        .padding(.leading, compact ? 0 : 7)
        .frame(height: 45)
        .padding(.top, 8)
        .padding(.bottom, compact ? 6 : 18)
    }

    private var searchButton: some View {
        Button(action: search) {
            Image(systemName: "magnifyingglass").frame(width: 32, height: 32)
        }
        .buttonStyle(DesktopPress())
        .keyboardShortcut("f").accessibilityLabel("搜索").help("搜索 ⌘F")
    }

    private var primaryNavigation: some View {
        let layout = compact ? AnyLayout(VStackLayout(spacing: 3)) : AnyLayout(HStackLayout(spacing: 6))
        return layout {
            if compact && canExpand { searchButton }
            destination(.home, "sparkles").keyboardShortcut("1")
            destination(.explore, "safari.fill").keyboardShortcut("2")
            destination(.library, "square.stack.fill").keyboardShortcut("3")
        }
    }

    private func destination(_ item: MainTab, _ symbol: String) -> some View {
        let active = tab == item && (item != .library || shortcut == nil)
        return Button { select(item) } label: {
            VStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 19, weight: .medium))
                    .frame(height: 22)
                if !compact {
                    Text(item.title).font(EnjoyType.metadata.weight(active ? .semibold : .medium))
                }
            }
            .foregroundStyle(active ? accent : ink)
            .frame(maxWidth: .infinity, minHeight: compact ? 42 : 64)
        }
        .buttonStyle(DesktopPress(selected: active, radius: 18))
        .accessibilityLabel(item.title).help(item.title)
    }

    private func heading(_ text: String) -> some View {
        Text(text).font(EnjoyType.metadata.weight(.medium)).foregroundStyle(secondary)
            .padding(.leading, 9).frame(height: 32).accessibilityAddTraits(.isHeader)
    }

    private func link(_ title: String, _ symbol: String, _ value: LibraryView.Destination) -> some View {
        let active = tab == .library && shortcut == value
        return Button { library(value) } label: {
            HStack(spacing: 12) {
                Image(systemName: symbol)
                    .symbolVariant(active ? .fill : .none)
                    .frame(width: 22).font(.system(size: 16, weight: .medium))
                if !compact { Text(title).font(active ? EnjoyType.title : EnjoyType.row) }
            }
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 40, alignment: compact ? .center : .leading)
            .foregroundStyle(active ? accent : ink)
        }
        .buttonStyle(DesktopPress(selected: active, radius: 15))
        .accessibilityLabel(title).help(title)
    }

    private var playlists: some View {
        VStack(spacing: 6) {
            if !compact {
                HStack {
                    heading("我的歌单")
                    Spacer()
                    Button { listMode.toggle() } label: {
                        Image(systemName: listMode ? "square.grid.2x2" : "list.bullet")
                            .font(.system(size: 14, weight: .medium)).foregroundStyle(secondary)
                            .frame(width: 32, height: 32)
                    }
                    .buttonStyle(DesktopPress())
                    .help(listMode ? "切换为封面" : "切换为列表")
                    .accessibilityLabel(listMode ? "切换为封面" : "切换为列表")
                }
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: showGrid ? 2 : 1),
                      spacing: showGrid ? 8 : 3) {
                ForEach(account.library.playlists) { playlist in
                    playlistButton(playlist)
                }
            }
        }
        .padding(.top, compact ? 14 : 18)
    }

    private func playlistButton(_ playlist: UserPlaylist) -> some View {
        let value = LibraryView.Destination.playlist(playlist.id)
        let active = tab == .library && shortcut == value
        let layout = showGrid ? AnyLayout(VStackLayout(alignment: .leading, spacing: 7))
                              : AnyLayout(HStackLayout(spacing: 10))
        return Button { library(value) } label: {
            layout {
                CoverImage(url: playlist.coverSong?.thumbnailCoverURL, cornerRadius: showGrid ? 11 : 8,
                           side: showGrid ? nil : 32)
                if !compact {
                    Text(playlist.name).lineLimit(1)
                        .font(showGrid ? EnjoyType.metadata.weight(.medium) : EnjoyType.caption)
                        .foregroundStyle(active ? accent : ink)
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
        }
        .buttonStyle(DesktopPress(selected: active, radius: 16))
        .help(playlist.name).accessibilityLabel(playlist.name)
    }

    private var profile: some View {
        Button { select(.settings) } label: {
            HStack(spacing: 11) {
                AccountAvatar(side: 36)
                if !compact {
                    Text(account.user?.displayName ?? "设置").font(EnjoyType.title).lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "gearshape").font(.system(size: 16, weight: .medium))
                }
            }
            .padding(.horizontal, compact ? 4 : 9)
            .frame(maxWidth: .infinity, minHeight: 52)
            .foregroundStyle(tab == .settings ? accent : ink)
        }
        .buttonStyle(DesktopPress(selected: tab == .settings, radius: 22))
        .keyboardShortcut(",").accessibilityLabel("设置").help("设置")
        .frame(height: 78).padding(.bottom, 14)
    }
}

private struct MacTransport: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    let track: Track
    @Binding var showLyrics: Bool
    @Binding var queue: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var volumeOpen = false
    @State private var devices = false

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let wide = width >= 840
            HStack(spacing: wide ? 16 : 6) {
                HStack(spacing: 3) {
                    Button { expand(false) } label: {
                        HStack(spacing: 11) {
                            CoverImage(url: track.thumbnailCoverURL, album: track.artworkAlbum, cornerRadius: 8, side: wide ? 50 : 42)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(track.title).font(.system(size: 15, weight: .medium))
                                Text(player.statusMessage ?? track.artist).font(.system(size: 13)).foregroundStyle(.secondary)
                            }.lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
                        }.padding(4)
                    }.buttonStyle(DesktopPress()).help("展开播放页")
                    key(account.isFavorite(track) ? "heart.fill" : "heart", account.isFavorite(track) ? "取消收藏" : "收藏") {
                        Task { await account.toggleFavorite(track) }
                    }.foregroundStyle(account.isFavorite(track) ? Color.pink : Color.primary)
                }.frame(width: min(270, max(164, width * 0.26)))
                HStack(spacing: wide ? 6 : 1) {
                    key("backward.end.fill", "上一首") { player.step(-1) }.disabled(!player.canGoBack)
                    Button { player.togglePlayPause() } label: {
                        Image(systemName: player.showsPauseControl ? "pause.fill" : "play.fill")
                            .font(.system(size: 17)).frame(width: 40, height: 40)
                            .foregroundStyle(Color(uiColor: .systemBackground)).background(Color.primary, in: Circle())
                    }.buttonStyle(EnjoyPressStyle(compact: true)).accessibilityLabel(player.showsPauseControl ? "暂停" : "播放")
                    key("forward.end.fill", "下一首") { player.step(1) }.disabled(!player.canGoForward)
                }
                MacScrubber(compact: width < 760).id(track.id)
                HStack(spacing: wide ? 4 : 0) {
                    key(player.playMode.symbolName, player.playMode.label) { player.cycleMode() }
                    key(player.macVolume == 0 ? "speaker.slash" : "speaker.wave.2", "音量") { volumeOpen.toggle() }
                        .popover(isPresented: $volumeOpen) {
                            Slider(value: Binding(get: { player.macVolume }, set: { player.macVolume = $0 }), in: 0...1)
                                .accessibilityLabel("音量").frame(width: 154).padding()
                        }
                    key("airplayaudio", "播放设备") { devices = true }
                    if wide { key("quote.bubble", "歌词") { expand(true) } }
                    key("music.note.list", "播放队列") { queue.toggle() }
                        .foregroundStyle(queue ? account.accentPreset.color(for: scheme) : Color.primary)
                        .keyboardShortcut("j")
                }
            }
            .padding(.horizontal, wide ? 18 : 10)
            .frame(height: geometry.size.height)
        }
        .frame(height: 78)
        .enjoyGlass(cornerRadius: 24)
        .shadow(color: .black.opacity(scheme == .dark ? 0.14 : 0.065), radius: 12, y: 3)
        .sheet(isPresented: $devices) { PlayerDevicesSheet().environment(account).environment(player) }
    }

    private func expand(_ lyrics: Bool) {
        showLyrics = lyrics
        player.isPlayerPresented = true
    }

    private func key(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 16, weight: .medium)).frame(width: 34, height: 36)
        }.buttonStyle(DesktopPress()).help(title).accessibilityLabel(title)
    }
}

// Keep playback ticks local to the time labels, including during a pointer drag.
private struct MacScrubber: View {
    @Environment(PlaybackEngine.self) private var player
    let compact: Bool
    @GestureState private var preview: Double?
    @State private var hovering = false
    var body: some View {
        let duration = player.duration.isFinite ? max(0, player.duration) : 0
        let time = min(duration, max(0, preview ?? player.currentTime))
        HStack(spacing: 8) {
            if !compact { Text(Track.formatSeconds(time)).fixedSize() }
            GeometryReader { bounds in
                let width = max(1, bounds.size.width)
                let fraction = duration > 0 ? CGFloat(time / duration) : 0
                let active = hovering || preview != nil
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.13)).frame(height: active ? 6 : 4)
                    Capsule().fill(.primary).frame(width: width * fraction, height: active ? 6 : 4)
                    Circle().fill(.primary).frame(width: 10, height: 10)
                        .offset(x: max(0, width - 10) * fraction)
                        .opacity(active ? 1 : 0)
                }
                .frame(height: 34)
                .contentShape(Rectangle())
                .gesture(DragGesture(minimumDistance: 0)
                    .updating($preview) { drag, sample, _ in
                        sample = duration * min(1, max(0, Double(drag.location.x / width)))
                    }
                    .onEnded { drag in
                        player.seek(to: duration * min(1, max(0, Double(drag.location.x / width))))
                    })
                .onHover { hovering = $0 }
            }
            .frame(height: 34)
            .overlay(alignment: .top) {
                if compact && preview != nil {
                    Text(Track.formatSeconds(time)).offset(y: -10).allowsHitTesting(false)
                }
            }
            .disabled(duration <= 0)
            .accessibilityElement()
            .accessibilityLabel("播放进度")
            .accessibilityValue(Track.formatSeconds(time) + " / " + Track.formatSeconds(duration))
            .accessibilityAdjustableAction { direction in
                if duration > 0 {
                    player.seek(to: min(duration, max(0, time + (direction == .increment ? 5 : -5))))
                }
            }
            if !compact { Text(Track.formatSeconds(duration)).fixedSize() }
        }
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
    }
}
#endif
