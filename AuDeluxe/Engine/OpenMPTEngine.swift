//
//  OpenMPTEngine.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 7/15/25.
//

import AVFoundation
import CryptoKit
import Foundation
import SwiftUI

@MainActor
final class OpenMPTEngine: ObservableObject, Sendable {
    // MARK: - Published Properties
    @Published var isPlaying = false
    @Published var currentSongInfo: String?
    @Published var songDetails: String?
    @Published var currentSongDuration: TimeInterval = 0
    @Published var isLooping = false
    @Published var isShuffling = false
    @Published var isPaulaFilterEnabled = UserDefaults.standard.bool(forKey: "paulaFilterEnabled") {
        didSet {
            guard isPaulaFilterEnabled != oldValue else { return }
            UserDefaults.standard.set(isPaulaFilterEnabled, forKey: "paulaFilterEnabled")
            applyPaulaFilterChange()
        }
    }
    @Published var searchText: String = "" {
        didSet {
            guard searchText != oldValue else { return }
            rebuildPlaylistItems()
        }
    }
    @Published var presentedError: FileOperationError?
    @Published private(set) var scanStatus: LibraryScanStatus = .idle

    @Published var sortOrder: SortOrder = .name {
        didSet {
            guard sortOrder != oldValue else { return }
            rebuildPlaylistItems()
        }
    }

    // MARK: - Playback Progress
    let playbackProgress = PlaybackProgressState()

    // MARK: - Playlist Properties
    @Published var allPlaylistItems: [PlaylistItem] = [] {
        didSet {
            guard !isUpdatingQueueBatch else { return }
            rebuildPlaylistItems()
        }
    }
    @Published var activePlaylist: Playlist? = nil {
        didSet {
            guard activePlaylist != oldValue, !isUpdatingQueueBatch else { return }
            rebuildPlaylistItems()
        }
    }
    @Published private(set) var playlistItems: [PlaylistItem] = []
    private var shuffledURLs: [URL]?
    private var isUpdatingQueueBatch = false

    var isTrackerVisible = false

