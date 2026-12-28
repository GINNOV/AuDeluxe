//
//  PlaybackControlsView.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 7/16/25.
//

import SwiftUI

struct PlaybackControlsView: View {
    @EnvironmentObject private var engine: OpenMPTEngine
    @EnvironmentObject private var settings: SettingsStore
    
    @Binding var selectedFileID: PlaylistItem.ID?

    var body: some View {
        VStack(spacing: 8) {
            PlaybackScrubberView(
                progress: engine.playbackProgress,
                duration: engine.currentSongDuration,
                isEnabled: engine.currentlyPlayingFileURL != nil
            ) { target in
                Task {
                    await engine.seek(to: target)
                }
            }

            HStack(spacing: 20) {
                Button(action: {
                    engine.toggleShuffle(selectionID: selectedFileID)
                }) {
                    Image(systemName: "shuffle")
                        .font(.title2)
                }
                .foregroundColor(engine.isShuffling ? .accentColor : .secondary)

                Spacer()

                HStack(spacing: 40) {
                    Button {
                        Task {
                            if let previousID = await engine.playPrevious(from: selectedFileID, musicFolderURL: settings.musicFolderURL) {
                                selectedFileID = previousID
                            }
                        }
                    } label: {
                        Image(systemName: "backward.fill")
                            .font(.title)
                    }
                    .disabled(!engine.canPlayPrevious(selectedID: selectedFileID))

                    Button {
                        Task {
                            await engine.handlePlayPause(selectedID: selectedFileID, musicFolderURL: settings.musicFolderURL)
                        }
                    } label: {
                        Image(systemName: engine.isPlaying ? "pause.fill" : "play.fill")
                            .font(.system(size: 44))
                    }
                    .disabled(selectedFileID == nil && engine.currentlyPlayingFileURL == nil && !engine.isPlaying)
                    .keyboardShortcut(.space, modifiers: [])
                    .foregroundColor(engine.isPlaying ? .red : .primary)

                    Button {
                        Task {
                            if let nextID = await engine.playNext(from: selectedFileID, musicFolderURL: settings.musicFolderURL) {
                                selectedFileID = nextID
                            }
                        }
                    } label: {
                        Image(systemName: "forward.fill")
                            .font(.title)
                    }
                    .disabled(!engine.canPlayNext(selectedID: selectedFileID))
                }
                
                Spacer()

                Button(action: {
                    engine.toggleLooping()
                }) {
                    Image(systemName: "repeat")
                        .font(.title2)
                }
                .foregroundColor(engine.isLooping ? .accentColor : .secondary)
            }
            .buttonStyle(.plain)
            .padding(.vertical, 5)
        }
        .padding(.horizontal, 25)
        .padding(.vertical, 15)
        .background(.regularMaterial)
    }
}

private struct PlaybackScrubberView: View {
    @ObservedObject var progress: PlaybackProgressState
    let duration: TimeInterval
    let isEnabled: Bool
    let onSeek: (TimeInterval) -> Void

    @State private var isScrubbing = false
    @State private var scrubbedTime: TimeInterval = 0

    var body: some View {
        HStack(spacing: 8) {
            Text(TimeFormatter.format(isScrubbing ? scrubbedTime : progress.currentPlaybackTime))
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 50, alignment: .leading)

            Slider(
                value: Binding(
                    get: { isScrubbing ? scrubbedTime : progress.currentPlaybackTime },
                    set: { newValue in
                        scrubbedTime = newValue
                        if !isScrubbing {
                            onSeek(newValue)
                        }
                    }
                ),
                in: 0...max(duration, 1),
                onEditingChanged: { editing in
                    if editing {
                        scrubbedTime = progress.currentPlaybackTime
                        isScrubbing = true
                    } else {
                        let target = scrubbedTime
                        isScrubbing = false
                        onSeek(target)
                    }
                }
            )
            .disabled(!isEnabled)

            Text(TimeFormatter.format(duration))
                .font(.caption.monospacedDigit())
                .foregroundColor(.secondary)
                .frame(width: 50, alignment: .trailing)
        }
    }
}
