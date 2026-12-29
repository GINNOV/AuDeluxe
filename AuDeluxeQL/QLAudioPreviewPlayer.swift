//
//  QLAudioPreviewPlayer.swift
//  AuDeluxeQL
//

import AVFoundation
import Foundation

struct QLIFF8SVXMetadata: Sendable {
    let title: String?
    let author: String?
    let annotation: String?
    let sampleRate: Int
    let isCompressed: Bool
    let sampleCount: Int

    var durationSeconds: TimeInterval {
        guard sampleRate > 0 else { return 0 }
        return Double(sampleCount) / Double(sampleRate)
    }
}

struct QLIFF8SVXAudio: Sendable {
    let metadata: QLIFF8SVXMetadata
    let samples: [Float]

    nonisolated static func isIFF8SVX(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        return asciiTag(data, at: 0) == "FORM" && asciiTag(data, at: 8) == "8SVX"
    }

    nonisolated static func decode(_ data: Data) -> QLIFF8SVXAudio? {
        guard isIFF8SVX(data) else { return nil }
        let formSize = Int(readUInt32BE(data, at: 4))
        let endOffset = min(data.count, 8 + formSize)
        guard endOffset >= 12 else { return nil }

        var sampleRate = 8_363
        var compression: UInt8 = 0
        var title: String?
        var author: String?
        var annotation: String?
        var bodyData: Data?
        var hasVHDR = false

        var offset = 12
        while offset + 8 <= endOffset {
            let chunkID = asciiTag(data, at: offset)
            let chunkSize = Int(readUInt32BE(data, at: offset + 4))
            let payloadStart = offset + 8
            let payloadEnd = payloadStart + chunkSize
            guard chunkSize >= 0, payloadEnd <= endOffset else { break }

            switch chunkID {
            case "VHDR":
                if chunkSize >= 20 {
                    hasVHDR = true
                    let rawRate = Int(readUInt16BE(data, at: payloadStart + 12))
                    if rawRate >= 1_000 && rawRate <= 192_000 {
                        sampleRate = rawRate
                    }
                    compression = data[payloadStart + 15]
                }
            case "NAME":
                title = decodeTrimmedString(data.subdata(in: payloadStart..<payloadEnd))
            case "AUTH":
                author = decodeTrimmedString(data.subdata(in: payloadStart..<payloadEnd))
            case "ANNO":
                annotation = decodeTrimmedString(data.subdata(in: payloadStart..<payloadEnd))
            case "BODY":
                bodyData = data.subdata(in: payloadStart..<payloadEnd)
            default:
                break
            }

            offset = payloadEnd + (chunkSize & 1)
        }

        guard hasVHDR, let body = bodyData, !body.isEmpty else { return nil }

        let pcmSamples: [Float]
        switch compression {
        case 0:
            pcmSamples = body.map { Float(Int8(bitPattern: $0)) / 128.0 }
        case 1:
            pcmSamples = decodeFibonacciDelta(body)
        default:
            return nil
        }

        guard !pcmSamples.isEmpty else { return nil }
        return QLIFF8SVXAudio(
            metadata: QLIFF8SVXMetadata(
                title: title,
                author: author,
                annotation: annotation,
                sampleRate: sampleRate,
                isCompressed: compression == 1,
                sampleCount: pcmSamples.count
            ),
            samples: pcmSamples
        )
    }

    nonisolated private static let fibonacciTable: [Int8] = [
        -34, -21, -13, -8, -5, -3, -2, -1, 0, 1, 2, 3, 5, 8, 13, 21
    ]

