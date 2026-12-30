import AppIntents

enum MusicStation: String, AppEnum {
    case daily, radio, favorites, recent
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "播放内容"
    static let caseDisplayRepresentations: [MusicStation: DisplayRepresentation] = [
        .daily: "每日推荐", .radio: "私人漫游", .favorites: "收藏歌曲", .recent: "最近播放"
    ]
}

// AudioPlaybackIntent runs in the app. The extension never reads account or media data.
struct StartStation: AudioPlaybackIntent {
    static let title: LocalizedStringResource = "开始听歌"
    static let openAppWhenRun = true
    @Parameter(title: "播放内容") var station: MusicStation

    init() {}
    init(_ choice: MusicStation) { station = choice }

    @MainActor
    func perform() async throws -> some IntentResult {
        #if !WIDGET_EXTENSION
        let session = MusicSession.shared
        await session.prepare()
        session.start(station.rawValue)
        #endif
        return .result()
    }
}
