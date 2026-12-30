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
                        switch selectedTab {
                        case .home: homeRoutes.append(route)
                        case .explore: exploreRoutes.append(route)
                        case .library: libraryRoutes.append(route)
                        case .settings:
                            selectedTab = .home
                            homeRoutes.append(route)
                        }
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

    private var tabs: some View {
        GeometryReader { proxy in
            HStack(spacing: 0) {
                MacSidebar(compact: proxy.size.width < 900, tab: selectedTab, shortcut: shortcut,
                           select: selectTab, library: openShortcut, search: {
                               exploreRoutes = NavigationPath()
                               selectedTab = .explore
                               searchRequested = true
                           })
                    .disabled(player.isPlayerPresented)
                Divider()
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
                        Divider()
                        MacTransport(track: track, showLyrics: $showFullLyrics)
                    }
                }
            }
        }
        .background(MacWindowSetup())
        .tint(account.accentPreset.color(for: colorScheme))
        .onAppear { visited.insert(selectedTab) }
        .onChange(of: selectedTab) { _, tab in
            visited.insert(tab)
            if tab != .explore { searchRequested = false }
        }
        .onChange(of: libraryRoutes.count) { _, count in if count == 0 { shortcut = nil } }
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

    private var tabContent: some View {
        TabView(selection: $selectedTab) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                stack(tab)
                    // The system tab accessory has a fixed, separate glass shell.
                    // Reserve the bar's actual height on every navigation stack.
                    .safeAreaInset(edge: .bottom, spacing: 8) {
                        if player.currentTrack != nil {
                            FloatingMiniPlayer()
                                .frame(maxWidth: 500)
                                .padding(.horizontal, 18)
                                .padding(.bottom, 6)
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
private struct DesktopSearchKey: EnvironmentKey {
    static let defaultValue = Binding.constant(false)
}

extension EnvironmentValues {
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
                    RoundedRectangle(cornerRadius: radius, style: .continuous)
                        .fill(.primary.opacity(pressed ? 0.15 : hovering ? 0.085 : selected ? 0.065 : 0))
                }
                .onHover { hovering = $0 }
        }
    }
}

private struct MacSidebar: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    let compact: Bool
    let tab: MainTab
    let shortcut: LibraryView.Destination?
    let select: (MainTab) -> Void
    let library: (LibraryView.Destination) -> Void
    let search: () -> Void
    private var accent: Color { account.accentPreset.color(for: scheme) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            let brandLayout = compact ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
            brandLayout {
                Image("EnjoyNote").renderingMode(.template).resizable().scaledToFit()
                    .frame(width: 30, height: 30).foregroundStyle(accent)
                if !compact {
                    Text("轻柠音乐").font(.system(size: 19, weight: .semibold))
                    Spacer(minLength: 0)
                }
                Button(action: search) {
                    Image(systemName: "magnifyingglass").frame(width: 30, height: 30)
                }
                .buttonStyle(DesktopPress()).keyboardShortcut("f").help("搜索 ⌘F").accessibilityLabel("搜索")
            }
            .padding(.horizontal, 10).padding(.top, 24).padding(.bottom, 8)
            ScrollView {
                VStack(alignment: .leading, spacing: 4) {
                    entry("推荐", "sparkles", tab == .home) { select(.home) }.keyboardShortcut("1")
                    entry("发现", "safari", tab == .explore) { select(.explore) }.keyboardShortcut("2")
                    entry("音乐库", "square.stack", tab == .library && shortcut == nil) { select(.library) }.keyboardShortcut("3")
                    heading("我的音乐")
                    link("收藏歌曲", "heart", .favorites)
                    link("最近播放", "clock", .recent)
                    link("离线音乐", "arrow.down.circle", .offline)
                    link("听歌统计", "chart.bar", .report)
                    if !account.library.playlists.isEmpty {
                        heading("我的歌单")
                        ForEach(account.library.playlists) { list in
                            let destination = LibraryView.Destination.playlist(list.id)
                            Button { library(destination) } label: {
                                HStack(spacing: 12) {
                                    CoverImage(url: list.coverSong?.thumbnailCoverURL, cornerRadius: 5, side: 26)
                                    if !compact { Text(list.name).lineLimit(1) }
                                }
                                .frame(maxWidth: .infinity, minHeight: 42, alignment: compact ? .center : .leading)
                                .padding(.horizontal, 10)
                            }
                            .buttonStyle(DesktopPress(selected: tab == .library && shortcut == destination))
                            .help(list.name).accessibilityLabel(list.name)
                        }
                    }
                }
            }.scrollIndicators(.hidden)
            Button { select(.settings) } label: {
                HStack(spacing: 10) {
                    AccountAvatar(side: 32)
                    if !compact {
                        Text(account.user?.displayName ?? "设置").lineLimit(1)
                        Spacer()
                        Image(systemName: "gearshape").foregroundStyle(.secondary)
                    }
                }.padding(9)
            }
            .buttonStyle(DesktopPress(selected: tab == .settings))
            .keyboardShortcut(",").accessibilityLabel("设置").help("设置")
        }
        .font(.system(size: 16, weight: .medium))
        .padding(.horizontal, compact ? 9 : 14).padding(.bottom, 16)
        .frame(width: compact ? 70 : 222)
        .background(.thinMaterial)
    }

    private func heading(_ text: String) -> some View {
        Group {
            if compact { Divider() }
            else { Text(text).font(.system(size: 13, weight: .medium)).foregroundStyle(.secondary) }
        }.padding(.horizontal, 12).padding(.top, 22).padding(.bottom, 6)
    }

    private func link(_ title: String, _ symbol: String, _ value: LibraryView.Destination) -> some View {
        entry(title, symbol, tab == .library && shortcut == value) { library(value) }
    }

    private func entry(_ title: String, _ symbol: String, _ active: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: symbol).frame(width: 26).font(.system(size: 18))
                if !compact { Text(title) }
            }
            .frame(maxWidth: .infinity, minHeight: 42, alignment: compact ? .center : .leading)
            .padding(.horizontal, 10)
            .foregroundStyle(active ? accent : .primary)
        }
        .buttonStyle(DesktopPress(selected: active)).accessibilityLabel(title).help(title)
    }
}

