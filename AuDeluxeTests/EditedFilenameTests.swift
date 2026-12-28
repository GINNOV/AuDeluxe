import Foundation
import Testing
@testable import AuDeluxe

struct EditedFilenameTests {
    @Test("An edited filename preserves internal spaces and the chosen extension")
    func editedFilenamePreservesSpacesAndExtension() throws {
        // Given
        let original = URL(fileURLWithPath: "/Music/MODS/original.mod")

        // When
        let destination = try EditedFilename.destinationURL(
            for: original,
            editedFilename: "  Summer Breeze.xm  "
        )

        // Then
        #expect(destination.lastPathComponent == "Summer Breeze.xm")
        #expect(destination.deletingLastPathComponent() == original.deletingLastPathComponent())
    }

    @Test("Invalid filenames are rejected", arguments: [
        "",
        "   \n\t  ",
        ".",
        "..",
        "  ..  ",
        "a/b.mod",
        "a:b.mod",
        "/absolute.mod",
        "trailing.mod/",
    ])
    func invalidFilenamesAreRejected(invalidFilename: String) {
        // Given
        let original = URL(fileURLWithPath: "/Music/MODS/original.mod")

        // When
        let error = #expect(throws: FileOperationError.self) {
            try EditedFilename.destinationURL(for: original, editedFilename: invalidFilename)
        }

        // Then
        #expect(error == .mutationFailed("Enter a valid filename without folder separators or colons."))
    }
}
