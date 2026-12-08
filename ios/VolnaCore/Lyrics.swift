import Foundation

public struct KaraokeWord: Codable, Equatable, Sendable {
    public let text: String
    public let start: Double
}

public struct LyricLine: Codable, Identifiable, Equatable, Sendable {
    public let id: Int
    public let text: String
    public let start: Double?
    public let words: [KaraokeWord]
}

public struct LyricsDocument: Codable, Equatable, Sendable {
    public let lines: [LyricLine]
    public var synchronized: Bool { lines.contains { $0.start != nil } }
    public var wordSynchronized: Bool { lines.contains { !$0.words.isEmpty } }
    public var isEmpty: Bool { lines.allSatisfy { $0.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } }

    public func activeIndex(at position: Double, adjustment: Double = 0) -> Int? {
        let time = position + adjustment
        guard time.isFinite else { return nil }
        // Upper-bound lookup also works after seeking backwards and with repeated timestamps.
        var lower = 0, upper = lines.count
        while lower < upper {
            let middle = (lower + upper) / 2
            if let start = lines[middle].start, start <= time { lower = middle + 1 }
            else { upper = middle }
        }
        return lower > 0 ? lower - 1 : nil
    }

    public func wordProgress(line index: Int, word: Int, at position: Double, adjustment: Double = 0, duration: Double) -> Double {
        guard lines.indices.contains(index), lines[index].words.indices.contains(word) else { return 0 }
        let words = lines[index].words
        let begin = words[word].start
        let end: Double
        if words.indices.contains(word + 1) { end = words[word + 1].start }
        else if lines.indices.contains(index + 1), let next = lines[index + 1].start { end = next }
        else { end = max(begin + 0.25, duration) }
        let time = position + adjustment
        guard time.isFinite else { return 0 }
        if end <= begin { return time >= begin ? 1 : 0 }
        return min(1, max(0, (time - begin) / (end - begin)))
    }
}

public enum LyricsParser {
    private static let timePattern = #"(\d{1,3}):(\d{2})(?:[.:](\d{1,3}))?"#
    private static let stamps = try! NSRegularExpression(pattern: #"\["# + timePattern + #"\]"#)
    private static let wordStamps = try! NSRegularExpression(pattern: #"<"# + timePattern + #">"#)
    private static let offsetPattern = try! NSRegularExpression(pattern: #"(?im)^\[offset:([+-]?\d+)\]\s*$"#)
    private static let metadata = try! NSRegularExpression(pattern: #"^\[(?:ar|al|ti|au|by|re|ve|length|offset):.*\]$"#, options: .caseInsensitive)

    public static func parse(_ raw: String) -> LyricsDocument {
        let source = raw.replacingOccurrences(of: "\u{FEFF}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
        let range = NSRange(source.startIndex..., in: source)
        let offset: Double = offsetPattern.firstMatch(in: source, range: range).flatMap {
            Range($0.range(at: 1), in: source).flatMap { Double(source[$0]) }
        }.map { $0 / 1000 } ?? 0
        var timed: [(time: Double, text: String, words: [KaraokeWord], order: Int)] = []
        var plain: [String] = []
        for rawLine in source.components(separatedBy: .newlines) {
            let line = rawLine.trimmingCharacters(in: .whitespaces)
            let whole = NSRange(line.startIndex..., in: line)
            if metadata.firstMatch(in: line, range: whole) != nil { continue }
            let matches = stamps.matches(in: line, range: whole)
            if matches.isEmpty {
                if !line.isEmpty { plain.append(line) }
                continue
            }
            guard let last = matches.last, let bodyRange = Range(NSRange(location: NSMaxRange(last.range), length: (line as NSString).length - NSMaxRange(last.range)), in: line) else { continue }
            let body = String(line[bodyRange])
            let wordMatches = wordStamps.matches(in: body, range: NSRange(body.startIndex..., in: body))
            var words: [KaraokeWord] = []
            for (index, match) in wordMatches.enumerated() {
                let begin = NSMaxRange(match.range)
                let end = index + 1 < wordMatches.count ? wordMatches[index + 1].range.location : (body as NSString).length
                let text = (body as NSString).substring(with: NSRange(location: begin, length: end - begin))
                if !text.isEmpty { words.append(KaraokeWord(text: text, start: seconds(match, in: body) + offset)) }
            }
            let text = wordStamps.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body), withTemplate: "")
            for match in matches {
                let time = seconds(match, in: line) + offset
                let shift = seconds(match, in: line) - seconds(matches[0], in: line)
                let shiftedWords = words.map { KaraokeWord(text: $0.text, start: $0.start + shift) }
                // Discard malformed word timing; keep honest line-level synchronization.
                let valid = zip(shiftedWords, shiftedWords.dropFirst()).allSatisfy { $0.0.start <= $0.1.start }
                timed.append((time, text, valid ? shiftedWords : [], timed.count))
            }
        }
        if timed.isEmpty {
            return LyricsDocument(lines: plain.enumerated().map { LyricLine(id: $0.offset, text: $0.element, start: nil, words: []) })
        }
        let ordered = timed.sorted { $0.time == $1.time ? $0.order < $1.order : $0.time < $1.time }
        return LyricsDocument(lines: ordered.enumerated().map { LyricLine(id: $0.offset, text: $0.element.text, start: $0.element.time, words: $0.element.words) })
    }

    private static func seconds(_ match: NSTextCheckingResult, in text: String) -> Double {
        let ns = text as NSString
        let minutes = Double(ns.substring(with: match.range(at: 1))) ?? 0
        let seconds = Double(ns.substring(with: match.range(at: 2))) ?? 0
        let fraction: Double
        if match.range(at: 3).location != NSNotFound {
            let digits = ns.substring(with: match.range(at: 3))
            fraction = (Double(digits) ?? 0) / pow(10, Double(digits.count))
        } else { fraction = 0 }
        return minutes * 60 + seconds + fraction
    }
}
