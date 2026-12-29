//
//  ADFExtractorView.swift
//  AuDeluxe
//

import AppKit
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

private final class ADFModuleHandle {
    let pointer: OpaquePointer

    init?(data: Data) {
        let ptr = data.withUnsafeBytes { buffer -> OpaquePointer? in
            guard let baseAddress = buffer.baseAddress else { return nil }
            return openmpt_module_create_from_memory2(baseAddress, buffer.count, nil, nil, nil, nil, nil, nil, nil)
        }
        guard let ptr else { return nil }
        self.pointer = ptr
        openmpt_module_set_render_param(ptr, OPENMPT_MODULE_RENDER_STEREOSEPARATION_PERCENT, 100)
        openmpt_module_set_render_param(ptr, OPENMPT_MODULE_RENDER_INTERPOLATIONFILTER_LENGTH, 8)
        openmpt_module_set_repeat_count(ptr, 0)
    }

    func renderStereoBuffer(format: AVAudioFormat, frameCount: Int) -> AVAudioPCMBuffer? {
        guard let capacity = AVAudioFrameCount(exactly: frameCount),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity),
              let channels = buffer.floatChannelData else {
            return nil
        }
        let rendered = Int(
            openmpt_module_read_float_stereo(pointer, Int32(format.sampleRate), frameCount, channels[0], channels[1])
        )
        guard rendered > 0, rendered <= frameCount else { return nil }
        buffer.frameLength = AVAudioFrameCount(rendered)
        return buffer
    }

    deinit {
        openmpt_module_destroy(pointer)
    }
}

@MainActor
private final class ADFAuditionPlayer: ObservableObject {
    @Published private(set) var playingTrackID: ADFExtractedAudio.ID?

    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var isNodeAttached = false
    private var currentModule: ADFModuleHandle?
    private var currentFormat: AVAudioFormat?
    private var playbackGeneration: UInt64 = 0
    private var pendingBuffers = 0
    private var reachedEOF = false
    private let chunkFrames = 4_096
    private let targetPendingBuffers = 6

    deinit {
        playerNode.stop()
        audioEngine.stop()
    }

    func toggle(_ track: ADFExtractedAudio) {
        if playingTrackID == track.id {
            stop()
            return
        }
        play(track)
    }

    func stop() {
        playbackGeneration &+= 1
        pendingBuffers = 0
        reachedEOF = false
        currentModule = nil
        playerNode.stop()
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        playingTrackID = nil
    }

    private func play(_ track: ADFExtractedAudio) {
        stop()
        let generation = playbackGeneration

        if !isNodeAttached {
            audioEngine.attach(playerNode)
            isNodeAttached = true
        }

        switch track.kind {
        case .iff8SVX:
            guard let audio = IFF8SVXDecoder.decode(track.data),
                  let buffer = audio.makePCMBuffer() else {
                return
            }
            audioEngine.disconnectNodeOutput(playerNode)
            audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: buffer.format)
            currentFormat = buffer.format
            do {
                try audioEngine.start()
            } catch {
                return
            }
            pendingBuffers = 1
            reachedEOF = true
            playingTrackID = track.id
            playerNode.scheduleBuffer(buffer) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleCompletion(generation: generation)
                }
            }
            playerNode.play()

        case .trackerModule:
            guard let handle = ADFModuleHandle(data: track.data),
                  let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) else {
                return
            }
            currentModule = handle
            currentFormat = format
            audioEngine.disconnectNodeOutput(playerNode)
            audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: format)
            do {
                try audioEngine.start()
            } catch {
                currentModule = nil
                return
            }
            for _ in 0..<targetPendingBuffers {
                scheduleNextModuleBuffer(generation: generation)
            }
            guard pendingBuffers > 0 else {
                stop()
                return
            }
            playingTrackID = track.id
            playerNode.play()
        }
    }

    private func scheduleNextModuleBuffer(generation: UInt64) {
        guard generation == playbackGeneration, !reachedEOF,
              let handle = currentModule, let format = currentFormat else {
            return
        }
        guard let buffer = handle.renderStereoBuffer(format: format, frameCount: chunkFrames) else {
            reachedEOF = true
            return
        }
        pendingBuffers += 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleCompletion(generation: generation)
            }
        }
    }

    private func handleCompletion(generation: UInt64) {
        guard generation == playbackGeneration else { return }
        pendingBuffers = max(pendingBuffers - 1, 0)
        if !reachedEOF {
            scheduleNextModuleBuffer(generation: generation)
        } else if pendingBuffers == 0 {
            stop()
        }
    }
}

