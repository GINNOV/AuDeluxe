import AVFoundation
import Foundation
import Testing
@testable import AuDeluxe

struct ADFAudioExtractorTests {
    @Test("IFF 8SVX decoder decodes uncompressed PCM and exports WAV")
    func iff8svxUncompressedDecodeAndWavExport() throws {
        let pcmBytes: [Int8] = [0, 32, 64, 96, 64, 32, 0, -32, -64, -96, -64, -32]
        let svxData = makeIFF8SVX(
            samples: pcmBytes.map { UInt8(bitPattern: $0) },
            sampleRate: 11_025,
            compression: 0,
            title: "Laser",
            author: "Amiga"
        )

        #expect(IFF8SVXDecoder.isIFF8SVX(svxData))
        let audio = try #require(IFF8SVXDecoder.decode(svxData))
        #expect(audio.title == "Laser")
        #expect(audio.author == "Amiga")
        #expect(audio.sampleRate == 11_025)
        #expect(!audio.isCompressed)
        #expect(audio.samples.count == pcmBytes.count)

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let wavURL = tempDir.appendingPathComponent("laser.wav")
        let result = try IFF8SVXDecoder.exportToWav(audio, to: wavURL, bitDepth: .pcm16)
        #expect(result.framesWritten == Int64(pcmBytes.count))

        let wavFile = try AVAudioFile(forReading: wavURL)
        #expect(wavFile.length == Int64(pcmBytes.count))
        #expect(wavFile.fileFormat.sampleRate == 11_025)
        #expect(wavFile.fileFormat.channelCount == 1)
    }

    @Test("IFF 8SVX decoder decodes Fibonacci delta compression")
    func iff8svxFibonacciDeltaDecode() throws {
        // Initial pad byte 0, starting sample 0, then nibbles: 12 (+5), 11 (+3), 10 (+2), 7 (-1)
        let encodedBody: [UInt8] = [0x00, 0x00, 0xCB, 0xA7]
        let svxData = makeIFF8SVX(
            samples: encodedBody,
            sampleRate: 8_363,
            compression: 1,
            title: "Delta"
        )

        let audio = try #require(IFF8SVXDecoder.decode(svxData))
        #expect(audio.isCompressed)
        #expect(audio.samples.count == 5)
        #expect(abs(audio.samples[0] - 0.0) < 0.001)
        #expect(abs(audio.samples[1] - (5.0 / 128.0)) < 0.001)
        #expect(abs(audio.samples[2] - (8.0 / 128.0)) < 0.001)
        #expect(abs(audio.samples[3] - (10.0 / 128.0)) < 0.001)
        #expect(abs(audio.samples[4] - (9.0 / 128.0)) < 0.001)
    }

