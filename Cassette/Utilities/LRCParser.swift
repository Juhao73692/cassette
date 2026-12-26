import Foundation

/// Line-timed LRC. No dependency on the server or its wire models.
nonisolated enum LRCParser {
    struct TimedLine: Equatable, Sendable {
        let milliseconds: Int
        let text: String
    }

    static func parse(_ data: Data, charset: String? = nil, mediaType: String? = nil) -> [TimedLine] {
        // Cassette's local policy. A server hint can be wrong even when decoding succeeds.
        if let encoding = bomEncoding(data) {
            let body = encoding == .utf8 ? data.dropFirst(3) : data
            return String(data: body, encoding: encoding).map(parseLines) ?? []
        }
        var tried = Set<String.Encoding>()
        for name in [charset, mediaType.flatMap(mimeCharset), "UTF-8"].compactMap({ $0 }) {
            guard let encoding = encoding(named: name), tried.insert(encoding).inserted,
                  let text = String(data: data, encoding: encoding) else { continue }
            let lines = parseLines(text)
            if !lines.isEmpty { return lines }
        }
        return []
    }

    private static func parseLines(_ text: String) -> [TimedLine] {
        var offset = 0
        var lines: [TimedLine] = []
        for line in text.split(whereSeparator: \.isNewline) {
            var rest = line.trimmingCharacters(in: .whitespaces)[...]
            var times: [Int] = []
            while rest.first == "[", let end = rest.firstIndex(of: "]") {
                let tag = rest[rest.index(after: rest.startIndex)..<end]
                if tag.hasPrefix("offset:"), let value = Int(tag.dropFirst(7)), Int32(exactly: value) != nil {
                    offset = value
                } else if let time = timestamp(tag) {
                    times.append(time)
                } else {
                    break
                }
                rest = rest[rest.index(after: end)...]
            }
            guard !times.isEmpty else { continue }
            let value = rest.trimmingCharacters(in: .whitespaces)
            guard !value.isEmpty else { continue }
            for time in times { lines.append(TimedLine(milliseconds: time, text: value)) }
        }
        // A positive LRC offset advances lyrics. Fold it into the start times for both seek and tracking.
        return lines.sorted { $0.milliseconds < $1.milliseconds }.map {
            TimedLine(milliseconds: max(0, $0.milliseconds - offset), text: $0.text)
        }
    }

    private static func bomEncoding(_ data: Data) -> String.Encoding? {
        // UTF-32LE and UTF-16LE share the first two signature bytes.
        if data.starts(with: [0xff, 0xfe, 0, 0]) || data.starts(with: [0, 0, 0xfe, 0xff]) { return .utf32 }
        if data.starts(with: [0xff, 0xfe]) || data.starts(with: [0xfe, 0xff]) { return .utf16 }
        if data.starts(with: [0xef, 0xbb, 0xbf]) { return .utf8 }
        return nil
    }

    private static func encoding(named name: String) -> String.Encoding? {
        guard !name.isEmpty, name.utf8.allSatisfy({ (33...126).contains($0) }) else { return nil }
        let cfEncoding = CFStringConvertIANACharSetNameToEncoding(name as CFString)
        guard cfEncoding != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cfEncoding))
    }

    private static func mimeCharset(_ mediaType: String) -> String? {
        // Consume entire quoted parameters so a semicolon inside a label cannot begin a charset.
        guard let start = mediaType.firstIndex(of: ";") else { return nil }
        let type = mediaType[..<start].trimmingCharacters(in: .whitespaces).lowercased()
        guard ["text/plain", "text/lrc", "text/x-lrc", "application/x-lrc"].contains(type) else { return nil }
        var rest = mediaType[start...]
        let parameter = #/;[ \t]*(?:([^=; \t]+)[ \t]*=[ \t]*(?:"((?:[^"\\]|\\.)*)"|([^; \t"]+))[ \t]*)?/#
        while let field = rest.prefixMatch(of: parameter) {
            if field.1?.lowercased() == "charset" {
                if let quoted = field.2 {
                    return String(quoted).replacing(/\\(.)/) { String($0.1) }
                }
                return field.3.map(String.init)
            }
            rest = rest[field.range.upperBound...]
        }
        return nil
    }

    private static func timestamp(_ tag: Substring) -> Int? {
        guard let match = tag.wholeMatch(of: /([0-9]{1,5}):([0-5][0-9])(?:\.([0-9]{1,3}))?/),
              let minutes = Int(match.1), let seconds = Int(match.2) else { return nil }
        let fraction = String(match.3 ?? "") + "000"
        return (minutes * 60 + seconds) * 1000 + (Int(fraction.prefix(3)) ?? 0)
    }
}
