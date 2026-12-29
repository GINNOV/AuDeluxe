import Foundation

enum ModuleFormat {
    static let supportedExtensions = [
        "mod", "s3m", "xm", "it", "med", "okt", "mtm", "669", "dsm", "far", "ptm", "ult",
        "amf", "ams", "dbm", "dmf", "imf", "j2b", "mdl", "mo3", "psm", "stm", "stx", "umx",
    ]

    /// Classic Amiga naming conventions place the tracker tag as a prefix (e.g. `mod.axelf`, `med.intro`).
    static let amigaPrefixTags = [
        "mod", "med", "okt", "s3m", "xm", "it", "mtm", "669", "dsm", "far", "ptm", "ult",
        "amf", "ams", "dbm", "dmf", "imf", "j2b", "mdl", "mo3", "psm", "stm", "stx", "umx",
    ]

    private static let extensionSet = Set(supportedExtensions)
    private static let prefixTagSet = Set(amigaPrefixTags)

    static func matchedExtension(for fileURL: URL) -> String? {
        matchedExtension(forFilename: fileURL.lastPathComponent)
    }

    static func matchedExtension(forFilename filename: String) -> String? {
        let lowercased = filename.lowercased()
        let pathExt = (lowercased as NSString).pathExtension
        if !pathExt.isEmpty, extensionSet.contains(pathExt) {
            return pathExt
        }

        if let dotIndex = lowercased.firstIndex(of: ".") {
            let prefix = String(lowercased[..<dotIndex])
            let remainder = lowercased[lowercased.index(after: dotIndex)...]
            if !remainder.isEmpty, prefixTagSet.contains(prefix) {
                return prefix
            }
        }
        return nil
    }

    static func isSupported(_ fileURL: URL) -> Bool {
        matchedExtension(for: fileURL) != nil
    }

    /// Converts classic Amiga prefix names (`mod.axelf` -> `axelf.mod`) and appends `fallbackExtension` if missing.
    static func normalizedFilename(for rawName: String, fallbackExtension: String) -> String {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let sanitized = trimmed
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: ":", with: "_")
        let baseName = sanitized.isEmpty ? "track" : sanitized
        let lowercased = baseName.lowercased()

        let ext = (lowercased as NSString).pathExtension
        if !ext.isEmpty, (extensionSet.contains(ext) || ext == fallbackExtension.lowercased()) {
            return baseName
        }

        if let dotIndex = baseName.firstIndex(of: ".") {
            let prefix = String(baseName[..<dotIndex]).lowercased()
            let remainder = String(baseName[baseName.index(after: dotIndex)...])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            if !remainder.isEmpty, prefixTagSet.contains(prefix) {
                return "\(remainder).\(prefix)"
            }
        }

        return "\(baseName).\(fallbackExtension.lowercased())"
    }
}
