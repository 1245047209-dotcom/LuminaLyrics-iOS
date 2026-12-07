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

    var lastTrackId: String?
    var lastPositionSeconds: Double = 0
    var favoriteTrackIds: [String] = []
    var recentTrackIds: [String] = []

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
