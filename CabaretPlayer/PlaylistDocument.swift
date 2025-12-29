import SwiftUI
import UniformTypeIdentifiers

struct PlaylistDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.cabaretPlaylist] }
    static var writableContentTypes: [UTType] { [.cabaretPlaylist] }

    var songs: [PlaylistManager.SavedSong]
    var currentIndex: Int
    var coverImageBookmark: Data?

    @MainActor
    init(playlistManager: PlaylistManager) {
        self.songs = playlistManager.songs.map { song in
            PlaylistManager.SavedSong(
                urlPath: song.url?.path,
                title: song.title,
                isPauseTrack: song.isPauseTrack,
                securityBookmark: song.securityScopedBookmark,
                duration: song.duration
            )
        }
        self.currentIndex = playlistManager.currentIndex
        self.coverImageBookmark = playlistManager.coverImageBookmark
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let playlist = try JSONDecoder().decode(PlaylistManager.SavedPlaylist.self, from: data)
        self.songs = playlist.songs
        self.currentIndex = playlist.currentIndex
        self.coverImageBookmark = playlist.coverImageBookmark
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        let playlist = PlaylistManager.SavedPlaylist(
            songs: songs,
            currentIndex: currentIndex,
            coverImageBookmark: coverImageBookmark
        )
        let data = try JSONEncoder().encode(playlist)
        return FileWrapper(regularFileWithContents: data)
    }
}
