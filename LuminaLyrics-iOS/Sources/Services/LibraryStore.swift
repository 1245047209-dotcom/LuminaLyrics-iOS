import AVFoundation
import Foundation
import UIKit

@MainActor
final class LibraryStore: ObservableObject {
    @Published var localTracks: [Track] = []
    @Published var subsonicTracks: [Track] = []
    @Published var onlineCachedTracks: [Track] = []
    @Published var isScanning = false
    @Published var statusMessage: String?

    private let fm = FileManager.default

    static let audioExtensions: Set<String> = ["mp3", "m4a", "wav", "flac", "aac", "aiff", "aif", "alac", "caf"]
    static let lyricExtensions: [String] = ["ttml", "yrc", "qrc", "lrc"]

    var documentsURL: URL {
        fm.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }

    var musicFolderURL: URL { documentsURL.appendingPathComponent("Music", isDirectory: true) }
    var lyricsFolderURL: URL { documentsURL.appendingPathComponent("Lyrics", isDirectory: true) }
    var coversFolderURL: URL { documentsURL.appendingPathComponent("Covers", isDirectory: true) }
    private var libraryIndexURL: URL { documentsURL.appendingPathComponent("library.json") }
    private var onlineMetaURL: URL { documentsURL.appendingPathComponent("online_meta.json") }

    var allTracks: [Track] {
        var seen = Set<String>()
        var combined: [Track] = []
        for t in (localTracks + subsonicTracks + onlineCachedTracks) {
            if seen.insert(t.id).inserted {
                combined.append(t)
            }
        }
        return combined
    }

    init() {
        ensureDirectories()
        loadIndex()
        loadOnlineMetaIndex()
    }

    func ensureDirectories() {
        for url in [musicFolderURL, lyricsFolderURL, coversFolderURL] {
            if !fm.fileExists(atPath: url.path) {
                try? fm.createDirectory(at: url, withIntermediateDirectories: true)
            }
        }
    }

    func resolveURL(relativePath: String?) -> URL? {
        guard let relativePath, !relativePath.isEmpty else { return nil }
        return documentsURL.appendingPathComponent(relativePath)
    }

    func loadIndex() {
        guard let data = try? Data(contentsOf: libraryIndexURL),
              let saved = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        localTracks = saved.filter { track in
            guard let url = resolveURL(relativePath: track.audioRelativePath) else { return false }
            return fm.fileExists(atPath: url.path)
        }
    }

    func saveIndex() {
        if let data = try? JSONEncoder().encode(localTracks) {
            try? data.write(to: libraryIndexURL, options: .atomic)
        }
    }

    private func loadOnlineMetaIndex() {
        guard let data = try? Data(contentsOf: onlineMetaURL),
              let saved = try? JSONDecoder().decode([Track].self, from: data) else {
            return
        }
        onlineCachedTracks = saved
    }

    func rememberOnlineTrack(_ track: Track) {
        guard track.source == .chksz else { return }
        onlineCachedTracks.removeAll { $0.id == track.id }
        onlineCachedTracks.insert(track, at: 0)
        if onlineCachedTracks.count > 80 {
            onlineCachedTracks = Array(onlineCachedTracks.prefix(80))
        }
        if let data = try? JSONEncoder().encode(onlineCachedTracks) {
            try? data.write(to: onlineMetaURL, options: .atomic)
        }
    }

    func scanDocumentsDirectory() async {
        guard !isScanning else { return }
        isScanning = true
        defer { isScanning = false }

        ensureDirectories()

        var discoveredAudio: [URL] = []
        let rootItems = (try? fm.contentsOfDirectory(at: documentsURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])) ?? []
        for item in rootItems {
            let ext = item.pathExtension.lowercased()
            if Self.audioExtensions.contains(ext) {
                // Move files dropped via 爱思助手 File Sharing into Documents/Music/ cleanly
                let dest = uniqueDestinationURL(in: musicFolderURL, fileName: item.lastPathComponent)
                try? fm.moveItem(at: item, to: dest)
                discoveredAudio.append(dest)
            } else if Self.lyricExtensions.contains(ext) {
                let dest = uniqueDestinationURL(in: lyricsFolderURL, fileName: item.lastPathComponent)
                try? fm.moveItem(at: item, to: dest)
            }
        }

