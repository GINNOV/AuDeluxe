import SwiftUI

struct AIPlaylistBuilderView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var settings: SettingsStore
    @EnvironmentObject private var engine: OpenMPTEngine
    @StateObject private var model = AIPlaylistBuilderModel()

    var body: some View {
        Section("Create a Playlist") {
            TextField(
                "For example: 20 highly rated MODs from Jazz folders under four minutes",
                text: $model.request,
                axis: .vertical
            )
            .lineLimit(2...4)

            HStack {
                Button("Generate Playlist", systemImage: "sparkles", action: generate)
                    .disabled(canGenerate == false)
                if model.isGenerating {
                    ProgressView()
                        .controlSize(.small)
                    Text("Asking \(settings.localAIProvider.rawValue)…")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button("Done") {
                    model.cancel()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)
            }

            if let unavailableReason {
                Label(unavailableReason, systemImage: "info.circle")
                    .foregroundStyle(.secondary)
            }
            if let errorMessage = model.errorMessage {
                Label(errorMessage, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.red)
            }
            if let statusMessage = model.statusMessage {
                Label(statusMessage, systemImage: "checkmark.circle")
                    .foregroundStyle(.green)
            }
            if let draft = model.draft {
                AIPlaylistDraftView(
                    draft: draft,
                    playlistName: $model.playlistName,
                    isSaved: model.isSaved,
                    save: save
                )
            }
        }
        .onDisappear {
            model.cancel()
        }
    }

    private var unavailableReason: String? {
        if settings.localAIEnabled == false {
            return "Enable local AI features in Settings (Cmd+,) to generate playlists."
        }
        if settings.localAIModelName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a model name in Settings → AI."
        }
        if settings.localAIEndpoint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return "Enter a local AI endpoint in Settings → AI."
        }
        if engine.allPlaylistItems.isEmpty {
            return "Choose and index a music folder before creating an AI playlist."
        }
        return nil
    }

    private var canGenerate: Bool {
        unavailableReason == nil
            && model.request.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            && model.isGenerating == false
    }

    private func generate() {
        let configuration = LocalAIConfiguration(
            provider: settings.localAIProvider,
            modelName: settings.localAIModelName,
            endpoint: settings.localAIEndpoint
        )
        model.startGeneration(items: engine.allPlaylistItems, configuration: configuration)
    }

    private func save() {
        model.save(using: settings)
    }
}