struct ADFExtractorView: View {
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss
    @StateObject private var audition = ADFAuditionPlayer()

    @State private var adfURL: URL?
    @State private var deepScanRawSectors = false
    @State private var scanResult: ADFScanResult?
    @State private var selectedTrackIDs: Set<ADFExtractedAudio.ID> = []
    @State private var isScanning = false
    @State private var isExporting = false
    @State private var exportProgress: Double = 0
    @State private var exportedURLs: [URL] = []
    @State private var errorMessage: String?
    @State private var activeTask: Task<Void, Never>?

    private var selectedTracks: [ADFExtractedAudio] {
        guard let tracks = scanResult?.tracks else { return [] }
        return tracks.filter { selectedTrackIDs.contains($0.id) }
    }

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Disk Image") {
                    LabeledContent("ADF file") {
                        Text(adfURL?.lastPathComponent ?? "No disk selected")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(adfURL == nil ? .secondary : .primary)
                    }

                    if let scanResult {
                        LabeledContent("Format") {
                            if let volumeName = scanResult.volumeName, !volumeName.isEmpty {
                                Text("\(scanResult.diskFormat.rawValue) · \(volumeName)")
                            } else {
                                Text(scanResult.diskFormat.rawValue)
                            }
                        }
                    }

                    HStack {
                        Button("Choose ADF…", systemImage: "externaldrive", action: chooseADF)
                            .disabled(isScanning || isExporting)
                        Spacer()
                        Toggle("Deep scan raw sectors", isOn: $deepScanRawSectors)
                            .disabled(adfURL == nil || isScanning || isExporting)
                            .onChange(of: deepScanRawSectors) { _, _ in
                                if let adfURL {
                                    startScan(for: adfURL)
                                }
                            }
                    }
                }

                if isScanning {
                    Section {
                        HStack(spacing: 10) {
                            ProgressView()
                                .controlSize(.small)
                            Text("Scanning ADF image…")
                        }
                    }
                } else if let scanResult {
                    Section {
                        if scanResult.tracks.isEmpty {
                            Text("No tracker modules or IFF 8SVX audio found.")
                                .foregroundStyle(.secondary)
                        } else {
                            HStack {
                                Text("\(selectedTrackIDs.count) of \(scanResult.tracks.count) selected")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Select All") {
                                    selectedTrackIDs = Set(scanResult.tracks.map(\.id))
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                                Button("Deselect All") {
                                    selectedTrackIDs.removeAll()
                                }
                                .buttonStyle(.link)
                                .font(.caption)
                            }

                            ForEach(scanResult.tracks) { track in
                                HStack(spacing: 10) {
                                    Toggle(isOn: Binding(
                                        get: { selectedTrackIDs.contains(track.id) },
                                        set: { isSelected in
                                            if isSelected {
                                                selectedTrackIDs.insert(track.id)
                                            } else {
                                                selectedTrackIDs.remove(track.id)
                                            }
                                        }
                                    )) {
                                        EmptyView()
                                    }
                                    .toggleStyle(.checkbox)
                                    .labelsHidden()

                                    Button {
                                        audition.toggle(track)
                                    } label: {
                                        Image(systemName: audition.playingTrackID == track.id ? "stop.circle.fill" : "play.circle.fill")
                                            .font(.title3)
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityLabel(audition.playingTrackID == track.id ? "Stop preview" : "Play preview")

                                    VStack(alignment: .leading, spacing: 2) {
                                        HStack(spacing: 6) {
                                            Text(track.suggestedFilename)
                                                .fontWeight(.medium)
                                                .lineLimit(1)
                                            Text(track.formatLabel)
                                                .font(.caption2.weight(.semibold))
                                                .padding(.horizontal, 5)
                                                .padding(.vertical, 1)
                                                .background(.quaternary, in: Capsule())
                                        }
                                        Text(track.sourceLocation)
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                            .truncationMode(.middle)
                                    }

                                    Spacer()

                                    VStack(alignment: .trailing, spacing: 2) {
                                        Text(TimeFormatter.format(track.durationSeconds))
                                            .font(.caption.monospacedDigit())
                                        Text(ByteCountFormatter.string(fromByteCount: Int64(track.byteCount), countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                .padding(.vertical, 2)
                                .disabled(isExporting)
                            }
                        }
                    } header: {
                        Text("Found Audio")
                    }
                }

                if isExporting {
                    Section("Export Progress") {
                        ProgressView(value: exportProgress) {
                            Text("Exporting…")
                        } currentValueLabel: {
                            Text("\(Int((exportProgress * 100).rounded()))%")
                                .monospacedDigit()
                        }
                    }
                } else if !exportedURLs.isEmpty {
                    Section("Completed") {
                        LabeledContent("Exported files") {
                            Text("\(exportedURLs.count)")
                                .monospacedDigit()
                        }
                        Button("Reveal in Finder", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting(exportedURLs)
                        }
                    }
                } else if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if isExporting || isScanning {
                    Button("Cancel", role: .cancel, action: cancelActiveTask)
                }
                Spacer()
                Button("Done") {
                    audition.stop()
                    cancelActiveTask()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Export Original…", action: exportOriginal)
                    .disabled(selectedTracks.isEmpty || isScanning || isExporting)

                Button("Export as WAV…", action: exportAsWav)
                    .buttonStyle(.borderedProminent)
                    .disabled(selectedTracks.isEmpty || isScanning || isExporting)
            }
            .padding()
        }
        .frame(width: 640, height: 560)
        .onDisappear {
            audition.stop()
            cancelActiveTask()
        }
    }

    private func chooseADF() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        if let adfType = UTType(filenameExtension: "adf") {
            panel.allowedContentTypes = [adfType]
        }

        if panel.runModal() == .OK, let url = panel.url {
            adfURL = url
            exportedURLs = []
            errorMessage = nil
            startScan(for: url)
        }
    }

    private func chooseOutputFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Export"
        return panel.runModal() == .OK ? panel.url : nil
    }

    private func startScan(for url: URL) {
        audition.stop()
        cancelActiveTask()
        scanResult = nil
        selectedTrackIDs = []
        exportedURLs = []
        errorMessage = nil
        isScanning = true

        let includeRaw = deepScanRawSectors
        activeTask = Task {
            do {
                let result = try await ADFAudioExtractor.scan(
                    adfURL: url,
                    includeRawSectorScan: includeRaw
                )
                guard !Task.isCancelled else { return }
                scanResult = result
                selectedTrackIDs = Set(result.tracks.map(\.id))
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
            }
            isScanning = false
            activeTask = nil
        }
    }

    private func exportOriginal() {
        let tracks = selectedTracks
        guard !tracks.isEmpty, let folderURL = chooseOutputFolder() else { return }

        audition.stop()
        exportedURLs = []
        errorMessage = nil
        isExporting = true
        exportProgress = 0

        activeTask = Task {
            do {
                let urls = try await Task.detached(priority: .userInitiated) {
                    try ADFAudioExtractor.exportOriginal(tracks, to: folderURL)
                }.value
                exportedURLs = urls
                exportProgress = 1
            } catch is CancellationError {
                exportProgress = 0
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
            activeTask = nil
        }
    }

    private func exportAsWav() {
        let tracks = selectedTracks
        guard !tracks.isEmpty, let folderURL = chooseOutputFolder() else { return }

        let wavSettings = settings.wavExportSettings
        audition.stop()
        exportedURLs = []
        errorMessage = nil
        isExporting = true
        exportProgress = 0

        activeTask = Task {
            do {
                let urls = try await ADFAudioExtractor.exportAsWav(
                    tracks,
                    to: folderURL,
                    settings: wavSettings
                ) { value in
                    Task { @MainActor in
                        exportProgress = value
                    }
                }
                exportedURLs = urls
                exportProgress = 1
            } catch is CancellationError {
                exportProgress = 0
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
            activeTask = nil
        }
    }

    private func cancelActiveTask() {
        activeTask?.cancel()
        activeTask = nil
        isScanning = false
        isExporting = false
    }
}
