import Foundation

enum TrackSource: String, Codable, Hashable {
    case local
    case subsonic
}

struct Track: Identifiable, Codable, Hashable {
    let id: String
    var source: TrackSource
    /// Relative path under Documents/ (so tracks survive i4Tools 7-day re-signing sandbox UUID changes)
    var audioRelativePath: String?
    var lyricRelativePath: String?
    var coverRelativePath: String?
    var subsonicId: String?
    var coverArtId: String?
    var title: String
    var artist: String
    var album: String
    var duration: TimeInterval
    var formatBadge: String
    var dateAdded: Date

    init(
        id: String = UUID().uuidString,
        source: TrackSource,
        audioRelativePath: String? = nil,
        lyricRelativePath: String? = nil,
        coverRelativePath: String? = nil,
        subsonicId: String? = nil,
        coverArtId: String? = nil,
        title: String,
        artist: String = "未知歌手",
        album: String = "未知专辑",
        duration: TimeInterval = 0,
        formatBadge: String = "AUDIO",
        dateAdded: Date = Date()
    ) {
        self.id = id
        self.source = source
        self.audioRelativePath = audioRelativePath
        self.lyricRelativePath = lyricRelativePath
        self.coverRelativePath = coverRelativePath
        self.subsonicId = subsonicId
        self.coverArtId = coverArtId
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
        self.formatBadge = formatBadge
        self.dateAdded = dateAdded
    }

    var durationFormatted: String {
        guard duration > 0, duration.isFinite else { return "--:--" }
        let total = Int(duration.rounded())
        let m = total / 60
        let s = total % 60
        return String(format: "%02d:%02d", m, s)
    }
}
