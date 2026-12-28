import SwiftUI

struct PlaylistPickerSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    let track: Track
    @State private var showCreate = false
    @State private var newPlaylistName = ""
    @State private var created = false

    var body: some View {
        FrostedPanel(title: "加入歌单", subtitle: track.title + " · " + track.artist, coverURL: track.thumbnailCoverURL) {
            PanelAction(title: "新建歌单并加入") {
                newPlaylistName = ""
                created = false
                showCreate = true
            }
            Text("我的歌单").font(EnjoyType.metadata).foregroundStyle(.secondary).padding(.top, 10)
            if account.library.playlists.isEmpty {
                Text("还没有自建歌单").font(EnjoyType.row).foregroundStyle(.secondary)
            } else {
                LazyVStack(spacing: 0) {
                    ForEach(account.library.playlists) { list in
                        let included = list.tracks.contains(where: { $0.id == track.id })
                        Button {
                            Task {
                                await account.addTrack(track, toPlaylist: list.id)
                                dismiss()
                            }
                        } label: {
                            HStack(spacing: 12) {
                                CoverImage(url: list.tracks.first?.thumbnailCoverURL, cornerRadius: 10, side: 45)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(list.name).font(EnjoyType.row).lineLimit(2)
                                    Text("\(list.tracks.count) 首").font(EnjoyType.metadata).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if included { Image(systemName: "checkmark").enjoyIcon(.compact) }
                            }
                            .frame(minHeight: 60)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(EnjoyPressStyle())
                        .accessibilityAddTraits(included ? .isSelected : [])
                        .disabled(included)
                    }
                }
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
}

/// Keep the draft visible if saving fails. Only dismiss after the server accepts it.
struct NameEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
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
        FrostedPanel(title: title, coverURL: coverURL, busy: saving, endEditing: { focused = false }) {
            TextField(nickname ? "昵称" : "歌单名称", text: $value)
                .font(EnjoyType.row)
                .focused($focused)
                .submitLabel(.done)
                .onSubmit(submit)
                .onChange(of: value) { _, _ in error = nil }
                .padding(.horizontal, 18)
                .frame(minHeight: 54)
                .enjoyGlass(cornerRadius: 22)
                .disabled(saving)
            HStack(alignment: .top) {
                if let error {
                    Text(error).foregroundStyle(.primary)
                } else if nickname {
                    Text("留空将显示用户名")
                }
                Spacer()
                Text("\(trimmed.count) / \(limit)").monospacedDigit()
                    .foregroundStyle(trimmed.count > limit ? Color.primary : Color.secondary)
            }
            .font(EnjoyType.metadata)
            .padding(.horizontal, 8)
            .padding(.bottom, 8)
            PanelAction(title: submitLabel, busy: saving, enabled: valid, action: submit)
        }
        .onAppear { focused = true }
    }

    private func submit() {
        guard valid, !saving else { return }
        focused = false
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
