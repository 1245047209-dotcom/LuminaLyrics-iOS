import AVFoundation
import Foundation
import MediaPlayer
import UIKit

@MainActor
final class PlaybackEngine: ObservableObject {
    @Published var settings: AppSettings
    @Published var currentTrack: Track?
    @Published var queue: [Track] = []
    @Published var isPlaying = false
    @Published var currentTime: TimeInterval = 0
    @Published var duration: TimeInterval = 0
    @Published var currentLyrics: LyricDocument = .empty
    @Published var currentPalette: AppPalette = .defaultPalette
    @Published var currentArtwork: UIImage?
    @Published var isResolvingStream = false
    @Published var errorMessage: String?

    private weak var library: LibraryStore?
    private var player: AVPlayer?
    private var timeObserver: Any?
    private var endObserver: NSObjectProtocol?
    private var interruptionObserver: NSObjectProtocol?
    private var routeObserver: NSObjectProtocol?
    private var resolveTask: Task<Void, Never>?
    private var lastSavedTickTime: Date = .distantPast
    private var pendingResumeSeconds: Double?

    var effectiveLyricTime: TimeInterval {
        let totalOffsetSec = Double(settings.lyricOffsetMs + currentLyrics.embeddedOffsetMs) / 1000.0
        return max(0, currentTime + totalOffsetSec)
    }

    init(library: LibraryStore) {
        self.library = library
        self.settings = AppSettings.load()
        self.queue = library.allTracks
        configureAudioSession()
        configureRemoteCommands()
        restoreLastTrackIfAvailable()
    }

    deinit {
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        if let interruptionObserver { NotificationCenter.default.removeObserver(interruptionObserver) }
        if let routeObserver { NotificationCenter.default.removeObserver(routeObserver) }
    }

    // MARK: - Controls

    func playTrack(_ track: Track, inQueue newQueue: [Track]? = nil) {
        if let newQueue, !newQueue.isEmpty {
            queue = newQueue
        } else if !queue.contains(where: { $0.id == track.id }) {
            queue.insert(track, at: 0)
        }

        loadTrack(track, autoPlay: true, resumeAt: nil)
    }

    func togglePlayPause() {
        if currentTrack == nil {
            if let first = queue.first ?? library?.allTracks.first {
                playTrack(first, inQueue: library?.allTracks)
            }
            return
        }

        if player == nil, let track = currentTrack, track.source == .chksz {
            loadTrack(track, autoPlay: true, resumeAt: pendingResumeSeconds)
            return
        }

        if isPlaying {
            player?.pause()
            isPlaying = false
            persistProgress(force: true)
            updateNowPlayingInfo()
        } else {
            try? AVAudioSession.sharedInstance().setActive(true)
            if let resume = pendingResumeSeconds, resume > 0.5, currentTime < 0.2 {
                pendingResumeSeconds = nil
                let target = CMTime(seconds: resume, preferredTimescale: 600)
                player?.seek(to: target) { [weak self] _ in
                    Task { @MainActor in
                        self?.currentTime = resume
                        self?.player?.play()
                        self?.isPlaying = true
                        self?.updateNowPlayingInfo()
                    }
                }
            } else {
                player?.play()
                isPlaying = true
                updateNowPlayingInfo()
            }
        }
    }

