import SwiftUI

struct PlaylistPickerSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    @Environment(\.colorScheme) private var scheme
    let track: Track
    @State private var showCreate = false
    @State private var newPlaylistName = ""
    @State private var errorText: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: 14) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: 14)
                            .frame(width: 54, height: 54)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(.headline)
                            Text(track.artist).font(.subheadline).foregroundStyle(.secondary)
                        }
                        .lineLimit(1)
                    }
                    .listRowBackground(Color.clear)
                    Button {
                        newPlaylistName = ""
                        errorText = nil
                        showCreate = true
                    } label: {
                        Label("新建歌单并加入", systemImage: "plus.circle.fill")
                            .font(.body.weight(.semibold))
                    }
                }

                Section("我的歌单") {
                    if account.library.playlists.isEmpty {
                        Text("还没有自建歌单")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(account.library.playlists) { list in
                            Button {
                                Task {
                                    await account.addTrack(track, toPlaylist: list.id)
                                    dismiss()
                                }
                            } label: {
                                HStack(spacing: 12) {
                                    CoverImage(url: list.tracks.first?.thumbnailCoverURL, cornerRadius: 8)
                                        .frame(width: 44, height: 44)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(list.name)
                                            .font(.body.weight(.medium))
                                            .foregroundStyle(.primary)
                                        Text("\(list.tracks.count) 首")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if list.tracks.contains(where: { $0.id == track.id }) {
                                        Image(systemName: "checkmark")
                                            .foregroundStyle(Color.accentColor)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .scrollContentBackground(.hidden)
            .background(EnjoyPageBackground(accent: account.accentPreset.color(for: scheme)))
            .navigationTitle("加入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .alert("新建歌单", isPresented: $showCreate) {
                TextField("歌单名称", text: $newPlaylistName)
                Button("取消", role: .cancel) {}
                Button("创建") {
                    Task {
                        do {
                            try await account.createPlaylist(name: newPlaylistName, initialTrack: track)
                            dismiss()
                        } catch {
                            errorText = error.localizedDescription
                        }
                    }
                }
            } message: {
                Text(errorText ?? "最多 40 个字符")
            }
        }
        .presentationDetents([.medium, .large])
    }
}
