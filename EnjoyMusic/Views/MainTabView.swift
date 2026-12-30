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
            NavigationStack { SettingsView() }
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
        content.padding(.bottom, player?.currentTrack == nil ? 32 : 84)
    }
}

extension View {
    func playerClearance() -> some View { modifier(PlayerClearance()) }
}
