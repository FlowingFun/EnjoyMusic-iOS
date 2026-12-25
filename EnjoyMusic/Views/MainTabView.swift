import SwiftUI

enum MainTab: Hashable {
    case home
    case explore
    case library
    case settings
}

struct MainTabView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    @State private var selectedTab: MainTab = .home
    @State private var homePath = NavigationPath()
    @State private var explorePath = NavigationPath()
    @State private var libraryPath = NavigationPath()
    @State private var playlistPickerTrack: Track?

    var body: some View {
        ZStack {
            ZStack(alignment: .bottom) {
                TabView(selection: $selectedTab) {
                    NavigationStack(path: $homePath) {
                        HomeView(
                            onOpenSettings: { selectedTab = .settings },
                            onAddToPlaylist: { playlistPickerTrack = $0 },
                            onOpenCollection: { homePath.append($0) }
                        )
                        .navigationDestination(for: CollectionRoute.self) { route in
                            CollectionDetailView(
                                route: route,
                                onAddToPlaylist: { playlistPickerTrack = $0 },
                                onOpenCollection: { homePath.append($0) }
                            )
                        }
                    }
                    .tabItem { Label("乐己", systemImage: "music.note.house.fill") }
                    .tag(MainTab.home)

                    NavigationStack(path: $explorePath) {
                        ExploreView(
                            onAddToPlaylist: { playlistPickerTrack = $0 },
                            onOpenCollection: { explorePath.append($0) }
                        )
                        .navigationDestination(for: CollectionRoute.self) { route in
                            CollectionDetailView(
                                route: route,
                                onAddToPlaylist: { playlistPickerTrack = $0 },
                                onOpenCollection: { explorePath.append($0) }
                            )
                        }
                    }
                    .tabItem { Label("发现", systemImage: "safari.fill") }
                    .tag(MainTab.explore)

                    NavigationStack(path: $libraryPath) {
                        LibraryView(
                            onAddToPlaylist: { playlistPickerTrack = $0 },
                            onOpenCollection: { libraryPath.append($0) }
                        )
                        .navigationDestination(for: CollectionRoute.self) { route in
                            CollectionDetailView(
                                route: route,
                                onAddToPlaylist: { playlistPickerTrack = $0 },
                                onOpenCollection: { libraryPath.append($0) }
                            )
                        }
                    }
                    .tabItem { Label("音乐库", systemImage: "square.stack.fill") }
                    .tag(MainTab.library)

                    NavigationStack {
                        SettingsView()
                    }
                    .tabItem { Label("设置", systemImage: "gearshape.fill") }
                    .tag(MainTab.settings)
                }

                if player.currentTrack != nil {
                    FloatingMiniPlayer()
                        .padding(.bottom, 64)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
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
                        case .home: homePath.append(route)
                        case .explore: explorePath.append(route)
                        case .library: libraryPath.append(route)
                        case .settings:
                            selectedTab = .home
                            homePath.append(route)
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
            if tab == .library || tab == .settings {
                Task { await account.refreshStateIfStale() }
            }
        }
    }
}
