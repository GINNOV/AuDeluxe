import Foundation

@MainActor
final class AIPlaylistBuilderModel: ObservableObject {
    @Published var request = ""
    @Published var playlistName = ""
    @Published private(set) var draft: AIPlaylistDraft?
    @Published private(set) var isGenerating = false
    @Published private(set) var statusMessage: String?
    @Published private(set) var errorMessage: String?

    private let service: LocalAIService
    private var generationTask: Task<Void, Never>?
    private var savedPlaylistID: UUID?
    private var generationID: UInt64 = 0

    var isSaved: Bool {
        savedPlaylistID != nil
    }

    init(service: LocalAIService = LocalAIService()) {
        self.service = service
    }

    func startGeneration(items: [PlaylistItem], configuration: LocalAIConfiguration) {
        generationTask?.cancel()
        generationTask = Task { [weak self] in
            await self?.generate(items: items, configuration: configuration)
        }
    }

    func cancel() {
        generationTask?.cancel()
        generationTask = nil
        generationID &+= 1
        isGenerating = false
    }

    func generate(items: [PlaylistItem], configuration: LocalAIConfiguration) async {
        guard Task.isCancelled == false else { return }
        generationID &+= 1
        let currentGenerationID = generationID
        isGenerating = true
        draft = nil
        savedPlaylistID = nil
        statusMessage = nil
        errorMessage = nil
        defer {
            if generationID == currentGenerationID {
                isGenerating = false
                generationTask = nil
            }
        }

        do {
            let result = try await service.generatePlaylist(
                request: request,
                items: items,
                configuration: configuration
            )
            guard Task.isCancelled == false, generationID == currentGenerationID else { return }
            draft = result
            savedPlaylistID = nil
            playlistName = result.criteria.name
        } catch is CancellationError {
            return
        } catch {
            guard Task.isCancelled == false, generationID == currentGenerationID else { return }
            errorMessage = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
        }
    }

    func save(using settings: SettingsStore) {
        guard let draft else { return }
        let cleanName = playlistName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanName.isEmpty == false else { return }
        let isUpdating = savedPlaylistID != nil
        let id = savedPlaylistID ?? UUID()
        savedPlaylistID = id
        settings.savePlaylist(Playlist(id: id, name: cleanName, fileURLs: draft.items.map(\.fileURL)))
        if isUpdating {
            statusMessage = "Updated “\(cleanName)” with \(draft.items.count) songs."
        } else {
            statusMessage = "Saved “\(cleanName)” with \(draft.items.count) songs."
        }
    }
}
