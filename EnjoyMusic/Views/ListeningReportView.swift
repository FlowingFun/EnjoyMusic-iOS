import SwiftUI

struct ListeningReportView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @State private var periodIndex = 2
    private var period: String { periods[periodIndex].id }
    @State private var group = 0 // 0: tracks, 1: artists, 2: albums
    @State private var loaded: (period: String, report: ListeningReportResponse)?
    private var report: ListeningReportResponse? {
        guard let loaded, loaded.period == period else { return nil }
        return loaded.report
    }
    @State private var errorMessage: String?
    @State private var retry = 0
    @State private var showClearConfirm = false

    private static let currentYear: Int = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar.component(.year, from: Date())
    }()
    @State private var year = ListeningReportView.currentYear
    @State private var updating = false
    @State private var card: ShareCard?

    private struct ShareCard: Identifiable {
        let id = UUID()
        let image: Image
    }

    private var periods: [(id: String, label: String)] { [
        ("today", "今日"),
        ("week", "本周"),
        ("month", "本月"),
        (String(year), "年度"),
        ("all", "全部"),
    ] }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: EnjoyLayout.sectionGap) {
                MusicTabs(labels: periods.map { $0.label }, selection: $periodIndex)
                    .padding(.horizontal, EnjoyLayout.margin)
                    .disabled(updating)

                if let report {
                    summary(report)
                    if report.hasActivity { rankings(report) }
                } else if let errorMessage {
                    ContentUnavailableView {
                        Label("统计加载失败", systemImage: "chart.bar")
                    } description: {
                        Text(errorMessage)
                    } actions: {
                        RetryButton { retry += 1 }
                    }
                } else {
                    LoadingRows().padding(.horizontal, EnjoyLayout.margin)
                }
            }
            .padding(.top, 12)
            .playerClearance()
        }
        .background(EnjoyPageBackground())
        .navigationTitle("听歌统计")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                actions
            }
        }
        .task(id: "\(period)-\(retry)") { await load() }
        .sheet(isPresented: $showClearConfirm) {
            PanelConfirmation(title: "清空全部听歌统计？", message: "所有设备、所有时间的听歌统计都将被永久清空。最近播放和续播进度会保留。", confirm: "清空统计") {
                Task { await mutate(action: "clear") }
            }
        }
        .sheet(item: $card) { item in
            NavigationStack {
                ScrollView {
                    item.image.resizable().scaledToFit().frame(maxWidth: 370)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                        .shadow(color: .black.opacity(0.08), radius: 12, y: 4)
                        .padding(EnjoyLayout.margin)
                }
                .navigationTitle("听歌卡片")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("关闭") { card = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        ShareLink(item: item.image, preview: SharePreview("我的听歌报告", image: item.image)) {
                            Label("分享", systemImage: "square.and.arrow.up")
                        }
                    }
                }
            }
        }
    }

    // Keep the navigation item mounted when the selected period has no response yet.
    private var actions: some View {
        Menu {
            if updating {
                Text("正在更新听歌统计…")
            } else if let report {
                if report.hasActivity {
                    Button("分享听歌卡片", systemImage: "square.and.arrow.up") {
                        guard let current = self.report, current.hasActivity else { return }
                        makeCard(current)
                    }
                }
                Button(report.config.enabled ? "暂停记录" : "恢复记录",
                       systemImage: report.config.enabled ? "pause.circle" : "play.circle") {
                    Task { await mutate(action: report.config.enabled ? "pause" : "resume") }
                }
                if report.hasActivity {
                    Divider()
                    Button("清空全部统计", systemImage: "trash", role: .destructive) {
                        guard self.report?.hasActivity == true else { return }
                        showClearConfirm = true
                    }
                }
            } else if errorMessage != nil {
                Button("重试", systemImage: "arrow.clockwise") { retry += 1 }
            } else {
                Text("正在加载听歌统计…")
            }
        } label: {
            Image(systemName: "ellipsis")
        }
        .accessibilityLabel("听歌统计选项")
    }

    private func makeCard(_ r: ListeningReportResponse) {
        let renderer = ImageRenderer(content: reportCard(r).dynamicTypeSize(.large))
        renderer.scale = 3
        if let output = renderer.uiImage {
            card = ShareCard(image: Image(uiImage: output))
        } else {
            account.showToast("听歌卡片生成失败，请重试")
        }
    }

    private func summary(_ r: ListeningReportResponse) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                if periodIndex == 3 {
                    Menu {
                        Picker("年份", selection: $year) {
                            ForEach((2020...Self.currentYear).reversed(), id: \.self) { value in
                                Text(String(value) + " 年").tag(value)
                            }
                        }
                    } label: {
                        HStack(spacing: 5) {
                            Text(String(year) + " 年收听")
                            Image(systemName: "chevron.down").enjoyIcon(.small)
                        }
                        .frame(minHeight: EnjoyLayout.buttonSide)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(EnjoyPressStyle(compact: true))
                    .accessibilityHint("选择统计年份")
                    .disabled(updating)
                } else {
                    Text(periodIndex == 4 ? "累计收听" : periods[periodIndex].label + "收听")
                }
                Spacer(minLength: 0)
                if r.config.enabled {
                    Image(systemName: "headphones").enjoyIcon(.action).accessibilityHidden(true)
                } else {
                    Label("记录已暂停", systemImage: "pause.circle")
                        .font(EnjoyType.metadata)
                        .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                }
            }
            .font(EnjoyType.title)
            .foregroundStyle(account.accentPreset.color(for: scheme))
            if r.hasActivity {
                Text(Self.duration(r.totals.ms))
                    .font(.largeTitle.weight(.medium).monospacedDigit())
                    .minimumScaleFactor(0.68).lineLimit(1)
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { metrics(r) }.fixedSize(horizontal: true, vertical: false)
                    VStack(alignment: .leading, spacing: 6) { metrics(r) }
                }
                .font(EnjoyType.metadata.monospacedDigit())
                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                if let points = r.trend, points.count > 1, points.count <= 31,
                   let peak = points.max(by: { $0.ms < $1.ms }), peak.ms > 0 {
                    trendChart(points, peak: peak)
                }
            } else {
                Text("暂无听歌记录").font(.title2.weight(.semibold))
                Text(emptyMessage(enabled: r.config.enabled))
                    .font(EnjoyType.metadata)
                    .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(EnjoyTheme.ink(scheme))
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(20)
        .listeningPanel(account.accentPreset, scheme: scheme)
        .padding(.horizontal, EnjoyLayout.margin)
    }

    private func emptyMessage(enabled: Bool) -> String {
        if !enabled { return "在右上角的更多菜单中恢复记录。" }
        if periodIndex == 3 && year < Self.currentYear { return "点年份可以查看其他年度的收听情况。" }
        return "播放音乐后，这里会显示收听时长和排行。"
    }

    @ViewBuilder private func metrics(_ r: ListeningReportResponse) -> some View {
        Label("\(r.totals.plays) 次播放", systemImage: "play.circle")
        Label("\(r.totals.completed) 次完播", systemImage: "checkmark.circle")
        Label("\(r.days) 天", systemImage: "calendar")
    }

    @ViewBuilder private func rankings(_ report: ListeningReportResponse) -> some View {
        MusicTabs(labels: periodIndex == 3 ? ["歌曲", "歌手", "专辑", "月份"] : ["常听歌曲", "歌手", "专辑"], selection: $group)
            .padding(.horizontal, EnjoyLayout.margin)

        let items = currentRanks(report)
        let peak = max(1, items.map(\.ms).max() ?? 0)
        if items.isEmpty {
            Text(["暂无歌曲排行", "暂无歌手排行", "暂无专辑排行", "暂无月度排行"][group])
                .font(.subheadline)
                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 36)
        } else {
            #if targetEnvironment(macCatalyst)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 344), spacing: 34)], spacing: 10) {
                ForEach(Array(items.prefix(30).enumerated()), id: \.offset) { idx, item in
                    desktopRank(item, rank: idx + 1, peak: peak)
                }
            }.padding(.horizontal, EnjoyLayout.margin)
            #else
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
                        Spacer(minLength: 0)
                        VStack(alignment: .trailing, spacing: 4) {
                            Text(Self.duration(item.ms)).font(EnjoyType.counter)
                            HStack(spacing: 7) {
                                ProgressView(value: Double(max(0, item.ms)), total: Double(peak))
                                    .progressViewStyle(.linear)
                                    .tint(account.accentPreset.color(for: scheme).opacity(0.72))
                                    .frame(width: 44)
                                    .accessibilityHidden(true)
                                Text("\(item.plays) 次")
                                    .font(.caption)
                                    .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                            }
                        }
                        .fixedSize(horizontal: true, vertical: false)
                    }
                    .padding(.vertical, 10)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, EnjoyLayout.margin)
            #endif
        }
    }

    private func rankNumber(_ rank: Int) -> some View {
        Text(String(format: "%02d", rank))
            .font(.title3.monospacedDigit())
            .foregroundStyle(rank <= 3 ? account.accentPreset.color(for: scheme) : EnjoyTheme.secondaryInk(scheme))
            .frame(minWidth: 30)
    }

    #if targetEnvironment(macCatalyst)
    private func desktopRank(_ item: ListeningRank, rank: Int, peak: Int64) -> some View {
        HStack(spacing: 14) {
            rankNumber(rank)
            VStack(alignment: .leading, spacing: 9) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(item.name).font(EnjoyType.title).lineLimit(1)
                    if !item.artist.isEmpty {
                        Text(item.artist).font(EnjoyType.metadata).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer(minLength: 0)
                    Text("\(item.plays) 次").font(.caption).foregroundStyle(.secondary).fixedSize()
                    Text(Self.duration(item.ms)).font(EnjoyType.counter).fixedSize()
                }
                ProgressView(value: Double(max(0, item.ms)), total: Double(peak))
                    .tint(account.accentPreset.swatchColor).accessibilityHidden(true)
            }
        }.padding(.vertical, 8).accessibilityElement(children: .combine)
    }
    #endif

    private func reportCard(_ r: ListeningReportResponse) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Label("轻柠音乐", systemImage: "music.note").font(.headline)
            Text(periodIndex == 3 ? String(year) + " 年度听歌报告" : periods[periodIndex].label + "听歌报告")
                .font(.title.bold())
            Text(Self.duration(r.totals.ms)).font(.largeTitle.bold()).minimumScaleFactor(0.65).lineLimit(1)
            Text("\(r.days) 天 · \(r.totals.plays) 次播放 · \(r.totals.completed) 次完播").font(.subheadline)
            Divider()
            if let artist = r.artists?.first { Text("最常听的歌手  " + artist.name).font(.headline).lineLimit(2) }
            ForEach(Array((r.tracks ?? []).prefix(3).enumerated()), id: \.offset) { index, song in
                HStack {
                    Text("0" + String(index + 1)).monospacedDigit()
                    VStack(alignment: .leading) {
                        Text(song.name).font(.headline).lineLimit(1)
                        Text(song.artist).font(.caption).lineLimit(1).opacity(0.7)
                    }
                    Spacer()
                    Text("\(song.plays) 次").font(.subheadline)
                }
            }
            Text("听见自己").font(.caption).tracking(3)
        }
        .padding(28).frame(width: 370, alignment: .leading)
        .foregroundStyle(Color(red: 0.08, green: 0.18, blue: 0.15))
        .background(LinearGradient(colors: [Color(red: 0.89, green: 0.99, blue: 0.77), .white, Color(red: 0.78, green: 0.95, blue: 0.91)], startPoint: .topLeading, endPoint: .bottomTrailing))
        .environment(\.colorScheme, .light)
    }

    private func currentRanks(_ r: ListeningReportResponse) -> [ListeningRank] {
        switch group {
        case 0: return r.tracks ?? []
        case 1: return r.artists ?? []
        case 3: return r.months ?? []
        default: return r.albums ?? []
        }
    }

    private func trendChart(_ points: [ListeningPoint], peak: ListeningPoint) -> some View {
        let accent = account.accentPreset.color(for: scheme)
        return VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(points, id: \.name) { point in
                    Capsule()
                        .fill(accent.opacity(point.name == peak.name ? 0.94 : (point.ms > 0 ? 0.45 : 0.13)))
                        .frame(maxWidth: 20)
                        .frame(height: max(3, 44 * CGFloat(point.ms) / CGFloat(peak.ms)))
                        .frame(maxWidth: .infinity)
                        .accessibilityLabel(point.name + "，" + Self.duration(point.ms))
                }
            }
            HStack {
                Text(points.first?.name ?? "")
                Spacer()
                Text("最多 " + peak.name + " · " + Self.duration(peak.ms))
                Spacer()
                Text(points.last?.name ?? "")
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }

    static func duration(_ ms: Int64) -> String {
        let totalMinutes = Int(ms / 60000)
        if totalMinutes < 1 {
            return "\(max(0, Int(ms / 1000))) 秒"
        }
        let hours = totalMinutes / 60
        let mins = totalMinutes % 60
        if hours > 0 && mins == 0 { return "\(hours) 小时" }
        if hours > 0 {
            return "\(hours) 小时 \(mins) 分钟"
        }
        return "\(mins) 分钟"
    }

    private func load() async {
        card = nil
        group = 0
        let requestedPeriod = period
        loaded = nil
        errorMessage = nil
        do {
            let res = try await APIClient.shared.fetchListeningReport(period: requestedPeriod)
            guard !Task.isCancelled, period == requestedPeriod else { return }
            loaded = (requestedPeriod, res)
            account.listeningConfig = res.config
        } catch {
            guard !Task.isCancelled, period == requestedPeriod else { return }
            errorMessage = error.localizedDescription
        }
    }

    private func mutate(action: String) async {
        guard !updating, let cfg = report?.config else { return }
        updating = true
        defer { updating = false }
        do {
            let updated = try await APIClient.shared.configureListening(revision: cfg.revision, action: action)
            account.listeningConfig = updated
            await load()
        } catch {
            account.showToast(error.localizedDescription)
        }
    }
}

private extension ListeningReportResponse {
    var hasActivity: Bool { totals.ms > 0 || totals.plays > 0 || days > 0 }
}