private struct MacTransport: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    let track: Track
    @Binding var showLyrics: Bool
    @State private var queue = false
    @State private var devices = false

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 780
            HStack(spacing: wide ? 16 : 6) {
                Button { expand(false) } label: {
                    HStack(spacing: 12) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: 8, side: 52)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(.system(size: 16, weight: .medium))
                            Text(player.statusMessage ?? track.artist).font(.system(size: 14)).foregroundStyle(.secondary)
                        }.lineLimit(1)
                    }.padding(5).frame(maxWidth: .infinity, alignment: .leading)
                }.buttonStyle(DesktopPress()).help("展开播放页")
                VStack(spacing: 2) {
                    HStack(spacing: 10) {
                        key(player.playMode.symbolName, player.playMode.label) { player.cycleMode() }
                        key("backward.end.fill", "上一首") { player.step(-1) }.disabled(!player.canGoBack)
                        Button { player.togglePlayPause() } label: {
                            Image(systemName: player.showsPauseControl ? "pause.fill" : "play.fill")
                                .font(.system(size: 19)).frame(width: 42, height: 42)
                                .foregroundStyle(Color(uiColor: .systemBackground)).background(Color.primary, in: Circle())
                        }.buttonStyle(EnjoyPressStyle(compact: true)).accessibilityLabel(player.showsPauseControl ? "暂停" : "播放")
                        key("forward.end.fill", "下一首") { player.step(1) }.disabled(!player.canGoForward)
                        key(account.isFavorite(track) ? "heart.fill" : "heart", account.isFavorite(track) ? "取消收藏" : "收藏") {
                            Task { await account.toggleFavorite(track) }
                        }
                    }
                    MacScrubber()
                }.frame(width: min(510, max(246, geometry.size.width * 0.43)))
                HStack(spacing: 6) {
                    if wide { key("quote.bubble", "歌词") { expand(true) } }
                    key("hifispeaker.2", "播放设备") { devices = true }
                    key("list.bullet", "播放队列") { queue = true }
                }.frame(maxWidth: .infinity, alignment: .trailing)
            }
            .padding(.horizontal, wide ? 24 : 10)
            .frame(height: geometry.size.height)
        }
        .frame(height: 94)
        .background(.regularMaterial)
        .sheet(isPresented: $queue) { PlayerQueueSheet { queue = false }.environment(account).environment(player) }
        .sheet(isPresented: $devices) { PlayerDevicesSheet().environment(account).environment(player) }
    }

    private func expand(_ lyrics: Bool) {
        showLyrics = lyrics
        player.isPlayerPresented = true
    }

    private func key(_ symbol: String, _ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol).font(.system(size: 18, weight: .medium)).frame(width: 38, height: 38)
        }.buttonStyle(DesktopPress()).help(title).accessibilityLabel(title)
    }
}

// Keep playback ticks local to the time labels, including during a pointer drag.
private struct MacScrubber: View {
    @Environment(PlaybackEngine.self) private var player
    @State private var preview: Double?
    var body: some View {
        let duration = player.duration.isFinite ? max(0, player.duration) : 0
        let time = min(duration, max(0, preview ?? player.currentTime))
        HStack(spacing: 8) {
            Text(Track.formatSeconds(time))
            Slider(value: Binding(get: { time }, set: { preview = $0 }), in: 0...max(1, duration)) { dragging in
                if !dragging, let preview { player.seek(to: preview); self.preview = nil }
            }
            .tint(.primary).disabled(duration <= 0).accessibilityLabel("播放进度")
            Text(Track.formatSeconds(duration))
        }
        .font(.system(size: 12).monospacedDigit()).foregroundStyle(.secondary)
        .onChange(of: player.currentTrack?.id) { preview = nil }
    }
}
#endif
