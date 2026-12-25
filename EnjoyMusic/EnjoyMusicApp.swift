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

    var body: some View {
        ZStack {
            if account.isBootstrapping {
                LaunchBrandView()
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
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                }
                .allowsHitTesting(false)
                .animation(.snappy(duration: 0.22), value: account.toastMessage)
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

/// Exact Web App launch screen (`frontend/index.html` `#launch-brand` 160x116pt),
/// seamlessly matching `Info.plist` `UILaunchScreen` (`LaunchBackground` + `LaunchLogo`) with zero jump.
private struct LaunchBrandView: View {
    var body: some View {
        ZStack {
            Color("LaunchBackground")
                .ignoresSafeArea()
            Image("LaunchLogo")
                .resizable()
                .interpolation(.high)
                .frame(width: 160, height: 116)
        }
        .ignoresSafeArea()
    }
}
