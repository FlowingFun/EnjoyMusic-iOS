import SwiftUI

struct PlaylistPickerSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    let track: Track
    @State private var showCreate = false
    @State private var newPlaylistName = ""
    @State private var created = false

    var body: some View {
        NavigationStack {
            List {
                Section {
                    HStack(spacing: EnjoyLayout.rowGap) {
                        CoverImage(url: track.thumbnailCoverURL, cornerRadius: EnjoyLayout.coverRadius)
                            .frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(track.title).font(EnjoyType.title)
                            Text(track.artist).font(EnjoyType.metadata).foregroundStyle(.primary.opacity(0.74))
                        }
                        .lineLimit(1)
                    }
                    .listRowBackground(Color.clear)
                    Button {
                        newPlaylistName = ""
                        created = false
                        showCreate = true
                    } label: {
                        Label("新建歌单并加入", systemImage: "plus.circle")
                            .font(EnjoyType.title)
                    }
                    .listRowBackground(Color.primary.opacity(0.045))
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
                                    CoverImage(url: list.tracks.first?.thumbnailCoverURL, cornerRadius: 10)
                                        .frame(width: 45, height: 45)
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(list.name)
                                            .font(EnjoyType.row)
                                            .foregroundStyle(.primary)
                                        Text("\(list.tracks.count) 首")
                                            .font(EnjoyType.metadata)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    if list.tracks.contains(where: { $0.id == track.id }) {
                                        Image(systemName: "checkmark")
                                            .enjoyIcon(.compact)
                                            .foregroundStyle(.tint)
                                    }
                                }
                            }
                        }
                    }
                }
                .listRowBackground(Color.primary.opacity(0.045))
            }
            .scrollContentBackground(.hidden)
            .background { PosterBackground(url: track.thumbnailCoverURL).ignoresSafeArea() }
            .navigationTitle("加入歌单")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .sheet(isPresented: $showCreate, onDismiss: {
                if created { dismiss() }
            }) {
                NameEditorSheet(title: "新建歌单", value: $newPlaylistName, submitLabel: "创建并加入", coverURL: track.thumbnailCoverURL) { name in
                    try await account.createPlaylist(name: name, initialTrack: track)
                    created = true
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }
}

/// Keep the draft visible if saving fails. Only dismiss after the server accepts it.
struct NameEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(PlaybackEngine.self) private var player
    let title: String
    @Binding var value: String
    var submitLabel = "保存"
    var coverURL: URL? = nil
    var nickname = false
    let save: (String) async throws -> Void

    @State private var saving = false
    @State private var error: String?
    @FocusState private var focused: Bool
    private var limit: Int { nickname ? 24 : 40 }
    private var trimmed: String { value.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var valid: Bool { (nickname || !trimmed.isEmpty) && trimmed.count <= limit }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    TextField(nickname ? "昵称" : "歌单名称", text: $value)
                        .font(EnjoyType.title)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(submit)
                        .onChange(of: value) { _, _ in error = nil }
                        .padding(.horizontal, 18)
                        .frame(minHeight: 54)
                        .enjoyGlass(cornerRadius: 20)
                        .disabled(saving)
                    HStack(alignment: .top) {
                        if let error {
                            Text(error).foregroundStyle(.red)
                        } else if nickname {
                            Text("留空将显示用户名")
                        }
                        Spacer()
                        Text("\(trimmed.count) / \(limit)").monospacedDigit()
                            .foregroundStyle(trimmed.count > limit ? Color.red : Color.secondary)
                    }
                    .font(EnjoyType.metadata)
                    .padding(.horizontal, 8)
                }
                .padding(20)
            }
            .background {
                if let coverURL {
                    PosterBackground(url: coverURL).ignoresSafeArea()
                } else if !nickname, let cover = player.currentCoverImage {
                    PosterBackground(cover: cover).ignoresSafeArea()
                } else {
                    EnjoyPageBackground()
                }
            }
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") { dismiss() }.disabled(saving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button(action: submit) {
                        if saving { AudioWaveView() } else { Text(submitLabel) }
                    }
                    .disabled(!valid || saving)
                }
            }
            .onAppear { focused = true }
        }
        .interactiveDismissDisabled(saving)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
    }

    private func submit() {
        guard valid, !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            do {
                try await save(trimmed)
                dismiss()
            } catch {
                self.error = error.localizedDescription
            }
        }
    }
}
