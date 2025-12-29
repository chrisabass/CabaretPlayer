import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ReorderableList: NSViewRepresentable {
    @Binding var songs: [Song]
    let currentIndex: Int
    let isPlaying: Bool
    let isLocked: Bool
    let onSelect: (Int) -> Void
    let onDoubleClick: (Int) -> Void
    let onMove: (Int, Int) -> Void
    let onRename: (Int, String) -> Void
    let onDelete: (Int) -> Void
    let onSetDuration: ((Int, TimeInterval) -> Void)?
    let onAddFiles: (([URL], Int) -> Void)?

    init(songs: Binding<[Song]>, currentIndex: Int, isPlaying: Bool, isLocked: Bool = false,
         onSelect: @escaping (Int) -> Void,
         onDoubleClick: @escaping (Int) -> Void,
         onMove: @escaping (Int, Int) -> Void,
         onRename: @escaping (Int, String) -> Void,
         onDelete: @escaping (Int) -> Void,
         onSetDuration: ((Int, TimeInterval) -> Void)? = nil,
         onAddFiles: (([URL], Int) -> Void)? = nil) {
        self._songs = songs
        self.currentIndex = currentIndex
        self.isPlaying = isPlaying
        self.isLocked = isLocked
        self.onSelect = onSelect
        self.onDoubleClick = onDoubleClick
        self.onMove = onMove
        self.onRename = onRename
        self.onDelete = onDelete
        self.onSetDuration = onSetDuration
        self.onAddFiles = onAddFiles
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        let tableView = NSTableView()

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("song"))
        column.title = "Playlist"
        column.width = 400
        tableView.addTableColumn(column)
        tableView.headerView = nil

        tableView.delegate = context.coordinator
        tableView.dataSource = context.coordinator
        tableView.rowHeight = 32
        tableView.style = .plain
        tableView.usesAlternatingRowBackgroundColors = true

        // Enable drag and drop (internal reorder + external file drops)
        tableView.registerForDraggedTypes([.string, .fileURL])
        tableView.draggingDestinationFeedbackStyle = .gap
        tableView.allowsMultipleSelection = false

        // Double-click action
        tableView.doubleAction = #selector(Coordinator.doubleClickAction(_:))
        tableView.target = context.coordinator

        // Context menu
        let menu = NSMenu()
        menu.delegate = context.coordinator
        let editItem = NSMenuItem(title: "Edit...", action: #selector(Coordinator.editAction(_:)), keyEquivalent: "")
        editItem.target = context.coordinator
        let showInFinderItem = NSMenuItem(title: "Show in Finder", action: #selector(Coordinator.showInFinderAction(_:)), keyEquivalent: "")
        showInFinderItem.target = context.coordinator
        let deleteItem = NSMenuItem(title: "Delete", action: #selector(Coordinator.deleteAction(_:)), keyEquivalent: "")
        deleteItem.target = context.coordinator
        menu.addItem(editItem)
        menu.addItem(showInFinderItem)
        menu.addItem(NSMenuItem.separator())
        menu.addItem(deleteItem)
        tableView.menu = menu

        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true

        context.coordinator.tableView = tableView

        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        context.coordinator.parent = self
        context.coordinator.tableView?.reloadData()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    class Coordinator: NSObject, NSTableViewDelegate, NSTableViewDataSource, NSTextFieldDelegate, NSMenuDelegate {
        var parent: ReorderableList
        weak var tableView: NSTableView?
        private var draggedRow: Int?
        private var editingRow: Int?

        init(_ parent: ReorderableList) {
            self.parent = parent
        }

        func controlTextDidEndEditing(_ obj: Notification) {
            guard let textField = obj.object as? NSTextField,
                  let row = editingRow else { return }
            let newTitle = textField.stringValue.trimmingCharacters(in: .whitespaces)
            if !newTitle.isEmpty {
                parent.onRename(row, newTitle)
            }
            editingRow = nil
            tableView?.reloadData()
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            parent.songs.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            let song = parent.songs[row]
            let isCurrent = row == parent.currentIndex
            let isPlayingThis = isCurrent && parent.isPlaying
            let isPause = song.isPauseTrack

            let cell = NSTableCellView()
            cell.identifier = NSUserInterfaceItemIdentifier("songCell")

            let stack = NSStackView()
            stack.orientation = .horizontal
            stack.spacing = 8
            stack.translatesAutoresizingMaskIntoConstraints = false

            // Track number or playing indicator or pause icon
            let indexText: String
            if isPause {
                indexText = "⏸"
            } else if isPlayingThis {
                indexText = "♪"
            } else {
                indexText = "\(row + 1)"
            }

            let indexLabel = NSTextField(labelWithString: indexText)
            indexLabel.font = NSFont.systemFont(ofSize: 11)
            indexLabel.textColor = isPause ? .systemOrange : (isPlayingThis ? .controlAccentColor : .secondaryLabelColor)
            indexLabel.alignment = .right
            indexLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)
            NSLayoutConstraint.activate([
                indexLabel.widthAnchor.constraint(equalToConstant: 24)
            ])

            // Song title - editable text field
            let titleLabel = NSTextField(string: song.title)
            titleLabel.isBordered = false
            titleLabel.drawsBackground = false
            titleLabel.isEditable = false  // Start non-editable, enable on right-click
            titleLabel.delegate = self
            titleLabel.tag = row
            if isPause {
                titleLabel.font = NSFont.boldSystemFont(ofSize: 13)
                titleLabel.textColor = .systemOrange
            } else {
                titleLabel.font = isCurrent ? NSFont.boldSystemFont(ofSize: 13) : NSFont.systemFont(ofSize: 13)
                titleLabel.textColor = .labelColor
            }
            titleLabel.lineBreakMode = .byTruncatingTail
            titleLabel.cell?.truncatesLastVisibleLine = true

            // Duration label
            let durationText: String
            if let duration = song.duration, duration > 0 {
                let minutes = Int(duration) / 60
                let seconds = Int(duration) % 60
                durationText = String(format: "%d:%02d", minutes, seconds)
            } else {
                durationText = ""
            }
            let durationLabel = NSTextField(labelWithString: durationText)
            durationLabel.font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .regular)
            durationLabel.textColor = .tertiaryLabelColor
            durationLabel.alignment = .right
            durationLabel.setContentHuggingPriority(.defaultHigh, for: .horizontal)

            stack.addArrangedSubview(indexLabel)
            stack.addArrangedSubview(titleLabel)
            stack.addArrangedSubview(durationLabel)

            cell.addSubview(stack)
            NSLayoutConstraint.activate([
                stack.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                stack.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                stack.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
            ])

            // Highlight current track
            cell.wantsLayer = true
            if isCurrent {
                cell.layer?.backgroundColor = isPause
                    ? NSColor.systemOrange.withAlphaComponent(0.15).cgColor
                    : NSColor.controlAccentColor.withAlphaComponent(0.1).cgColor
                cell.layer?.cornerRadius = 4
            } else if isPause {
                cell.layer?.backgroundColor = NSColor.systemOrange.withAlphaComponent(0.05).cgColor
                cell.layer?.cornerRadius = 4
            }

            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard let tableView = tableView, tableView.selectedRow >= 0 else { return }
            parent.onSelect(tableView.selectedRow)
        }

        @objc func doubleClickAction(_ sender: NSTableView) {
            guard sender.clickedRow >= 0 else { return }
            parent.onDoubleClick(sender.clickedRow)
        }

        @objc func editAction(_ sender: NSMenuItem) {
            guard let tableView = tableView else { return }
            let row = tableView.clickedRow
            guard row >= 0, row < parent.songs.count else { return }

            let song = parent.songs[row]
            let isPause = song.isPauseTrack

            // Create unified edit dialog
            let alert = NSAlert()
            alert.messageText = isPause ? "Edit Pause" : "Edit Track"
            alert.alertStyle = .informational
            alert.addButton(withTitle: "Save")
            alert.addButton(withTitle: "Cancel")

            // Create container view for multiple fields
            let containerView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: isPause ? 70 : 40))

            // Title label and field
            let titleLabel = NSTextField(labelWithString: "Title:")
            titleLabel.frame = NSRect(x: 0, y: isPause ? 46 : 16, width: 60, height: 17)
            containerView.addSubview(titleLabel)

            let titleField = NSTextField(frame: NSRect(x: 65, y: isPause ? 44 : 14, width: 230, height: 24))
            titleField.stringValue = song.title
            titleField.placeholderString = "Track title"
            containerView.addSubview(titleField)

            // Duration field (only for pause tracks)
            var durationField: NSTextField?
            if isPause {
                let durationLabel = NSTextField(labelWithString: "Duration:")
                durationLabel.frame = NSRect(x: 0, y: 16, width: 60, height: 17)
                containerView.addSubview(durationLabel)

                let field = NSTextField(frame: NSRect(x: 65, y: 14, width: 80, height: 24))
                let currentDuration = song.duration ?? 60
                field.stringValue = String(Int(currentDuration))
                field.placeholderString = "Seconds"
                containerView.addSubview(field)
                durationField = field

                let secondsLabel = NSTextField(labelWithString: "seconds")
                secondsLabel.frame = NSRect(x: 150, y: 16, width: 60, height: 17)
                secondsLabel.textColor = .secondaryLabelColor
                containerView.addSubview(secondsLabel)
            }

            alert.accessoryView = containerView

            // Make the title field first responder after the alert is shown
            DispatchQueue.main.async {
                titleField.selectText(nil)
                alert.window.makeFirstResponder(titleField)
            }

            let response = alert.runModal()
            if response == .alertFirstButtonReturn {
                let newTitle = titleField.stringValue.trimmingCharacters(in: .whitespaces)
                if !newTitle.isEmpty {
                    parent.onRename(row, newTitle)
                }

                if isPause, let durationField = durationField,
                   let seconds = Double(durationField.stringValue), seconds > 0 {
                    parent.onSetDuration?(row, seconds)
                }

                tableView.reloadData()
            }
        }

        @objc func deleteAction(_ sender: NSMenuItem) {
            guard let tableView = tableView else { return }
            let row = tableView.clickedRow
            guard row >= 0 else { return }
            parent.onDelete(row)
        }

        @objc func showInFinderAction(_ sender: NSMenuItem) {
            guard let tableView = tableView else { return }
            let row = tableView.clickedRow
            guard row >= 0, row < parent.songs.count else { return }

            let song = parent.songs[row]
            guard let url = song.url else { return }  // Pause tracks have no URL

            NSWorkspace.shared.activateFileViewerSelecting([url])
        }

        // MARK: - NSMenuDelegate

        func menuNeedsUpdate(_ menu: NSMenu) {
            // No dynamic menu updates needed anymore
        }

        // MARK: - Drag and Drop

        private let audioExtensions = ["mp3", "m4a", "wav", "aiff", "aac", "flac"]

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            // Prevent dragging when locked
            guard !parent.isLocked else { return nil }

            let item = NSPasteboardItem()
            item.setString(String(row), forType: .string)
            draggedRow = row
            return item
        }

        func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
            // Prevent drops when locked
            guard !parent.isLocked else { return [] }
            guard dropOperation == .above else { return [] }

            // Check if it's an internal drag (reordering)
            if draggedRow != nil {
                return .move
            }

            // Check if it's an external file drop
            let pasteboard = info.draggingPasteboard
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                // Check if any are audio files
                let hasAudioFiles = urls.contains { url in
                    audioExtensions.contains(url.pathExtension.lowercased())
                }
                if hasAudioFiles {
                    return .copy
                }
            }

            return []
        }

        func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
            // Handle internal reorder
            if let draggedRow = draggedRow {
                let destinationRow = draggedRow < row ? row - 1 : row

                if draggedRow != destinationRow {
                    parent.onMove(draggedRow, row)
                }

                self.draggedRow = nil
                return true
            }

            // Handle external file drop
            let pasteboard = info.draggingPasteboard
            if let urls = pasteboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] {
                let audioURLs = urls.filter { url in
                    audioExtensions.contains(url.pathExtension.lowercased())
                }.sorted { $0.lastPathComponent < $1.lastPathComponent }

                if !audioURLs.isEmpty {
                    parent.onAddFiles?(audioURLs, row)
                    return true
                }
            }

            return false
        }
    }
}
