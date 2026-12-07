import SwiftUI

struct RhythmLyricsView: View {
    @EnvironmentObject private var playback: PlaybackEngine

    private var currentDoc: LyricDocument { playback.currentLyrics }
    private var activeIndex: Int {
        currentDoc.activeLineIndex(at: playback.effectiveLyricTime)
    }

    var body: some View {
        ZStack {
            if playback.settings.rhythmSparksEnabled {
                SparksCanvas(accent: playback.currentPalette.accent.swiftUIColor, isPlaying: playback.isPlaying)
                    .allowsHitTesting(false)
            }

            if currentDoc.lines.isEmpty {
                VStack(spacing: 10) {
                    Image(systemName: "waveform.path.ecg")
                        .font(.system(size: 36))
                        .foregroundColor(.white.opacity(0.5))
                    Text(playback.currentTrack == nil ? "选择一首歌曲开始体验" : "当前曲目暂无歌词")
                        .font(.headline)
                        .foregroundColor(.white.opacity(0.75))
                }
            } else {
                rhythmStage
            }
        }
        .padding(.horizontal, 20)
    }

    @ViewBuilder
    private var rhythmStage: some View {
        let idx = max(0, activeIndex)
        let prevLine = idx > 0 ? currentDoc.lines[idx - 1] : nil
        let currLine = currentDoc.lines[min(idx, currentDoc.lines.count - 1)]
        let nextLine = idx + 1 < currentDoc.lines.count ? currentDoc.lines[idx + 1] : nil
        let next2Line = idx + 2 < currentDoc.lines.count ? currentDoc.lines[idx + 2] : nil

        let preset = playback.settings.rhythmPreset
        let alignment: HorizontalAlignment = (preset == .cloudSteps || preset == .classicWave) ? .leading : .center
        let textAlignment: TextAlignment = alignment == .leading ? .leading : .center

        VStack(alignment: alignment, spacing: preset == .minimalFocus ? 18 : 14) {
            Spacer()

            if let prevLine, preset != .minimalFocus {
                Text(prevLine.text)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundColor(.white.opacity(0.32))
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(2)
                    .offset(x: preset == .cloudSteps ? -8 : 0)
            }

            KineticActiveLineView(
                line: currLine,
                time: playback.effectiveLyricTime,
                fontSize: CGFloat(playback.settings.lyricFontSize + (preset == .minimalFocus ? 6 : 3)),
                accent: playback.currentPalette.accent.swiftUIColor,
                enableGlow: playback.settings.enableLyricGlow || preset == .flowGlow,
                showTranslation: playback.settings.showTranslation,
                alignment: textAlignment
            )
            .rotationEffect(.degrees(preset == .confideTilt ? -1.4 : 0))
            .scaleEffect(preset == .dynamicCenter ? 1.03 : 1.0)
            .animation(.spring(response: 0.38, dampingFraction: 0.78), value: currLine.id)

            if let nextLine, preset != .minimalFocus {
                Text(nextLine.text)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundColor(.white.opacity(0.45))
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(2)
                    .offset(x: preset == .cloudSteps ? 14 : 0)
            }

            if let next2Line, preset == .flowGlow || preset == .classicWave {
                Text(next2Line.text)
                    .font(.system(size: 15, weight: .regular))
                    .foregroundColor(.white.opacity(0.24))
                    .multilineTextAlignment(textAlignment)
                    .lineLimit(1)
            }

            Spacer()

            // Preset pill bar
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RhythmPreset.allCases) { p in
                        let selected = playback.settings.rhythmPreset == p
                        Button {
                            playback.settings.rhythmPreset = p
                            playback.saveSettings()
                        } label: {
                            Text(p.displayName)
                                .font(.caption.weight(selected ? .bold : .medium))
                                .foregroundColor(selected ? .black : .white.opacity(0.82))
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(selected ? playback.currentPalette.accent.swiftUIColor : Color.white.opacity(0.12))
                                .clipShape(Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 4)
            }
        }
    }
}

struct KineticActiveLineView: View {
    let line: LyricLine
    let time: TimeInterval
    let fontSize: CGFloat
    let accent: Color
    let enableGlow: Bool
    let showTranslation: Bool
    let alignment: TextAlignment

    private var fillProgress: Double {
        if line.hasWordTiming {
            let totalChars = max(1, line.words.reduce(0) { $0 + max(1, $1.text.count) })
            var doneChars = 0.0
            for w in line.words {
                let len = Double(max(1, w.text.count))
                doneChars += len * w.progress(at: time)
            }
            return min(1.0, max(0.0, doneChars / Double(totalChars)))
        }
        return line.lineProgress(at: time)
    }

    var body: some View {
        VStack(alignment: alignment == .leading ? .leading : .center, spacing: 8) {
            ZStack(alignment: alignment == .leading ? .leading : .center) {
                Text(line.text)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundColor(.white.opacity(0.32))
                    .multilineTextAlignment(alignment)

                Text(line.text)
                    .font(.system(size: fontSize, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .multilineTextAlignment(alignment)
                    .mask(
                        GeometryReader { geo in
                            let p = fillProgress
                            LinearGradient(
                                stops: [
                                    .init(color: .white, location: 0),
                                    .init(color: .white, location: max(0, p - 0.04)),
                                    .init(color: .clear, location: min(1, p + 0.04)),
                                    .init(color: .clear, location: 1)
                                ],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                            .frame(width: geo.size.width, height: geo.size.height)
                        }
                    )
                    .shadow(color: enableGlow ? accent.opacity(0.55) : .clear, radius: 14, y: 2)
            }

            if showTranslation, let trans = line.translation, !trans.isEmpty {
                Text(trans)
                    .font(.system(size: max(13, fontSize * 0.56), weight: .medium))
                    .foregroundColor(.white.opacity(0.74))
                    .multilineTextAlignment(alignment)
            }
        }
    }
}

private struct SparksCanvas: View {
    let accent: Color
    let isPlaying: Bool

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30.0)) { timeline in
            let t = timeline.date.timeIntervalSinceReferenceDate
            Canvas { context, size in
                let count = 20
                for i in 0..<count {
                    let seed = Double(i) * 1.6180339
                    let speed = isPlaying ? (0.07 + Double(i % 4) * 0.025) : 0.02
                    let progress = (t * speed + seed).truncatingRemainder(dividingBy: 1.0)
                    let xNorm = (sin(seed * 9.3 + progress * 3.0) * 0.08) + ((seed * 37.0).truncatingRemainder(dividingBy: 1.0))
                    let x = CGFloat(xNorm) * size.width
                    let y = CGFloat(1.0 - progress) * size.height
                    let r = CGFloat(1.8 + Double(i % 3) * 1.4)
                    let alpha = sin(progress * .pi) * (isPlaying ? 0.55 : 0.25)

                    let rect = CGRect(x: x - r, y: y - r, width: r * 2, height: r * 2)
                    context.fill(Path(ellipseIn: rect), with: .color(accent.opacity(alpha)))
                }
            }
        }
    }
}
