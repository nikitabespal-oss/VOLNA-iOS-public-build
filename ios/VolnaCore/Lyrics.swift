import Foundation

public struct KaraokeWord: Codable, Equatable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double?
    public init(text: String, start: Double, end: Double? = nil) {
        self.text = text; self.start = start; self.end = end
    }
}

public struct KaraokeSegment: Equatable, Sendable {
    public let text: String
    public let start: Double
    public let end: Double
    public func progress(at time: Double) -> Double {
        guard time.isFinite else { return 0 }
        guard end > start else { return time >= start ? 1 : 0 }
        return min(1, max(0, (time - start) / (end - start)))
    }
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
    public var estimatedWordTiming: Bool { lines.contains { $0.start != nil && $0.words.isEmpty && !$0.text.trimmingCharacters(in: .whitespaces).isEmpty } }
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
        let segments = wordSegments(line: index, duration: duration)
        guard segments.indices.contains(word) else { return 0 }
        return segments[word].progress(at: position + adjustment)
    }

    public func wordSegments(line index: Int, duration: Double) -> [KaraokeSegment] {
        guard lines.indices.contains(index), let begin = lines[index].start, begin.isFinite else { return [] }
        let line = lines[index]
        let next = lines.dropFirst(index + 1).compactMap(\.start).first { $0 > begin }
        let boundary = next ?? (duration.isFinite && duration > begin ? duration : begin + 8)
        if !line.words.isEmpty {
            return line.words.enumerated().map { wordIndex, word in
                let nextWord = wordIndex + 1 < line.words.count ? line.words[wordIndex + 1].start : boundary
                return KaraokeSegment(text: word.text, start: word.start, end: max(word.start, min(word.end ?? nextWord, boundary)))
            }
        }
        // Line-only LRC has no exact vocal alignment. Supply an explicitly labelled approximation.
        let pattern = try! NSRegularExpression(pattern: #"\S+\s*"#)
        let text = line.text as NSString
        let tokens = pattern.matches(in: line.text, range: NSRange(location: 0, length: text.length)).map { text.substring(with: $0.range) }
        guard !tokens.isEmpty, boundary > begin else { return [] }
        let weights = tokens.map { max(1, pow(Double($0.filter { !$0.isWhitespace && !$0.isPunctuation }.count), 0.65)) }
        let total = weights.reduce(0, +)
        // Do not stretch the final word across a long instrumental break.
        let span = min(boundary - begin, max(1.2, total * 0.32))
        var cursor = begin
        return zip(tokens, weights).map { token, weight in
            let start = cursor; cursor += span * weight / total
            return KaraokeSegment(text: token, start: start, end: cursor)
        }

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
                if !text.isEmpty { words.append(KaraokeWord(text: text, start: seconds(match, in: body) + offset, end: index + 1 < wordMatches.count ? seconds(wordMatches[index + 1], in: body) + offset : nil)) }
            }
            let text = wordStamps.stringByReplacingMatches(in: body, range: NSRange(body.startIndex..., in: body), withTemplate: "")
            for match in matches {
                let time = seconds(match, in: line) + offset
                let shift = seconds(match, in: line) - seconds(matches[0], in: line)
                let shiftedWords = words.map { KaraokeWord(text: $0.text, start: $0.start + shift, end: $0.end.map { $0 + shift }) }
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
