import Foundation
import SwiftSonic

/// One song and one authenticated client, retained only for this player panel.
nonisolated struct RawLyricsSource: Sendable {
    private let client: SwiftSonicClient
    private let songId: String
    let files: [RawLyricsFile]

    init(client: SwiftSonicClient, songId: String) async throws {
        self.client = client
        self.songId = songId
        let listed = try await client.getRawLyricsList(id: songId)
        files = listed.filter { $0.format == "lrc" && $0.size > 0 && $0.size <= 1_048_576 }
            .sorted { ($0.priority ?? 0) > ($1.priority ?? 0) }
    }

    func lyrics(for file: RawLyricsFile) async throws -> StructuredLyrics {
        let data = try await client.getRawLyricsFile(id: songId, file: file)
        let lines = LRCParser.parse(data, charset: file.charset, mediaType: file.mediaType)
        guard !lines.isEmpty else { throw LyricsError.notFound }
        return StructuredLyrics(lang: file.primaryLang, synced: true, line: lines.map {
            LyricsLine(value: $0.text, start: $0.milliseconds)
        })
    }
}
