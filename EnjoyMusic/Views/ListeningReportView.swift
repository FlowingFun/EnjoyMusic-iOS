import SwiftUI

struct ListeningReportView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.dismiss) private var dismiss

    @Environment(\.colorScheme) private var scheme
    @Environment(PlaybackEngine.self) private var player
    @State private var period = "month"
    @State private var group = 0 // 0: tracks, 1: artists, 2: albums
    @State private var report: ListeningReportResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showClearConfirm = false

    private let periods: [(id: String, label: String)] = [
        ("today", "今日"),
        ("week", "本周"),
        ("month", "本月"),
        ("all", "全部"),
    ]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                    Picker("周期", selection: $period) {
                        ForEach(periods, id: \.id) { item in
                            Text(item.label).tag(item.id)
                        }
                    }
                    .pickerStyle(.segmented)
                    .padding(.horizontal, EnjoyLayout.margin)

                    if isLoading && report == nil {
                        HStack {
                            Spacer()
                            AudioWaveView(color: account.accentPreset.color(for: scheme), height: 20)
                            Spacer()
                        }
                        .padding(.top, 60)
                    } else if let errorMessage, report == nil {
                        ContentUnavailableView("统计加载失败", systemImage: "chart.bar", description: Text(errorMessage))
                            .padding(.top, 40)
                    } else if let report {

                        VStack(alignment: .leading, spacing: 8) {
                            Label("收听时长", systemImage: "waveform")
                                .font(EnjoyType.title)
                                .foregroundStyle(account.accentPreset.color(for: scheme))
                            Text(formatHoursAndMinutes(ms: report.totals.ms))
                                .font(Font.title.weight(.medium).monospacedDigit())
                            HStack(spacing: 16) {
                                Label("\(report.totals.plays) 次播放", systemImage: "play.circle")
                                Label("\(report.totals.completed) 次完播", systemImage: "checkmark.circle")
                                Label("\(report.days) 天", systemImage: "calendar")
                            }
                            .font(.caption)
                            .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                        .paperPanel(scheme)
                        .padding(.horizontal, EnjoyLayout.margin)

                        Picker("榜单维度", selection: $group) {
                            Text("最常听歌曲").tag(0)
                            Text("常听歌手").tag(1)
                            Text("常听专辑").tag(2)
                        }
                        .pickerStyle(.segmented)
                        .padding(.horizontal, EnjoyLayout.margin)

                        let items = currentRanks(report)
                        if items.isEmpty {
                            Text("该周期内暂无听歌记录")
                                .font(.subheadline)
                                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 36)
                        } else {
                            LazyVStack(spacing: 0) {
                                ForEach(Array(items.prefix(30).enumerated()), id: \.offset) { idx, item in
                                    HStack(spacing: 12) {
                                        Text("\(idx + 1)")
                                            .font(EnjoyType.counter)
                                            .foregroundStyle(idx < 3 ? account.accentPreset.color(for: scheme) : .secondary)
                                            .frame(width: 24, alignment: .center)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.name)
                                                .font(EnjoyType.title)
                                                .lineLimit(1)
                                            if !item.artist.isEmpty {
                                                Text(item.artist)
                                                    .font(EnjoyType.metadata)
                                                    .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                                                    .lineLimit(1)
                                            }
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(formatHoursAndMinutes(ms: item.ms))
                                                .font(EnjoyType.counter)
                                            Text("\(item.plays) 次")
                                                .font(.caption2)
                                                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                                        }
                                    }
                                    .padding(.vertical, 10)
                                    if idx < min(items.count, 30) - 1 {
                                        Divider().padding(.leading, 36)
                                    }
                                }
                            }
                            .padding(.horizontal, 14)
                            .paperPanel(scheme)
                            .padding(.horizontal, EnjoyLayout.margin)
                        }

                        // Controls
                        HStack(spacing: 12) {
                            Button(report.config.enabled ? "暂停记录" : "恢复记录") {
                                Task { await mutate(action: report.config.enabled ? "pause" : "resume") }
                            }
                            .buttonStyle(.bordered)

                            Spacer()

                            Button("清空统计", role: .destructive) {
                                showClearConfirm = true
                            }
                            .buttonStyle(.bordered)
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                        .padding(.bottom, 24)
                    }
                }
                .padding(.top, 12)
            }
            .background {
                if let cover = player.currentCoverImage {
                    PosterBackground(cover: cover).ignoresSafeArea()
                } else {
                    EnjoyPageBackground()
                }
            }
            .navigationTitle("听歌统计")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("关闭") { dismiss() }
                }
            }
            .onChange(of: period) { _, _ in
                Task { await load() }
            }
            .task {
                await load()
            }
            .confirmationDialog("永久清空所有设备上的听歌统计？", isPresented: $showClearConfirm, titleVisibility: .visible) {
                Button("清空统计", role: .destructive) {
                    Task { await mutate(action: "clear") }
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("最近播放和续播进度会保留。")
            }
        }
        .presentationDragIndicator(.visible)
    }

    private func currentRanks(_ r: ListeningReportResponse) -> [ListeningRank] {
        switch group {
        case 0: return r.tracks ?? []
        case 1: return r.artists ?? []
        default: return r.albums ?? []
        }
    }

    private func formatHoursAndMinutes(ms: Int64) -> String {
        let totalMinutes = Int(ms / 60000)
        if totalMinutes < 1 {
            return "\(max(0, Int(ms / 1000))) 秒"
        }
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 {
            return "\(hours) 小时 \(mins) 分钟"
        }
        return "\(mins) 分钟"
    }

    private func load() async {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }
        do {
            let res = try await APIClient.shared.fetchListeningReport(period: period)
            report = res
            account.listeningConfig = res.config
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func mutate(action: String) async {
        guard let cfg = report?.config else { return }
        do {
            let updated = try await APIClient.shared.configureListening(revision: cfg.revision, action: action)
            account.listeningConfig = updated
            await load()
        } catch {
            account.showToast(error.localizedDescription)
        }
    }
}