    nonisolated private static func decodeFibonacciDelta(_ body: Data) -> [Float] {
        guard body.count >= 2 else { return [] }
        var output: [Float] = []
        output.reserveCapacity((body.count - 2) * 2 + 1)

        var accumulator = Int(Int8(bitPattern: body[1]))
        output.append(Float(accumulator) / 128.0)

        for index in 2..<body.count {
            let byte = body[index]
            let highNibble = Int((byte >> 4) & 0x0F)
            let lowNibble = Int(byte & 0x0F)

            accumulator = min(max(accumulator + Int(fibonacciTable[highNibble]), -128), 127)
            output.append(Float(accumulator) / 128.0)

            accumulator = min(max(accumulator + Int(fibonacciTable[lowNibble]), -128), 127)
            output.append(Float(accumulator) / 128.0)
        }
        return output
    }

    nonisolated private static func asciiTag(_ data: Data, at offset: Int) -> String {
        guard offset >= 0, offset + 4 <= data.count else { return "" }
        return String(bytes: data[offset..<(offset + 4)], encoding: .ascii) ?? ""
    }

    nonisolated private static func readUInt16BE(_ data: Data, at offset: Int) -> UInt16 {
        (UInt16(data[offset]) << 8) | UInt16(data[offset + 1])
    }

    nonisolated private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        (UInt32(data[offset]) << 24)
            | (UInt32(data[offset + 1]) << 16)
            | (UInt32(data[offset + 2]) << 8)
            | UInt32(data[offset + 3])
    }

    nonisolated private static func decodeTrimmedString(_ data: Data) -> String? {
        let stripped = data.prefix { $0 != 0 }
        guard let text = String(data: stripped, encoding: .isoLatin1)?
            .trimmingCharacters(in: .whitespacesAndNewlines),
              !text.isEmpty else {
            return nil
        }
        return text
    }
}

private final class QLModuleHandle {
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

    var durationSeconds: TimeInterval {
        max(openmpt_module_get_duration_seconds(pointer), 0)
    }

