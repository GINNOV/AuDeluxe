import SwiftUI

// A dedicated, simple view for the Quick Look extension.
// It has no dependencies on the main app's environment.
struct AuDeluxePreviewView: View {
    let item: PlaylistItem
    @ObservedObject var player: QLAudioPreviewPlayer

    @State private var isScrubbing = false
    @State private var scrubbedTime: TimeInterval = 0

    private var sortedMetadataKeys: [String] {
        item.metadata.keys.filter { key in
            guard key != "title", key != "artist", key != "duration" else { return false }
            let trimmedValue = (item.metadata[key] ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            return !trimmedValue.isEmpty
        }.sorted()
    }

    var body: some View {
        VStack(spacing: 16) {
            Text("Module Preview")
                .font(.largeTitle.weight(.thin))
                .padding(.bottom, 2)

            Text(item.title)
                .font(.title2.weight(.semibold))

            if !item.artist.isEmpty {
                Text("by \(item.artist)")
                    .font(.headline)
                    .foregroundColor(.secondary)
            }

            if player.canPlay {
                HStack(spacing: 12) {
                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 28))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(player.isPlaying ? "Pause" : "Play")

                    Text(formatTime(isScrubbing ? scrubbedTime : player.currentTime))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 44, alignment: .leading)

                    Slider(
                        value: Binding(
                            get: { isScrubbing ? scrubbedTime : player.currentTime },
                            set: { newValue in
                                scrubbedTime = newValue
                                if !isScrubbing {
                                    player.seek(to: newValue)
                                }
                            }
                        ),
                        in: 0...max(player.duration, 0.1),
                        onEditingChanged: { editing in
                            if editing {
                                scrubbedTime = player.currentTime
                                isScrubbing = true
                            } else {
                                let target = scrubbedTime
                                isScrubbing = false
                                player.seek(to: target)
                            }
                        }
                    )

                    Text(formatTime(player.duration))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(.quaternary.opacity(0.4), in: RoundedRectangle(cornerRadius: 10))
            }

            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        Text("Duration:")
                            .fontWeight(.semibold)
                            .frame(width: 120, alignment: .trailing)
                        Text(formatTime(item.duration))
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .font(.system(.body, design: .monospaced))

                    ForEach(sortedMetadataKeys, id: \.self) { key in
                        HStack(alignment: .top) {
                            Text("\(key.capitalized):")
                                .fontWeight(.semibold)
                                .frame(width: 120, alignment: .trailing)
                            Text(item.metadata[key] ?? "N/A")
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .lineLimit(3)
                        }
                        .font(.system(.body, design: .monospaced))
                    }
                }
                .padding()
            }
        }
        .padding(30)
        .frame(minWidth: 550, minHeight: 450)
    }

    private func formatTime(_ time: TimeInterval) -> String {
        guard time.isFinite, time >= 0 else { return "00:00" }
        let totalSeconds = Int(min(time, Double(Int32.max)))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