    // MARK: - Private Properties
    private let debug = false
    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private let processingFormat = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)!
    @Published private(set) var currentlyPlayingFileURL: URL?
    private var timeUpdateTask: Task<Void, Never>?
    private var trackerUpdateTask: Task<Void, Never>?
    private var patternCacheTask: Task<Void, Never>?
    private var scanTask: Task<Void, Never>?
    private var scanGeneration: UInt64 = 0
    private var playbackGeneration: UInt64 = 0
    private var playbackStartOffset: TimeInterval = 0

    private let moduleActor = ModuleActor()
    private let uiModuleActor = ModuleActor()

    private let visibleWindowSize = 51
    private var halfWindowSize: Int { visibleWindowSize / 2 }

    let supportedExtensions = ModuleFormat.supportedExtensions
    let ratingKey = "com.audeluxe.rating"
    let titleKey = "com.audeluxe.title"
    let artistKey = "com.audeluxe.artist"
    private var pendingBufferCount = 0
    private var reachedEndOfFile = false
    private let targetPendingBuffers = 10
    private var bufferGeneration: UInt64 = 0

    weak var settingsStore: SettingsStore?
    private var scannedMusicFolderURL: URL?
    private var loadedMusicFolderURL: URL?
    var onSongChange: ((PlaylistItem.ID) -> Void)?
    var onLibraryReady: (() -> Void)?
    private var configChangeObserver: Any?

    private var cacheURL: URL? {
        guard let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first else {
            return nil
        }
        guard let folderPath = scannedMusicFolderURL?.path else {
            return nil
        }
        let digest = SHA256.hash(data: Data(folderPath.utf8))
        let digestHex = digest.map { String(format: "%02x", $0) }.joined()
        let appDirectory = appSupport.appendingPathComponent("AuDeluxe")
        return appDirectory.appendingPathComponent("\(digestHex).audeluxecache")
    }

    // MARK: - Initialization & Setup
    init() {
        setupAudioEngine()
        Task {
            await moduleActor.setDebug(debug)
            await uiModuleActor.setDebug(debug)
        }
        if debug { print("OpenMPTEngine: Initialized and ready.") }
    }

    private func setupAudioEngine() {
        audioEngine.attach(playerNode)
        audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: processingFormat)
        if debug { print("OpenMPTEngine: Audio engine setup with format: \(processingFormat)") }

        configChangeObserver = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: audioEngine,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                let wasPlaying = self.isPlaying
                let currentFile = self.currentlyPlayingFileURL
                let currentFolder = self.scannedMusicFolderURL ?? self.settingsStore?.musicFolderURL
                let resumeTime = self.currentAudibleTime()
                let expectedGeneration = self.playbackGeneration &+ 1
                await self.stopAndReset()
                guard self.playbackGeneration == expectedGeneration else { return }
                if wasPlaying, let fileURL = currentFile {
                    await self.startPlayback(fileURL: fileURL, musicFolderURL: currentFolder, startingAt: resumeTime)
                }
            }
        }
    }

    // MARK: - Public Queue Methods
    func indexInQueue(for itemID: PlaylistItem.ID?) -> Int? {
        guard let itemID else { return nil }
        return playlistItems.firstIndex(where: { $0.id == itemID })
    }

    func canPlayPrevious(selectedID: PlaylistItem.ID?) -> Bool {
        guard let index = indexInQueue(for: selectedID) else { return false }
        return index > 0
    }

    func canPlayNext(selectedID: PlaylistItem.ID?) -> Bool {
        guard let index = indexInQueue(for: selectedID) else { return false }
        return index + 1 < playlistItems.count
    }

    @discardableResult
    func playNext(from selectedID: PlaylistItem.ID?, musicFolderURL: URL?) async -> PlaylistItem.ID? {
        guard let index = indexInQueue(for: selectedID),
              index + 1 < playlistItems.count else {
            return nil
        }
        let nextItem = playlistItems[index + 1]
        await play(fileURL: nextItem.fileURL, musicFolderURL: musicFolderURL)
        return currentlyPlayingFileURL == nextItem.fileURL ? nextItem.id : nil
    }

    @discardableResult
    func playPrevious(from selectedID: PlaylistItem.ID?, musicFolderURL: URL?) async -> PlaylistItem.ID? {
        guard let index = indexInQueue(for: selectedID),
              index > 0 else {
            return nil
        }
        let previousItem = playlistItems[index - 1]
        await play(fileURL: previousItem.fileURL, musicFolderURL: musicFolderURL)
        return currentlyPlayingFileURL == previousItem.fileURL ? previousItem.id : nil
    }

    func handlePlayPause(selectedID: PlaylistItem.ID?, musicFolderURL: URL?) async {
        if isPlaying {
            pause()
            return
        }
        if let selectedID,
           let selectedItem = playlistItems.first(where: { $0.id == selectedID }) {
            if selectedItem.fileURL == currentlyPlayingFileURL {
                resume()
            } else {
                await play(fileURL: selectedItem.fileURL, musicFolderURL: musicFolderURL)
            }
            return
        }
        if currentlyPlayingFileURL != nil {
            resume()
        }
    }

    func syncDeletedPlaylist(_ playlist: Playlist) {
        if activePlaylist?.id == playlist.id {
            activePlaylist = nil
        }
    }

    func syncRenamedFile(from oldURL: URL, to newURL: URL) {
        let oldStandardized = oldURL.standardizedFileURL
        if let shuffledURLs {
            self.shuffledURLs = shuffledURLs.map { url in
                url.standardizedFileURL == oldStandardized ? newURL : url
            }
        }
        if currentlyPlayingFileURL?.standardizedFileURL == oldStandardized {
            currentlyPlayingFileURL = newURL
            currentSongInfo = newURL.lastPathComponent
        }
    }

    // MARK: - Public Control Methods
    func clearAllSongs() {
        cancelMusicFolderScan(showCancelledStatus: false)
        scanStatus = .idle
        loadedMusicFolderURL = nil
        isUpdatingQueueBatch = true
        allPlaylistItems = []
        activePlaylist = nil
        isUpdatingQueueBatch = false
        rebuildPlaylistItems()
    }

    func requestMusicFolderScan(for musicFolderURL: URL?) {
        cancelMusicFolderScan(showCancelledStatus: false)
        guard let musicFolderURL else {
            clearAllSongs()
            return
        }
        scanTask = Task { [weak self] in
            await self?.scanMusicFolder(for: musicFolderURL)
        }
    }

    func cancelMusicFolderScan() {
        cancelMusicFolderScan(showCancelledStatus: true)
    }

    func dismissScanStatus() {
        guard !scanStatus.isActive else { return }
        scanStatus = .idle
    }

    func scanMusicFolder(for musicFolderURL: URL) async {
        self.scannedMusicFolderURL = musicFolderURL
        scanGeneration &+= 1
        let generation = scanGeneration
        let cacheURL = self.cacheURL
        scanStatus = .discovering

        do {
            let worker = Task.detached(priority: .userInitiated) { [weak self, ratingKey, titleKey, artistKey] in
                guard musicFolderURL.startAccessingSecurityScopedResource() else {
                    throw FileOperationError.accessDenied
                }
                defer { musicFolderURL.stopAccessingSecurityScopedResource() }

                let discovery = try LibraryFingerprint.discover(in: musicFolderURL)
                if let cacheURL,
                   let data = try? Data(contentsOf: cacheURL),
                   let cache = try? JSONDecoder().decode(PlaylistCache.self, from: data),
                   cache.metadataVersion == 2,
                   cache.fingerprint == discovery.fingerprint {
                    return (
                        items: cache.items,
                        fingerprint: discovery.fingerprint,
                        usedCache: true
                    )
                }

                var items: [PlaylistItem] = []
                let total = discovery.moduleURLs.count
                await self?.publishScanProgress(
                    .processing(
                        processed: 0,
                        total: total,
                        loaded: 0,
                        skipped: 0,
                        currentFile: ""
                    ),
                    generation: generation
                )

                for (index, fileURL) in discovery.moduleURLs.enumerated() {
                    try Task.checkCancellation()
                    if let metadata = getMetadata(
                        for: fileURL,
                        ratingKey: ratingKey,
                        titleKey: titleKey,
                        artistKey: artistKey
                    ) {
                        items.append(metadata)
                    }
                    let processed = index + 1
                    if processed.isMultiple(of: 25) || processed == total {
                        await self?.publishScanProgress(
                            .processing(
                                processed: processed,
                                total: total,
                                loaded: items.count,
                                skipped: processed - items.count,
                                currentFile: discovery.fingerprint.entries[index].relativePath
                            ),
                            generation: generation
                        )
                    }
                }
                return (
                    items: items,
                    fingerprint: discovery.fingerprint,
                    usedCache: false
                )
            }
            let result = try await withTaskCancellationHandler {
                try await worker.value
            } onCancel: {
                worker.cancel()
            }

            guard generation == scanGeneration, !Task.isCancelled else { return }
            let didChangeFolder = loadedMusicFolderURL?.standardizedFileURL != musicFolderURL.standardizedFileURL
            loadedMusicFolderURL = musicFolderURL

            let nextActivePlaylist: Playlist?
            if didChangeFolder {
                nextActivePlaylist = nil
            } else if let currentPlaylist = activePlaylist {
                if let playlists = settingsStore?.playlists {
                    nextActivePlaylist = playlists.first(where: { $0.id == currentPlaylist.id })
                } else {
                    nextActivePlaylist = currentPlaylist
                }
            } else {
                nextActivePlaylist = nil
            }

            isUpdatingQueueBatch = true
            allPlaylistItems = result.items
            if activePlaylist != nextActivePlaylist {
                activePlaylist = nextActivePlaylist
            }
            isUpdatingQueueBatch = false
            rebuildPlaylistItems()

            if !result.usedCache {
                savePlaylistToCache(items: result.items, fingerprint: result.fingerprint)
            }
            if result.usedCache {
                scanStatus = .idle
            } else {
                scanStatus = .completed(
                    loaded: result.items.count,
                    skipped: result.fingerprint.entries.count - result.items.count,
                    usedCache: false
                )
            }
            onLibraryReady?()
            scanTask = nil
        } catch is CancellationError {
            guard generation == scanGeneration else { return }
            scanStatus = .cancelled
            scanTask = nil
            return
        } catch {
            guard generation == scanGeneration else { return }
            scanStatus = .failed(message: error.localizedDescription)
            scanTask = nil
        }
    }

    private func cancelMusicFolderScan(showCancelledStatus: Bool) {
        let wasActive = scanStatus.isActive
        scanTask?.cancel()
        scanTask = nil
        scanGeneration &+= 1
        if showCancelledStatus, wasActive {
            scanStatus = .cancelled
        }
    }

    private func publishScanProgress(_ status: LibraryScanStatus, generation: UInt64) {
        guard generation == scanGeneration, !Task.isCancelled else { return }
        scanStatus = status
    }

    func play(fileURL: URL, musicFolderURL: URL? = nil) async {
        await startPlayback(fileURL: fileURL, musicFolderURL: musicFolderURL, startingAt: 0)
    }

    private func startPlayback(fileURL: URL, musicFolderURL: URL?, startingAt startTime: TimeInterval) async {
        playbackGeneration &+= 1
        let generation = playbackGeneration
        await stopAndResetInternal(expectedGeneration: generation)
        guard generation == playbackGeneration else { return }

        if let musicFolderURL {
            self.scannedMusicFolderURL = musicFolderURL
        }

        let moduleActor = self.moduleActor
        let uiModuleActor = self.uiModuleActor

        let data: Data? = await Task.detached(priority: .userInitiated) {
            let folderAccess = musicFolderURL?.startAccessingSecurityScopedResource() ?? false
            defer {
                if folderAccess {
                    musicFolderURL?.stopAccessingSecurityScopedResource()
                }
            }

            let fileAccess = fileURL.startAccessingSecurityScopedResource()
            defer {
                if fileAccess {
                    fileURL.stopAccessingSecurityScopedResource()
                }
            }

            return loadModuleData(from: fileURL)
        }.value

        guard generation == playbackGeneration else { return }
        guard let data else {
            await stopAndResetInternal(expectedGeneration: generation)
            return
        }

        let createResult = await moduleActor.create(from: data)
        guard generation == playbackGeneration else { return }
        guard createResult.module != nil else {
            await stopAndResetInternal(expectedGeneration: generation)
            return
        }

        let uiResult = await uiModuleActor.create(from: data)
        guard generation == playbackGeneration else { return }
        guard uiResult.module != nil else {
            await stopAndResetInternal(expectedGeneration: generation)
            return
        }

        let result = (channels: createResult.channels, duration: createResult.duration)

        let repeatCount: Int32 = isLooping ? -1 : 0
        await moduleActor.setRepeat(count: repeatCount)
        guard generation == playbackGeneration else { return }
        await uiModuleActor.setRepeat(count: repeatCount)
        guard generation == playbackGeneration else { return }

        let paulaEnabled = isPaulaFilterEnabled
        await moduleActor.setPaulaFilterEnabled(paulaEnabled)
        guard generation == playbackGeneration else { return }
        await uiModuleActor.setPaulaFilterEnabled(paulaEnabled)
        guard generation == playbackGeneration else { return }

        let initialOffset = clampedPlaybackTime(startTime, duration: result.duration, isLooping: isLooping)
        if initialOffset > 0 {
            await moduleActor.setPosition(seconds: initialOffset)
            guard generation == playbackGeneration else { return }
            await uiModuleActor.setPosition(seconds: initialOffset)
            guard generation == playbackGeneration else { return }
        }

        currentlyPlayingFileURL = fileURL
        playbackProgress.reset()
        playbackProgress.numChannels = result.channels
        playbackProgress.currentPlaybackTime = initialOffset
        playbackStartOffset = initialOffset
        currentSongDuration = result.duration

        if let item = allPlaylistItems.first(where: { $0.fileURL == fileURL }) {
            let type = item.metadata["type_long"] ?? ""
            let tracker = item.metadata["tracker"] ?? ""
            let date = item.metadata["date"] ?? ""
            let container = item.metadata["container_long"] ?? ""
            var details: [String] = []
            if !type.isEmpty { details.append("Type: \(type)") }
            if !tracker.isEmpty { details.append("Tracker: \(tracker)") }
            if !date.isEmpty { details.append("Date: \(date)") }
            if !container.isEmpty { details.append("Container: \(container)") }
            songDetails = details.joined(separator: " | ")
            onSongChange?(item.id)
        }

        let uiActor = self.uiModuleActor
        let numChannels = result.channels
        let debug = self.debug
        patternCacheTask?.cancel()
        patternCacheTask = Task.detached(priority: .background) {
            let numPatterns = await uiActor.getNumPatterns()
            if debug { print("OpenMPTEngine: Starting background caching for \(numPatterns) patterns") }
            let cachingStart = Date()
            for p in 0..<numPatterns {
                if Task.isCancelled { break }
                let nr = await uiActor.getPatternNumRows(p)
                if Task.isCancelled { break }
                _ = await uiActor.getFormattedPattern(pattern: p, numRows: nr, numChannels: numChannels)
            }
            if debug && !Task.isCancelled {
                print("OpenMPTEngine: Background caching completed in \(Date().timeIntervalSince(cachingStart)) seconds")
            }
        }

        pendingBufferCount = 0
        reachedEndOfFile = false

        var preRenderedBuffers: [AVAudioPCMBuffer] = []
        for i in 1...targetPendingBuffers {
            let buffer = await renderBuffer()
            guard generation == playbackGeneration else { return }
            if let buffer {
                preRenderedBuffers.append(buffer)
                if debug { print("OpenMPTEngine: Pre-rendered buffer \(i)/\(targetPendingBuffers)") }
            } else {
                reachedEndOfFile = true
                break
            }
        }

        guard generation == playbackGeneration else { return }

        if preRenderedBuffers.isEmpty && reachedEndOfFile {
            await checkForPlaybackCompletion()
            return
        }

        do {
            try audioEngine.start()
            for buffer in preRenderedBuffers {
                scheduleBuffer(buffer)
            }
            playerNode.play()

            isPlaying = true
            currentSongInfo = fileURL.lastPathComponent
            startTimeUpdateTimer()
        } catch {
            if debug { print("OpenMPTEngine: ERROR - Could not start AVAudioEngine: \(error.localizedDescription)") }
            guard generation == playbackGeneration else { return }
            await stopAndResetInternal(expectedGeneration: generation)
        }
    }

    func pause() {
        guard isPlaying else { return }
        timeUpdateTask?.cancel()
        timeUpdateTask = nil
        trackerUpdateTask?.cancel()
        trackerUpdateTask = nil
        playerNode.pause()
        audioEngine.pause()
        isPlaying = false
    }

    func resume() {
        guard !isPlaying, currentlyPlayingFileURL != nil else { return }
        do {
            try audioEngine.start()
            playerNode.play()
            isPlaying = true
            startTimeUpdateTimer()
        } catch {
            if debug { print("OpenMPTEngine: ERROR - Could not resume AVAudioEngine: \(error.localizedDescription)") }
        }
    }

    func stopAndReset() async {
        await stopAndResetInternal(expectedGeneration: nil)
    }

    private func stopAndResetInternal(expectedGeneration: UInt64?) async {
        timeUpdateTask?.cancel()
        timeUpdateTask = nil
        trackerUpdateTask?.cancel()
        trackerUpdateTask = nil
        patternCacheTask?.cancel()
        patternCacheTask = nil
        bufferGeneration &+= 1
        let generation: UInt64
        if let expectedGeneration {
            generation = expectedGeneration
        } else {
            playbackGeneration &+= 1
            generation = playbackGeneration
        }

        playerNode.stop()
        playerNode.reset()
        if audioEngine.isRunning {
            audioEngine.pause()
        }

        await moduleActor.destroy()
        await uiModuleActor.destroy()

        guard generation == playbackGeneration else { return }

        isPlaying = false
        currentSongInfo = nil
        songDetails = nil
        pendingBufferCount = 0
        reachedEndOfFile = false
        playbackStartOffset = 0
        currentSongDuration = 0
        playbackProgress.reset()
        currentlyPlayingFileURL = nil
    }

    func toggleLooping() {
        isLooping.toggle()
        if debug { print("Toggling loop to: \(isLooping)") }
        if currentlyPlayingFileURL != nil {
            let repeatCount: Int32 = isLooping ? -1 : 0
            if debug { print("Setting repeat count to: \(repeatCount)") }
            Task {
                await moduleActor.setRepeat(count: repeatCount)
                await uiModuleActor.setRepeat(count: repeatCount)
            }
        }
    }

    func toggleShuffle(selectionID: PlaylistItem.ID?) {
        isShuffling.toggle()
        if isShuffling {
            var urls = PlaybackQueue.make(
                items: allPlaylistItems,
                activePlaylist: activePlaylist,
                searchText: searchText,
                sortOrder: sortOrder,
                shuffledIDs: nil
            ).map(\.fileURL).shuffled()
            if let selectionID,
               let selectedURL = allPlaylistItems.first(where: { $0.id == selectionID })?.fileURL,
               let index = urls.firstIndex(where: { $0.standardizedFileURL == selectedURL.standardizedFileURL }) {
                urls.remove(at: index)
                urls.insert(selectedURL, at: 0)
            }
            shuffledURLs = urls
        } else {
            shuffledURLs = nil
        }
        rebuildPlaylistItems()
    }

    func seek(to time: TimeInterval) async {
        guard currentlyPlayingFileURL != nil else { return }

        playbackGeneration &+= 1
        let generation = playbackGeneration
        let shouldResume = isPlaying
        let effectiveTime = clampedPlaybackTime(time, duration: currentSongDuration, isLooping: isLooping)

        timeUpdateTask?.cancel()
        timeUpdateTask = nil
        trackerUpdateTask?.cancel()
        trackerUpdateTask = nil
        bufferGeneration &+= 1
        playerNode.stop()
        playerNode.reset()
        pendingBufferCount = 0
        reachedEndOfFile = false

        await moduleActor.setPosition(seconds: effectiveTime)
        guard generation == playbackGeneration else { return }
        await uiModuleActor.setPosition(seconds: effectiveTime)
        guard generation == playbackGeneration else { return }

        playbackStartOffset = effectiveTime
        playbackProgress.currentPlaybackTime = effectiveTime

        var buffers: [AVAudioPCMBuffer] = []
        for _ in 0..<targetPendingBuffers {
            let buffer = await renderBuffer()
            guard generation == playbackGeneration else { return }
            guard let buffer else {
                reachedEndOfFile = true
                break
            }
            buffers.append(buffer)
        }

        guard generation == playbackGeneration else { return }

        if buffers.isEmpty && reachedEndOfFile {
            if shouldResume {
                await checkForPlaybackCompletion()
            }
            return
        }

        do {
            if shouldResume {
                try audioEngine.start()
            }
            for buffer in buffers {
                scheduleBuffer(buffer)
            }
            guard shouldResume else {
                refreshTrackerSnapshot(at: effectiveTime)
                return
            }
            playerNode.play()
            isPlaying = true
            startTimeUpdateTimer()
        } catch {
            guard generation == playbackGeneration else { return }
            await stopAndResetInternal(expectedGeneration: generation)
        }
    }

    func togglePaulaFilter() {
        isPaulaFilterEnabled.toggle()
    }

    func toggleChannelMute(_ channel: Int) {
        let count = Int(playbackProgress.numChannels)
        guard channel >= 0, channel < count else { return }
        var nextMuted = playbackProgress.mutedChannels
        if nextMuted.contains(channel) {
            nextMuted.remove(channel)
        } else {
            nextMuted.insert(channel)
        }
        applyMutedChannels(nextMuted)
    }

    func soloChannel(_ channel: Int) {
        let count = Int(playbackProgress.numChannels)
        guard channel >= 0, channel < count else { return }
        let allExceptTarget = Set((0..<count).filter { $0 != channel })
        let nextMuted: Set<Int> = playbackProgress.mutedChannels == allExceptTarget ? [] : allExceptTarget
        applyMutedChannels(nextMuted)
    }

    func unmuteAllChannels() {
        guard !playbackProgress.mutedChannels.isEmpty else { return }
        applyMutedChannels([])
    }

    private func applyMutedChannels(_ nextMuted: Set<Int>) {
        let count = Int(playbackProgress.numChannels)
        guard count > 0 else { return }
        playbackProgress.mutedChannels = nextMuted

        let generation = playbackGeneration
        let moduleActor = self.moduleActor
        let uiActor = self.uiModuleActor
        let resumeTime = isPlaying ? currentAudibleTime() : nil

        Task { @MainActor [weak self] in
            for ch in 0..<count {
                let muted = nextMuted.contains(ch)
                await moduleActor.setChannelMuted(Int32(ch), muted: muted)
                await uiActor.setChannelMuted(Int32(ch), muted: muted)
            }
            guard let self, generation == self.playbackGeneration else { return }
            if let resumeTime, self.isPlaying {
                await self.seek(to: resumeTime)
            }
        }
    }

    private func applyPaulaFilterChange() {
        guard currentlyPlayingFileURL != nil else { return }
        let enabled = isPaulaFilterEnabled
        let generation = playbackGeneration
        let moduleActor = self.moduleActor
        let uiActor = self.uiModuleActor
        let resumeTime = isPlaying ? currentAudibleTime() : nil

        Task { @MainActor [weak self] in
            await moduleActor.setPaulaFilterEnabled(enabled)
            await uiActor.setPaulaFilterEnabled(enabled)
            guard let self, generation == self.playbackGeneration else { return }
            if let resumeTime, self.isPlaying {
                await self.seek(to: resumeTime)
            }
        }
    }

    func refreshTrackerSnapshot(at time: TimeInterval? = nil) {
        guard currentlyPlayingFileURL != nil, playbackProgress.numChannels > 0 else { return }
        let targetTime = time ?? currentAudibleTime()
        updateVisibleRows(at: targetTime, generation: playbackGeneration, requirePlaying: false)
    }

    func setActivePlaylist(_ playlist: Playlist?) {
        activePlaylist = playlist
    }

    // MARK: - Playback Clock & Tracker Sync
    private func clampedPlaybackTime(_ time: TimeInterval, duration: TimeInterval, isLooping: Bool) -> TimeInterval {
        guard time.isFinite else { return 0 }
        if isLooping && duration.isFinite && duration > 0 {
            let wrapped = time.truncatingRemainder(dividingBy: duration)
            return wrapped >= 0 ? wrapped : wrapped + duration
        }
        guard duration.isFinite && duration > 0 else { return max(time, 0) }
        return min(max(time, 0), duration)
    }

    private func currentAudibleTime() -> TimeInterval {
        guard let nodeTime = playerNode.lastRenderTime,
              let playerTime = playerNode.playerTime(forNodeTime: nodeTime),
              playerTime.sampleRate.isFinite,
              playerTime.sampleRate > 0 else {
            return playbackProgress.currentPlaybackTime
        }
        let elapsedSeconds = Double(playerTime.sampleTime) / playerTime.sampleRate
        guard elapsedSeconds.isFinite, elapsedSeconds >= 0 else {
            return playbackProgress.currentPlaybackTime
        }
        return clampedPlaybackTime(
            playbackStartOffset + elapsedSeconds,
            duration: currentSongDuration,
            isLooping: isLooping
        )
    }

    private func updateVisibleRows(at audibleTime: TimeInterval, generation: UInt64, requirePlaying: Bool = true) {
        trackerUpdateTask?.cancel()
        let halfWindow = halfWindowSize
        let windowSize = visibleWindowSize
        let numChannels = playbackProgress.numChannels
        let renderWave = isPlaying
        let uiActor = uiModuleActor

        trackerUpdateTask = Task { @MainActor [weak self] in
            let worker = Task.detached(priority: .userInitiated) { () -> (snapshot: TrackerSnapshot, allRows: [PatternRow], visibleRows: [PatternRow])? in
                guard !Task.isCancelled else { return nil }
                let snapshot = await uiActor.sampleTrackerSnapshot(
                    at: audibleTime,
                    numChannels: numChannels,
                    renderPreviewWave: renderWave
                )
                guard !Task.isCancelled, snapshot.pattern >= 0, snapshot.numRows > 0 else {
                    return (snapshot, [], [])
                }

                let allRows = await uiActor.getFormattedPattern(
                    pattern: snapshot.pattern,
                    numRows: snapshot.numRows,
                    numChannels: numChannels
                )
                guard !Task.isCancelled, !allRows.isEmpty else {
                    return (snapshot, [], [])
                }

                let first = max(0, Int(snapshot.row) - halfWindow)
                let last = min(allRows.count - 1, first + windowSize - 1)
                guard first <= last, first < allRows.count, last < allRows.count else {
                    return (snapshot, allRows, [])
                }
                return (snapshot, allRows, Array(allRows[first...last]))
            }
            let result = await withTaskCancellationHandler {
                await worker.value
            } onCancel: {
                worker.cancel()
            }

            guard let self,
                  generation == self.playbackGeneration,
                  !requirePlaying || self.isPlaying,
                  !Task.isCancelled,
                  let result else {
                return
            }

            let snap = result.snapshot
            let patternChanged = snap.pattern != self.playbackProgress.currentPattern
            let rowChanged = snap.row != self.playbackProgress.currentRow

            if self.playbackProgress.currentOrder != snap.order {
                self.playbackProgress.currentOrder = snap.order
            }
            if self.playbackProgress.numOrders != snap.numOrders {
                self.playbackProgress.numOrders = snap.numOrders
            }
            if patternChanged {
                self.playbackProgress.currentPattern = snap.pattern
            }
            if rowChanged {
                self.playbackProgress.currentRow = snap.row
            }
            if self.playbackProgress.numRows != snap.numRows {
                self.playbackProgress.numRows = snap.numRows
            }
            if abs(self.playbackProgress.currentBPM - snap.bpm) > 0.05 {
                self.playbackProgress.currentBPM = snap.bpm
            }
            if self.playbackProgress.currentSpeed != snap.speed {
                self.playbackProgress.currentSpeed = snap.speed
            }
            if renderWave {
                self.playbackProgress.channelVUs = snap.channelVUs
                self.playbackProgress.waveformLeft = snap.waveformLeft
                self.playbackProgress.waveformRight = snap.waveformRight
            }
            if patternChanged || self.playbackProgress.allPatternRows.count != result.allRows.count {
                self.playbackProgress.allPatternRows = result.allRows
            }
            if patternChanged || rowChanged || self.playbackProgress.visiblePatternRows.isEmpty != result.visibleRows.isEmpty {
                self.playbackProgress.visiblePatternRows = result.visibleRows
            }
        }
    }

    private func startTimeUpdateTimer() {
        timeUpdateTask?.cancel()
        let generation = playbackGeneration
        timeUpdateTask = Task { [weak self] in
            var lastTrackerTime: TimeInterval = -1
            while !Task.isCancelled {
                guard let self, generation == self.playbackGeneration, self.isPlaying else { break }
                let audibleTime = self.currentAudibleTime()
                self.playbackProgress.currentPlaybackTime = audibleTime

                if self.isTrackerVisible && abs(audibleTime - lastTrackerTime) >= 0.01 {
                    lastTrackerTime = audibleTime
                    self.updateVisibleRows(at: audibleTime, generation: generation)
                }

                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    // MARK: - Audio Buffer Scheduling
    private func renderBuffer() async -> AVAudioPCMBuffer? {
        return await moduleActor.render(format: processingFormat, frameCount: 8192)
    }

    private func scheduleBuffer(_ buffer: AVAudioPCMBuffer) {
        let generation = bufferGeneration
        pendingBufferCount += 1
        if debug { print("OpenMPTEngine: Scheduled buffer, pending: \(pendingBufferCount)") }
        playerNode.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                await self?.handleBufferCompletion(generation: generation)
            }
        }
    }

    private func handleBufferCompletion(generation: UInt64) async {
        guard generation == bufferGeneration else { return }
        pendingBufferCount = max(0, pendingBufferCount - 1)
        if debug { print("OpenMPTEngine: Buffer completed, pending: \(pendingBufferCount)") }

        if !reachedEndOfFile {
            let newBuffer = await renderBuffer()
            guard generation == bufferGeneration else { return }
            if let newBuffer {
                scheduleBuffer(newBuffer)
            } else {
                if debug { print("OpenMPTEngine: Rendered nil buffer, marking reachedEndOfFile.") }
                reachedEndOfFile = true
            }
        }

        await checkForPlaybackCompletion()
    }

    private func checkForPlaybackCompletion() async {
        guard reachedEndOfFile && pendingBufferCount == 0 else { return }
        if debug { print("OpenMPTEngine: Playback complete.") }
        if settingsStore?.automaticallyPlayNext == true && !isLooping {
            guard let currentURL = currentlyPlayingFileURL,
                  let currentIndex = playlistItems.firstIndex(where: { $0.fileURL == currentURL }) else {
                await stopAndReset()
                return
            }

            let nextIndex = currentIndex + 1
            if playlistItems.indices.contains(nextIndex) {
                let nextItem = playlistItems[nextIndex]
                if debug { print("OpenMPTEngine: Playing next track: \(nextItem.fileURL.lastPathComponent)") }
                await play(fileURL: nextItem.fileURL, musicFolderURL: scannedMusicFolderURL ?? settingsStore?.musicFolderURL)
            } else {
                await stopAndReset()
            }
        } else {
            await stopAndReset()
        }
    }

    // MARK: - Queue Derivation
    private func rebuildPlaylistItems() {
        let shuffledIDs: [PlaylistItem.ID]?
        if let shuffledURLs {
            let idByURL = Dictionary(
                allPlaylistItems.map { ($0.fileURL.standardizedFileURL, $0.id) },
                uniquingKeysWith: { first, _ in first }
            )
            shuffledIDs = shuffledURLs.compactMap { idByURL[$0.standardizedFileURL] }
        } else {
            shuffledIDs = nil
        }

        playlistItems = PlaybackQueue.make(
            items: allPlaylistItems,
            activePlaylist: activePlaylist,
            searchText: searchText,
            sortOrder: sortOrder,
            shuffledIDs: shuffledIDs
        )
    }

    // MARK: - File Operations
    @discardableResult
    func rateFile(fileURL: URL, rating: Int, musicFolderURL: URL) -> Bool {
        guard musicFolderURL.startAccessingSecurityScopedResource() else {
            presentedError = .accessDenied
            return false
        }
        defer { musicFolderURL.stopAccessingSecurityScopedResource() }

        do {
            try setAttribute(key: ratingKey, value: rating, forFileAt: fileURL)
            return true
        } catch {
            presentedError = .mutationFailed(error.localizedDescription)
            return false
        }
    }

    func updateFile(from oldURL: URL, to newURL: URL, newTitle: String, newArtist: String, musicFolderURL: URL) async -> Bool {
        guard musicFolderURL.startAccessingSecurityScopedResource() else {
            presentedError = .accessDenied
            return false
        }
        defer { musicFolderURL.stopAccessingSecurityScopedResource() }

        do {
            try FileMutator.update(from: oldURL, to: newURL) { updatedURL in
                try setAttribute(key: titleKey, value: newTitle, forFileAt: updatedURL)
                try setAttribute(key: artistKey, value: newArtist, forFileAt: updatedURL)
            }
            return true
        } catch let error as FileOperationError {
            presentedError = error
            return false
        } catch {
            presentedError = .mutationFailed(error.localizedDescription)
            return false
        }
    }

    func trashFile(_ item: PlaylistItem, musicFolderURL: URL) -> Bool {
        guard musicFolderURL.startAccessingSecurityScopedResource() else {
            presentedError = .accessDenied
            return false
        }
        defer { musicFolderURL.stopAccessingSecurityScopedResource() }

        do {
            try FileManager.default.trashItem(at: item.fileURL, resultingItemURL: nil)
            requestMusicFolderScan(for: musicFolderURL)
            return true
        } catch {
            presentedError = .mutationFailed(error.localizedDescription)
            return false
        }
    }

    // MARK: - Caching Logic
    private func savePlaylistToCache(items: [PlaylistItem], fingerprint: LibraryFingerprint) {
        guard let cacheURL = self.cacheURL else { return }

        do {
            let cache = PlaylistCache(fingerprint: fingerprint, items: items)
            let data = try JSONEncoder().encode(cache)

            let directoryURL = cacheURL.deletingLastPathComponent()
            try FileManager.default.createDirectory(at: directoryURL, withIntermediateDirectories: true, attributes: nil)

            try data.write(to: cacheURL)
        } catch {
            if debug { print("Error saving cache: \(error.localizedDescription)") }
        }
    }

    deinit {
        scanTask?.cancel()
        timeUpdateTask?.cancel()
        trackerUpdateTask?.cancel()
        patternCacheTask?.cancel()
        if let observer = configChangeObserver {
            NotificationCenter.default.removeObserver(observer)
        }
    }
}
