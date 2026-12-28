import Foundation

struct AIPlaylistCriteria: Equatable, Decodable {
    private enum CodingKeys: String, CodingKey {
        case name
        case titleTerms
        case artistTerms
        case folderTerms
        case fileTypes
        case minimumDuration
        case maximumDuration
        case minimumRating
        case limit
    }

    let name: String
    let titleTerms: [String]
    let artistTerms: [String]
    let folderTerms: [String]
    let fileTypes: [String]
    let minimumDuration: TimeInterval?
    let maximumDuration: TimeInterval?
    let minimumRating: Int?
    let limit: Int

    init(
        name: String,
        titleTerms: [String] = [],
        artistTerms: [String] = [],
        folderTerms: [String] = [],
        fileTypes: [String] = [],
        minimumDuration: TimeInterval? = nil,
        maximumDuration: TimeInterval? = nil,
        minimumRating: Int? = nil,
        limit: Int = 25
    ) {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.name = cleanName.isEmpty ? "AI Playlist" : cleanName
        self.titleTerms = Self.normalizeTerms(titleTerms)
        self.artistTerms = Self.normalizeTerms(artistTerms)
        self.folderTerms = Self.normalizeTerms(folderTerms)
        self.fileTypes = Self.normalizeFileTypes(fileTypes)

        var minDuration = Self.normalizeDuration(minimumDuration)
        var maxDuration = Self.normalizeDuration(maximumDuration)
        if let minValue = minDuration, let maxValue = maxDuration, minValue > maxValue {
            swap(&minDuration, &maxDuration)
        }
        self.minimumDuration = minDuration
        self.maximumDuration = maxDuration

        self.minimumRating = minimumRating.map { min(max($0, 0), 5) }
        self.limit = min(max(limit, 1), 100)
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            name: try values.decodeIfPresent(String.self, forKey: .name) ?? "AI Playlist",
            titleTerms: try values.decodeIfPresent([String].self, forKey: .titleTerms) ?? [],
            artistTerms: try values.decodeIfPresent([String].self, forKey: .artistTerms) ?? [],
            folderTerms: try values.decodeIfPresent([String].self, forKey: .folderTerms) ?? [],
            fileTypes: try values.decodeIfPresent([String].self, forKey: .fileTypes) ?? [],
            minimumDuration: try values.decodeIfPresent(TimeInterval.self, forKey: .minimumDuration),
            maximumDuration: try values.decodeIfPresent(TimeInterval.self, forKey: .maximumDuration),
            minimumRating: try values.decodeIfPresent(Int.self, forKey: .minimumRating),
            limit: try values.decodeIfPresent(Int.self, forKey: .limit) ?? 25
        )
    }

    static func decodeModelResponse(_ response: String) throws -> AIPlaylistCriteria {
        let stripped = strippingThinkBlocks(from: response)
        let decoder = JSONDecoder()
        for candidate in jsonObjectCandidates(in: stripped) {
            if let criteria = try? decoder.decode(AIPlaylistCriteria.self, from: Data(candidate.utf8)) {
                return criteria
            }
        }
        throw AIPlaylistError.invalidResponse
    }

    private static func normalizeTerms(_ terms: [String]) -> [String] {
        terms
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.isEmpty == false }
    }

    private static func normalizeFileTypes(_ fileTypes: [String]) -> [String] {
        fileTypes.compactMap { raw in
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            let normalized = String(trimmed.drop { $0 == "." }).uppercased()
            return normalized.isEmpty ? nil : normalized
        }
    }

    private static func normalizeDuration(_ value: TimeInterval?) -> TimeInterval? {
        guard let value, value.isFinite, value >= 0 else { return nil }
        return value
    }

    private static func strippingThinkBlocks(from text: String) -> String {
        guard let regex = try? NSRegularExpression(
            pattern: "<think>.*?</think>",
            options: [.caseInsensitive, .dotMatchesLineSeparators]
        ) else {
            return text
        }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.stringByReplacingMatches(in: text, options: [], range: range, withTemplate: "")
    }

    private static func jsonObjectCandidates(in text: String) -> [String] {
        var candidates: [String] = []
        var depth = 0
        var startIndex: String.Index?
        var inString = false
        var isEscaped = false

        for index in text.indices {
            let character = text[index]

            if inString {
                if isEscaped {
                    isEscaped = false
                } else if character == "\\" {
                    isEscaped = true
                } else if character == "\"" {
                    inString = false
                }
                continue
            }

            if character == "\"" {
                if depth > 0 {
                    inString = true
                }
                continue
            }

            if character == "{" {
                if depth == 0 {
                    startIndex = index
                }
                depth += 1
            } else if character == "}" {
                if depth > 0 {
                    depth -= 1
                    if depth == 0, let start = startIndex {
                        candidates.append(String(text[start...index]))
                        startIndex = nil
                    }
                }
            }
        }

        return candidates
    }
}
