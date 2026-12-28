import AVFoundation
import Foundation
import Testing
@testable import AuDeluxe

struct WavExporterTests {
    @Test("Converting a valid MOD fixture produces a readable 44.1 kHz 16-bit stereo WAV")
    func convertsValidModToDefaultWav() async throws {
        let sourceURL = try fixtureURL()
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }
        let destinationURL = outputDir.appendingPathComponent("output.wav")

        let result = try await WavExporter.export(
            sourceURL: sourceURL,
            to: destinationURL,
            settings: .default
        )

        #expect(result.destinationURL == destinationURL)
        #expect(result.framesWritten > 0)
        #expect(result.durationSeconds > 0)

        let audioFile = try AVAudioFile(forReading: destinationURL)
        #expect(audioFile.length == result.framesWritten)
        #expect(audioFile.fileFormat.sampleRate == 44_100)
        #expect(audioFile.fileFormat.channelCount == 2)
        #expect(audioFile.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 16)
        #expect(audioFile.fileFormat.settings[AVLinearPCMIsFloatKey] as? Bool == false)

        let header = try Data(contentsOf: destinationURL).prefix(12)
        #expect(String(data: header.prefix(4), encoding: .ascii) == "RIFF")
        #expect(String(data: header.suffix(4), encoding: .ascii) == "WAVE")
    }

    @Test("Custom WAV format settings apply sample rate, bit depth, and channels")
    func customFormatSettingsProduceExpectedWavHeaders() async throws {
        let sourceURL = try fixtureURL()
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }

        let mono24URL = outputDir.appendingPathComponent("mono24.wav")
        let mono24Settings = WavExportSettings(
            sampleRate: .hz48000,
            bitDepth: .pcm24,
            channels: .mono,
            stereoSeparation: 50,
            interpolation: .cubic,
            repeatCount: 0
        )
        _ = try await WavExporter.export(sourceURL: sourceURL, to: mono24URL, settings: mono24Settings)
        let mono24File = try AVAudioFile(forReading: mono24URL)
        #expect(mono24File.fileFormat.sampleRate == 48_000)
        #expect(mono24File.fileFormat.channelCount == 1)
        #expect(mono24File.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 24)
        #expect(mono24File.fileFormat.settings[AVLinearPCMIsFloatKey] as? Bool == false)

        let float96URL = outputDir.appendingPathComponent("float96.wav")
        let float96Settings = WavExportSettings(
            sampleRate: .hz96000,
            bitDepth: .float32,
            channels: .stereo,
            stereoSeparation: 150,
            interpolation: .linear,
            repeatCount: 0
        )
        _ = try await WavExporter.export(sourceURL: sourceURL, to: float96URL, settings: float96Settings)
        let float96File = try AVAudioFile(forReading: float96URL)
        #expect(float96File.fileFormat.sampleRate == 96_000)
        #expect(float96File.fileFormat.channelCount == 2)
        #expect(float96File.fileFormat.settings[AVLinearPCMBitDepthKey] as? Int == 32)
        #expect(float96File.fileFormat.settings[AVLinearPCMIsFloatKey] as? Bool == true)
    }

    @Test("Extra loops increase rendered WAV length")
    func repeatCountIncreasesRenderedFrames() async throws {
        let sourceURL = try fixtureURL()
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }

        let onceURL = outputDir.appendingPathComponent("once.wav")
        let loopedURL = outputDir.appendingPathComponent("looped.wav")

        let once = try await WavExporter.export(
            sourceURL: sourceURL,
            to: onceURL,
            settings: WavExportSettings(repeatCount: 0)
        )
        let looped = try await WavExporter.export(
            sourceURL: sourceURL,
            to: loopedURL,
            settings: WavExportSettings(repeatCount: 1)
        )

        #expect(looped.framesWritten > once.framesWritten)
    }

    @Test("Malformed module data fails without writing destination WAV")
    func malformedModuleThrowsWithoutCreatingDestination() async throws {
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }

        let badSource = outputDir.appendingPathComponent("invalid.mod")
        try Data("not a tracker module".utf8).write(to: badSource)
        let destinationURL = outputDir.appendingPathComponent("should-not-exist.wav")

        await #expect(throws: WavExportError.unsupportedModule) {
            _ = try await WavExporter.export(sourceURL: badSource, to: destinationURL)
        }
        #expect(!FileManager.default.fileExists(atPath: destinationURL.path))
    }

    @Test("Cancelled export throws CancellationError without modifying destination")
    func cancelledExportLeavesDestinationUntouched() async throws {
        let sourceURL = try fixtureURL()
        let outputDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outputDir) }

        let destinationURL = outputDir.appendingPathComponent("cancelled.wav")
        let task = Task {
            try await WavExporter.export(sourceURL: sourceURL, to: destinationURL)
        }
        task.cancel()

        await #expect(throws: CancellationError.self) {
            _ = try await task.value
        }
        #expect(!FileManager.default.fileExists(atPath: destinationURL.path))
    }

    @Test("Suggested filename replaces module extension with wav and settings clamp bounds")
    func suggestedFilenameAndClamping() {
        #expect(WavExporter.suggestedFilename(for: URL(fileURLWithPath: "/Music/Stardust.mod")) == "Stardust.wav")
        #expect(WavExporter.suggestedFilename(for: URL(fileURLWithPath: "/Music/Track.s3m")) == "Track.wav")

        let outOfBounds = WavExportSettings(stereoSeparation: 500, repeatCount: -3)
        #expect(outOfBounds.clampedStereoSeparation == 200)
        #expect(outOfBounds.clampedRepeatCount == 0)

        let upperRepeat = WavExportSettings(stereoSeparation: -20, repeatCount: 99)
        #expect(upperRepeat.clampedStereoSeparation == 0)
        #expect(upperRepeat.clampedRepeatCount == 5)
    }

    private func fixtureURL() throws -> URL {
        try #require(
            Bundle(for: WavFixtureBundleToken.self).url(
                forResource: "MINISONG",
                withExtension: "MOD"
            )
        )
    }
}

private final class WavFixtureBundleToken {}
