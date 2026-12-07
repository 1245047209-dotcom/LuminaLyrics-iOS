import Foundation

enum LyricParser {
    static func parseAuto(_ content: String, fileExtension: String? = nil) -> LyricDocument {
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return .empty }

        let ext = (fileExtension ?? "").lowercased()
        if ext == "ttml" || ext == "xml" || trimmed.hasPrefix("<tt") || trimmed.contains("<tt ") {
            let doc = parseTTML(trimmed)
            if !doc.lines.isEmpty { return doc }
        }
        if ext == "yrc" || isLikelyYRC(trimmed) {
            let doc = parseYRC(trimmed)
            if !doc.lines.isEmpty { return doc }
        }
        if ext == "qrc" || isLikelyQRC(trimmed) {
            let doc = parseQRC(trimmed)
            if !doc.lines.isEmpty { return doc }
        }
        return parseLRC(trimmed)
    }

    // MARK: - LRC & Enhanced LRC

    private static let lineTimeRegex = try! NSRegularExpression(pattern: #"\[(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?\]"#)
    private static let wordTimeRegex = try! NSRegularExpression(pattern: #"<(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?>"#)
    private static let offsetRegex = try! NSRegularExpression(pattern: #"\[offset:\s*([+-]?\d+)\s*\]"#, options: .caseInsensitive)
    private static let metadataTagRegex = try! NSRegularExpression(pattern: #"^\[[a-zA-Z]+:.*\]$"#)

    static func parseLRC(_ content: String) -> LyricDocument {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        let rawLines = normalized.components(separatedBy: "\n")

        var offsetMs = 0
        var entries: [(time: TimeInterval, text: String, words: [LyricWord])] = []
        var plainLines: [String] = []

        for raw in rawLines {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }

            let ns = trimmed as NSString
            let fullRange = NSRange(location: 0, length: ns.length)

            if let offMatch = offsetRegex.firstMatch(in: trimmed, range: fullRange),
               offMatch.numberOfRanges > 1,
               let parsed = Int(ns.substring(with: offMatch.range(at: 1))) {
                offsetMs = parsed
                continue
            }

            let matches = lineTimeRegex.matches(in: trimmed, range: fullRange)
            if matches.isEmpty {
                if metadataTagRegex.firstMatch(in: trimmed, range: fullRange) == nil {
                    plainLines.append(trimmed)
                }
                continue
            }

            guard let lastMatch = matches.last else { continue }
            let bodyStart = lastMatch.range.location + lastMatch.range.length
            let body = ns.substring(from: bodyStart).trimmingCharacters(in: .whitespaces)
            guard !body.isEmpty else { continue }

            for m in matches {
                let minStr = ns.substring(with: m.range(at: 1))
                let secStr = ns.substring(with: m.range(at: 2))
                let fracStr = m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : nil
                let lineStart = parseTimestamp(min: minStr, sec: secStr, frac: fracStr)
                let (plainText, words) = parseEnhancedWords(body: body, lineStart: lineStart)
                if !plainText.trimmingCharacters(in: .whitespaces).isEmpty {
                    entries.append((lineStart, plainText, words))
                }
            }
        }

        if entries.isEmpty {
            guard !plainLines.isEmpty else { return .empty }
            let lines = plainLines.map { LyricLine(startTime: 0, endTime: 0, text: $0) }
            return LyricDocument(lines: lines, sourceType: .lrc, isSynced: false, embeddedOffsetMs: offsetMs)
        }

        entries.sort { $0.time < $1.time }

        var merged: [LyricLine] = []
        for entry in entries {
            if let lastIdx = merged.indices.last,
               abs(entry.time - merged[lastIdx].startTime) <= 0.035,
               entry.words.isEmpty {
                if merged[lastIdx].translation == nil {
                    merged[lastIdx].translation = entry.text
                    continue
                } else if merged[lastIdx].transliteration == nil {
                    merged[lastIdx].transliteration = entry.text
                    continue
                }
            }
            merged.append(LyricLine(startTime: entry.time, endTime: entry.time + 5.0, text: entry.text, words: entry.words))
        }

        for i in merged.indices {
            let nextStart = i + 1 < merged.count ? merged[i + 1].startTime : merged[i].startTime + 5.0
            if let lastWordEnd = merged[i].words.last?.endTime, lastWordEnd > merged[i].startTime {
                merged[i].endTime = lastWordEnd
            } else {
                let maxEnd = merged[i].startTime + 8.0
                merged[i].endTime = (nextStart > merged[i].startTime && nextStart < maxEnd) ? nextStart : maxEnd
            }
        }

        return LyricDocument(lines: merged, sourceType: .lrc, isSynced: true, embeddedOffsetMs: offsetMs)
    }

    private static func parseEnhancedWords(body: String, lineStart: TimeInterval) -> (String, [LyricWord]) {
        let ns = body as NSString
        let matches = wordTimeRegex.matches(in: body, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else {
            return (body.trimmingCharacters(in: .whitespaces), [])
        }

        var words: [LyricWord] = []
        var fullText = ""

        for i in matches.indices {
            let m = matches[i]
            let wStart = parseTimestamp(
                min: ns.substring(with: m.range(at: 1)),
                sec: ns.substring(with: m.range(at: 2)),
                frac: m.range(at: 3).location != NSNotFound ? ns.substring(with: m.range(at: 3)) : nil
            )
            let tokenStart = m.range.location + m.range.length
            let tokenEnd = i + 1 < matches.count ? matches[i + 1].range.location : ns.length
            let wordText = tokenEnd > tokenStart ? ns.substring(with: NSRange(location: tokenStart, length: tokenEnd - tokenStart)) : ""
            guard !wordText.isEmpty else { continue }

            let wEnd: TimeInterval
            if i + 1 < matches.count {
                let nm = matches[i + 1]
                wEnd = parseTimestamp(
                    min: ns.substring(with: nm.range(at: 1)),
                    sec: ns.substring(with: nm.range(at: 2)),
                    frac: nm.range(at: 3).location != NSNotFound ? ns.substring(with: nm.range(at: 3)) : nil
                )
            } else {
                wEnd = max(wStart, lineStart) + 0.45
            }

            fullText += wordText
            words.append(LyricWord(startTime: wStart, endTime: max(wStart + 0.05, wEnd), text: wordText))
        }

        return (fullText.trimmingCharacters(in: .whitespaces), words)
    }

    private static func parseTimestamp(min: String, sec: String, frac: String?) -> TimeInterval {
        let m = Double(min) ?? 0
        let s = Double(sec) ?? 0
        var ms = 0.0
        if let frac, !frac.isEmpty {
            let val = Double(frac) ?? 0
            switch frac.count {
            case 1: ms = val * 0.1
            case 2: ms = val * 0.01
            default: ms = val * 0.001
            }
        }
        return m * 60.0 + s + ms
    }

    // MARK: - YRC (NetEase Word-by-Word)

    private static let yrcLineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
    private static let yrcWordRegex = try! NSRegularExpression(pattern: #"\((\d+),(\d+),\d+\)([^\(]*)"#)

    private static func isLikelyYRC(_ text: String) -> Bool {
        text.contains("](") && yrcLineRegex.firstMatch(in: text, range: NSRange(location: 0, length: min(400, (text as NSString).length))) != nil
    }

    static func parseYRC(_ content: String) -> LyricDocument {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricLine] = []

        for raw in normalized.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            guard let m = yrcLineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { continue }

            let startMs = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: m.range(at: 2))) ?? 0
            let body = ns.substring(with: m.range(at: 3))
            let bNs = body as NSString
            let wMatches = yrcWordRegex.matches(in: body, range: NSRange(location: 0, length: bNs.length))

            var words: [LyricWord] = []
            var fullText = ""
            for wm in wMatches {
                let ws = (Double(bNs.substring(with: wm.range(at: 1))) ?? 0) / 1000.0
                let wd = (Double(bNs.substring(with: wm.range(at: 2))) ?? 0) / 1000.0
                let wText = bNs.substring(with: wm.range(at: 3))
                guard !wText.isEmpty else { continue }
                fullText += wText
                words.append(LyricWord(startTime: ws, endTime: ws + max(0.04, wd), text: wText))
            }

            let lineText = fullText.isEmpty ? body.trimmingCharacters(in: .whitespaces) : fullText
            guard !lineText.isEmpty else { continue }
            let startSec = startMs / 1000.0
            let endSec = (startMs + max(400, durMs)) / 1000.0
            lines.append(LyricLine(startTime: startSec, endTime: endSec, text: lineText, words: words))
        }

        lines.sort { $0.startTime < $1.startTime }
        return LyricDocument(lines: lines, sourceType: .yrc, isSynced: !lines.isEmpty, embeddedOffsetMs: 0)
    }

    // MARK: - QRC (QQ Music Word-by-Word)

    private static let qrcLineRegex = try! NSRegularExpression(pattern: #"^\[(\d+),(\d+)\](.*)$"#)
    private static let qrcWordRegex = try! NSRegularExpression(pattern: #"([^\(\[\n]+)\((\d+),(\d+)\)"#)

    private static func isLikelyQRC(_ text: String) -> Bool {
        let ns = text as NSString
        return qrcWordRegex.firstMatch(in: text, range: NSRange(location: 0, length: min(600, ns.length))) != nil
    }

    static func parseQRC(_ content: String) -> LyricDocument {
        let normalized = content.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        var lines: [LyricLine] = []

        for raw in normalized.components(separatedBy: "\n") {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            let ns = trimmed as NSString
            guard let m = qrcLineRegex.firstMatch(in: trimmed, range: NSRange(location: 0, length: ns.length)) else { continue }

            let startMs = Double(ns.substring(with: m.range(at: 1))) ?? 0
            let durMs = Double(ns.substring(with: m.range(at: 2))) ?? 0
            let body = ns.substring(with: m.range(at: 3))
            let bNs = body as NSString
            let wMatches = qrcWordRegex.matches(in: body, range: NSRange(location: 0, length: bNs.length))

            var words: [LyricWord] = []
            var fullText = ""
            for wm in wMatches {
                let wText = bNs.substring(with: wm.range(at: 1))
                let ws = (Double(bNs.substring(with: wm.range(at: 2))) ?? 0) / 1000.0
                let wd = (Double(bNs.substring(with: wm.range(at: 3))) ?? 0) / 1000.0
                guard !wText.isEmpty else { continue }
                fullText += wText
                words.append(LyricWord(startTime: ws, endTime: ws + max(0.04, wd), text: wText))
            }

            let lineText = fullText.isEmpty ? body.trimmingCharacters(in: .whitespaces) : fullText
            guard !lineText.isEmpty else { continue }
            let startSec = startMs / 1000.0
            let endSec = (startMs + max(400, durMs)) / 1000.0
            lines.append(LyricLine(startTime: startSec, endTime: endSec, text: lineText, words: words))
        }

        lines.sort { $0.startTime < $1.startTime }
        return LyricDocument(lines: lines, sourceType: .qrc, isSynced: !lines.isEmpty, embeddedOffsetMs: 0)
    }

    // MARK: - TTML (AMLL Word-by-Word & Bilingual)

    static func parseTTML(_ content: String) -> LyricDocument {
        guard let data = content.data(using: .utf8) else { return .empty }
        let delegate = TTMLXMLDelegate()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        let lines = delegate.lines.sorted { $0.startTime < $1.startTime }
        return LyricDocument(lines: lines, sourceType: .ttml, isSynced: !lines.isEmpty, embeddedOffsetMs: 0)
    }

    private final class TTMLXMLDelegate: NSObject, XMLParserDelegate {
        var lines: [LyricLine] = []

        private var inP = false
        private var pStart: TimeInterval = 0
        private var pEnd: TimeInterval = 0
        private var pText = ""
        private var pTranslation: String?
        private var pIsBg = false
        private var pWords: [LyricWord] = []

        private var inSpan = false
        private var spanRole: String?
        private var spanStart: TimeInterval = 0
        private var spanEnd: TimeInterval = 0
        private var spanText = ""

        func parser(_ parser: XMLParser, didStartElement elementName: String, namespaceURI: String?, qualifiedName qName: String?, attributes attributeDict: [String: String] = [:]) {
            let local = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
            if local == "p" {
                inP = true
                pStart = parseTTMLTime(attributeDict["begin"]) ?? 0
                pEnd = parseTTMLTime(attributeDict["end"]) ?? (pStart + 4.0)
                pText = ""
                pTranslation = nil
                pWords = []
                let role = attributeDict["ttm:role"] ?? attributeDict["role"] ?? ""
                pIsBg = role.contains("x-bg")
            } else if local == "span", inP {
                inSpan = true
                spanRole = attributeDict["ttm:role"] ?? attributeDict["role"]
                spanStart = parseTTMLTime(attributeDict["begin"]) ?? pStart
                spanEnd = parseTTMLTime(attributeDict["end"]) ?? (spanStart + 0.3)
                spanText = ""
            }
        }

        func parser(_ parser: XMLParser, foundCharacters string: String) {
            if inSpan {
                spanText += string
            } else if inP {
                pText += string
            }
        }

        func parser(_ parser: XMLParser, didEndElement elementName: String, namespaceURI: String?, qualifiedName qName: String?) {
            let local = elementName.components(separatedBy: ":").last?.lowercased() ?? elementName.lowercased()
            if local == "span", inSpan {
                inSpan = false
                if spanRole == "x-translation" {
                    pTranslation = (pTranslation ?? "") + spanText.trimmingCharacters(in: .whitespacesAndNewlines)
                } else if spanRole != "x-roman" {
                    pText += spanText
                    if !spanText.isEmpty {
                        pWords.append(LyricWord(startTime: spanStart, endTime: max(spanStart + 0.04, spanEnd), text: spanText))
                    }
                }
                spanText = ""
                spanRole = nil
            } else if local == "p", inP {
                inP = false
                let clean = pText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !clean.isEmpty {
                    lines.append(LyricLine(
                        startTime: pStart,
                        endTime: max(pStart + 0.4, pEnd),
                        text: clean,
                        translation: pTranslation?.isEmpty == true ? nil : pTranslation,
                        words: pWords,
                        isBackgroundVocal: pIsBg
                    ))
                }
            }
        }

        private func parseTTMLTime(_ raw: String?) -> TimeInterval? {
            guard let raw = raw?.trimmingCharacters(in: .whitespaces), !raw.isEmpty else { return nil }
            if raw.hasSuffix("s") {
                return Double(raw.dropLast())
            }
            let parts = raw.components(separatedBy: ":")
            if parts.count == 3 {
                let h = Double(parts[0]) ?? 0
                let m = Double(parts[1]) ?? 0
                let s = Double(parts[2]) ?? 0
                return h * 3600 + m * 60 + s
            } else if parts.count == 2 {
                let m = Double(parts[0]) ?? 0
                let s = Double(parts[1]) ?? 0
                return m * 60 + s
            }
            return Double(raw)
        }
    }
}
