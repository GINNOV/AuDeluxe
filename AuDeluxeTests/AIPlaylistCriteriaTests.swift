import Foundation
import Testing
@testable import AuDeluxe

struct AIPlaylistCriteriaTests {
    @Test("Criteria decode from a fenced local-model response")
    func criteriaDecodeFromFencedResponse() throws {
        // Given
        let response = """
        ```json
        {"name":"Jazz break","folderTerms":["Jazz"],"fileTypes":["mod"],"minimumRating":3,"limit":12}
        ```
        """

        // When
        let criteria = try AIPlaylistCriteria.decodeModelResponse(response)

        // Then
        #expect(criteria.name == "Jazz break")
        #expect(criteria.folderTerms == ["Jazz"])
        #expect(criteria.fileTypes == ["MOD"])
        #expect(criteria.minimumRating == 3)
        #expect(criteria.limit == 12)
    }

    @Test("Missing optional criteria use safe defaults")
    func missingCriteriaUseDefaults() throws {
        // Given
        let response = "{\"name\":\"Everything\"}"

        // When
        let criteria = try AIPlaylistCriteria.decodeModelResponse(response)

        // Then
        #expect(criteria.titleTerms.isEmpty)
        #expect(criteria.artistTerms.isEmpty)
        #expect(criteria.folderTerms.isEmpty)
        #expect(criteria.fileTypes.isEmpty)
        #expect(criteria.limit == 25)
    }

    @Test("Think blocks containing JSON are ignored before decoding criteria")
    func thinkBlockIsIgnoredBeforeDecoding() throws {
        // Given
        let response = """
        <THINK>
        {"ignored":true}
        </THINK>
        {"name":"Focus","folderTerms":["Ambient"],"limit":10}
        """

        // When
        let criteria = try AIPlaylistCriteria.decodeModelResponse(response)

        // Then
        #expect(criteria.name == "Focus")
        #expect(criteria.folderTerms == ["Ambient"])
        #expect(criteria.limit == 10)
    }

    @Test("Commentary with braces before and after JSON is skipped")
    func commentaryWithBracesIsSkipped() throws {
        // Given
        let response = "Draft {not json} -> {\"name\":\"Late Night\",\"artistTerms\":[\"Moby\"]} (extra {note})"

        // When
        let criteria = try AIPlaylistCriteria.decodeModelResponse(response)

        // Then
        #expect(criteria.name == "Late Night")
        #expect(criteria.artistTerms == ["Moby"])
    }

    @Test("Escaped quotes, backslashes, and braces inside JSON strings decode intact")
    func escapedBracesInsideStringsDecodeIntact() throws {
        // Given
        let response = #"""
        {"name":"Live {Set} \"1\" \\ {End}","titleTerms":["foo}bar","baz{qux"]}
        """#

        // When
        let criteria = try AIPlaylistCriteria.decodeModelResponse(response)

        // Then
        #expect(criteria.name == #"Live {Set} "1" \ {End}"#)
        #expect(criteria.titleTerms == ["foo}bar", "baz{qux"])
    }

    @Test("Terms and file types are trimmed and leading dots are stripped")
    func termsAndFileTypesAreNormalized() {
        // Given / When
        let criteria = AIPlaylistCriteria(
            name: "  Trimmed  ",
            titleTerms: ["  Sunset ", "   ", "\n"],
            artistTerms: ["\tMoby\n", ""],
            folderTerms: [" Jazz ", " "],
            fileTypes: [" .mod ", "..xm", ".", "   ", "s3m"]
        )

        // Then
        #expect(criteria.name == "Trimmed")
        #expect(criteria.titleTerms == ["Sunset"])
        #expect(criteria.artistTerms == ["Moby"])
        #expect(criteria.folderTerms == ["Jazz"])
        #expect(criteria.fileTypes == ["MOD", "XM", "S3M"])
    }

    @Test("Durations drop negative or non-finite values and swap reversed bounds")
    func durationsAreNormalized() {
        // Given / When
        let swapped = AIPlaylistCriteria(name: "Swapped", minimumDuration: 240, maximumDuration: 60)
        let invalid = AIPlaylistCriteria(name: "Invalid", minimumDuration: -10, maximumDuration: .infinity)
        let minOnly = AIPlaylistCriteria(name: "Min Only", minimumDuration: 30, maximumDuration: -5)
        let maxOnly = AIPlaylistCriteria(name: "Max Only", minimumDuration: .nan, maximumDuration: 120)

        // Then
        #expect(swapped.minimumDuration == 60)
        #expect(swapped.maximumDuration == 240)
        #expect(invalid.minimumDuration == nil)
        #expect(invalid.maximumDuration == nil)
        #expect(minOnly.minimumDuration == 30)
        #expect(minOnly.maximumDuration == nil)
        #expect(maxOnly.minimumDuration == nil)
        #expect(maxOnly.maximumDuration == 120)
    }
}