    @Test("AmigaDOS FFS ADF extracts multi-block MOD and extensionless 8SVX with exact fidelity")
    func scanAndExportFFSADF() async throws {
        let modData = try loadFixtureMOD()
        let svxData = makeIFF8SVX(
            samples: Array(repeating: 0x20, count: 256),
            sampleRate: 11_025,
            compression: 0,
            title: "Ping"
        )
        let adf = try buildSyntheticADF(
            isFFS: true,
            volumeName: "DemoFFS",
            files: [
                ("Music", "mod.minisong", modData),
                ("Sounds", "laser", svxData),
            ]
        )

        let result = try ADFAudioExtractor.scan(data: adf)
        #expect(result.diskFormat == .ffs)
        #expect(result.volumeName == "DemoFFS")
        #expect(!result.usedRawScan)
        #expect(result.tracks.count == 2)

        let modTrack = try #require(result.tracks.first { $0.kind == .trackerModule })
        #expect(modTrack.suggestedFilename == "minisong.mod")
        #expect(modTrack.data == modData)

        let svxTrack = try #require(result.tracks.first { $0.kind == .iff8SVX })
        #expect(svxTrack.suggestedFilename == "laser.8svx")
        #expect(svxTrack.data == svxData)

        let outDir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: outDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: outDir) }

        let originals = try ADFAudioExtractor.exportOriginal(result.tracks, to: outDir)
        #expect(originals.count == 2)
        let wavURLs = try await ADFAudioExtractor.exportAsWav(result.tracks, to: outDir, settings: .default)
        #expect(wavURLs.count == 2)
        #expect(wavURLs.allSatisfy { $0.pathExtension.lowercased() == "wav" })
    }

    @Test("AmigaDOS OFS ADF extracts multi-block MOD spanning extension blocks")
    func scanOFSADFWithExtensionBlocks() throws {
        let modData = try loadFixtureMOD()
        let svxData = makeIFF8SVX(
            samples: Array(repeating: 0x10, count: 600),
            sampleRate: 8_363,
            compression: 0,
            title: "Beep"
        )
        let adf = try buildSyntheticADF(
            isFFS: false,
            volumeName: "DemoOFS",
            files: [
                ("Music", "mod.minisong", modData),
                ("Sounds", "beep", svxData),
            ]
        )

        let result = try ADFAudioExtractor.scan(data: adf)
        #expect(result.diskFormat == .ofs)
        #expect(result.volumeName == "DemoOFS")
        #expect(result.tracks.count == 2)

        let modTrack = try #require(result.tracks.first { $0.kind == .trackerModule })
        #expect(modTrack.suggestedFilename == "minisong.mod")
        #expect(modTrack.data == modData)

        let svxTrack = try #require(result.tracks.first { $0.kind == .iff8SVX })
        #expect(svxTrack.suggestedFilename == "beep.8svx")
        #expect(svxTrack.data == svxData)
    }

    @Test("NDOS raw ADF ripper detects embedded MOD and IFF 8SVX without duplicates")
    func scanNDOSRawADF() throws {
        let modData = try loadFixtureMOD()
        let svxData = makeIFF8SVX(
            samples: Array(repeating: 0x18, count: 128),
            sampleRate: 11_025,
            compression: 0,
            title: "RawSfx"
        )

        var disk = [UInt8](repeating: 0, count: 1_760 * 512)
        // Embed MOD at block 10 (raw offset 0x1400)
        let modStart = 10 * 512
        disk.replaceSubrange(modStart..<(modStart + modData.count), with: modData)
        // Embed duplicate MOD later to confirm deduplication
        let dupStart = 900 * 512
        if dupStart + modData.count < disk.count {
            disk.replaceSubrange(dupStart..<(dupStart + modData.count), with: modData)
        }
        // Embed IFF 8SVX at block 500
        let svxStart = 500 * 512
        disk.replaceSubrange(svxStart..<(svxStart + svxData.count), with: svxData)

        let result = try ADFAudioExtractor.scan(data: Data(disk))
        #expect(result.diskFormat == .ndos)
        #expect(result.usedRawScan)
        #expect(result.tracks.count == 2)

        let modTrack = try #require(result.tracks.first { $0.kind == .trackerModule })
        #expect(modTrack.data == modData)

        let svxTrack = try #require(result.tracks.first { $0.kind == .iff8SVX })
        #expect(svxTrack.data == svxData)
    }

    // MARK: - Helpers

    private func loadFixtureMOD() throws -> Data {
        let fixtureURL = try #require(
            Bundle(for: ADFFixtureBundleToken.self).url(
                forResource: "MINISONG",
                withExtension: "MOD"
            )
        )
        return try Data(contentsOf: fixtureURL)
    }

    private func makeIFF8SVX(
        samples: [UInt8],
        sampleRate: UInt16,
        compression: UInt8,
        title: String? = nil,
        author: String? = nil
    ) -> Data {
        var chunks = Data("8SVX".utf8)

        var vhdr = Data(count: 20)
        vhdr[12] = UInt8((sampleRate >> 8) & 0xFF)
        vhdr[13] = UInt8(sampleRate & 0xFF)
        vhdr[14] = 1 // ctOctave
        vhdr[15] = compression
        vhdr[16] = 0x00; vhdr[17] = 0x01; vhdr[18] = 0x00; vhdr[19] = 0x00 // unity volume
        appendChunk(id: "VHDR", payload: vhdr, to: &chunks)

        if let title {
            appendChunk(id: "NAME", payload: Data(title.utf8), to: &chunks)
        }
        if let author {
            appendChunk(id: "AUTH", payload: Data(author.utf8), to: &chunks)
        }
        appendChunk(id: "BODY", payload: Data(samples), to: &chunks)

        var form = Data("FORM".utf8)
        var sizeBE = UInt32(chunks.count).bigEndian
        withUnsafeBytes(of: &sizeBE) { form.append(contentsOf: $0) }
        form.append(chunks)
        return form
    }

    private func appendChunk(id: String, payload: Data, to data: inout Data) {
        data.append(Data(id.utf8))
        var sizeBE = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &sizeBE) { data.append(contentsOf: $0) }
        data.append(payload)
        if payload.count % 2 == 1 {
            data.append(0)
        }
    }

    private func buildSyntheticADF(
        isFFS: Bool,
        volumeName: String,
        files: [(dir: String, name: String, data: Data)]
    ) throws -> Data {
        let blockSize = 512
        let totalBlocks = 1_760
        let rootBlock = 880
        var disk = [UInt8](repeating: 0, count: totalBlocks * blockSize)

        // Boot block
        disk[0] = 0x44 // 'D'
        disk[1] = 0x4F // 'O'
        disk[2] = 0x53 // 'S'
        disk[3] = isFFS ? 1 : 0

        var nextFreeBlock = 10

        func allocBlock() -> Int {
            defer { nextFreeBlock += 1 }
            if nextFreeBlock == rootBlock { nextFreeBlock += 1 }
            return nextFreeBlock
        }

        func writeU32(_ value: UInt32, block: Int, offset: Int) {
            let base = block * blockSize + offset
            disk[base] = UInt8((value >> 24) & 0xFF)
            disk[base + 1] = UInt8((value >> 16) & 0xFF)
            disk[base + 2] = UInt8((value >> 8) & 0xFF)
            disk[base + 3] = UInt8(value & 0xFF)
        }

        func writeBCPL(_ text: String, block: Int, offset: Int) {
            let bytes = Array(text.utf8.prefix(30))
            let base = block * blockSize + offset
            disk[base] = UInt8(bytes.count)
            for (idx, b) in bytes.enumerated() {
                disk[base + 1 + idx] = b
            }
        }

        func fixChecksum(block: Int) {
            let base = block * blockSize
            writeU32(0, block: block, offset: 20)
            var sum: UInt32 = 0
            for off in stride(from: 0, to: blockSize, by: 4) {
                let w = (UInt32(disk[base + off]) << 24)
                    | (UInt32(disk[base + off + 1]) << 16)
                    | (UInt32(disk[base + off + 2]) << 8)
                    | UInt32(disk[base + off + 3])
                sum = sum &+ w
            }
            writeU32((0 as UInt32) &- sum, block: block, offset: 20)
        }

        // Root block
        writeU32(2, block: rootBlock, offset: 0) // T_HEADER
        writeU32(72, block: rootBlock, offset: 12) // ht_size
        writeBCPL(volumeName, block: rootBlock, offset: 432)
        writeU32(1, block: rootBlock, offset: 508) // ST_ROOT

        var dirBlocks: [String: Int] = [:]
        var rootSlot = 0

        for file in files {
            let dirBlock: Int
            if let existing = dirBlocks[file.dir] {
                dirBlock = existing
            } else {
                dirBlock = allocBlock()
                dirBlocks[file.dir] = dirBlock
                writeU32(2, block: dirBlock, offset: 0)
                writeU32(UInt32(dirBlock), block: dirBlock, offset: 4)
                writeBCPL(file.dir, block: dirBlock, offset: 432)
                writeU32(UInt32(rootBlock), block: dirBlock, offset: 500)
                writeU32(2, block: dirBlock, offset: 508) // ST_USERDIR
                writeU32(UInt32(dirBlock), block: rootBlock, offset: 24 + rootSlot * 4)
                rootSlot += 1
            }

            // Write data blocks
            let fileBytes = [UInt8](file.data)
            let payloadPerBlock = isFFS ? 512 : 488
            var dataBlockIDs: [Int] = []
            var cursor = 0
            while cursor < fileBytes.count {
                let db = allocBlock()
                let chunkSize = min(payloadPerBlock, fileBytes.count - cursor)
                if isFFS {
                    disk.replaceSubrange((db * blockSize)..<(db * blockSize + chunkSize), with: fileBytes[cursor..<(cursor + chunkSize)])
                } else {
                    writeU32(8, block: db, offset: 0) // T_DATA
                    writeU32(UInt32(chunkSize), block: db, offset: 12)
                    disk.replaceSubrange((db * blockSize + 24)..<(db * blockSize + 24 + chunkSize), with: fileBytes[cursor..<(cursor + chunkSize)])
                }
                dataBlockIDs.append(db)
                cursor += chunkSize
            }

            // File header + optional extension blocks (72 pointers per block, reverse order)
            let headerBlock = allocBlock()
            var metaBlock = headerBlock
            var isFirstMeta = true
            var blockIdx = 0

            while blockIdx < dataBlockIDs.count || isFirstMeta {
                let countHere = min(72, dataBlockIDs.count - blockIdx)
                writeU32(isFirstMeta ? 2 : 16, block: metaBlock, offset: 0)
                writeU32(UInt32(headerBlock), block: metaBlock, offset: 4)
                writeU32(UInt32(countHere), block: metaBlock, offset: 8) // high_seq
                for i in 0..<countHere {
                    writeU32(UInt32(dataBlockIDs[blockIdx + i]), block: metaBlock, offset: 308 - i * 4)
                }
                if isFirstMeta {
                    writeU32(UInt32(fileBytes.count), block: metaBlock, offset: 324)
                    writeBCPL(file.name, block: metaBlock, offset: 432)
                    writeU32(UInt32(dirBlock), block: metaBlock, offset: 500)
                }
                writeU32(0xFFFF_FFFD, block: metaBlock, offset: 508) // ST_FILE
                blockIdx += countHere
                isFirstMeta = false

                if blockIdx < dataBlockIDs.count {
                    let extBlock = allocBlock()
                    writeU32(UInt32(extBlock), block: metaBlock, offset: 504)
                    fixChecksum(block: metaBlock)
                    metaBlock = extBlock
                } else {
                    fixChecksum(block: metaBlock)
                }
            }

            // Link file header into parent directory's hash table slot 0 chain
            let existingHead = (disk[dirBlock * blockSize + 24] << 24)
            let headVal = UInt32(existingHead)
                | (UInt32(disk[dirBlock * blockSize + 25]) << 16)
                | (UInt32(disk[dirBlock * blockSize + 26]) << 8)
                | UInt32(disk[dirBlock * blockSize + 27])
            if headVal != 0 {
                writeU32(headVal, block: headerBlock, offset: 496)
                fixChecksum(block: headerBlock)
            }
            writeU32(UInt32(headerBlock), block: dirBlock, offset: 24)
        }

        for (_, db) in dirBlocks {
            fixChecksum(block: db)
        }
        fixChecksum(block: rootBlock)
        return Data(disk)
    }
}

private final class ADFFixtureBundleToken {}
