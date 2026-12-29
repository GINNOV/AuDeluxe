import Foundation
import Testing
@testable import AuDeluxe

struct ModuleFormatTests {
    @Test("Every declared module extension is recognized", arguments: ModuleFormat.supportedExtensions)
    func declaredExtensionIsRecognized(extension fileExtension: String) {
        // Given
        let url = URL(fileURLWithPath: "/tmp/song.\(fileExtension.uppercased())")

        // When
        let isSupported = ModuleFormat.isSupported(url)

        // Then
        #expect(isSupported)
    }

    @Test("Unrelated audio extensions are rejected")
    func unrelatedExtensionIsRejected() {
        // Given
        let url = URL(fileURLWithPath: "/tmp/song.mp3")

        // When
        let isSupported = ModuleFormat.isSupported(url)

        // Then
        #expect(!isSupported)
    }

    @Test("Malformed module data is rejected")
    func malformedModuleDataIsRejected() {
        // Given
        let malformedURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("mod")
        try? Data("not a tracker module".utf8).write(to: malformedURL)
        defer { try? FileManager.default.removeItem(at: malformedURL) }

        // When
        let metadata = getMetadata(
            for: malformedURL,
            ratingKey: "test.rating",
            titleKey: "test.title",
            artistKey: "test.artist"
        )

        // Then
        #expect(metadata == nil)
    }

    @Test("App and Quick Look Info.plist register tracker module UTIs including VLC MOD")
    func infoPlistsRegisterModuleDocumentTypes() throws {
        let testBundleURL = Bundle(for: ModuleFormatBundleToken.self).bundleURL
        let pluginsURL = testBundleURL.deletingLastPathComponent()
        let contentsURL = pluginsURL.deletingLastPathComponent()

        let appPlistURL = contentsURL.appendingPathComponent("Info.plist")
        let appPlist = try #require(NSDictionary(contentsOf: appPlistURL) as? [String: Any])
        let docTypes = try #require(appPlist["CFBundleDocumentTypes"] as? [[String: Any]])
        let claimedAppUTIs = Set(docTypes.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] })

        let expectedUTIs: Set<String> = [
            "com.theblifemovement.audeluxe.module",
            "com.theblifemovement.audeluxe.8svx",
            "org.videolan.mod",
            "com.firecore.fileformat.mod",
            "org.videolan.s3m",
            "org.videolan.xm",
            "org.videolan.it",
        ]
        #expect(expectedUTIs.isSubset(of: claimedAppUTIs))

        let qlPlistURL = pluginsURL
            .appendingPathComponent("AuDeluxeQL.appex")
            .appendingPathComponent("Contents")
            .appendingPathComponent("Info.plist")
        let qlPlist = try #require(NSDictionary(contentsOf: qlPlistURL) as? [String: Any])
        let qlExt = try #require(qlPlist["NSExtension"] as? [String: Any])
        let qlAttrs = try #require(qlExt["NSExtensionAttributes"] as? [String: Any])
        let qlUTIs = Set(qlAttrs["QLSupportedContentTypes"] as? [String] ?? [])
        #expect(expectedUTIs.isSubset(of: qlUTIs))
    }

    @Test("Classic Amiga prefix filenames are recognized and normalized")
    func amigaPrefixFilenamesAreRecognizedAndNormalized() {
        #expect(ModuleFormat.isSupported(URL(fileURLWithPath: "/Music/mod.axelf")))
        #expect(ModuleFormat.isSupported(URL(fileURLWithPath: "/Music/MOD.INTRO")))
        #expect(ModuleFormat.isSupported(URL(fileURLWithPath: "/Music/med.title")))
        #expect(ModuleFormat.matchedExtension(forFilename: "mod.axelf") == "mod")
        #expect(ModuleFormat.matchedExtension(forFilename: "mod") == nil)
        #expect(!ModuleFormat.isSupported(URL(fileURLWithPath: "/Music/mod")))
        #expect(!ModuleFormat.isSupported(URL(fileURLWithPath: "/Music/mod.")))

        #expect(ModuleFormat.normalizedFilename(for: "mod.axelf", fallbackExtension: "mod") == "axelf.mod")
        #expect(ModuleFormat.normalizedFilename(for: "MOD.Intro", fallbackExtension: "mod") == "Intro.mod")
        #expect(ModuleFormat.normalizedFilename(for: "laser", fallbackExtension: "8svx") == "laser.8svx")
        #expect(ModuleFormat.normalizedFilename(for: "song.xm", fallbackExtension: "mod") == "song.xm")
    }
}

private final class ModuleFormatBundleToken {}
