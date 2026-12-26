import Foundation
import Testing
@testable import Cassette

struct RawLyricsTests {
    @Test func parsesTimedUTF8AndAppliesOffset() {
        let data = Data("\u{feff}[ti:Demo]\r\n[00:02.125][00:01.2]测试\r\n[00:00.04]A\r\n[offset:+100]".utf8)
        #expect(LRCParser.parse(data) == [
            .init(milliseconds: 0, text: "A"),
            .init(milliseconds: 1100, text: "测试"),
            .init(milliseconds: 2025, text: "测试")
        ])
    }

    @Test func skipsInvalidInput() {
        #expect(LRCParser.parse(Data([0xff])).isEmpty)
        #expect(LRCParser.parse(Data("[ti:Demo]\n[00:89.1]bad\n[00:03]  \nplain".utf8)).isEmpty)
        #expect(LRCParser.parse(Data("[offset:-25]\n[01:03]valid".utf8)) == [.init(milliseconds: 63025, text: "valid")])
    }

    @Test func usesCharsetHintForAmbiguousText() {
        let data = Data("[00:01.00]".utf8) + Data([0xc2, 0xa9])
        #expect(LRCParser.parse(data).first?.text == "©")
        #expect(LRCParser.parse(data, charset: "gB18030").first?.text == "漏")
        #expect(LRCParser.parse(data, charset: "GBK", mediaType: "text/plain; charset=UTF-8").first?.text == "漏")
        let type = #"Text/Plain; label="a;charset=UTF-8"; CHARSET="GB18030""#
        #expect(LRCParser.parse(data, mediaType: type).first?.text == "漏")
        let escaped = #"text/lrc; ; charset="gb\18030""#
        #expect(LRCParser.parse(data, mediaType: escaped).first?.text == "漏")
        #expect(LRCParser.parse(data, charset: "x-not-supported", mediaType: type).first?.text == "漏")
        #expect(LRCParser.parse(data, charset: "x-not-supported").first?.text == "©")
    }

    @Test func retriesLocallyWhenHintsFailToDecodeOrYieldNoTimedLines() {
        let data = Data("[00:01.00]测试".utf8)
        // Even byte count: UTF-16BE can decode this input, but loses the timestamp.
        #expect(String(data: data, encoding: .utf16BigEndian) != nil)
        for hint in ["US-ASCII", "UTF-16BE", "x-not-supported", ""] {
            #expect(LRCParser.parse(data, charset: hint) == [.init(milliseconds: 1000, text: "测试")])
        }
        #expect(LRCParser.parse(data, mediaType: "text/plain; charset=UTF-16BE").first?.text == "测试")
        #expect(LRCParser.parse(Data([0xff]), charset: "x-not-supported").isEmpty)
    }

    @Test func honorsExplicitUnicodeSignaturesWithoutModifyingData() throws {
        let text = "[00:01.5]测试"
        for encoding: String.Encoding in [.utf8, .utf16LittleEndian, .utf16BigEndian, .utf32LittleEndian, .utf32BigEndian] {
            let data = try #require(("\u{feff}" + text).data(using: encoding))
            #expect(LRCParser.parse(data, charset: "GB18030") == [.init(milliseconds: 1500, text: "测试")])
        }
        let unmarked = try #require(text.data(using: .utf16LittleEndian))
        #expect(LRCParser.parse(unmarked, charset: "UTF-16LE").first?.text == "测试")
    }
}
