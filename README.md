# EnjoyMusic iOS

Native SwiftUI iOS client for EnjoyMusic (iOS 17+, with native Liquid Glass on iOS 26+).

## Features

- Native `AVPlayer` background playback, Lock Screen & Control Center integration (`MPNowPlayingInfoCenter` / `MPRemoteCommandCenter`)
- Standard MP3 local LRU cache & lossless FLAC switching
- Classic & immersive full-screen player with synced scrollable lyrics
- Favorites, custom playlists, recent history, and listening statistics sync
- Zero third-party dependencies, single app target (no extensions, no paid entitlements)

## Building an Unsigned IPA

```bash
# Optional: bake a default server URL at build time
ENJOYMUSIC_API_BASE_URL="https://your-server.example/enjoy-music" ./scripts/build-ipa.sh 1.0.0
```

Or run the **Build Unsigned iOS IPA** GitHub Actions workflow directly (configure optional repository secret `ENJOYMUSIC_API_BASE_URL` if you want the server URL pre-filled; otherwise enter your server URL on the login screen).