    func seek(to seconds: TimeInterval) {
        let clamped = max(0, min(duration > 0 ? duration : seconds, seconds))
        currentTime = clamped
        pendingResumeSeconds = nil
        let target = CMTime(seconds: clamped, preferredTimescale: 600)
        player?.seek(to: target, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                self?.persistProgress(force: true)
                self?.updateNowPlayingInfo()
            }
        }
    }

    func nextTrack() {
        guard !queue.isEmpty else { return }
        if settings.repeatMode == .shuffle, queue.count > 1 {
            let candidates = queue.filter { $0.id != currentTrack?.id }
            if let pick = candidates.randomElement() {
                playTrack(pick)
                return
            }
        }
        guard let cur = currentTrack,
              let idx = queue.firstIndex(where: { $0.id == cur.id }) else {
            if let first = queue.first { playTrack(first) }
            return
        }
        let nextIdx = (idx + 1) % queue.count
        playTrack(queue[nextIdx])
    }

    func previousTrack() {
        if currentTime > 3.0 {
            seek(to: 0)
            return
        }
        guard !queue.isEmpty else { return }
        if settings.repeatMode == .shuffle, queue.count > 1 {
            let candidates = queue.filter { $0.id != currentTrack?.id }
            if let pick = candidates.randomElement() {
                playTrack(pick)
                return
            }
        }
        guard let cur = currentTrack,
              let idx = queue.firstIndex(where: { $0.id == cur.id }) else {
            if let first = queue.first { playTrack(first) }
            return
        }
        let prevIdx = (idx - 1 + queue.count) % queue.count
        playTrack(queue[prevIdx])
    }

    func cycleRepeatMode() {
        let all = RepeatMode.allCases
        if let idx = all.firstIndex(of: settings.repeatMode) {
            settings.repeatMode = all[(idx + 1) % all.count]
            settings.save()
        }
    }

    func toggleFavorite(_ track: Track) {
        if let idx = settings.favoriteTrackIds.firstIndex(of: track.id) {
            settings.favoriteTrackIds.remove(at: idx)
        } else {
            settings.favoriteTrackIds.insert(track.id, at: 0)
        }
        settings.save()
        objectWillChange.send()
    }

    func isFavorite(_ track: Track) -> Bool {
        settings.favoriteTrackIds.contains(track.id)
    }

    func adjustLyricOffset(deltaMs: Int) {
        settings.lyricOffsetMs = max(-10000, min(10000, settings.lyricOffsetMs + deltaMs))
        settings.save()
    }

    func resetLyricOffset() {
        settings.lyricOffsetMs = 0
        settings.save()
    }

    func reloadLyricsForCurrentTrack() {
        guard let track = currentTrack, let library else { return }
        if track.source == .chksz && ChkszPlatform.parse(track.chkszPlatform) == .netEase,
           let songId = track.chkszSongId {
            Task {
                if let doc = await ChkszService.shared.fetchNetEaseLyrics(settings: settings, songId: songId),
                   self.currentTrack?.id == track.id {
                    self.currentLyrics = doc
                }
            }
            return
        }
        Task {
            let doc = await library.loadLyricDocument(for: track, settings: settings)
            if self.currentTrack?.id == track.id {
                self.currentLyrics = doc
            }
        }
    }

    func saveSettings() {
        settings.save()
    }

    // MARK: - Private Loading

    private func restoreLastTrackIfAvailable() {
        guard let lastId = settings.lastTrackId,
              let match = library?.allTracks.first(where: { $0.id == lastId }) else {
            return
        }
        loadTrack(match, autoPlay: false, resumeAt: settings.lastPositionSeconds)
    }

    private func loadTrack(_ track: Track, autoPlay: Bool, resumeAt: Double?) {
        resolveTask?.cancel()
        resolveTask = nil
        cleanupPlayer()
        isResolvingStream = false

        if track.source == .chksz {
            library?.rememberOnlineTrack(track)
            errorMessage = nil
            currentTrack = track
            duration = track.duration
            currentTime = resumeAt ?? 0
            pendingResumeSeconds = autoPlay ? nil : resumeAt
            currentLyrics = .empty
            isPlaying = false

            recordRecent(track.id)
            settings.lastTrackId = track.id
            if autoPlay { settings.lastPositionSeconds = 0 }
            settings.save()

            loadArtworkAndPalette(for: track)
            updateNowPlayingInfo()

            guard autoPlay else { return }

            isResolvingStream = true
            resolveTask = Task { [weak self] in
                guard let self else { return }
                let (resolved, err, _) = await ChkszService.shared.resolveTrack(settings: self.settings, track: track)
                guard !Task.isCancelled, self.currentTrack?.id == track.id else { return }

                self.isResolvingStream = false
                guard let resolved, let streamURL = URL(string: resolved.audioUrl) else {
                    self.errorMessage = err ?? "无法获取在线播放地址"
                    return
                }

                var updated = track
                updated.title = resolved.title
                updated.artist = resolved.artist
                updated.album = resolved.album
                if let cov = resolved.coverUrl, !cov.isEmpty {
                    updated.remoteCoverUrl = cov
                }
                if resolved.duration > 0 {
                    updated.duration = resolved.duration
                    self.duration = resolved.duration
                }
                self.currentTrack = updated
                self.library?.rememberOnlineTrack(updated)

                if updated.remoteCoverUrl != track.remoteCoverUrl {
                    self.loadArtworkAndPalette(for: updated)
                }

                self.startAVPlayer(with: streamURL, track: updated, autoPlay: true, resumeAt: resumeAt)

                if ChkszPlatform.parse(updated.chkszPlatform) == .netEase,
                   let songId = updated.chkszSongId, !songId.isEmpty {
                    if let netEaseLyrics = await ChkszService.shared.fetchNetEaseLyrics(settings: self.settings, songId: songId),
                       self.currentTrack?.id == updated.id {
                        self.currentLyrics = netEaseLyrics
                    }
                } else if let rawLrc = resolved.rawLrc, !rawLrc.isEmpty,
                          self.currentTrack?.id == updated.id {
                    self.currentLyrics = LyricParser.parseAuto(rawLrc)
                }
            }
            return
        }

        let url: URL?
        if track.source == .local {
            url = library?.resolveURL(relativePath: track.audioRelativePath)
        } else {
            url = SubsonicService.shared.streamURL(for: track, settings: settings)
        }

        guard let streamURL = url else {
            errorMessage = "找不到音频文件或服务器配置无效"
            return
        }

        errorMessage = nil
        currentTrack = track
        duration = track.duration
        currentTime = resumeAt ?? 0
        pendingResumeSeconds = autoPlay ? nil : resumeAt
        currentLyrics = .empty

        recordRecent(track.id)
        settings.lastTrackId = track.id
        if autoPlay {
            settings.lastPositionSeconds = 0
        }
        settings.save()

        startAVPlayer(with: streamURL, track: track, autoPlay: autoPlay, resumeAt: resumeAt)
        loadArtworkAndPalette(for: track)
        loadLyricsAsync(for: track)
        updateNowPlayingInfo()
    }

    private func startAVPlayer(with streamURL: URL, track: Track, autoPlay: Bool, resumeAt: Double?) {
        let item = AVPlayerItem(url: streamURL)
        let newPlayer = AVPlayer(playerItem: item)
        self.player = newPlayer

        let interval = CMTime(seconds: 1.0 / 30.0, preferredTimescale: 600)
        timeObserver = newPlayer.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            Task { @MainActor in
                guard let self else { return }
                let sec = CMTimeGetSeconds(time)
                if sec.isFinite && sec >= 0 {
                    self.currentTime = sec
                    if let itemDur = self.player?.currentItem?.duration {
                        let d = CMTimeGetSeconds(itemDur)
                        if d.isFinite && d > 0.5 {
                            self.duration = d
                        }
                    }
                    if Date().timeIntervalSince(self.lastSavedTickTime) >= 4.0 {
                        self.lastSavedTickTime = Date()
                        self.persistProgress(force: false)
                    }
                }
            }
        }

        endObserver = NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: item,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.settings.repeatMode == .one {
                    self.seek(to: 0)
                    self.player?.play()
                    self.isPlaying = true
                } else {
                    self.nextTrack()
                }
            }
        }

        if let resumeAt, resumeAt > 0.5 {
            newPlayer.seek(to: CMTime(seconds: resumeAt, preferredTimescale: 600))
        }

        if autoPlay {
            try? AVAudioSession.sharedInstance().setActive(true)
            newPlayer.play()
            isPlaying = true
        } else {
            isPlaying = false
        }
        updateNowPlayingInfo()
    }

    private func cleanupPlayer() {
        if let timeObserver, let player {
            player.removeTimeObserver(timeObserver)
            self.timeObserver = nil
        }
        if let endObserver {
            NotificationCenter.default.removeObserver(endObserver)
            self.endObserver = nil
        }
        player?.pause()
        player = nil
    }

    private func loadLyricsAsync(for track: Track) {
        guard let library else { return }
        Task {
            let doc = await library.loadLyricDocument(for: track, settings: settings)
            if self.currentTrack?.id == track.id {
                self.currentLyrics = doc
            }
        }
    }

    private func loadArtworkAndPalette(for track: Track) {
        currentArtwork = nil
        currentPalette = .defaultPalette

        if track.source == .local,
           let url = library?.resolveURL(relativePath: track.coverRelativePath),
           let img = UIImage(contentsOfFile: url.path) {
            currentArtwork = img
            currentPalette = ColorExtractor.extractPalette(from: img)
            updateNowPlayingInfo()
            return
        }

        let remoteURL: URL?
        if track.source == .subsonic, let coverId = track.coverArtId {
            remoteURL = SubsonicService.shared.coverArtURL(coverId: coverId, settings: settings, size: 512)
        } else if let raw = track.remoteCoverUrl, let u = URL(string: raw) {
            remoteURL = u
        } else {
            remoteURL = nil
        }

        if let artURL = remoteURL {
            Task {
                if let (data, _) = try? await URLSession.shared.data(from: artURL),
                   let img = UIImage(data: data),
                   self.currentTrack?.id == track.id {
                    self.currentArtwork = img
                    self.currentPalette = ColorExtractor.extractPalette(from: img)
                    self.updateNowPlayingInfo()
                }
            }
        }
    }

    private func recordRecent(_ id: String) {
        settings.recentTrackIds.removeAll { $0 == id }
        settings.recentTrackIds.insert(id, at: 0)
        if settings.recentTrackIds.count > 30 {
            settings.recentTrackIds = Array(settings.recentTrackIds.prefix(30))
        }
    }

    private func persistProgress(force: Bool) {
        guard let track = currentTrack else { return }
        if force || abs(currentTime - settings.lastPositionSeconds) >= 1.5 {
            settings.lastTrackId = track.id
            settings.lastPositionSeconds = currentTime
            settings.save()
        }
    }

    // MARK: - iOS Audio Session & Lock Screen

    private func configureAudioSession() {
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [])
            try session.setActive(true)
        } catch {
        }

        interruptionObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.interruptionNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let typeRaw = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let optionsRaw = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt
            Task { @MainActor in
                guard let self, let typeRaw,
                      let type = AVAudioSession.InterruptionType(rawValue: typeRaw) else { return }
                if type == .began {
                    self.player?.pause()
                    self.isPlaying = false
                    self.updateNowPlayingInfo()
                } else if type == .ended, let optionsRaw {
                    let opts = AVAudioSession.InterruptionOptions(rawValue: optionsRaw)
                    if opts.contains(.shouldResume) {
                        self.player?.play()
                        self.isPlaying = true
                        self.updateNowPlayingInfo()
                    }
                }
            }
        }

        routeObserver = NotificationCenter.default.addObserver(
            forName: AVAudioSession.routeChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] note in
            let reasonRaw = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            Task { @MainActor in
                guard let self, let reasonRaw,
                      let reason = AVAudioSession.RouteChangeReason(rawValue: reasonRaw),
                      reason == .oldDeviceUnavailable else { return }
                self.player?.pause()
                self.isPlaying = false
                self.updateNowPlayingInfo()
            }
        }
    }

    private func configureRemoteCommands() {
        let rc = MPRemoteCommandCenter.shared()
        rc.playCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == false { self?.togglePlayPause() }
            }
            return .success
        }
        rc.pauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in
                if self?.isPlaying == true { self?.togglePlayPause() }
            }
            return .success
        }
        rc.togglePlayPauseCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.togglePlayPause() }
            return .success
        }
        rc.nextTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.nextTrack() }
            return .success
        }
        rc.previousTrackCommand.addTarget { [weak self] _ in
            Task { @MainActor in self?.previousTrack() }
            return .success
        }
        rc.changePlaybackPositionCommand.addTarget { [weak self] event in
            guard let posEvent = event as? MPChangePlaybackPositionCommandEvent else { return .commandFailed }
            Task { @MainActor in self?.seek(to: posEvent.positionTime) }
            return .success
        }
    }

    private func updateNowPlayingInfo() {
        guard let track = currentTrack else {
            MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
            return
        }

        var info: [String: Any] = [
            MPMediaItemPropertyTitle: track.title,
            MPMediaItemPropertyArtist: track.artist,
            MPMediaItemPropertyAlbumTitle: track.album,
            MPMediaItemPropertyPlaybackDuration: max(0, duration),
            MPNowPlayingInfoPropertyElapsedPlaybackTime: max(0, currentTime),
            MPNowPlayingInfoPropertyPlaybackRate: isPlaying ? 1.0 : 0.0
        ]

        if let img = currentArtwork {
            info[MPMediaItemPropertyArtwork] = MPMediaItemArtwork(boundsSize: img.size) { _ in img }
        }

        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }
}
