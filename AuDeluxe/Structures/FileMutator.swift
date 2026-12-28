import Foundation

enum FileOperationError: LocalizedError, Equatable, Identifiable {
    case accessDenied
    case destinationExists(URL)
    case mutationFailed(String)
    case rollbackFailed(String)

    var id: String { errorDescription ?? String(describing: self) }

    var errorDescription: String? {
        switch self {
        case .accessDenied:
            "AuDeluxe could not access the selected music folder."
        case .destinationExists(let url):
            "A file named “\(url.lastPathComponent)” already exists."
        case .mutationFailed(let message):
            "The file could not be updated: \(message)"
        case .rollbackFailed(let message):
            "The update failed and the original filename could not be restored: \(message)"
        }
    }
}

enum FileMutator {
    static func update(
        from originalURL: URL,
        to destinationURL: URL,
        writeMetadata: (URL) throws -> Void
    ) throws {
        let fileManager = FileManager.default
        let shouldRename = originalURL.standardizedFileURL != destinationURL.standardizedFileURL
        var isCaseOnlyRename = false

        if shouldRename, fileManager.fileExists(atPath: destinationURL.path) {
            let sameParent = originalURL.deletingLastPathComponent().standardizedFileURL
                == destinationURL.deletingLastPathComponent().standardizedFileURL
            let sameNameIgnoringCase = originalURL.lastPathComponent
                .caseInsensitiveCompare(destinationURL.lastPathComponent) == .orderedSame
            if sameParent && sameNameIgnoringCase && refersToSameFile(originalURL, destinationURL) {
                isCaseOnlyRename = true
            } else {
                throw FileOperationError.destinationExists(destinationURL)
            }
        }

        if shouldRename {
            do {
                if isCaseOnlyRename {
                    try moveItemTwoStep(from: originalURL, to: destinationURL, fileManager: fileManager)
                } else {
                    try fileManager.moveItem(at: originalURL, to: destinationURL)
                }
            } catch let error as FileOperationError {
                throw error
            } catch {
                throw FileOperationError.mutationFailed(error.localizedDescription)
            }
        }

        do {
            try writeMetadata(shouldRename ? destinationURL : originalURL)
        } catch let operationError {
            guard shouldRename, fileManager.fileExists(atPath: destinationURL.path) else {
                throw FileOperationError.mutationFailed(operationError.localizedDescription)
            }
            do {
                if isCaseOnlyRename {
                    try moveItemTwoStep(from: destinationURL, to: originalURL, fileManager: fileManager)
                } else {
                    try fileManager.moveItem(at: destinationURL, to: originalURL)
                }
            } catch let rollbackError as FileOperationError {
                throw rollbackError
            } catch {
                throw FileOperationError.rollbackFailed(error.localizedDescription)
            }
            throw FileOperationError.mutationFailed(operationError.localizedDescription)
        }
    }

    private static func refersToSameFile(_ firstURL: URL, _ secondURL: URL) -> Bool {
        var first = firstURL
        var second = secondURL
        first.removeCachedResourceValue(forKey: .fileResourceIdentifierKey)
        second.removeCachedResourceValue(forKey: .fileResourceIdentifierKey)
        guard let firstID = try? first.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier,
              let secondID = try? second.resourceValues(forKeys: [.fileResourceIdentifierKey]).fileResourceIdentifier else {
            return false
        }
        return firstID.isEqual(secondID)
    }

    private static func uniqueTempURL(nextTo targetURL: URL, fileManager: FileManager) -> URL {
        let directory = targetURL.deletingLastPathComponent()
        var candidate: URL
        repeat {
            candidate = directory.appendingPathComponent(".audeluxe-rename-\(UUID().uuidString)")
        } while fileManager.fileExists(atPath: candidate.path)
        return candidate
    }

    private static func moveItemTwoStep(
        from sourceURL: URL,
        to targetURL: URL,
        fileManager: FileManager
    ) throws {
        let tempURL = uniqueTempURL(nextTo: targetURL, fileManager: fileManager)
        try fileManager.moveItem(at: sourceURL, to: tempURL)
        do {
            try fileManager.moveItem(at: tempURL, to: targetURL)
        } catch let moveError {
            do {
                try fileManager.moveItem(at: tempURL, to: sourceURL)
            } catch let rollbackError {
                throw FileOperationError.rollbackFailed(rollbackError.localizedDescription)
            }
            throw moveError
        }
    }
}
