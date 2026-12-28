import Foundation

enum EditedFilename {
    static func destinationURL(for originalURL: URL, editedFilename: String) throws -> URL {
        let filename = editedFilename.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !filename.isEmpty,
              filename != ".",
              filename != "..",
              !filename.contains("/"),
              !filename.contains(":"),
              filename == URL(fileURLWithPath: filename).lastPathComponent else {
            throw FileOperationError.mutationFailed("Enter a valid filename without folder separators or colons.")
        }
        return originalURL.deletingLastPathComponent().appendingPathComponent(filename)
    }
}
