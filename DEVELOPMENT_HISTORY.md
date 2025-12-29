# CabaretPlayer Development History

## Project Start: December 26, 2024

### Initial Request
Build a native macOS audio player application for managing show playlists, specifically designed for cabaret and theater performances.

---

## December 26, 2024 - Initial Development

### Core Features Implemented
- **Basic Audio Playback**: AVAudioPlayer-based audio engine with play/pause/stop/seek functionality
- **Playlist Management**: Load folders of audio files, save/load playlist files (.cabaretlist format)
- **Drag-and-Drop Reordering**: NSTableView-based playlist with drag-and-drop support via `ReorderableList.swift`
- **Waveform Visualization**: Real-time waveform display with seeking support
- **Pause Tracks**: Special non-audio tracks for announcements/intermissions with configurable duration
- **Context Menu**: Right-click menu with Edit and Delete options for playlist items
- **Keyboard Shortcuts**: Standard macOS menu bar with File, Edit menus and keyboard shortcuts

### Architecture
- SwiftUI with AppKit integration (NSViewRepresentable for NSTableView)
- MVVM pattern with `PlaylistManager` as the main state manager
- `AudioEngine` for audio playback
- `Song` struct for track data model
- Security-scoped bookmarks for sandboxed file access

---

## December 27, 2024 - Performance & UX Improvements

### Audio Preloading System
- Implemented adjacent track preloading (previous/current/next tracks cached)
- Reduced track switching latency from ~200ms to near-instant for cached tracks
- `PreloadedAudio` struct for caching AVAudioPlayer instances with security scope management

### Waveform Caching
- Added waveform sample caching to `Song` struct
- Eliminated redundant waveform extraction on track revisits
- Background waveform preloading for entire playlist

### Timing Diagnostics
- Added performance logging throughout audio loading pipeline
- Identified bottlenecks in AVAudioPlayer initialization and security scope access

---

## December 28, 2024 - Sandbox & Migration Features

### Security-Scoped Bookmark Improvements
- Enhanced `Song.accessSecurityScopedURL()` with detailed logging
- Better error handling for stale bookmarks
- Fallback chain: bookmark resolution -> direct URL access -> error

### Migration Feature (Edit Menu > Migrate Songs to Library...)
- **Initial Implementation**: Automatic migration to app's container folder
- **Problem**: Sandbox restrictions prevented writing without user interaction
- **Solution**: NSOpenPanel-based folder selection grants write permission
- Keyboard shortcut: ⌘⇧M

### Entitlements Updated
- `com.apple.security.files.music.read-write` for Music folder access
- `com.apple.security.files.user-selected.read-write` for user-selected folders

---

## December 29, 2024 - Polish & GitHub Setup

### Show in Finder Feature
- Added "Show in Finder" to right-click context menu
- Uses `NSWorkspace.shared.activateFileViewerSelecting()` to reveal files
- Gracefully handles pause tracks (no URL to reveal)

### Migration Refinements
- NSOpenPanel now defaults to playlist's parent directory
- Clear user messaging about sandbox permissions
- Shows success/failure counts with detailed error reasons
- "Open Folder" button in result alert

### GitHub Repository Created
- Repository: https://github.com/chrisabass/CabaretPlayer
- Initial commit with all source files
- `.gitignore` configured to exclude:
  - Audio files (*.mp3, *.m4a, etc.)
  - Playlist files (*.cabaretlist)
  - Xcode build artifacts
  - Sample music folders

---

## Current State (December 29, 2024)

### Features
- Native macOS app (SwiftUI + AppKit)
- Drag-and-drop reorderable playlist
- Waveform visualization with click-to-seek
- Audio preloading for instant track switching
- Pause track support with configurable duration
- Undo/redo for playlist changes
- Auto-save playlist state
- Migration tool to consolidate songs
- Show in Finder context menu
- Custom file type (.cabaretlist) association

### Known Limitations
- Migration requires user to select destination folder (sandbox restriction)
- External file drops work but require security bookmark refresh on app restart

### File Structure
```
CabaretPlayer/
├── CabaretPlayerApp.swift    # App entry, menu commands, notifications
├── ContentView.swift         # Main UI, transport controls, playlist view
├── AudioEngine.swift         # Playback, preloading, volume control
├── PlaylistManager.swift     # State management, file I/O, migration
├── Song.swift                # Data model, security-scoped access
├── ReorderableList.swift     # NSTableView wrapper, drag-drop, context menu
├── WaveformView.swift        # Waveform extraction and display
├── PlaylistDocument.swift    # Document-based app support
├── Info.plist                # UTI declarations for .cabaretlist
└── CabaretPlayer.entitlements # Sandbox permissions
```

---

## Future Considerations
- Volume normalization across tracks
- Crossfade between tracks
- MIDI controller support for live show control
- Multiple playlist support
- Track notes/cue sheets
