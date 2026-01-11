import SwiftUI

@main
struct CabaretPlayerApp: App {
    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .windowStyle(.automatic)
        .commands {
            // Undo/Redo commands
            CommandGroup(replacing: .undoRedo) {
                Button("Undo") {
                    NotificationCenter.default.post(name: .undoPlaylist, object: nil)
                }
                .keyboardShortcut("z", modifiers: .command)

                Button("Redo") {
                    NotificationCenter.default.post(name: .redoPlaylist, object: nil)
                }
                .keyboardShortcut("z", modifiers: [.command, .shift])
            }

            // File menu commands
            CommandGroup(after: .newItem) {
                Button("Open Playlist...") {
                    NotificationCenter.default.post(name: .openPlaylist, object: nil)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Load Folder...") {
                    NotificationCenter.default.post(name: .loadFolder, object: nil)
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])

                Divider()

                Button("Save") {
                    NotificationCenter.default.post(name: .savePlaylist, object: nil)
                }
                .keyboardShortcut("s", modifiers: .command)

                Button("Save As...") {
                    NotificationCenter.default.post(name: .savePlaylistAs, object: nil)
                }
                .keyboardShortcut("s", modifiers: [.command, .shift])

                Divider()

                Button("Migrate Songs to Library...") {
                    NotificationCenter.default.post(name: .migrateSongsToLibrary, object: nil)
                }
                .keyboardShortcut("m", modifiers: [.command, .shift])
            }

            // Edit menu commands
            CommandGroup(after: .pasteboard) {
                Divider()

                Button("Add Pause") {
                    NotificationCenter.default.post(name: .addPause, object: nil)
                }
                .keyboardShortcut("p", modifiers: [.command, .shift])

                Button("Delete Selected") {
                    NotificationCenter.default.post(name: .deleteSelected, object: nil)
                }
                .keyboardShortcut(.delete, modifiers: [])

                Divider()

                Button("Clear Playlist") {
                    NotificationCenter.default.post(name: .clearPlaylist, object: nil)
                }
            }

            // View menu commands
            CommandMenu("View") {
                Button("Show Karaoke View") {
                    NotificationCenter.default.post(name: .showKaraokeView, object: nil)
                }
                .keyboardShortcut("k", modifiers: .command)

                Button("Edit Lyrics...") {
                    NotificationCenter.default.post(name: .showLyricsEditor, object: nil)
                }
                .keyboardShortcut("l", modifiers: .command)
            }

            // Playback commands
            CommandMenu("Playback") {
                Button("Play/Pause") {
                    NotificationCenter.default.post(name: .togglePlayPause, object: nil)
                }
                .keyboardShortcut(.space, modifiers: [])

                Button("Stop") {
                    NotificationCenter.default.post(name: .stopPlayback, object: nil)
                }
                .keyboardShortcut(".", modifiers: .command)

                Divider()

                Button("Next Track") {
                    NotificationCenter.default.post(name: .nextTrack, object: nil)
                }
                .keyboardShortcut(.rightArrow, modifiers: .command)

                Button("Previous Track") {
                    NotificationCenter.default.post(name: .previousTrack, object: nil)
                }
                .keyboardShortcut(.leftArrow, modifiers: .command)

                Divider()

                Button("Beginning of Song") {
                    NotificationCenter.default.post(name: .seekToBeginning, object: nil)
                }
                .keyboardShortcut(.leftArrow, modifiers: .option)

                Button("End of Song") {
                    NotificationCenter.default.post(name: .seekToEnd, object: nil)
                }
                .keyboardShortcut(.rightArrow, modifiers: .option)
            }
        }
    }
}

// Notification names for keyboard shortcuts
extension Notification.Name {
    // Playback
    static let togglePlayPause = Notification.Name("togglePlayPause")
    static let stopPlayback = Notification.Name("stopPlayback")
    static let nextTrack = Notification.Name("nextTrack")
    static let previousTrack = Notification.Name("previousTrack")
    static let seekToBeginning = Notification.Name("seekToBeginning")
    static let seekToEnd = Notification.Name("seekToEnd")

    // File
    static let openPlaylist = Notification.Name("openPlaylist")
    static let loadFolder = Notification.Name("loadFolder")
    static let savePlaylist = Notification.Name("savePlaylist")
    static let savePlaylistAs = Notification.Name("savePlaylistAs")

    // Edit
    static let undoPlaylist = Notification.Name("undoPlaylist")
    static let redoPlaylist = Notification.Name("redoPlaylist")
    static let addPause = Notification.Name("addPause")
    static let deleteSelected = Notification.Name("deleteSelected")
    static let clearPlaylist = Notification.Name("clearPlaylist")
    static let migrateSongsToLibrary = Notification.Name("migrateSongsToLibrary")

    // View/Karaoke
    static let showKaraokeView = Notification.Name("showKaraokeView")
    static let showLyricsEditor = Notification.Name("showLyricsEditor")
}