    func setPosition(seconds: TimeInterval) {
        openmpt_module_set_position_seconds(pointer, max(seconds, 0))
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
final class QLAudioPreviewPlayer: ObservableObject {
    private enum Source {
        case module(QLModuleHandle, AVAudioFormat)
        case iff8svx(QLIFF8SVXAudio, AVAudioFormat)
        case unsupported
    }

    @Published private(set) var isPlaying = false
    @Published private(set) var currentTime: TimeInterval = 0

    let duration: TimeInterval
    let canPlay: Bool

    private let source: Source
    private let audioEngine = AVAudioEngine()
    private let playerNode = AVAudioPlayerNode()
    private var attachedFormat: AVAudioFormat?
    private var playbackGeneration: UInt64 = 0
    private var pendingBuffers = 0
    private var reachedEOF = false
    private var startOffset: TimeInterval = 0
    private var timeTask: Task<Void, Never>?

    private let chunkFrames = 4_096
    private let targetPendingBuffers = 6

    init(data: Data) {
        if let audio = QLIFF8SVXAudio.decode(data),
           let format = AVAudioFormat(
               commonFormat: .pcmFormatFloat32,
               sampleRate: Double(audio.metadata.sampleRate),
               channels: 1,
               interleaved: false
           ) {
            self.source = .iff8svx(audio, format)
            self.duration = audio.metadata.durationSeconds
            self.canPlay = !audio.samples.isEmpty
            self.attachedFormat = format
        } else if let handle = QLModuleHandle(data: data),
                  let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 2) {
            self.source = .module(handle, format)
            self.duration = handle.durationSeconds
            self.canPlay = handle.durationSeconds > 0
            self.attachedFormat = format
        } else {
            self.source = .unsupported
            self.duration = 0
            self.canPlay = false
        }

        if let format = attachedFormat {
            audioEngine.attach(playerNode)
            audioEngine.connect(playerNode, to: audioEngine.mainMixerNode, format: format)
        }
    }

    deinit {
        timeTask?.cancel()
        playerNode.stop()
        audioEngine.stop()
    }

    func togglePlayPause() {
        guard canPlay else { return }
        if isPlaying {
            stop()
        } else {
            let resumeAt = currentTime >= max(duration - 0.1, 0) ? 0 : currentTime
            start(at: resumeAt)
        }
    }

    func seek(to time: TimeInterval) {
        guard canPlay else { return }
        let clamped = min(max(time, 0), max(duration, 0))
        let shouldResume = isPlaying
        if shouldResume {
            start(at: clamped)
        } else {
            currentTime = clamped
            startOffset = clamped
            if case .module(let handle, _) = source {
                handle.setPosition(seconds: clamped)
            }
        }
    }

    func stop() {
        playbackGeneration &+= 1
        timeTask?.cancel()
        timeTask = nil
        pendingBuffers = 0
        reachedEOF = false
        playerNode.stop()
        if audioEngine.isRunning {
            audioEngine.stop()
        }
        isPlaying = false
    }

    private func start(at offset: TimeInterval) {
        stop()
        guard let format = attachedFormat else { return }

        let generation = playbackGeneration
        startOffset = min(max(offset, 0), max(duration, 0))
        currentTime = startOffset
        pendingBuffers = 0
        reachedEOF = false

        do {
            if !audioEngine.isRunning {
                try audioEngine.start()
            }
        } catch {
            isPlaying = false
            return
        }

        switch source {
        case .module(let handle, _):
            handle.setPosition(seconds: startOffset)
            for _ in 0..<targetPendingBuffers {
                scheduleNextModuleBuffer(generation: generation)
            }
        case .iff8svx(let audio, _):
            let startSample = min(
                max(Int(startOffset * Double(audio.metadata.sampleRate)), 0),
                audio.samples.count
            )
            let remaining = audio.samples.count - startSample
            guard remaining > 0,
                  let frameCount = AVAudioFrameCount(exactly: remaining),
                  let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
                  let channelData = buffer.floatChannelData else {
                isPlaying = false
                return
            }
            buffer.frameLength = frameCount
            audio.samples.withUnsafeBufferPointer { ptr in
                guard let base = ptr.baseAddress else { return }
                channelData[0].update(from: base.advanced(by: startSample), count: remaining)
            }
            pendingBuffers = 1
            reachedEOF = true
            playerNode.scheduleBuffer(buffer) { [weak self] in
                Task { @MainActor [weak self] in
                    self?.handleBufferCompletion(generation: generation)
                }
            }
        case .unsupported:
            return
        }

        guard pendingBuffers > 0 else {
            isPlaying = false
            return
        }

        playerNode.play()
        isPlaying = true
        startTimeUpdates(generation: generation)
    }

    private func scheduleNextModuleBuffer(generation: UInt64) {
        guard generation == playbackGeneration, !reachedEOF else { return }
        guard case .module(let handle, let format) = source else { return }

        guard let buffer = handle.renderStereoBuffer(format: format, frameCount: chunkFrames) else {
            reachedEOF = true
            return
        }

        pendingBuffers += 1
        playerNode.scheduleBuffer(buffer) { [weak self] in
            Task { @MainActor [weak self] in
                self?.handleBufferCompletion(generation: generation)
            }
        }
    }

    private func handleBufferCompletion(generation: UInt64) {
        guard generation == playbackGeneration else { return }
        pendingBuffers = max(pendingBuffers - 1, 0)

        if !reachedEOF {
            scheduleNextModuleBuffer(generation: generation)
        } else if pendingBuffers == 0 {
            let finalDuration = duration
            stop()
            currentTime = finalDuration
            startOffset = 0
        }
    }

    private func startTimeUpdates(generation: UInt64) {
        timeTask?.cancel()
        timeTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(100))
                guard let self, self.playbackGeneration == generation, self.isPlaying else { break }
                if let nodeTime = self.playerNode.lastRenderTime,
                   let playerTime = self.playerNode.playerTime(forNodeTime: nodeTime),
                   playerTime.sampleRate > 0 {
                    let elapsed = Double(playerTime.sampleTime) / playerTime.sampleRate
                    self.currentTime = min(max(self.startOffset + elapsed, 0), max(self.duration, 0))
                }
            }
        }
    }
}
