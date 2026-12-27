import SwiftUI

struct ListeningReportView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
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
                    LoadingRows().padding(.horizontal, EnjoyLayout.margin)
                } else if let errorMessage, report == nil {
                    ContentUnavailableView("统计加载失败", systemImage: "chart.bar", description: Text(errorMessage))
                        .padding(.top, 40)
                } else if let report {

                    VStack(alignment: .leading, spacing: 12) {
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 8) {
                                Label("收听时长", systemImage: "headphones")
                                    .font(EnjoyType.title)
                                    .foregroundStyle(EnjoyTheme.ink(scheme))
                                Text(formatHoursAndMinutes(ms: report.totals.ms))
                                    .font(Font.title.weight(.medium).monospacedDigit())
                                    .foregroundStyle(EnjoyTheme.ink(scheme))
                            }
                            .layoutPriority(1)
                            ListeningWave()
                                .frame(maxWidth: 108)
                                .frame(height: 48)
                                .frame(maxWidth: .infinity, alignment: .trailing)
                        }
                        HStack(spacing: 16) {
                            Label("\(report.totals.plays) 次播放", systemImage: "play.circle")
                            Label("\(report.totals.completed) 次完播", systemImage: "checkmark.circle")
                            Label("\(report.days) 天", systemImage: "calendar")
                        }
                        .font(.caption)
                        .foregroundStyle(EnjoyTheme.ink(scheme).opacity(0.78))
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .listeningPanel(account.accentPreset, scheme: scheme)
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
                                    rankNumber(idx + 1)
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
                        .buttonStyle(EnjoyPressStyle(pill: true))

                        Spacer()

                        Button("清空统计", role: .destructive) {
                            showClearConfirm = true
                        }
                        .buttonStyle(EnjoyPressStyle(pill: true))
                    }
                    .padding(.horizontal, EnjoyLayout.margin)
                    .padding(.bottom, 24)
                }
            }
            .padding(.top, 12)
        }
        .background(EnjoyPageBackground())
        .navigationTitle("听歌统计")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .task(id: period) { await load() }
        .sheet(isPresented: $showClearConfirm) {
            PanelConfirmation(title: "清空听歌统计？", message: "所有设备上的听歌统计将被永久清空。最近播放和续播进度会保留。", confirm: "清空统计") {
                Task { await mutate(action: "clear") }
            }
        }
    }

    private func rankNumber(_ rank: Int) -> some View {
        let accent = account.accentPreset
        return Text(String(rank))
            .font(EnjoyType.counter.weight(rank <= 3 ? .semibold : .regular))
            .foregroundStyle(rank <= 3 ? EnjoyTheme.ink(scheme) : EnjoyTheme.secondaryInk(scheme))
            .frame(minWidth: 24, minHeight: 24)
            .background {
                if rank <= 3 {
                    Circle().fill(accent.swatchColor.opacity(0.32 - Double(rank - 1) * 0.08))
                }
            }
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
        defer { if !Task.isCancelled { isLoading = false } }
        do {
            let res = try await APIClient.shared.fetchListeningReport(period: period)
            try Task.checkCancellation()
            report = res
            account.listeningConfig = res.config
        } catch {
            guard !Task.isCancelled else { return }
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
