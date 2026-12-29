//
//  WavExporter.swift
//  AuDeluxe
//

import AVFoundation
import Foundation

enum WavExportError: LocalizedError, Equatable {
    case unreadableSource
    case unsupportedModule
    case invalidAudioFormat
    case writeFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableSource:
            return "Could not read the selected module file."
        case .unsupportedModule:
            return "libopenmpt could not decode this file as a tracker module."
        case .invalidAudioFormat:
            return "Could not create the requested WAV audio format."
        case .writeFailed(let message):
            return "Could not write the WAV file: \(message)"
        }
    }
}

struct WavExportResult: Equatable, Sendable {
    let destinationURL: URL
    let framesWritten: Int64
    let durationSeconds: TimeInterval
}

enum WavExporter {
    private static let renderChunkFrames = 8_192
    private static let copyBufferSize = 256 * 1_024
    private static let maxExportDurationSeconds: Double = 2 * 3_600

    nonisolated static func suggestedFilename(for sourceURL: URL) -> String {
        let stem = sourceURL.deletingPathExtension().lastPathComponent
        return "\(stem.isEmpty ? "export" : stem).wav"
    }

    nonisolated static func export(
        sourceURL: URL,
        to destinationURL: URL,
        settings: WavExportSettings = .default,
        musicFolderURL: URL? = nil,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> WavExportResult {
        let worker = Task.detached(priority: .userInitiated) {
            try exportSync(
                sourceURL: sourceURL,
                to: destinationURL,
                settings: settings,
                musicFolderURL: musicFolderURL,
                progress: progress
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated static func export(
        data: Data,
        to destinationURL: URL,
        settings: WavExportSettings = .default,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> WavExportResult {
        let worker = Task.detached(priority: .userInitiated) {
            try exportModuleDataSync(
                data: data,
                to: destinationURL,
                settings: settings,
                progress: progress
            )
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated private static func exportSync(
        sourceURL: URL,
        to destinationURL: URL,
        settings: WavExportSettings,
        musicFolderURL: URL?,
        progress: (@Sendable (Double) -> Void)?
    ) throws -> WavExportResult {
        try Task.checkCancellation()

        let data: Data
        do {
            let folderAccess = musicFolderURL?.startAccessingSecurityScopedResource() ?? false
            defer {
                if folderAccess {
                    musicFolderURL?.stopAccessingSecurityScopedResource()
                }
            }
            let fileAccess = sourceURL.startAccessingSecurityScopedResource()
            defer {
                if fileAccess {
                    sourceURL.stopAccessingSecurityScopedResource()
                }
            }
            guard let loaded = loadModuleData(from: sourceURL) else {
                throw WavExportError.unreadableSource
            }
            data = loaded
        }

        return try exportModuleDataSync(
            data: data,
            to: destinationURL,
            settings: settings,
            progress: progress
        )
    }

    nonisolated private static func exportModuleDataSync(
        data: Data,
        to destinationURL: URL,
        settings: WavExportSettings,
        progress: (@Sendable (Double) -> Void)?
    ) throws -> WavExportResult {
        try Task.checkCancellation()

        let modulePtr = data.withUnsafeBytes { buffer -> OpaquePointer? in
            guard let baseAddress = buffer.baseAddress else { return nil }
            return openmpt_module_create_from_memory2(baseAddress, buffer.count, nil, nil, nil, nil, nil, nil, nil)
        }
        guard let mod = modulePtr else {
            throw WavExportError.unsupportedModule
        }
        defer { openmpt_module_destroy(mod) }

        openmpt_module_set_render_param(
            mod,
            OPENMPT_MODULE_RENDER_STEREOSEPARATION_PERCENT,
            Int32(settings.clampedStereoSeparation)
        )
        openmpt_module_set_render_param(
            mod,
            OPENMPT_MODULE_RENDER_INTERPOLATIONFILTER_LENGTH,
            settings.interpolation.rawValue
        )
        openmpt_module_set_repeat_count(mod, Int32(settings.clampedRepeatCount))

        let sampleRate = Int32(settings.sampleRate.rawValue)
        let channelCount = AVAudioChannelCount(settings.channels.channelCount)
        guard let processingFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(sampleRate),
            channels: channelCount,
            interleaved: false
        ),
        let buffer = AVAudioPCMBuffer(
            pcmFormat: processingFormat,
            frameCapacity: AVAudioFrameCount(renderChunkFrames)
        ),
        let channelData = buffer.floatChannelData else {
            throw WavExportError.invalidAudioFormat
        }

        let estimatedSeconds = max(openmpt_module_get_duration_seconds(mod) * Double(settings.clampedRepeatCount + 1), 0)
        let estimatedFrames = estimatedSeconds > 0 ? estimatedSeconds * Double(sampleRate) : 0
        let maxFrames = Int64(maxExportDurationSeconds * Double(sampleRate))

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuDeluxe-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        var totalFramesWritten: Int64 = 0
        do {
            let outputFile = try AVAudioFile(
                forWriting: tempURL,
                settings: settings.avAudioFileSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )

            while totalFramesWritten < maxFrames {
                try Task.checkCancellation()

                let remaining = Int(min(Int64(renderChunkFrames), maxFrames - totalFramesWritten))
                let framesRendered: Int
                if channelCount == 1 {
                    framesRendered = Int(openmpt_module_read_float_mono(mod, sampleRate, remaining, channelData[0]))
                } else {
                    framesRendered = Int(
                        openmpt_module_read_float_stereo(mod, sampleRate, remaining, channelData[0], channelData[1])
                    )
                }

                guard framesRendered > 0 else { break }

                buffer.frameLength = AVAudioFrameCount(framesRendered)
                try outputFile.write(from: buffer)
                totalFramesWritten += Int64(framesRendered)

                if estimatedFrames > 0 {
                    progress?(min(Double(totalFramesWritten) / estimatedFrames, 0.99))
                }
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as WavExportError {
            throw error
        } catch {
            throw WavExportError.writeFailed(error.localizedDescription)
        }

        try Task.checkCancellation()
        try copyFileContents(from: tempURL, to: destinationURL)
        progress?(1.0)

        return WavExportResult(
            destinationURL: destinationURL,
            framesWritten: totalFramesWritten,
            durationSeconds: Double(totalFramesWritten) / Double(sampleRate)
        )
    }

    nonisolated static func copyFileContents(from tempURL: URL, to destinationURL: URL) throws {
        let destAccess = destinationURL.startAccessingSecurityScopedResource()
        defer {
            if destAccess {
                destinationURL.stopAccessingSecurityScopedResource()
            }
        }

        do {
            let reader = try FileHandle(forReadingFrom: tempURL)
            defer { try? reader.close() }

            if !FileManager.default.fileExists(atPath: destinationURL.path) {
                guard FileManager.default.createFile(atPath: destinationURL.path, contents: nil) else {
                    throw WavExportError.writeFailed("Could not create the destination file.")
                }
            }

            let writer = try FileHandle(forWritingTo: destinationURL)
            defer { try? writer.close() }
            try writer.truncate(atOffset: 0)

            while true {
                try Task.checkCancellation()
                let chunk = try reader.read(upToCount: copyBufferSize)
                guard let chunk, !chunk.isEmpty else { break }
                try writer.write(contentsOf: chunk)
            }
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as WavExportError {
            throw error
        } catch {
            throw WavExportError.writeFailed(error.localizedDescription)
        }
    }
}
