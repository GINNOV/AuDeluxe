import Foundation
import Testing
@testable import AuDeluxe

struct LocalAIRequestTests {
    @Test("Provider request uses its compatible chat endpoint", arguments: [
        (LocalAIProvider.lmStudio, "http://localhost:1234/v1", "/v1/chat/completions"),
        (LocalAIProvider.ollama, "http://localhost:11434", "/api/chat"),
        (LocalAIProvider.openAICompatible, "http://localhost:8080/v1", "/v1/chat/completions")
    ])
    func providerUsesChatEndpoint(provider: LocalAIProvider, endpoint: String, expectedPath: String) throws {
        // Given
        let configuration = LocalAIConfiguration(provider: provider, modelName: "local-model", endpoint: endpoint)

        // When
        let request = try LocalAIRequest.make(configuration: configuration, prompt: "{}")

        // Then
        #expect(request.url?.path == expectedPath)
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
    }

    @Test("Provider response exposes the assistant JSON", arguments: [
        (LocalAIProvider.lmStudio, "{\"choices\":[{\"message\":{\"content\":\"{\\\"name\\\":\\\"Mix\\\"}\"}}]}"),
        (LocalAIProvider.ollama, "{\"message\":{\"content\":\"{\\\"name\\\":\\\"Mix\\\"}\"}}")
    ])
    func providerResponseExposesContent(provider: LocalAIProvider, payload: String) throws {
        // Given
        let data = Data(payload.utf8)

        // When
        let content = try LocalAIResponse.content(from: data, provider: provider)

        // Then
        #expect(content == "{\"name\":\"Mix\"}")
    }

    @Test("Chat endpoint normalizes trailing slashes and /api suffixes", arguments: [
        (LocalAIProvider.lmStudio, "http://localhost:1234/v1/", "/v1/chat/completions"),
        (LocalAIProvider.lmStudio, "http://localhost:1234/v1/chat/completions/", "/v1/chat/completions"),
        (LocalAIProvider.openAICompatible, "http://localhost:8080/chat/completions/", "/chat/completions"),
        (LocalAIProvider.ollama, "http://localhost:11434/", "/api/chat"),
        (LocalAIProvider.ollama, "http://localhost:11434/api", "/api/chat"),
        (LocalAIProvider.ollama, "http://localhost:11434/api/", "/api/chat"),
        (LocalAIProvider.ollama, "http://localhost:11434/api/chat/", "/api/chat")
    ])
    func chatEndpointNormalizesPaths(provider: LocalAIProvider, endpoint: String, expectedPath: String) throws {
        // Given
        let configuration = LocalAIConfiguration(provider: provider, modelName: "local-model", endpoint: endpoint)

        // When
        let request = try LocalAIRequest.make(configuration: configuration, prompt: "{}")

        // Then
        #expect(request.url?.path == expectedPath)
        #expect(request.timeoutInterval == 120)
    }

    @Test("Availability endpoint normalizes trailing slashes and /api suffixes", arguments: [
        (LocalAIProvider.lmStudio, "http://localhost:1234/v1/", "/v1/models"),
        (LocalAIProvider.lmStudio, "http://localhost:1234/v1/chat/completions/", "/v1/models"),
        (LocalAIProvider.ollama, "http://localhost:11434/", "/api/tags"),
        (LocalAIProvider.ollama, "http://localhost:11434/api", "/api/tags"),
        (LocalAIProvider.ollama, "http://localhost:11434/api/", "/api/tags"),
        (LocalAIProvider.ollama, "http://localhost:11434/api/chat/", "/api/tags")
    ])
    func availabilityEndpointNormalizesPaths(provider: LocalAIProvider, endpoint: String, expectedPath: String) throws {
        // Given
        let configuration = LocalAIConfiguration(provider: provider, modelName: "", endpoint: endpoint)

        // When
        let request = try LocalAIRequest.availabilityRequest(configuration: configuration)

        // Then
        #expect(request.url?.path == expectedPath)
        #expect(request.httpMethod == "GET")
        #expect(request.timeoutInterval == 3)
        #expect(request.value(forHTTPHeaderField: "Accept") == "application/json")
    }

    @Test("Endpoint whitespace is trimmed and query parameters are preserved")
    func endpointWhitespaceTrimmedAndQueryPreserved() throws {
        // Given
        let configuration = LocalAIConfiguration(
            provider: .openAICompatible,
            modelName: "  local-model  ",
            endpoint: "  https://localhost:8080/v1/?api-version=1  "
        )

        // When
        try LocalAIRequest.validate(configuration: configuration)
        let request = try LocalAIRequest.make(configuration: configuration, prompt: "{}")

        // Then
        #expect(request.url?.scheme == "https")
        #expect(request.url?.host == "localhost")
        #expect(request.url?.path == "/v1/chat/completions")
        #expect(request.url?.query == "api-version=1")
    }

    @Test("Validate rejects empty or whitespace-only model names", arguments: ["", "   \n\t "])
    func validateRejectsMissingModel(modelName: String) {
        // Given
        let configuration = LocalAIConfiguration(
            provider: .lmStudio,
            modelName: modelName,
            endpoint: "http://localhost:1234/v1"
        )

        // When / Then
        #expect(throws: AIPlaylistError.missingModel) {
            try LocalAIRequest.validate(configuration: configuration)
        }
    }

    @Test("Validate and availability reject non-http or hostless endpoints", arguments: [
        "ftp://localhost:1234/v1",
        "file:///tmp/model",
        "http:///v1",
        "",
        "   "
    ])
    func rejectsInvalidEndpoints(endpoint: String) {
        // Given
        let configuration = LocalAIConfiguration(
            provider: .lmStudio,
            modelName: "local-model",
            endpoint: endpoint
        )

        // When / Then
        #expect(throws: AIPlaylistError.invalidEndpoint) {
            try LocalAIRequest.validate(configuration: configuration)
        }
        #expect(throws: AIPlaylistError.invalidEndpoint) {
            try LocalAIRequest.availabilityRequest(configuration: configuration)
        }
    }
}
