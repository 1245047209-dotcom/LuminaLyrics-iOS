import SwiftUI

@main
struct LuminaLyricsApp: App {
    @StateObject private var library: LibraryStore
    @StateObject private var playback: PlaybackEngine

    init() {
        let store = LibraryStore()
        _library = StateObject(wrappedValue: store)
        _playback = StateObject(wrappedValue: PlaybackEngine(library: store))
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(library)
                .environmentObject(playback)
                .preferredColorScheme(.dark)
                .task {
                    await library.scanDocumentsDirectory()
                    if playback.queue.isEmpty && !library.allTracks.isEmpty {
                        playback.queue = library.allTracks
                    }
                    if playback.currentTrack == nil,
                       let lastId = playback.settings.lastTrackId,
                       let found = library.allTracks.first(where: { $0.id == lastId }) {
                        playback.currentTrack = found
                    }
                }
        }
    }
}
