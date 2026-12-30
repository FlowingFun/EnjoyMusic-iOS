import SwiftUI

struct ListeningReportView: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @State private var periodIndex = 2
    private var period: String { periods[periodIndex].id }
    @State private var group = 0 // 0: tracks, 1: artists, 2: albums
    @State private var report: ListeningReportResponse?
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var showClearConfirm = false

    private static let currentYear: Int = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar.component(.year, from: Date())
    }()
    @State private var year = ListeningReportView.currentYear
    @State private var card: Image?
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

                if periodIndex == 3 {
                    Menu {
                        ForEach((2020...Self.currentYear).reversed(), id: \.self) { value in
                            Button(String(value) + " 年") { year = value }
                        }
                    } label: {
                        Label(String(year) + " 年听歌报告", systemImage: "calendar")
                    }
                }
                if isLoading && report == nil {
                    LoadingRows().padding(.horizontal, EnjoyLayout.margin)
                } else if let errorMessage, report == nil {
                    ContentUnavailableView("统计加载失败", systemImage: "chart.bar", description: Text(errorMessage))
                        .padding(.top, 40)
                } else if let report {

                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(periods[periodIndex].label + "收听").font(EnjoyType.title)
                            Spacer()
                            Image(systemName: "headphones").enjoyIcon(.action)
                        }.foregroundStyle(account.accentPreset.color(for: scheme))
                        Text(Self.duration(report.totals.ms))
                            .font(.largeTitle.weight(.medium).monospacedDigit())
                            .minimumScaleFactor(0.68).lineLimit(1)
                        HStack(spacing: 10) {
                            Label("\(report.totals.plays) 次播放", systemImage: "play.circle")
                            Label("\(report.totals.completed) 次完播", systemImage: "checkmark.circle")
                            Label("\(report.days) 天", systemImage: "calendar")
                        }
                        .font(.caption)
                        .foregroundStyle(EnjoyTheme.ink(scheme).opacity(0.78))
                        if let points = report.trend, points.count > 1, points.count <= 31,
                           let peak = points.max(by: { $0.ms < $1.ms }), peak.ms > 0 {
                            trendChart(points, peak: peak)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(20)
                    .listeningPanel(account.accentPreset, scheme: scheme)
                    .padding(.horizontal, EnjoyLayout.margin)

                    if report.totals.plays > 0 {
                        if let card {
                            ShareLink(item: card, preview: SharePreview("我的听歌报告", image: card)) {
                                Label("分享听歌卡片", systemImage: "square.and.arrow.up")
                                    .font(.subheadline).padding(.horizontal, 18).frame(minHeight: 45)
                                    .enjoyGlass(cornerRadius: 23)
                            }
                        } else {
                            Button {
                                let renderer = ImageRenderer(content: reportCard(report))
                                renderer.scale = 3
                                if let output = renderer.uiImage { card = Image(uiImage: output) }
                            } label: {
                                Label("生成分享卡片", systemImage: "photo").frame(minHeight: 45)
                            }.buttonStyle(EnjoyPressStyle())
                        }
                        if let card { card.resizable().scaledToFit().frame(maxWidth: 300).clipShape(RoundedRectangle(cornerRadius: 22)) }
                    }
                    MusicTabs(labels: periodIndex == 3 ? ["歌曲", "歌手", "专辑", "月份"] : ["常听歌曲", "歌手", "专辑"], selection: $group)
                    .padding(.horizontal, EnjoyLayout.margin)

                    let items = currentRanks(report)
                    let peak = max(1, items.map(\.ms).max() ?? 0)
                    if items.isEmpty {
                        Text("该周期内暂无听歌记录")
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
                                    Spacer()
                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(Self.duration(item.ms))
                                            .font(EnjoyType.counter)
                                        Text("\(item.plays) 次")
                                            .font(.caption2)
                                            .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                                    }
                                }
                                .padding(.vertical, 10)
                                GeometryReader { proxy in
                                    Capsule().fill(Color.secondary.opacity(0.11))
                                        .overlay(alignment: .leading) {
                                            Capsule().fill(account.accentPreset.swatchColor.opacity(0.8))
                                                .frame(width: proxy.size.width * CGFloat(max(0, item.ms)) / CGFloat(peak))
                                        }
                                }
                                .frame(height: 3).padding(.leading, 42).padding(.bottom, 6)
                                .accessibilityHidden(true)
                            }
                        }
                        .padding(.horizontal, EnjoyLayout.margin)
                        #endif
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
                    .playerClearance()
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
        if hours > 0 {
            return "\(hours) 小时 \(mins) 分钟"
        }
        return "\(mins) 分钟"
    }

    private func load() async {
        card = nil
        group = 0
        isLoading = true
        report = nil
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