        if let musicItems = try? fm.contentsOfDirectory(at: musicFolderURL, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles]) {
            for item in musicItems where Self.audioExtensions.contains(item.pathExtension.lowercased()) {
                if !discoveredAudio.contains(where: { $0.path == item.path }) {
                    discoveredAudio.append(item)
                }
            }
        }

        let existingByPath = Dictionary(uniqueKeysWithValues: localTracks.compactMap { t -> (String, Track)? in
            guard let rel = t.audioRelativePath else { return nil }
            return (rel, t)
        })

        var nextTracks: [Track] = []
        for audioURL in discoveredAudio.sorted(by: { $0.lastPathComponent.localizedCaseInsensitiveCompare($1.lastPathComponent) == .orderedAscending }) {
            let rel = relativePath(for: audioURL)
            if var existing = existingByPath[rel] {
                if existing.lyricRelativePath == nil {
                    existing.lyricRelativePath = findSidecarLyricRelativePath(for: audioURL)
                }
                nextTracks.append(existing)
            } else {
                let built = await extractTrackMetadata(audioURL: audioURL)
                nextTracks.append(built)
            }
        }

        localTracks = nextTracks
        saveIndex()
        statusMessage = "已扫描本地歌曲 \(localTracks.count) 首"
    }

    func importFiles(urls: [URL]) async -> Track? {
        ensureDirectories()
        var firstImportedAudio: Track?

        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer {
                if accessed { url.stopAccessingSecurityScopedResource() }
            }

            let ext = url.pathExtension.lowercased()
            if Self.audioExtensions.contains(ext) {
                let dest = uniqueDestinationURL(in: musicFolderURL, fileName: url.lastPathComponent)
                if (try? fm.copyItem(at: url, to: dest)) != nil {
                    let track = await extractTrackMetadata(audioURL: dest)
                    localTracks.removeAll { $0.audioRelativePath == track.audioRelativePath }
                    localTracks.insert(track, at: 0)
                    if firstImportedAudio == nil {
                        firstImportedAudio = track
                    }
                }
            } else if Self.lyricExtensions.contains(ext) {
                let dest = uniqueDestinationURL(in: lyricsFolderURL, fileName: url.lastPathComponent)
                if (try? fm.copyItem(at: url, to: dest)) != nil {
                    let baseName = dest.deletingPathExtension().lastPathComponent
                    if let idx = localTracks.firstIndex(where: {
                        guard let aRel = $0.audioRelativePath else { return false }
                        let aBase = URL(fileURLWithPath: aRel).deletingPathExtension().lastPathComponent
                        return aBase.caseInsensitiveCompare(baseName) == .orderedSame ||
                               $0.title.caseInsensitiveCompare(baseName) == .orderedSame
                    }) {
                        localTracks[idx].lyricRelativePath = relativePath(for: dest)
                    }
                }
            }
        }

        await scanDocumentsDirectory()
        return firstImportedAudio
    }

    func deleteLocalTrack(_ track: Track) {
        if let audioURL = resolveURL(relativePath: track.audioRelativePath) {
            try? fm.removeItem(at: audioURL)
        }
        if let coverURL = resolveURL(relativePath: track.coverRelativePath) {
            try? fm.removeItem(at: coverURL)
        }
        localTracks.removeAll { $0.id == track.id }
        saveIndex()
    }

    func attachLyricFile(url: URL, toTrackId trackId: String) -> Bool {
        ensureDirectories()
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        guard let idx = localTracks.firstIndex(where: { $0.id == trackId }) else { return false }
        let audioBase = localTracks[idx].audioRelativePath.map {
            URL(fileURLWithPath: $0).deletingPathExtension().lastPathComponent
        } ?? localTracks[idx].title
        let targetName = "\(audioBase).\(url.pathExtension.lowercased())"
        let dest = lyricsFolderURL.appendingPathComponent(targetName)
        try? fm.removeItem(at: dest)
        guard (try? fm.copyItem(at: url, to: dest)) != nil else { return false }
        localTracks[idx].lyricRelativePath = relativePath(for: dest)
        saveIndex()
        return true
    }

    func loadLyricDocument(for track: Track, settings: AppSettings) async -> LyricDocument {
        if let rel = track.lyricRelativePath,
           let url = resolveURL(relativePath: rel),
           let content = try? String(contentsOf: url, encoding: .utf8) {
            return LyricParser.parseAuto(content, fileExtension: url.pathExtension)
        }

        if let aRel = track.audioRelativePath,
           let aURL = resolveURL(relativePath: aRel),
           let sidecarRel = findSidecarLyricRelativePath(for: aURL),
           let sidecarURL = resolveURL(relativePath: sidecarRel),
           let content = try? String(contentsOf: sidecarURL, encoding: .utf8) {
            return LyricParser.parseAuto(content, fileExtension: sidecarURL.pathExtension)
        }

        if track.source == .subsonic {
            if let remote = await SubsonicService.shared.fetchLyrics(for: track, settings: settings) {
                return remote
            }
        }

        return .empty
    }

    func createDemoTrack() async -> Track? {
        ensureDirectories()
        let audioURL = musicFolderURL.appendingPathComponent("Lumina Demo - 仲夏星海.wav")
        let lyricURL = lyricsFolderURL.appendingPathComponent("Lumina Demo - 仲夏星海.lrc")

        if !fm.fileExists(atPath: audioURL.path) {
            writeWarmAmbientWav(to: audioURL, durationSeconds: 26)
        }

        let demoLrc = """
        [ti:仲夏星海 (Lumina Demo)]
        [ar:Lumina Studio]
        [al:Fluid Echoes]
        [00:00.20]<00:00.20>Lumina <00:01.00>Lyrics <00:01.80>— <00:02.40>欢迎来到<00:03.60>流光声景
        [00:00.20]Welcome to Lumina Lyrics fluid acoustics
        [00:04.40]<00:04.40>夜色<00:05.10>漫过<00:05.90>窗边<00:06.80>微亮<00:07.60>的海岸线
        [00:04.40]Night drifts gently across the glowing shoreline
        [00:08.80]<00:08.80>逐字<00:09.60>呼吸<00:10.50>跟随着<00:11.60>每道<00:12.40>声波起伏
        [00:08.80]Word-by-word glow breathes with every wave
        [00:13.40]<00:13.40>轻点<00:14.20>上方<00:15.10>「律动」<00:16.20>切换<00:17.20>六种歌词动效
        [00:13.40]Tap Rhythm mode above for 6 kinetic lyric presets
        [00:18.40]<00:18.40>通过<00:19.20>爱思助手<00:20.40>文件共享<00:21.60>即可导入<00:22.80>你的无损曲库
        [00:18.40]Drop your lossless music & lyrics anytime via File Sharing
        """
        try? demoLrc.write(to: lyricURL, atomically: true, encoding: .utf8)

        let coverRel = ensureDemoCover(fileName: "demo_cover.png")
        let audioRel = relativePath(for: audioURL)
        let lyricRel = relativePath(for: lyricURL)

        let track = Track(
            id: "demo_lumina_starlight",
            source: .local,
            audioRelativePath: audioRel,
            lyricRelativePath: lyricRel,
            coverRelativePath: coverRel,
            title: "仲夏星海 (演示曲目)",
            artist: "Lumina Studio",
            album: "Fluid Echoes",
            duration: 26,
            formatBadge: "WAV · DEMO"
        )

        localTracks.removeAll { $0.id == track.id }
        localTracks.insert(track, at: 0)
        saveIndex()
        return track
    }

    // MARK: - Private Helpers

    private func relativePath(for url: URL) -> String {
        let docPath = documentsURL.standardizedFileURL.path
        let filePath = url.standardizedFileURL.path
        if filePath.hasPrefix(docPath) {
            var trimmed = String(filePath.dropFirst(docPath.count))
            if trimmed.hasPrefix("/") { trimmed.removeFirst() }
            return trimmed
        }
        return url.lastPathComponent
    }

    private func uniqueDestinationURL(in folder: URL, fileName: String) -> URL {
        let candidate = folder.appendingPathComponent(fileName)
        if !fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        let stem = candidate.deletingPathExtension().lastPathComponent
        let ext = candidate.pathExtension
        var index = 2
        while index < 999 {
            let next = folder.appendingPathComponent("\(stem) (\(index)).\(ext)")
            if !fm.fileExists(atPath: next.path) {
                return next
            }
            index += 1
        }
        return folder.appendingPathComponent("\(UUID().uuidString).\(ext)")
    }

    private func findSidecarLyricRelativePath(for audioURL: URL) -> String? {
        let stem = audioURL.deletingPathExtension().lastPathComponent
        let parent = audioURL.deletingLastPathComponent()

        for ext in Self.lyricExtensions {
            let sameDir = parent.appendingPathComponent("\(stem).\(ext)")
            if fm.fileExists(atPath: sameDir.path) {
                return relativePath(for: sameDir)
            }
            let lyrDir = lyricsFolderURL.appendingPathComponent("\(stem).\(ext)")
            if fm.fileExists(atPath: lyrDir.path) {
                return relativePath(for: lyrDir)
            }
        }
        return nil
    }

    private func extractTrackMetadata(audioURL: URL) async -> Track {
        let asset = AVURLAsset(url: audioURL)
        let fallbackTitle = audioURL.deletingPathExtension().lastPathComponent
        var title = fallbackTitle
        var artist = "未知歌手"
        var album = "未知专辑"
        var coverRel: String?
        var durationSeconds: TimeInterval = 0

        if let dur = try? await asset.load(.duration) {
            let sec = CMTimeGetSeconds(dur)
            if sec.isFinite && sec > 0 {
                durationSeconds = sec
            }
        }

        let trackId = UUID().uuidString
        if let meta = try? await asset.load(.commonMetadata) {
            for item in meta {
                guard let key = item.commonKey else { continue }
                switch key {
                case .commonKeyTitle:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { title = v }
                case .commonKeyArtist:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { artist = v }
                case .commonKeyAlbumName:
                    if let v = try? await item.load(.stringValue), !v.isEmpty { album = v }
                case .commonKeyArtwork:
                    if let data = try? await item.load(.dataValue), UIImage(data: data) != nil {
                        let coverURL = coversFolderURL.appendingPathComponent("\(trackId).jpg")
                        if (try? data.write(to: coverURL)) != nil {
                            coverRel = relativePath(for: coverURL)
                        }
                    }
                default:
                    break
                }
            }
        }

        let ext = audioURL.pathExtension.uppercased()
        return Track(
            id: trackId,
            source: .local,
            audioRelativePath: relativePath(for: audioURL),
            lyricRelativePath: findSidecarLyricRelativePath(for: audioURL),
            coverRelativePath: coverRel,
            title: title,
            artist: artist,
            album: album,
            duration: durationSeconds,
            formatBadge: ext.isEmpty ? "AUDIO" : ext
        )
    }

    private func ensureDemoCover(fileName: String) -> String? {
        let dest = coversFolderURL.appendingPathComponent(fileName)
        if fm.fileExists(atPath: dest.path) {
            return relativePath(for: dest)
        }
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: 512, height: 512))
        let img = renderer.image { ctx in
            let cg = ctx.cgContext
            let colors = [
                UIColor(red: 0.04, green: 0.25, blue: 0.22, alpha: 1).cgColor,
                UIColor(red: 0.06, green: 0.52, blue: 0.44, alpha: 1).cgColor,
                UIColor(red: 0.09, green: 0.16, blue: 0.34, alpha: 1).cgColor
            ] as CFArray
            if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0.0, 0.5, 1.0]) {
                cg.drawLinearGradient(grad, start: .zero, end: CGPoint(x: 512, y: 512), options: [])
            }
            UIColor(red: 0.03, green: 0.90, blue: 0.49, alpha: 0.45).setFill()
            cg.fillEllipse(in: CGRect(x: 116, y: 116, width: 280, height: 280))
        }
        if let png = img.pngData(), (try? png.write(to: dest)) != nil {
            return relativePath(for: dest)
        }
        return nil
    }

    private func writeWarmAmbientWav(to url: URL, durationSeconds: Int) {
        let sampleRate = 22050
        let totalSamples = sampleRate * durationSeconds
        let dataSize = totalSamples * 2
        var data = Data(capacity: 44 + dataSize)

        func appendUInt32(_ v: UInt32) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 4))
        }
        func appendUInt16(_ v: UInt16) {
            var le = v.littleEndian
            data.append(Data(bytes: &le, count: 2))
        }

        data.append(contentsOf: "RIFF".utf8)
        appendUInt32(UInt32(36 + dataSize))
        data.append(contentsOf: "WAVEfmt ".utf8)
        appendUInt32(16)
        appendUInt16(1) // PCM
        appendUInt16(1) // Mono
        appendUInt32(UInt32(sampleRate))
        appendUInt32(UInt32(sampleRate * 2))
        appendUInt16(2)
        appendUInt16(16)
        data.append(contentsOf: "data".utf8)
        appendUInt32(UInt32(dataSize))

        let freqs: [Double] = [220.0, 277.18, 329.63, 440.0]
        for i in 0..<totalSamples {
            let t = Double(i) / Double(sampleRate)
            let envIn = min(1.0, t / 1.5)
            let envOut = min(1.0, Double(durationSeconds) - t)
            let env = max(0.0, min(envIn, envOut)) * (0.65 + 0.35 * sin(2 * .pi * 0.25 * t))
            var sample = 0.0
            for (idx, f) in freqs.enumerated() {
                sample += sin(2.0 * .pi * f * t + Double(idx)) * (0.14 / Double(idx + 1))
            }
            let intSample = Int16(max(-32767, min(32767, sample * env * 22000.0)))
            var le = intSample.littleEndian
            data.append(Data(bytes: &le, count: 2))
        }

        try? data.write(to: url, options: .atomic)
    }
}
