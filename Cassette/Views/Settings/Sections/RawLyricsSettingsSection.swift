import SwiftUI

struct RawLyricsSettingsSection: View {
    static let key = "tryRawLyrics"
    @AppStorage(Self.key) private var enabled = false

    var body: some View {
        Section {
            Toggle("Try requesting original lyrics files", isOn: $enabled)
        } header: {
            Text("Lyrics")
        } footer: {
            Text("Use local LRC parsing when available. Choose a file in the player’s lyrics view.")
        }
    }
}
