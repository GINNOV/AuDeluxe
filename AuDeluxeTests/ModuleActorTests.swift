import AVFoundation
import CoreAudioTypes
import Foundation
import Testing
@testable import AuDeluxe

struct ModuleActorTests {
    @Test("A valid MOD fixture produces metadata and audio frames")
    func validMODProducesMetadataAndAudioFrames() async throws {
        // Given
        let data = try loadFixtureData()
        let actor = ModuleActor()
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        )

        // When
        let module = await actor.create(from: data)
        let buffer = await actor.render(format: format, frameCount: 1_024)

        // Then
        #expect(module.module != nil)
        #expect(module.duration > 0)
        #expect(buffer?.frameLength == 1_024)
        await actor.destroy()
    }

    @Test("A mono format renders audio frames without crashing")
    func monoFormatRendersAudioFrames() async throws {
        // Given
        let data = try loadFixtureData()
        let actor = ModuleActor()
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1)
        )

        // When
        let module = await actor.create(from: data)
        let buffer = try #require(await actor.render(format: format, frameCount: 1_024))

        // Then
        #expect(module.module != nil)
        #expect(buffer.frameLength == 1_024)
        #expect(buffer.format.channelCount == 1)
        await actor.destroy()
    }

    @Test("A four-channel format renders stereo and zero-fills extra channels")
    func quadFormatRendersAndZeroFillsExtraChannels() async throws {
        // Given
        let data = try loadFixtureData()
        let actor = ModuleActor()
        let layout = try #require(
            AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_Quadraphonic)
        )
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channelLayout: layout)

        // When
        let module = await actor.create(from: data)
        let buffer = try #require(await actor.render(format: format, frameCount: 1_024))

        // Then
        #expect(module.module != nil)
        #expect(buffer.frameLength == 1_024)
        #expect(buffer.format.channelCount == 4)
        let channelData = try #require(buffer.floatChannelData)
        let channel2AllZero = (0..<Int(buffer.frameLength)).allSatisfy { channelData[2][$0] == 0 }
        let channel3AllZero = (0..<Int(buffer.frameLength)).allSatisfy { channelData[3][$0] == 0 }
        #expect(channel2AllZero)
        #expect(channel3AllZero)
        await actor.destroy()
    }

    @Test("An interleaved four-channel format renders safely and zero-fills extra channels")
    func interleavedQuadFormatRendersAndZeroFillsExtraChannels() async throws {
        // Given
        let data = try loadFixtureData()
        let actor = ModuleActor()
        let layout = try #require(
            AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_Quadraphonic)
        )
        let format = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: 44_100,
            interleaved: true,
            channelLayout: layout
        )

        // When
        let module = await actor.create(from: data)
        let buffer = try #require(await actor.render(format: format, frameCount: 1_024))

        // Then
        #expect(module.module != nil)
        #expect(buffer.frameLength == 1_024)
        #expect(buffer.format.channelCount == 4)
        let rawData = try #require(buffer.mutableAudioBufferList.pointee.mBuffers.mData)
        let samples = rawData.assumingMemoryBound(to: Float.self)
        let channel2AllZero = (0..<Int(buffer.frameLength)).allSatisfy { samples[$0 * 4 + 2] == 0 }
        let channel3AllZero = (0..<Int(buffer.frameLength)).allSatisfy { samples[$0 * 4 + 3] == 0 }
        #expect(channel2AllZero)
        #expect(channel3AllZero)
        await actor.destroy()
    }

    @Test("Repeated create calls replace the loaded module and unloaded pattern formatting returns empty")
    func repeatedCreateAndUnloadedPatternFormatting() async throws {
        // Given
        let data = try loadFixtureData()
        let actor = ModuleActor()
        let format = try #require(
            AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2)
        )

        // When
        let emptyBeforeLoad = await actor.getFormattedPattern(pattern: 0, numRows: 64, numChannels: 4)
        let first = await actor.create(from: data)
        let rowsFirst = await actor.getFormattedPattern(pattern: 0, numRows: 4, numChannels: first.channels)
        let second = await actor.create(from: data)
        let buffer = await actor.render(format: format, frameCount: 512)
        await actor.destroy()
        let emptyAfterDestroy = await actor.getFormattedPattern(pattern: 0, numRows: 4, numChannels: second.channels)

        // Then
        #expect(emptyBeforeLoad.isEmpty)
        #expect(first.module != nil)
        #expect(rowsFirst.count == 4)
        #expect(second.module != nil)
        #expect(second.duration > 0)
        #expect(buffer?.frameLength == 512)
        #expect(emptyAfterDestroy.isEmpty)
    }

    private func loadFixtureData() throws -> Data {
        let fixtureURL = try #require(
            Bundle(for: FixtureBundleToken.self).url(
                forResource: "MINISONG",
                withExtension: "MOD"
            )
        )
        return try Data(contentsOf: fixtureURL)
    }
}

private final class FixtureBundleToken {}
