import Foundation

enum LocalAIRequest {
    private struct Message: Encodable {
        let role: String
        let content: String
    }

    private struct OpenAIBody: Encodable {
        let model: String
        let messages: [Message]
        let temperature: Double
    }

    private struct OllamaBody: Encodable {
        let model: String
        let messages: [Message]
        let stream: Bool
        let format: String
    }

    static func validate(configuration: LocalAIConfiguration) throws {
        _ = try validatedConfiguration(configuration)
    }

    static func make(configuration: LocalAIConfiguration, prompt: String) throws -> URLRequest {
        let (baseURL, modelName) = try validatedConfiguration(configuration)

        let message = Message(role: "user", content: prompt)
        let url: URL
        let body: Data
        switch configuration.provider {
        case .ollama:
            url = try replacingPath(in: baseURL) { path in
                if path.hasSuffix("/api/chat") {
                    return path
                } else if path.hasSuffix("/api") {
                    return path + "/chat"
                } else {
                    return path + "/api/chat"
                }
            }
            body = try JSONEncoder().encode(OllamaBody(model: modelName, messages: [message], stream: false, format: "json"))
        case .lmStudio, .openAICompatible:
            url = try replacingPath(in: baseURL) { path in
                if path.hasSuffix("/chat/completions") {
                    return path
                } else {
                    return path + "/chat/completions"
                }
            }
            body = try JSONEncoder().encode(OpenAIBody(model: modelName, messages: [message], temperature: 0.1))
        }

        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = body
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        return request
    }

    static func availabilityRequest(configuration: LocalAIConfiguration) throws -> URLRequest {
        let baseURL = try validatedBaseURL(from: configuration.endpoint)

        let url: URL
        switch configuration.provider {
        case .ollama:
            url = try replacingPath(in: baseURL) { path in
                if path.hasSuffix("/api/chat") {
                    return String(path.dropLast("/api/chat".count)) + "/api/tags"
                } else if path.hasSuffix("/api") {
                    return path + "/tags"
                } else {
                    return path + "/api/tags"
                }
            }
        case .lmStudio, .openAICompatible:
            url = try replacingPath(in: baseURL) { path in
                if path.hasSuffix("/chat/completions") {
                    return String(path.dropLast("/chat/completions".count)) + "/models"
                } else {
                    return path + "/models"
                }
            }
        }

        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 3
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    @discardableResult
    private static func validatedConfiguration(_ configuration: LocalAIConfiguration) throws -> (baseURL: URL, modelName: String) {
        let modelName = configuration.modelName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard modelName.isEmpty == false else { throw AIPlaylistError.missingModel }
        let baseURL = try validatedBaseURL(from: configuration.endpoint)
        return (baseURL: baseURL, modelName: modelName)
    }

    private static func validatedBaseURL(from endpoint: String) throws -> URL {
        let trimmedEndpoint = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmedEndpoint),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              host.isEmpty == false else {
            throw AIPlaylistError.invalidEndpoint
        }
        return url
    }

    private static func replacingPath(in baseURL: URL, transform: (String) -> String) throws -> URL {
        guard var components = URLComponents(url: baseURL, resolvingAgainstBaseURL: false) else {
            throw AIPlaylistError.invalidEndpoint
        }
        var path = components.path
        while path.hasSuffix("/") {
            path.removeLast()
        }
        components.path = transform(path)
        guard let url = components.url else {
            throw AIPlaylistError.invalidEndpoint
        }
        return url
    }
}
