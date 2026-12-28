import Foundation
import Testing
@testable import AuDeluxe

@MainActor
struct SettingsStoreTests {
    @Test("New preferences persist across settings-store instances")
    func newPreferencesPersist() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let playlistID = UUID()

        let settings = SettingsStore(userDefaults: defaults)
        settings.checkForUpdatesOnLaunch = false
        settings.playPlaylistOnLaunch = true
        settings.startupPlaylistID = playlistID
        settings.localAIEnabled = true
        settings.localAIProvider = .ollama
        settings.localAIModelName = "qwen2.5"
        settings.localAIEndpoint = "http://localhost:11434"
        let customWavSettings = WavExportSettings(
            sampleRate: .hz48000,
            bitDepth: .pcm24,
            channels: .mono,
            stereoSeparation: 80,
            interpolation: .cubic,
            repeatCount: 2
        )
        settings.wavExportSettings = customWavSettings

        let restored = SettingsStore(userDefaults: defaults)
        #expect(restored.checkForUpdatesOnLaunch == false)
        #expect(restored.playPlaylistOnLaunch)
        #expect(restored.startupPlaylistID == playlistID)
        #expect(restored.localAIEnabled)
        #expect(restored.localAIProvider == .ollama)
        #expect(restored.localAIModelName == "qwen2.5")
        #expect(restored.localAIEndpoint == "http://localhost:11434")
        #expect(restored.wavExportSettings == customWavSettings)
    }

    @Test("Startup playlist resolves from saved playlists")
    func startupPlaylistResolves() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let playlist = Playlist(name: "Morning", fileURLs: [])
        let settings = SettingsStore(userDefaults: defaults)

        settings.savePlaylist(playlist)
        settings.startupPlaylistID = playlist.id

        #expect(settings.startupPlaylist == playlist)
    }

    @Test("Deleting the startup playlist disables startup playback")
    func deletingStartupPlaylistClearsSelection() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }
        let playlist = Playlist(name: "Morning", fileURLs: [])
        let settings = SettingsStore(userDefaults: defaults)
        settings.savePlaylist(playlist)
        settings.startupPlaylistID = playlist.id
        settings.playPlaylistOnLaunch = true

        settings.deletePlaylist(playlist)

        #expect(settings.startupPlaylistID == nil)
        #expect(settings.playPlaylistOnLaunch == false)
    }

    @Test("Replacing a file URL updates playlists, avoids duplicates, and persists changes")
    func replaceFileURLUpdatesOrderAvoidsDuplicatesAndPersists() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let urlA = URL(fileURLWithPath: "/Music/a.mod")
        let urlB = URL(fileURLWithPath: "/Music/b.mod")
        let nonStandardB = URL(fileURLWithPath: "/Music/sub/../b.mod")
        let urlC = URL(fileURLWithPath: "/Music/c.mod")
        let urlD = URL(fileURLWithPath: "/Music/d.mod")

        let replacedPlaylist = Playlist(name: "Replaced", fileURLs: [urlA, urlB, urlC])
        let duplicateBeforePlaylist = Playlist(name: "DupBefore", fileURLs: [urlD, urlB, urlC])
        let duplicateAfterPlaylist = Playlist(name: "DupAfter", fileURLs: [urlC, urlB, urlD])
        let repeatedOldPlaylist = Playlist(name: "RepeatedOld", fileURLs: [urlB, urlA, urlB])
        let unchangedPlaylist = Playlist(name: "Unchanged", fileURLs: [urlA, urlC])

        let settings = SettingsStore(userDefaults: defaults)
        settings.savePlaylist(replacedPlaylist)
        settings.savePlaylist(duplicateBeforePlaylist)
        settings.savePlaylist(duplicateAfterPlaylist)
        settings.savePlaylist(repeatedOldPlaylist)
        settings.savePlaylist(unchangedPlaylist)

        settings.replaceFileURL(nonStandardB, with: urlD)

        let restored = SettingsStore(userDefaults: defaults)
        #expect(restored.playlists.first { $0.id == replacedPlaylist.id }?.fileURLs == [urlA, urlD, urlC])
        #expect(restored.playlists.first { $0.id == duplicateBeforePlaylist.id }?.fileURLs == [urlD, urlC])
        #expect(restored.playlists.first { $0.id == duplicateAfterPlaylist.id }?.fileURLs == [urlC, urlD])
        #expect(restored.playlists.first { $0.id == repeatedOldPlaylist.id }?.fileURLs == [urlD, urlA])
        #expect(restored.playlists.first { $0.id == unchangedPlaylist.id }?.fileURLs == [urlA, urlC])

        defaults.removeObject(forKey: "customPlaylists")
        settings.replaceFileURL(URL(fileURLWithPath: "/Music/missing.mod"), with: urlD)
        #expect(defaults.data(forKey: "customPlaylists") == nil)
    }

    @Test("Removing a file URL removes matching entries and persists changes")
    func removeFileURLRemovesMatchesAndPersists() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let urlA = URL(fileURLWithPath: "/Music/a.mod")
        let urlB = URL(fileURLWithPath: "/Music/b.mod")
        let nonStandardB = URL(fileURLWithPath: "/Music/sub/../b.mod")
        let urlC = URL(fileURLWithPath: "/Music/c.mod")

        let first = Playlist(name: "First", fileURLs: [urlA, urlB, urlC])
        let second = Playlist(name: "Second", fileURLs: [urlB, urlC, urlB])
        let third = Playlist(name: "Third", fileURLs: [urlA, urlC])

        let settings = SettingsStore(userDefaults: defaults)
        settings.savePlaylist(first)
        settings.savePlaylist(second)
        settings.savePlaylist(third)

        settings.removeFileURL(nonStandardB)

        let restored = SettingsStore(userDefaults: defaults)
        #expect(restored.playlists.first { $0.id == first.id }?.fileURLs == [urlA, urlC])
        #expect(restored.playlists.first { $0.id == second.id }?.fileURLs == [urlC])
        #expect(restored.playlists.first { $0.id == third.id }?.fileURLs == [urlA, urlC])

        defaults.removeObject(forKey: "customPlaylists")
        settings.removeFileURL(urlB)
        #expect(defaults.data(forKey: "customPlaylists") == nil)
    }

    @Test("Music folder URL starts nil and clears on clearMusicFolder")
    func musicFolderURLStartsNilAndClears() throws {
        let suiteName = "SettingsStoreTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let emptySettings = SettingsStore(userDefaults: defaults)
        #expect(emptySettings.musicFolderURL == nil)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let bookmark: Data
        let creationOptions: URL.BookmarkCreationOptions
        let resolutionOptions: URL.BookmarkResolutionOptions
        do {
            bookmark = try tempDir.bookmarkData(
                options: .withSecurityScope,
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            creationOptions = .withSecurityScope
            resolutionOptions = .withSecurityScope
        } catch let error as NSError
            where error.domain == NSCocoaErrorDomain
                && error.code == NSFileReadUnknownError
                && (error.userInfo[NSDebugDescriptionErrorKey] as? String)?.contains("ScopedBookmarksAgent") == true {
            // Headless macOS LaunchDaemons have no Aqua ScopedBookmarksAgent session;
            // fall back to a standard file bookmark so resolution and clearing stay tested.
            bookmark = try tempDir.bookmarkData(
                options: [],
                includingResourceValuesForKeys: nil,
                relativeTo: nil
            )
            creationOptions = []
            resolutionOptions = []
        }
        defaults.set(bookmark, forKey: "musicFolderBookmark")

        let settings = SettingsStore(
            userDefaults: defaults,
            bookmarkCreationOptions: creationOptions,
            bookmarkResolutionOptions: resolutionOptions
        )
        #expect(settings.musicFolderURL?.resolvingSymlinksInPath().standardizedFileURL
            == tempDir.resolvingSymlinksInPath().standardizedFileURL)

        settings.clearMusicFolder()

        #expect(settings.musicFolderBookmark == nil)
        #expect(settings.musicFolderURL == nil)
        #expect(defaults.data(forKey: "musicFolderBookmark") == nil)
    }
}
