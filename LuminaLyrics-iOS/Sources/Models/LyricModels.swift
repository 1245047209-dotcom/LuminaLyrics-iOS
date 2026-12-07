import Foundation
import SwiftUI

enum LyricSourceType: String, Codable, Hashable {
    case none
    case ttml
    case yrc
    case qrc
    case lrc
}

struct LyricWord: Identifiable, Hashable, Codable {
    let id: UUID
    var startTime: TimeInterval
    var endTime: TimeInterval
    var text: String

    init(id: UUID = UUID(), startTime: TimeInterval, endTime: TimeInterval, text: String) {
        self.id = id
        self.startTime = startTime
        self.endTime = max(startTime, endTime)
        self.text = text
    }

    func progress(at time: TimeInterval) -> Double {
        let dur = endTime - startTime
        guard dur > 0.005 else {
            return time >= startTime ? 1.0 : 0.0
        }
        return min(1.0, max(0.0, (time - startTime) / dur))
    }
}

struct LyricLine: Identifiable, Hashable, Codable {
    let id: UUID
    var startTime: TimeInterval
    var endTime: TimeInterval
    var text: String
    var translation: String?
    var transliteration: String?
    var words: [LyricWord]
    var isBackgroundVocal: Bool

    init(
        id: UUID = UUID(),
        startTime: TimeInterval,
        endTime: TimeInterval,
        text: String,
        translation: String? = nil,
        transliteration: String? = nil,
        words: [LyricWord] = [],
        isBackgroundVocal: Bool = false
    ) {
        self.id = id
        self.startTime = startTime
        self.endTime = max(startTime, endTime)
        self.text = text
        self.translation = translation
        self.transliteration = transliteration
        self.words = words
        self.isBackgroundVocal = isBackgroundVocal
    }

    var hasWordTiming: Bool { !words.isEmpty }

    func lineProgress(at time: TimeInterval) -> Double {
        let dur = endTime - startTime
        guard dur > 0.01 else {
            return time >= startTime ? 1.0 : 0.0
        }
        return min(1.0, max(0.0, (time - startTime) / dur))
    }
}

struct LyricDocument: Equatable {
    static let empty = LyricDocument(lines: [], sourceType: .none, isSynced: false, embeddedOffsetMs: 0)

    var lines: [LyricLine]
    var sourceType: LyricSourceType
    var isSynced: Bool
    var embeddedOffsetMs: Int

    var hasWordTiming: Bool { lines.contains { $0.hasWordTiming } }
    var hasTranslation: Bool { lines.contains { !($0.translation?.isEmpty ?? true) } }

    func activeLineIndex(at time: TimeInterval) -> Int {
        guard !lines.isEmpty, isSynced else { return -1 }
        if time < lines[0].startTime { return -1 }

        var lo = 0
        var hi = lines.count - 1
        var result = 0
        while lo <= hi {
            let mid = lo + ((hi - lo) >> 1)
            if lines[mid].startTime <= time {
                result = mid
                lo = mid + 1
            } else {
                hi = mid - 1
            }
        }
        return result
    }
}

enum RhythmPreset: String, CaseIterable, Codable, Identifiable {
    case flowGlow = "FlowGlow"
    case cloudSteps = "CloudSteps"
    case confideTilt = "ConfideTilt"
    case dynamicCenter = "DynamicCenter"
    case classicWave = "ClassicWave"
    case minimalFocus = "MinimalFocus"

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .flowGlow: return "流光溢彩"
        case .cloudSteps: return "云阶律动"
        case .confideTilt: return "倾诉微倾"
        case .dynamicCenter: return "灵动居中"
        case .classicWave: return "经典波浪"
        case .minimalFocus: return "极简聚焦"
        }
    }
}

enum RepeatMode: String, CaseIterable, Codable {
    case all
    case one
    case shuffle

    var displayName: String {
        switch self {
        case .all: return "列表循环"
        case .one: return "单曲循环"
        case .shuffle: return "随机播放"
        }
    }

    var systemImage: String {
        switch self {
        case .all: return "repeat"
        case .one: return "repeat.1"
        case .shuffle: return "shuffle"
        }
    }
}

struct RGBColor: Codable, Equatable {
    var r: Double
    var g: Double
    var b: Double

    var swiftUIColor: Color {
        Color(red: r, green: g, blue: b)
    }
}

struct AppPalette: Codable, Equatable {
    var primary: RGBColor
    var secondary: RGBColor
    var accent: RGBColor

    static let defaultPalette = AppPalette(
        primary: RGBColor(r: 0.08, g: 0.34, b: 0.28),
        secondary: RGBColor(r: 0.07, g: 0.14, b: 0.28),
        accent: RGBColor(r: 0.03, g: 0.89, b: 0.48)
    )
}
