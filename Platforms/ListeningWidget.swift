import AppIntents
import SwiftUI
import WidgetKit

struct ListeningEntry: TimelineEntry { let date: Date }
struct ListeningProvider: TimelineProvider {
    func placeholder(in context: Context) -> ListeningEntry { ListeningEntry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (ListeningEntry) -> Void) {
        completion(placeholder(in: context))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<ListeningEntry>) -> Void) {
        completion(Timeline(entries: [placeholder(in: context)], policy: .never))
    }
}

private struct ListeningButtons: View {
    @Environment(\.widgetFamily) private var family
    @Environment(\.colorScheme) private var scheme
    private func action(_ name: String, icon: String, station: MusicStation) -> some View {
        Button(intent: StartStation(station)) {
            HStack(spacing: 6) {
                Image(systemName: icon).frame(width: 21)
                Text(name).lineLimit(1).minimumScaleFactor(0.75)
            }
            .font(.subheadline.weight(.medium))
            .frame(maxWidth: .infinity, minHeight: 40)
            .background(.thinMaterial, in: Capsule())
        }.buttonStyle(.plain)
    }
    var body: some View {
        VStack(spacing: 8) {
            Label("轻柠音乐", systemImage: "music.note").font(.headline)
                .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                action("每日推荐", icon: "sun.max.fill", station: .daily)
                if family == .systemMedium { action("收藏歌曲", icon: "heart.fill", station: .favorites) }
            }
            HStack {
                action("私人漫游", icon: "waveform", station: .radio)
                if family == .systemMedium { action("最近播放", icon: "clock.fill", station: .recent) }
            }
        }
        .containerBackground(for: .widget) {
            LinearGradient(colors: [.green.opacity(0.19), .cyan.opacity(0.12), .yellow.opacity(0.17)],
                           startPoint: .topLeading, endPoint: .bottomTrailing)
                .background(scheme == .dark ? Color.black : Color.white)
        }
    }
}

@main
struct ListeningWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Listening", provider: ListeningProvider()) { _ in ListeningButtons() }
            .configurationDisplayName("轻柠音乐")
            .description("一键播放每日推荐、私人漫游或你的收藏。")
            .supportedFamilies([.systemSmall, .systemMedium])
    }
}
