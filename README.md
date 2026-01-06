# CabaretPlayer

A macOS audio player designed specifically for cabaret performances, musical theatre, and live shows. Built with SwiftUI for native macOS integration.

## Features

### Playlist Management
- **Drag & Drop**: Add audio files by dragging them into the playlist
- **Reorderable**: Drag tracks to reorder your setlist
- **Pause Tracks**: Insert pause/intermission markers between songs
- **Lock Mode**: Lock the playlist during a performance to prevent accidental changes
- **Auto-save**: Playlists automatically save as `.cabaret` files

### Audio Playback
- **Waveform Display**: Visual waveform for each track with scrubbing support
- **Volume Normalization**: Automatic level balancing across tracks
- **Gapless Playback**: Smooth transitions between tracks
- **Seek Controls**: Jump to any position in a track

### Karaoke/Lyrics System
- **Synchronized Lyrics**: Display lyrics in sync with audio playback
- **Character Parts**: Assign lyrics to different characters (EMCEE, SALLY, etc.)
- **Color-Coded Parts**: Each character gets a consistent color throughout
- **Full-Screen View**: Dedicated karaoke display for performers
- **LRC Import**: Import standard LRC format lyrics with timestamps
- **Smart Paste**: Paste lyrics with automatic character/part detection

### File Management
- **Portable Playlists**: Songs can be migrated to a playlist folder for portability
- **Security Bookmarks**: macOS sandbox-safe file access
- **Multiple Formats**: Supports MP3, M4A, WAV, AIFF, AAC, FLAC

## Keyboard Shortcuts

### Playback
| Shortcut | Action |
|----------|--------|
| `Space` | Play/Pause |
| `Cmd + .` | Stop |
| `Cmd + Right` | Next Track |
| `Cmd + Left` | Previous Track |
| `Right Arrow` | Seek to End |
| `Left Arrow` | Seek to Beginning |

### File Operations
| Shortcut | Action |
|----------|--------|
| `Cmd + O` | Open Playlist |
| `Cmd + Shift + O` | Load Folder |
| `Cmd + S` | Save |
| `Cmd + Shift + S` | Save As |
| `Cmd + Shift + M` | Migrate Songs to Library |

### Editing
| Shortcut | Action |
|----------|--------|
| `Cmd + Z` | Undo |
| `Cmd + Shift + Z` | Redo |
| `Cmd + Shift + P` | Add Pause |
| `Delete` | Delete Selected |

### View
| Shortcut | Action |
|----------|--------|
| `Cmd + K` | Show Karaoke View |
| `Cmd + L` | Edit Lyrics |

## Karaoke/Lyrics System

### Adding Lyrics
1. Select a song and press `Cmd + L` to open the Lyrics Editor
2. Either:
   - **Paste lyrics**: Copy lyrics from a website and paste them in
   - **Search online**: Use the built-in search to find lyrics
   - **Import LRC**: Import a timestamped LRC file

### Supported Lyrics Formats

When pasting lyrics, the app automatically recognizes character parts in these formats:

```
EMCEE: Willkommen, bienvenue, welcome!
Sally: Maybe this time I'll be lucky
[CLIFF] Why should I wake up?
(All) Money makes the world go round
```

Standalone character names on their own line are applied to following lines:

```
EMCEE
Willkommen, bienvenue
Welcome to the Cabaret

SALLY
Maybe this time
I'll be lucky
```

### Timing Lyrics
1. In the Lyrics Editor, use the "Set Time" button to stamp the current playback time
2. Alternatively, manually edit timestamps in the format `M:SS.ms`
3. Lines are automatically sorted by timestamp

### Karaoke Display
- Press `Cmd + K` to enter full-screen karaoke mode
- Current line is highlighted and centered
- Upcoming lines shown below
- Click anywhere to seek to that lyric's timestamp
- Part names only appear when they change (reduces visual clutter)

## Playlist File Format

CabaretPlayer uses `.cabaret` files (JSON format) containing:

- Song references with security bookmarks
- Track order and current position
- Duration and waveform data (cached)
- Peak audio levels for normalization
- Lyrics for each song
- Cover image reference

### Data Persistence

The following data is saved with your playlist and won't need to be regenerated:

- **Waveform samples**: Visual waveform data for each track
- **Peak levels**: Audio analysis for volume normalization
- **Lyrics**: All lyrics with timing and character assignments

## Building from Source

### Requirements
- macOS 13.0 or later
- Xcode 15.0 or later

### Build Steps
```bash
git clone <repository>
cd CabaretPlayer
open CabaretPlayer.xcodeproj
# Build with Cmd+B or Run with Cmd+R
```

## Architecture

```
CabaretPlayer/
├── CabaretPlayerApp.swift    # App entry point, menu commands
├── ContentView.swift         # Main UI, playback controls
├── AudioEngine.swift         # AVFoundation audio playback
├── PlaylistManager.swift     # Playlist state, persistence
├── PlaylistDocument.swift    # File import/export
├── Song.swift                # Song model, security bookmarks
├── WaveformView.swift        # Waveform visualization
├── KaraokeLyrics.swift       # Lyrics data model, LyricsManager
├── KaraokeDisplayView.swift  # Full-screen karaoke display
├── LyricsEditorView.swift    # Lyrics editing UI
├── LyricsSearchService.swift # Online lyrics search, LRC parsing
└── ReorderableList.swift     # Drag-and-drop list component
```

## License

[Add your license here]

## Credits

Built for cabaret performers and musical theatre productions.
