import Foundation

struct AppSettings: Codable {
    var repeatMode: RepeatMode = .all
    var showTranslation: Bool = true
    var rhythmPreset: RhythmPreset = .flowGlow
    var rhythmSparksEnabled: Bool = true
    var lyricFontSize: Double = 26
    var enableLyricGlow: Bool = true
    var lyricOffsetMs: Int = 0

    var subsonicEnabled: Bool = false
    var subsonicServerUrl: String = ""
    var subsonicUsername: String = ""
    var subsonicPassword: String = ""

    var chkszEnabled: Bool = true
    var chkszBaseUrl: String = "https://api.chksz.com"
    var chkszApiKey: String = ""
    var chkszNetEaseLevel: String = "lossless"
    var chkszQqKugouSize: String = "flac"
    var chkszDefaultPlatform: String = "163"
    var savedPlaylists: [SavedOnlinePlaylist] = []

    var lastTrackId: String?
    var lastPositionSeconds: Double = 0
    var favoriteTrackIds: [String] = []
    var recentTrackIds: [String] = []

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        repeatMode = try c.decodeIfPresent(RepeatMode.self, forKey: .repeatMode) ?? .all
        showTranslation = try c.decodeIfPresent(Bool.self, forKey: .showTranslation) ?? true
        rhythmPreset = try c.decodeIfPresent(RhythmPreset.self, forKey: .rhythmPreset) ?? .flowGlow
        rhythmSparksEnabled = try c.decodeIfPresent(Bool.self, forKey: .rhythmSparksEnabled) ?? true
        lyricFontSize = try c.decodeIfPresent(Double.self, forKey: .lyricFontSize) ?? 26
        enableLyricGlow = try c.decodeIfPresent(Bool.self, forKey: .enableLyricGlow) ?? true
        lyricOffsetMs = try c.decodeIfPresent(Int.self, forKey: .lyricOffsetMs) ?? 0

        subsonicEnabled = try c.decodeIfPresent(Bool.self, forKey: .subsonicEnabled) ?? false
        subsonicServerUrl = try c.decodeIfPresent(String.self, forKey: .subsonicServerUrl) ?? ""
        subsonicUsername = try c.decodeIfPresent(String.self, forKey: .subsonicUsername) ?? ""
        subsonicPassword = try c.decodeIfPresent(String.self, forKey: .subsonicPassword) ?? ""

        chkszEnabled = try c.decodeIfPresent(Bool.self, forKey: .chkszEnabled) ?? true
        chkszBaseUrl = try c.decodeIfPresent(String.self, forKey: .chkszBaseUrl) ?? "https://api.chksz.com"
        chkszApiKey = try c.decodeIfPresent(String.self, forKey: .chkszApiKey) ?? ""
        chkszNetEaseLevel = try c.decodeIfPresent(String.self, forKey: .chkszNetEaseLevel) ?? "lossless"
        chkszQqKugouSize = try c.decodeIfPresent(String.self, forKey: .chkszQqKugouSize) ?? "flac"
        chkszDefaultPlatform = try c.decodeIfPresent(String.self, forKey: .chkszDefaultPlatform) ?? "163"
        savedPlaylists = try c.decodeIfPresent([SavedOnlinePlaylist].self, forKey: .savedPlaylists) ?? []

        lastTrackId = try c.decodeIfPresent(String.self, forKey: .lastTrackId)
        lastPositionSeconds = try c.decodeIfPresent(Double.self, forKey: .lastPositionSeconds) ?? 0
        favoriteTrackIds = try c.decodeIfPresent([String].self, forKey: .favoriteTrackIds) ?? []
        recentTrackIds = try c.decodeIfPresent([String].self, forKey: .recentTrackIds) ?? []
    }

    private static let storageKey = "LuminaLyrics.AppSettings.v1"

    static func load() -> AppSettings {
        guard let data = UserDefaults.standard.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(AppSettings.self, from: data) else {
            return AppSettings()
        }
        return decoded
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }
}
