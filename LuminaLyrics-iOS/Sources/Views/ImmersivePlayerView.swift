import SwiftUI

enum PlayerTabMode: String, CaseIterable {
    case lyrics = "歌词"
    case rhythm = "律动"
    case queue = "队列"
}

struct ImmersivePlayerView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: PlaybackEngine
    @EnvironmentObject private var library: LibraryStore

    @State private var tab: PlayerTabMode = .lyrics
    @State private var isDraggingSlider = false
    @State private var dragSeconds: Double = 0
    @State private var manualScrollPausedUntil: Date = .distantPast
    @State private var showOffsetBar = false

    private var displayedTime: TimeInterval {
        isDraggingSlider ? dragSeconds : playback.currentTime
    }

    var body: some View {
        ZStack {
            FluidBackgroundView(palette: playback.currentPalette, isPlaying: playback.isPlaying)

            VStack(spacing: 12) {
                topBar
                trackHeaderCard

                if playback.isResolvingStream {
                    HStack(spacing: 8) {
                        ProgressView().scaleEffect(0.85)
                        Text("正在解析在线音源...")
                            .font(.caption)
                            .foregroundColor(.white.opacity(0.85))
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 6)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                } else if let err = playback.errorMessage {
                    Text(err)
                        .font(.caption)
                        .foregroundColor(.orange)
                        .padding(.horizontal, 16)
                }

                Group {
                    switch tab {
                    case .lyrics:
                        scrollingLyricsView
                    case .rhythm:
                        RhythmLyricsView()
                    case .queue:
                        queueListView
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if showOffsetBar {
                    offsetAdjustBar
                }

                transportControls
            }
            .padding(.top, 8)
            .padding(.bottom, 18)
        }
    }

    private var topBar: some View {
        HStack {
            Button {
                dismiss()
            } label: {
                Image(systemName: "chevron.down")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundColor(.white.opacity(0.88))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }

            Spacer()

            HStack(spacing: 4) {
                ForEach(PlayerTabMode.allCases, id: \.self) { m in
                    let active = tab == m
                    Button {
                        withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                            tab = m
                        }
                    } label: {
                        Text(m.rawValue)
                            .font(.subheadline.weight(active ? .semibold : .regular))
                            .foregroundColor(active ? .white : .white.opacity(0.65))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(active ? Color.white.opacity(0.2) : Color.clear)
                            .clipShape(Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(3)
            .background(Color.white.opacity(0.09))
            .clipShape(Capsule())

            Spacer()

            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showOffsetBar.toggle()
                }
            } label: {
                Image(systemName: "slider.horizontal.3")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundColor(showOffsetBar ? playback.currentPalette.accent.swiftUIColor : .white.opacity(0.85))
                    .frame(width: 36, height: 36)
                    .background(Color.white.opacity(0.1))
                    .clipShape(Circle())
            }
        }
        .padding(.horizontal, 18)
    }

    private var trackHeaderCard: some View {
        HStack(spacing: 14) {
            ArtworkImageView(track: playback.currentTrack, size: 62, cornerRadius: 12)

            VStack(alignment: .leading, spacing: 3) {
                Text(playback.currentTrack?.title ?? "未在播放")
                    .font(.headline.weight(.bold))
                    .foregroundColor(.white)
                    .lineLimit(1)

                Text(playback.currentTrack?.artist ?? "LuminaLyrics")
                    .font(.subheadline)
                    .foregroundColor(.white.opacity(0.7))
                    .lineLimit(1)
            }

            Spacer()

            if let track = playback.currentTrack {
                Button {
                    playback.toggleFavorite(track)
                } label: {
                    Image(systemName: playback.isFavorite(track) ? "heart.fill" : "heart")
                        .font(.system(size: 20))
                        .foregroundColor(playback.isFavorite(track) ? .pink : .white.opacity(0.75))
                        .padding(8)
                }
            }
        }
        .padding(.horizontal, 20)
        .padding(.top, 4)
    }

    private var scrollingLyricsView: some View {
        let doc = playback.currentLyrics
        let activeIdx = doc.activeLineIndex(at: playback.effectiveLyricTime)

        return Group {
            if doc.lines.isEmpty {
                VStack(spacing: 10) {
                    Spacer()
                    Image(systemName: "text.quote")
                        .font(.system(size: 36))
                        .foregroundColor(.white.opacity(0.4))
                    Text(playback.currentTrack == nil ? "未选择歌曲" : "暂无时间轴歌词")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.75))
                    Text("在曲库中左滑歌曲可关联本地 .lrc / .ttml / .yrc / .qrc 歌词")
                        .font(.caption)
                        .foregroundColor(.white.opacity(0.5))
                    Spacer()
                }
            } else {
                ScrollViewReader { proxy in
                    ScrollView(showsIndicators: false) {
                        LazyVStack(alignment: .leading, spacing: 20) {
                            Spacer().frame(height: 60)
                            ForEach(Array(doc.lines.enumerated()), id: \.element.id) { index, line in
                                let isActive = index == activeIdx
                                Button {
                                    playback.seek(to: line.startTime)
                                } label: {
                                    VStack(alignment: .leading, spacing: 5) {
                                        if isActive {
                                            KineticActiveLineView(
                                                line: line,
                                                time: playback.effectiveLyricTime,
                                                fontSize: CGFloat(playback.settings.lyricFontSize),
                                                accent: playback.currentPalette.accent.swiftUIColor,
                                                enableGlow: playback.settings.enableLyricGlow,
                                                showTranslation: playback.settings.showTranslation,
                                                alignment: .leading
                                            )
                                        } else {
                                            Text(line.text)
                                                .font(.system(size: max(18, CGFloat(playback.settings.lyricFontSize - 4)), weight: .semibold, design: .rounded))
                                                .foregroundColor(.white.opacity(index < activeIdx ? 0.28 : 0.48))
                                                .multilineTextAlignment(.leading)

                                            if playback.settings.showTranslation, let t = line.translation, !t.isEmpty {
                                                Text(t)
                                                    .font(.subheadline)
                                                    .foregroundColor(.white.opacity(0.32))
                                            }
                                        }
                                    }
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .id(line.id)
                            }
                            Spacer().frame(height: 120)
                        }
                        .padding(.horizontal, 22)
                    }
                    .simultaneousGesture(
                        DragGesture().onChanged { _ in
                            manualScrollPausedUntil = Date().addingTimeInterval(3.5)
                        }
                    )
                    .onChange(of: activeIdx) { newIdx in
                        guard newIdx >= 0, newIdx < doc.lines.count, Date() >= manualScrollPausedUntil else { return }
                        withAnimation(.easeInOut(duration: 0.42)) {
                            proxy.scrollTo(doc.lines[newIdx].id, anchor: .center)
                        }
                    }
                }
            }
        }
    }

    private var queueListView: some View {
        List {
            ForEach(playback.queue) { track in
                TrackRowView(track: track) {
                    playback.playTrack(track)
                }
                .listRowBackground(Color.clear)
                .listRowSeparatorTint(Color.white.opacity(0.08))
            }
        }
        .listStyle(.plain)
        .scrollContentBackground(.hidden)
    }

    private var offsetAdjustBar: some View {
        HStack(spacing: 10) {
            Text("歌词偏移")
                .font(.caption.weight(.medium))
                .foregroundColor(.white.opacity(0.75))

            Button("-0.2s") { playback.adjustLyricOffset(deltaMs: -200) }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())

            Text(String(format: "%+.1fs", Double(playback.settings.lyricOffsetMs) / 1000.0))
                .font(.caption.monospacedDigit().weight(.bold))
                .foregroundColor(playback.currentPalette.accent.swiftUIColor)
                .frame(minWidth: 46)

            Button("+0.2s") { playback.adjustLyricOffset(deltaMs: 200) }
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.white.opacity(0.12))
                .clipShape(Capsule())

            Button("重置") { playback.resetLyricOffset() }
                .font(.caption)
                .foregroundColor(.white.opacity(0.7))
        }
        .foregroundColor(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.ultraThinMaterial)
        .clipShape(Capsule())
    }

    private var transportControls: some View {
        VStack(spacing: 14) {
            VStack(spacing: 4) {
                Slider(
                    value: Binding(
                        get: { displayedTime },
                        set: { val in
                            isDraggingSlider = true
                            dragSeconds = val
                        }
                    ),
                    in: 0...max(1, playback.duration),
                    onEditingChanged: { editing in
                        if !editing {
                            playback.seek(to: dragSeconds)
                            isDraggingSlider = false
                        }
                    }
                )
                .tint(.white)

                HStack {
                    Text(formatTime(displayedTime))
                    Spacer()
                    Text(formatTime(playback.duration))
                }
                .font(.caption.monospacedDigit())
                .foregroundColor(.white.opacity(0.65))
            }
            .padding(.horizontal, 22)

            HStack(spacing: 28) {
                Button {
                    playback.cycleRepeatMode()
                } label: {
                    Image(systemName: playback.settings.repeatMode.systemImage)
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(.white.opacity(0.8))
                }

                Button {
                    playback.previousTrack()
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(.white)
                }

                Button {
                    playback.togglePlayPause()
                } label: {
                    Image(systemName: playback.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                        .font(.system(size: 62))
                        .foregroundColor(.white)
                }

                Button {
                    playback.nextTrack()
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.system(size: 26, weight: .semibold))
                        .foregroundColor(.white)
                }

                Button {
                    tab = .queue
                } label: {
                    Image(systemName: "list.bullet")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundColor(tab == .queue ? playback.currentPalette.accent.swiftUIColor : .white.opacity(0.8))
                }
            }
        }
    }

    private func formatTime(_ sec: TimeInterval) -> String {
        guard sec.isFinite, sec >= 0 else { return "00:00" }
        let total = Int(sec.rounded())
        return String(format: "%02d:%02d", total / 60, total % 60)
    }
}
