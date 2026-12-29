//
//  IFF8SVXDecoder.swift
//  AuDeluxe
//

import AVFoundation
import Foundation

struct IFF8SVXAudio: Sendable {
    let title: String?
    let author: String?
    let annotation: String?
    let sampleRate: Int
    let isCompressed: Bool
    let samples: [Float]

    var durationSeconds: TimeInterval {
        guard sampleRate > 0 else { return 0 }
        return Double(samples.count) / Double(sampleRate)
    }

    func makePCMBuffer() -> AVAudioPCMBuffer? {
        guard !samples.isEmpty,
              let format = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Double(sampleRate),
                channels: 1,
                interleaved: false
              ),
              let frameCount = AVAudioFrameCount(exactly: samples.count),
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCount),
              let channelData = buffer.floatChannelData else {
            return nil
        }

        buffer.frameLength = frameCount
        samples.withUnsafeBufferPointer { source in
            guard let baseAddress = source.baseAddress else { return }
            channelData[0].update(from: baseAddress, count: samples.count)
        }
        return buffer
    }
}

enum IFF8SVXDecoder {
    private static let fibonacciTable: [Int8] = [
        -34, -21, -13, -8, -5, -3, -2, -1, 0, 1, 2, 3, 5, 8, 13, 21
    ]

    nonisolated static func isIFF8SVX(_ data: Data) -> Bool {
        guard data.count >= 12 else { return false }
        return asciiTag(data, at: 0) == "FORM" && asciiTag(data, at: 8) == "8SVX"
    }

    nonisolated static func decode(_ data: Data) -> IFF8SVXAudio? {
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

            // IFF chunks are word-aligned (padded to even length).
            offset = payloadEnd + (chunkSize & 1)
        }

        guard hasVHDR, let body = bodyData, !body.isEmpty else { return nil }

        let pcmSamples: [Float]
        switch compression {
        case 0:
            pcmSamples = body.map { byte in
                Float(Int8(bitPattern: byte)) / 128.0
            }
        case 1:
            pcmSamples = decodeFibonacciDelta(body)
        default:
            return nil
        }

        guard !pcmSamples.isEmpty else { return nil }
        return IFF8SVXAudio(
            title: title,
            author: author,
            annotation: annotation,
            sampleRate: sampleRate,
            isCompressed: compression == 1,
            samples: pcmSamples
        )
    }

    nonisolated static func exportToWav(
        _ audio: IFF8SVXAudio,
        to destinationURL: URL,
        bitDepth: WavBitDepth = .pcm16
    ) throws -> WavExportResult {
        guard let buffer = audio.makePCMBuffer() else {
            throw WavExportError.invalidAudioFormat
        }

        let wavSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Double(audio.sampleRate),
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: bitDepth.rawValue,
            AVLinearPCMIsFloatKey: bitDepth.isFloat,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]

        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("AuDeluxe-8SVX-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        do {
            let outputFile = try AVAudioFile(
                forWriting: tempURL,
                settings: wavSettings,
                commonFormat: .pcmFormatFloat32,
                interleaved: false
            )
            try outputFile.write(from: buffer)
        } catch {
            throw WavExportError.writeFailed(error.localizedDescription)
        }

        try WavExporter.copyFileContents(from: tempURL, to: destinationURL)
        return WavExportResult(
            destinationURL: destinationURL,
            framesWritten: Int64(audio.samples.count),
            durationSeconds: audio.durationSeconds
        )
    }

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

            accumulator = clampInt8(accumulator + Int(fibonacciTable[highNibble]))
            output.append(Float(accumulator) / 128.0)

            accumulator = clampInt8(accumulator + Int(fibonacciTable[lowNibble]))
            output.append(Float(accumulator) / 128.0)
        }
        return output
    }

    nonisolated private static func clampInt8(_ value: Int) -> Int {
        min(max(value, -128), 127)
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
