import SwiftUI

enum MainTab: String, CaseIterable, Hashable {
    case home
    case explore
    case library
    case settings

    var title: String {
        switch self {
        case .home: return "首页"
        case .explore: return "发现"
        case .library: return "音乐库"
        case .settings: return "设置"
        }
    }

    @ViewBuilder var tabLabel: some View {
        switch self {
        case .home: Label(title, image: "EnjoyNote")
        case .explore: Label(title, systemImage: "safari")
        case .library: Label(title, systemImage: "music.note.list")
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

    @State private var homeRoutes: [CollectionRoute] = []
    @State private var exploreRoutes: [CollectionRoute] = []
    @State private var libraryRoutes: [CollectionRoute] = []
    @State private var playlistPickerTrack: Track?
    var body: some View {
        ZStack {
            browsingTabs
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
                .transition(reduceMotion ? .opacity : .move(edge: .bottom))
                .zIndex(20)
            }
        }
        .animation(reduceMotion ? .easeOut(duration: 0.15) : .timingCurve(0.22, 0.74, 0.26, 1.0, duration: 0.34), value: player.isPlayerPresented)
        .sheet(item: $playlistPickerTrack) { track in
            PlaylistPickerSheet(track: track)
                .environment(account)
        }
        .onChange(of: selectedTab) { _, tab in
            if tab == .library || tab == .settings {
                Task { await account.refreshStateIfStale() }
            }
        }
    }

    @ViewBuilder
    private var browsingTabs: some View {
        #if compiler(>=6.2.1)
        if #available(iOS 26.1, *) {
            tabs
                .tabViewBottomAccessory(isEnabled: player.currentTrack != nil) {
                    FloatingMiniPlayer()
                        .padding(.leading, 12)
                        .padding(.trailing, 6)
                        .background { MiniPlayerBackdrop() }
                }
        } else {
            tabs
        }
        #else
        tabs
        #endif
    }

    private var tabs: some View {
        TabView(selection: $selectedTab) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                stack(tab)
                    .modifier(LegacyPlayerInset())
                    .tabItem { tab.tabLabel }
                    .tag(tab)
            }
        }
        .tint(account.accentPreset.color(for: colorScheme))
    }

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
                .navigationDestination(for: CollectionRoute.self) { route in
                    collection(route) { homeRoutes.append($0) }
                }
            }
        case .explore:
            NavigationStack(path: $exploreRoutes) {
                ExploreView(
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { exploreRoutes.append($0) }
                )
                .navigationDestination(for: CollectionRoute.self) { route in
                    collection(route) { exploreRoutes.append($0) }
                }
            }
        case .library:
            NavigationStack(path: $libraryRoutes) {
                LibraryView(
                    onAddToPlaylist: { playlistPickerTrack = $0 },
                    onOpenCollection: { libraryRoutes.append($0) }
                )
                .navigationDestination(for: CollectionRoute.self) { route in
                    collection(route) { libraryRoutes.append($0) }
                }
            }
        case .settings:
            NavigationStack { SettingsView() }
        }
    }

    private func collection(_ route: CollectionRoute, open: @escaping (CollectionRoute) -> Void) -> some View {
        CollectionDetailView(route: route, onAddToPlaylist: { playlistPickerTrack = $0 }, onOpenCollection: open)
    }
}

private struct LegacyPlayerInset: ViewModifier {
    @Environment(PlaybackEngine.self) private var player

    func body(content: Content) -> some View {
        #if compiler(>=6.2.1)
        if #available(iOS 26.1, *) {
            content
        } else {
            inset(content)
        }
        #else
        inset(content)
        #endif
    }

    private func inset(_ content: Content) -> some View {
        content.safeAreaInset(edge: .bottom, spacing: 4) {
            if player.currentTrack != nil {
                FloatingMiniPlayer()
                    .padding(8)
                    .frame(maxWidth: 500)
                    .background { MiniPlayerBackdrop() }
                    .enjoyGlass(cornerRadius: 30.5)
                    .padding(.horizontal, 16)
            }
        }
    }
}

private struct MiniPlayerBackdrop: View {
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.accessibilityReduceTransparency) private var opaque

    var body: some View {
        PosterBackground(cover: player.currentCoverImage, url: player.currentTrack?.thumbnailCoverURL,
                         placement: .mini)
            .opacity(opaque ? 1 : 0.78)
            .clipShape(Capsule())
            .allowsHitTesting(false)
    }
}
