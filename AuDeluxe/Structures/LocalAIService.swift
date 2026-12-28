import Foundation

protocol LocalAIHTTPClient {
    func data(for request: URLRequest) async throws -> (Data, URLResponse)
}

extension URLSession: LocalAIHTTPClient {}

struct LocalAIService {
    private let client: any LocalAIHTTPClient

    init(client: any LocalAIHTTPClient = URLSession.shared) {
        self.client = client
    }

    func generatePlaylist(
        request: String,
        items: [PlaylistItem],
        configuration: LocalAIConfiguration
    ) async throws -> AIPlaylistDraft {
        guard items.isEmpty == false else { throw AIPlaylistError.emptyLibrary }
        let cleanRequest = request.trimmingCharacters(in: .whitespacesAndNewlines)
        guard cleanRequest.isEmpty == false else { throw AIPlaylistError.emptyRequest }

        try LocalAIRequest.validate(configuration: configuration)

        let availabilityRequest = try LocalAIRequest.availabilityRequest(configuration: configuration)
        do {
            let (_, response) = try await client.data(for: availabilityRequest)
            guard let httpResponse = response as? HTTPURLResponse,
                  200..<300 ~= httpResponse.statusCode else {
                throw AIPlaylistError.serverUnavailable
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as AIPlaylistError {
            throw error
        } catch {
            throw AIPlaylistError.serverUnavailable
        }

        let prompt = AIPlaylistPrompt.make(request: cleanRequest, items: items)
        let urlRequest = try LocalAIRequest.make(configuration: configuration, prompt: prompt)
        let result: (Data, URLResponse)
        do {
            result = try await client.data(for: urlRequest)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch let error as AIPlaylistError {
            throw error
        } catch {
            throw AIPlaylistError.serverUnavailable
        }
        let (data, response) = result
        guard let httpResponse = response as? HTTPURLResponse,
              200..<300 ~= httpResponse.statusCode else {
            throw AIPlaylistError.server(statusCode: (response as? HTTPURLResponse)?.statusCode ?? 0)
        }

        let content = try LocalAIResponse.content(from: data, provider: configuration.provider)
        let criteria = try AIPlaylistCriteria.decodeModelResponse(content)
        let matches = AIPlaylistMatcher.matches(in: items, criteria: criteria)
        guard matches.isEmpty == false else { throw AIPlaylistError.noMatches }
        return AIPlaylistDraft(criteria: criteria, items: matches)
    }
}
