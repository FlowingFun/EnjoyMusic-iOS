import SwiftUI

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
    @Environment(\.colorScheme) private var colorScheme

    @State private var showLoadingWave = false

    var body: some View {
        ZStack {
            if account.isBootstrapping {
                LaunchBrandView()
                    .ignoresSafeArea()
                    .overlay {
                        if showLoadingWave {
                            AudioWaveView(color: account.accentPreset.color(for: colorScheme), height: 18)
                                .accessibilityLabel("正在恢复登录状态")
                                .offset(y: 58)
                        }
                    }
                    .task {
                        // Don't flash a loader during an instant local session restore.
                        try? await Task.sleep(for: .milliseconds(400))
                        guard !Task.isCancelled, account.isBootstrapping else { return }
                        withAnimation(.easeIn(duration: 0.16)) { showLoadingWave = true }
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
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .enjoyGlass(cornerRadius: 999)
                        .padding(.bottom, player.isPlayerPresented ? 42 : 124)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
                .zIndex(1)
                .allowsHitTesting(false)
            }
        }
        .animation(.snappy(duration: 0.22), value: account.toastMessage)
        .onChange(of: account.isSignedIn) { _, signedIn in
            if signedIn {
                player.restoreSavedQueueIfNeeded()
            } else {
                player.resetOnLogout()
            }
        }
    }
}
