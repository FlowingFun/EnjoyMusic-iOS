import SwiftUI

enum MainTab: String, CaseIterable, Hashable {
    case home
    case explore
    case library
    case settings

    var title: String {
        switch self {
        case .home: return "乐己"
        case .explore: return "发现"
        case .library: return "音乐库"
        case .settings: return "设置"
        }
    }

    var symbolName: String {
        switch self {
        case .home: return "music.note.house.fill"
        case .explore: return "safari.fill"
        case .library: return "square.stack.fill"
        case .settings: return "gearshape.fill"
        }
    }
}

struct MainTabView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.colorScheme) private var colorScheme

    @State private var mounted: Set<MainTab>
    @State private var selectedTab: MainTab
    private let initialHome: HomeResponse?

    init(initialTab: MainTab = .home, initialHome: HomeResponse? = nil) {
        _selectedTab = State(initialValue: initialTab)
        _mounted = State(initialValue: [.home, initialTab])
        self.initialHome = initialHome
    }

    @State private var homeRoutes: [CollectionRoute] = []
    @State private var exploreRoutes: [CollectionRoute] = []
    @State private var libraryRoutes: [CollectionRoute] = []
    @State private var libraryInSubpage = false
    @State private var playlistPickerTrack: Track?
    @Namespace private var tabNS

    private var activeCollectionRoute: CollectionRoute? {
        switch selectedTab {
        case .home: return homeRoutes.last
        case .explore: return exploreRoutes.last
        case .library: return libraryRoutes.last
        case .settings: return nil
        }
    }

    private var isDetailActive: Bool {
        switch selectedTab {
        case .home: return !homeRoutes.isEmpty
        case .explore: return !exploreRoutes.isEmpty
        case .library: return !libraryRoutes.isEmpty || libraryInSubpage
        case .settings: return false
        }
    }

    private var isImmersiveDetail: Bool {
        guard let route = activeCollectionRoute else { return false }
        return route.kind != "chart"
    }

    private var accentColor: Color {
        account.accentPreset.color(for: colorScheme)
    }

    var body: some View {
        ZStack {
            // Keep visited stacks alive to preserve scroll and navigation state.
            // Using our own floating Liquid Glass tab bar completely avoids iOS 26/27 TabView z-order hit-testing bugs.
            ZStack(alignment: .bottom) {
                tabContentLayer

                // Unified bottom dock: Mini Player stacked directly above Floating Tab Bar (zero overlap)
                VStack(spacing: 8) {
                    if player.currentTrack != nil {
                        FloatingMiniPlayer(
                            isDetailPage: isDetailActive,
                            isImmersiveDetail: isImmersiveDetail
                        )
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }

                    if !isDetailActive {
                        floatingTabBar
                            .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                }
                .padding(.bottom, 6)
                .animation(.snappy(duration: 0.26), value: isDetailActive)
                .animation(.snappy(duration: 0.26), value: player.currentTrack != nil)
            }
            .allowsHitTesting(!player.isPlayerPresented)
            .accessibilityHidden(player.isPlayerPresented)

            // Full-screen player overlay keeps the browsing canvas & scroll position mounted underneath
            // so pulling down or edge-swiping smoothly reveals the exact page behind it, matching Web App.
            if player.isPlayerPresented && player.currentTrack != nil {
                PlayerView(
                    onDismiss: {
                        withAnimation(.timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.32)) {
                            player.isPlayerPresented = false
                        }
                    },
                    onAddToPlaylist: { track in
                        playlistPickerTrack = track
                    },
                    onNavigateCollection: { route in
                        withAnimation(.timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.28)) {
                            player.isPlayerPresented = false
                        }
                        switch selectedTab {
                        case .home: homeRoutes.append(route)
                        case .explore: exploreRoutes.append(route)
                        case .library: libraryRoutes.append(route)
                        case .settings:
                            selectedTab = .home
                            homeRoutes.append(route)
                        }
                    }
                )
                .environment(account)
                .environment(player)
                .transition(.move(edge: .bottom))
                .zIndex(20)
            }
        }
        .animation(.timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.34), value: player.isPlayerPresented)
        .sheet(item: $playlistPickerTrack) { track in
            PlaylistPickerSheet(track: track)
                .environment(account)
        }
        .onChange(of: selectedTab) { _, tab in
            mounted.insert(tab)
            if tab == .library || tab == .settings {
                Task { await account.refreshStateIfStale() }
            }
        }
    }

    private var tabContentLayer: some View {
        ZStack {
            NavigationStack(path: $homeRoutes) {
                HomeView(
                    home: initialHome,
                    onOpenSettings: { selectedTab = .settings },
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { homeRoutes.append($0) }
                )
                .navigationDestination(for: CollectionRoute.self) { route in
                    CollectionDetailView(
                        route: route,
                        onAddToPlaylist: { playlistPickerTrack = $0 },
                        onOpenCollection: { homeRoutes.append($0) }
                    )
                }
            }
            .opacity(selectedTab == .home ? 1 : 0)
            .allowsHitTesting(selectedTab == .home)
            .accessibilityHidden(selectedTab != .home)
            .zIndex(selectedTab == .home ? 1 : 0)

            if selectedTab == .explore || mounted.contains(.explore) {
                NavigationStack(path: $exploreRoutes) {
                    ExploreView(
                        onAddToPlaylist: { playlistPickerTrack = $0 },
                        onOpenCollection: { exploreRoutes.append($0) }
                    )
                    .navigationDestination(for: CollectionRoute.self) { route in
                        CollectionDetailView(
                            route: route,
                            onAddToPlaylist: { playlistPickerTrack = $0 },
                            onOpenCollection: { exploreRoutes.append($0) }
                        )
                    }
                }
                .opacity(selectedTab == .explore ? 1 : 0)
                .allowsHitTesting(selectedTab == .explore)
                .accessibilityHidden(selectedTab != .explore)
                .zIndex(selectedTab == .explore ? 1 : 0)
            }

            if selectedTab == .library || mounted.contains(.library) {
                NavigationStack(path: $libraryRoutes) {
                    LibraryView(
                        isInSubpage: $libraryInSubpage,
                        onAddToPlaylist: { playlistPickerTrack = $0 },
                        onOpenCollection: { libraryRoutes.append($0) }
                    )
                    .navigationDestination(for: CollectionRoute.self) { route in
                        CollectionDetailView(
                            route: route,
                            onAddToPlaylist: { playlistPickerTrack = $0 },
                            onOpenCollection: { libraryRoutes.append($0) }
                        )
                    }
                }
                .opacity(selectedTab == .library ? 1 : 0)
                .allowsHitTesting(selectedTab == .library)
                .accessibilityHidden(selectedTab != .library)
                .zIndex(selectedTab == .library ? 1 : 0)
            }

            if selectedTab == .settings || mounted.contains(.settings) {
                NavigationStack {
                    SettingsView()
                }
                .opacity(selectedTab == .settings ? 1 : 0)
                .allowsHitTesting(selectedTab == .settings)
                .accessibilityHidden(selectedTab != .settings)
                .zIndex(selectedTab == .settings ? 1 : 0)
            }
        }
    }

    private var floatingTabBar: some View {
        HStack(spacing: 3) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let isSelected = selectedTab == tab
                Button {
                    if selectedTab == tab {
                        // Pop current tab stack to root if tapping active tab
                        switch tab {
                        case .home: homeRoutes.removeAll()
                        case .explore: exploreRoutes.removeAll()
                        case .library: libraryRoutes.removeAll()
                        case .settings: break
                        }
                    } else {
                        withAnimation(.spring(response: 0.34, dampingFraction: 0.80)) {
                            selectedTab = tab
                        }
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.symbolName)
                            .font(.system(size: 19, weight: .medium))
                        if isSelected {
                            Text(tab.title)
                                .font(.subheadline.bold())
                                .lineLimit(1)
                                .minimumScaleFactor(0.75)
                        }
                    }
                    .foregroundStyle(isSelected ? accentColor : Color.secondary)
                    .frame(minWidth: isSelected ? 100 : 44, maxWidth: .infinity, minHeight: 48)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(accentColor.opacity(0.13))
                                .matchedGeometryEffect(id: "activeTabPill", in: tabNS)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tab.title)
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
            }
        }
        .padding(4)
        .frame(maxWidth: 370)
        .enjoyGlass(cornerRadius: 29, interactive: false)
        .padding(.horizontal, 16)
    }
}
