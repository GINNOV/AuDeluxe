//
//  MenuBarView.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 8/18/25.
//

import SwiftUI

struct MenuBarView: View {
    @EnvironmentObject private var engine: OpenMPTEngine
    @EnvironmentObject private var settings: SettingsStore
    
    @Binding var selectedFileID: PlaylistItem.ID?
    
    var body: some View {
        VStack(spacing: 15) {
            Text(engine.currentSongInfo ?? "AuDeluxe")
                .font(.headline)
                .lineLimit(1)
            
            if let details = engine.songDetails, !details.trimmingCharacters(in: .whitespaces).isEmpty {
                Text(details)
                    .font(.caption)
                    .foregroundColor(.secondary)
                    .lineLimit(1)
            }
            
            HStack(spacing: 30) {
                Button {
                    Task {
                        if let previousID = await engine.playPrevious(from: selectedFileID, musicFolderURL: settings.musicFolderURL) {
                            selectedFileID = previousID
                        }
                    }
                } label: {
                    Image(systemName: "backward.fill")
                        .font(.title2)
                }
                .disabled(!engine.canPlayPrevious(selectedID: selectedFileID))

                Button {
                    Task {
                        await engine.handlePlayPause(selectedID: selectedFileID, musicFolderURL: settings.musicFolderURL)
                    }
                } label: {
                    Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                        .font(.title)
                }
                .tint(.green)
                .disabled(selectedFileID == nil && engine.currentlyPlayingFileURL == nil && !engine.isPlaying)
                
                Button {
                    Task {
                        if let nextID = await engine.playNext(from: selectedFileID, musicFolderURL: settings.musicFolderURL) {
                            selectedFileID = nextID
                        }
                    }
                } label: {
                    Image(systemName: "forward.fill")
                        .font(.title2)
                }
                .disabled(!engine.canPlayNext(selectedID: selectedFileID))
            }
            .buttonStyle(.plain)

            Divider()

            Button("Show AuDeluxe", systemImage: "macwindow", action: DockVisibilityController.shared.showMainWindow)

            Divider()
            
            Button("Quit AuDeluxe") {
                NSApplication.shared.terminate(nil)
            }
            .keyboardShortcut("q", modifiers: .command)
            
        }
        .padding()
        .frame(minWidth: 300)
    }
}
