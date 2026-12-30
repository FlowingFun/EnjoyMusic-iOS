import SwiftUI
import AppIntents

@main
struct EnjoyMusicApp: App {
    @State private var accountStore = AccountStore()
    @State private var playbackEngine = PlaybackEngine()

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .environment(accountStore)
                .environment(playbackEngine)
                .preferredColorScheme(accountStore.preferredColorScheme)
                .task {
                    playbackEngine.attach(accountStore: accountStore)
                    await accountStore.bootstrap()
                    RecommendationIntent.account = accountStore
                    RecommendationIntent.engine = playbackEngine
                    if accountStore.isSignedIn {
                        playbackEngine.restoreSavedQueueIfNeeded()
                    }
                }
        }
    }
}

private struct RootContainerView: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.colorScheme) private var colorScheme

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var minimumLaunchTimeElapsed = false

    private var showingLaunch: Bool {
        !minimumLaunchTimeElapsed || account.isBootstrapping
    }

    var body: some View {
        ZStack {
            if showingLaunch {
                LaunchBrandView()
                    .ignoresSafeArea()
                    .overlay {
                        if minimumLaunchTimeElapsed && account.isBootstrapping {
                            AudioWaveView(color: account.accentPreset.color(for: colorScheme), height: 16)
                                .accessibilityLabel("正在恢复登录状态")
                                .offset(y: 108)
                        }
                    }
                    .transition(.opacity)
                    .zIndex(2)
                    .task {
                        // Restoration runs in parallel on the parent. Never restart on resume.
                        guard !minimumLaunchTimeElapsed else { return }
                        do {
                            try await Task.sleep(for: .milliseconds(1_500))
                            minimumLaunchTimeElapsed = true
                        } catch { return }
                    }
            } else if account.isSignedIn {
                MainTabView()
                    .tint(account.accentPreset.color(for: colorScheme))
            } else {
                LoginView()
            }

            if let toast = account.toastMessage {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(EnjoyType.row)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .enjoyGlass(cornerRadius: 999)
                        .padding(.bottom, player.isPlayerPresented ? 42 : 124)
                }
                .transition(.offset(y: 12).combined(with: .opacity))
                .zIndex(1)
                .allowsHitTesting(false)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.22), value: showingLaunch)
        .animation(reduceMotion ? nil : .snappy(duration: 0.22), value: account.toastMessage)
        .task(id: account.user?.id) { await player.refreshDownloads() }
        .task(id: account.user?.id) { if account.isSignedIn { await player.handleDevices() } }
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active, !account.isBootstrapping else { return }
            // Reuse the conditional state sync to renew the server session.
            Task {
                try? await account.refreshState(force: true)
                player.restoreSavedQueueIfNeeded()
            }
        }
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn {
                player.restoreSavedQueueIfNeeded()
            } else {
                player.resetOnLogout()
            }
        }
    }
}

struct RecommendationIntent: AppIntent {
    static let title: LocalizedStringResource = "播放每日推荐"
    static let openAppWhenRun = true
    @MainActor static weak var engine: PlaybackEngine?
    @MainActor static weak var account: AccountStore?

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        for _ in 0..<50 {
            if Self.engine != nil { break }
            try await Task.sleep(for: .milliseconds(100))
        }
        guard let engine = Self.engine, let account = Self.account else {
            return .result(dialog: "轻柠音乐还在准备中，请稍后再试")
        }
        guard account.isSignedIn else { return .result(dialog: "请先登录轻柠音乐") }
        engine.startMix("daily")
        return .result(dialog: "正在获取每日推荐")
    }
}

struct MusicShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: RecommendationIntent(),
                    phrases: ["用\(.applicationName)播放每日推荐", "播放\(.applicationName)的每日推荐"],
                    shortTitle: "播放每日推荐", systemImageName: "play.circle")
    }
}
