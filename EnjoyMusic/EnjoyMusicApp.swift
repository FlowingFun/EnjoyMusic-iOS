import SwiftUI
import AppIntents

// All scenes share the same transport, account and in-flight restoration.
@MainActor
final class MusicSession {
    static let shared = MusicSession()
    let account = AccountStore()
    let player = PlaybackEngine()
    private var startup: Task<Void, Never>?
    private var monitoring: Task<Void, Never>?
    private var localFiles: Task<Void, Never>?

    private func updateIdentity(_ user: Int64?) {
        monitoring?.cancel()
        localFiles?.cancel()
        guard user != nil else { player.resetOnLogout(); return }
        monitoring = Task { [player] in await player.handleDevices() }
        localFiles = Task { [player] in await player.refreshDownloads() }
    }

    func prepare() async {
        if let startup { return await startup.value }
        player.attach(accountStore: account)
        account.onIdentityChanged = { [weak self] id in self?.updateIdentity(id) }
        let task = Task {
            await account.bootstrap()
            if account.isSignedIn { player.restoreSavedQueueIfNeeded() }
        }
        startup = task
        await task.value
    }

    func start(_ mode: String, onStarted: (@MainActor () -> Void)? = nil) {
        guard account.isSignedIn else { account.showToast("请先登录轻柠音乐"); return }
        switch mode {
        case "favorites", "recent":
            let tracks = mode == "favorites" ? account.favorites : account.recent
            guard !tracks.isEmpty else { account.showToast("这里还没有歌曲"); return }
            player.play(tracks: tracks, startIndex: 0, openPlayer: true)
            onStarted?()
        case "daily", "radio": player.startMix(mode, onStarted: onStarted)
        default: break
        }
    }
}

@main
struct EnjoyMusicApp: App {
    private let session = MusicSession.shared

    var body: some Scene {
        WindowGroup {
            RootContainerView()
                .environment(session.account)
                .environment(session.player)
                .preferredColorScheme(session.account.preferredColorScheme)
                .task { await session.prepare() }
        }
        #if targetEnvironment(macCatalyst)
        .commands {
            CommandMenu("播放") {
                Button(session.player.showsPauseControl ? "暂停" : "播放") { session.player.togglePlayPause() }
                    .keyboardShortcut("p", modifiers: [.command, .shift])
                    .disabled(!session.account.isSignedIn || session.player.currentTrack == nil)
                Button("上一首") { session.player.step(-1) }
                    .keyboardShortcut(.leftArrow, modifiers: [.command, .option])
                    .disabled(!session.player.canGoBack)
                Button("下一首") { session.player.step(1) }
                    .keyboardShortcut(.rightArrow, modifiers: [.command, .option])
                    .disabled(!session.player.canGoForward)
                Divider()
                Button("每日推荐") { session.start("daily") }.disabled(!session.account.isSignedIn)
                Button("私人漫游") { session.start("radio") }.disabled(!session.account.isSignedIn)
            }
        }
        #endif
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
            }
        }
    }
}

struct RecommendationIntent: AppIntent {
    static let title: LocalizedStringResource = "播放每日推荐"
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let session = MusicSession.shared
        await session.prepare()
        guard session.account.isSignedIn else { return .result(dialog: "请先登录轻柠音乐") }
        session.start("daily")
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
