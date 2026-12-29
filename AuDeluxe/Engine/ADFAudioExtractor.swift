//
//  ADFAudioExtractor.swift
//  AuDeluxe
//

import CryptoKit
import Foundation

enum ADFDiskFormat: String, Sendable {
    case ofs = "AmigaDOS OFS"
    case ffs = "AmigaDOS FFS"
    case ndos = "NDOS / Custom"
}

enum ADFAudioKind: String, Sendable {
    case trackerModule
    case iff8SVX
}

struct ADFExtractedAudio: Identifiable, Sendable {
    let id: UUID
    let suggestedFilename: String
    let displayTitle: String
    let formatLabel: String
    let sourceLocation: String
    let kind: ADFAudioKind
    let durationSeconds: TimeInterval
    let byteCount: Int
    let data: Data

    init(
        id: UUID = UUID(),
        suggestedFilename: String,
        displayTitle: String,
        formatLabel: String,
        sourceLocation: String,
        kind: ADFAudioKind,
        durationSeconds: TimeInterval,
        byteCount: Int,
        data: Data
    ) {
        self.id = id
        self.suggestedFilename = suggestedFilename
        self.displayTitle = displayTitle
        self.formatLabel = formatLabel
        self.sourceLocation = sourceLocation
        self.kind = kind
        self.durationSeconds = durationSeconds
        self.byteCount = byteCount
        self.data = data
    }
}

struct ADFScanResult: Sendable {
    let diskFormat: ADFDiskFormat
    let volumeName: String?
    let tracks: [ADFExtractedAudio]
    let usedRawScan: Bool
}

enum ADFExtractError: LocalizedError, Equatable {
    case unreadableDisk
    case invalidDiskSize
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .unreadableDisk:
            return "Could not read the selected ADF image."
        case .invalidDiskSize:
            return "The selected file is too small or too large to be a valid ADF image."
        case .exportFailed(let message):
            return "Could not export audio: \(message)"
        }
    }
}

enum ADFAudioExtractor {
    private static let blockSize = 512
    private static let maxDiskSize = 4 * 1_024 * 1_024
    private static let maxAudioEntrySize = 2 * 1_024 * 1_024
    private static let hashTableStart = 24
    private static let hashTableCount = 72
    private static let ofsHeaderSize = 24
    private static let ofsMaxPayload = blockSize - ofsHeaderSize

    private static let typeShort: UInt32 = 2
    private static let typeData: UInt32 = 8
    private static let typeList: UInt32 = 16
    private static let secTypeRoot: UInt32 = 1
    private static let secTypeUserDir: UInt32 = 2
    private static let secTypeFile: UInt32 = 0xFFFF_FFFD // -3

    private static let proTrackerTags: [String: Int] = [
        "M.K.": 4,
        "M!K!": 4,
        "FLT4": 4,
        "4CHN": 4,
        "6CHN": 6,
        "8CHN": 8,
        "CD81": 8,
        "OKTA": 8,
    ]

    private static let octaMEDTags: Set<String> = ["MMD0", "MMD1", "MMD2", "MMD3"]

    nonisolated static func scan(
        adfURL: URL,
        includeRawSectorScan: Bool = false
    ) async throws -> ADFScanResult {
        let worker = Task.detached(priority: .userInitiated) {
            let didAccess = adfURL.startAccessingSecurityScopedResource()
            defer {
                if didAccess {
                    adfURL.stopAccessingSecurityScopedResource()
                }
            }

            guard let values = try? adfURL.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey]),
                  values.isRegularFile == true,
                  let fileSize = values.fileSize else {
                throw ADFExtractError.unreadableDisk
            }
            guard fileSize >= 1_024, fileSize <= maxDiskSize else {
                throw ADFExtractError.invalidDiskSize
            }
            guard let data = try? Data(contentsOf: adfURL, options: .mappedIfSafe) else {
                throw ADFExtractError.unreadableDisk
            }
            return try scan(data: data, includeRawSectorScan: includeRawSectorScan)
        }
        return try await withTaskCancellationHandler {
            try await worker.value
        } onCancel: {
            worker.cancel()
        }
    }

    nonisolated static func scan(
        data: Data,
        includeRawSectorScan: Bool = false
    ) throws -> ADFScanResult {
        guard data.count >= 1_024, data.count <= maxDiskSize else {
            throw ADFExtractError.invalidDiskSize
        }
        let bytes = [UInt8](data)
        let totalBlocks = bytes.count / blockSize
        let rootBlock: Int
        if totalBlocks == 1_760 {
            rootBlock = 880
        } else if totalBlocks == 3_520 {
            rootBlock = 1_760
        } else {
            rootBlock = totalBlocks / 2
        }

        var tracks: [ADFExtractedAudio] = []
        var seenHashes: Set<Data> = []
        var diskFormat: ADFDiskFormat = .ndos
        var volumeName: String?
        var parsedFilesystem = false

        if let bootInfo = parseBootBlock(bytes),
           let parsedRootName = validateRootBlock(bytes, block: rootBlock, totalBlocks: totalBlocks) {
            diskFormat = bootInfo.isFFS ? .ffs : .ofs
            volumeName = parsedRootName
            parsedFilesystem = true

            var visitedBlocks: Set<Int> = [rootBlock]
            walkDirectory(
                bytes: bytes,
                dirBlock: rootBlock,
                pathPrefix: "",
                isFFS: bootInfo.isFFS,
                totalBlocks: totalBlocks,
                visitedBlocks: &visitedBlocks,
                tracks: &tracks,
                seenHashes: &seenHashes
            )
        }

        let shouldRunRawScan = !parsedFilesystem || includeRawSectorScan
        if shouldRunRawScan {
            scanRawBytes(
                bytes: bytes,
                tracks: &tracks,
                seenHashes: &seenHashes
            )
        }

        return ADFScanResult(
            diskFormat: diskFormat,
            volumeName: volumeName,
            tracks: tracks,
            usedRawScan: shouldRunRawScan
        )
    }

    nonisolated static func exportOriginal(
        _ tracks: [ADFExtractedAudio],
        to directoryURL: URL
    ) throws -> [URL] {
        let didAccess = directoryURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                directoryURL.stopAccessingSecurityScopedResource()
            }
        }

        var exportedURLs: [URL] = []
        var usedNames: Set<String> = []
        for track in tracks {
            try Task.checkCancellation()
            let destinationURL = uniqueDestinationURL(
                in: directoryURL,
                preferredFilename: track.suggestedFilename,
                usedNames: &usedNames
            )
            do {
                try track.data.write(to: destinationURL, options: .atomic)
                exportedURLs.append(destinationURL)
            } catch {
                throw ADFExtractError.exportFailed(error.localizedDescription)
            }
        }
        return exportedURLs
    }

    nonisolated static func exportAsWav(
        _ tracks: [ADFExtractedAudio],
        to directoryURL: URL,
        settings: WavExportSettings = .default,
        progress: (@Sendable (Double) -> Void)? = nil
    ) async throws -> [URL] {
        let didAccess = directoryURL.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                directoryURL.stopAccessingSecurityScopedResource()
            }
        }

        guard !tracks.isEmpty else { return [] }

        var exportedURLs: [URL] = []
        var usedNames: Set<String> = []
        let total = Double(tracks.count)

        for (index, track) in tracks.enumerated() {
            try Task.checkCancellation()
            let stem = (track.suggestedFilename as NSString).deletingPathExtension
            let wavName = "\(stem.isEmpty ? "track" : stem).wav"
            let destinationURL = uniqueDestinationURL(
                in: directoryURL,
                preferredFilename: wavName,
                usedNames: &usedNames
            )

            switch track.kind {
            case .iff8SVX:
                guard let audio = IFF8SVXDecoder.decode(track.data) else {
                    throw ADFExtractError.exportFailed("Could not decode IFF 8SVX file \(track.suggestedFilename).")
                }
                _ = try IFF8SVXDecoder.exportToWav(audio, to: destinationURL, bitDepth: settings.bitDepth)
                progress?(Double(index + 1) / total)
            case .trackerModule:
                let baseProgress = Double(index) / total
                let span = 1.0 / total
                _ = try await WavExporter.export(
                    data: track.data,
                    to: destinationURL,
                    settings: settings
                ) { trackProgress in
                    progress?(min(baseProgress + trackProgress * span, 0.999))
                }
            }

            exportedURLs.append(destinationURL)
        }

        progress?(1.0)
        return exportedURLs
    }

    // MARK: - AmigaDOS OFS/FFS Parsing

    nonisolated private static func parseBootBlock(_ bytes: [UInt8]) -> (isFFS: Bool, flags: UInt8)? {
        guard bytes.count >= 4,
              bytes[0] == 0x44, // 'D'
              bytes[1] == 0x4F, // 'O'
              bytes[2] == 0x53, // 'S'
              bytes[3] <= 7 else {
            return nil
        }
        let flags = bytes[3]
        return (isFFS: (flags & 1) == 1, flags: flags)
    }

    nonisolated private static func validateRootBlock(
        _ bytes: [UInt8],
        block: Int,
        totalBlocks: Int
    ) -> String? {
        guard block >= 0, block < totalBlocks else { return nil }
        let base = block * blockSize
        guard base + blockSize <= bytes.count else { return nil }
        guard verifyBlockChecksum(bytes, base: base),
              readUInt32BE(bytes, at: base) == typeShort,
              readUInt32BE(bytes, at: base + 508) == secTypeRoot else {
            return nil
        }
        return readBCPLString(bytes, at: base + 432, maxLength: 30)
    }

    nonisolated private static func walkDirectory(
        bytes: [UInt8],
        dirBlock: Int,
        pathPrefix: String,
        isFFS: Bool,
        totalBlocks: Int,
        visitedBlocks: inout Set<Int>,
        tracks: inout [ADFExtractedAudio],
        seenHashes: inout Set<Data>
    ) {
        let dirBase = dirBlock * blockSize
        guard dirBase + blockSize <= bytes.count else { return }

        for slot in 0..<hashTableCount {
            var entryBlock = Int(readUInt32BE(bytes, at: dirBase + hashTableStart + slot * 4))
            while entryBlock > 0 && entryBlock < totalBlocks {
                if !visitedBlocks.insert(entryBlock).inserted {
                    break
                }
                let entryBase = entryBlock * blockSize
                guard entryBase + blockSize <= bytes.count else { break }

                let nextChain = Int(readUInt32BE(bytes, at: entryBase + 496))
                let entryType = readUInt32BE(bytes, at: entryBase)
                let secType = readUInt32BE(bytes, at: entryBase + 508)

                if verifyBlockChecksum(bytes, base: entryBase), entryType == typeShort {
                    let name = readBCPLString(bytes, at: entryBase + 432, maxLength: 30)
                    let fullPath = pathPrefix.isEmpty ? name : "\(pathPrefix)/\(name)"

                    if secType == secTypeUserDir {
                        walkDirectory(
                            bytes: bytes,
                            dirBlock: entryBlock,
                            pathPrefix: fullPath,
                            isFFS: isFFS,
                            totalBlocks: totalBlocks,
                            visitedBlocks: &visitedBlocks,
                            tracks: &tracks,
                            seenHashes: &seenHashes
                        )
                    } else if secType == secTypeFile, !name.isEmpty {
                        if let fileData = readFileData(
                            bytes: bytes,
                            headerBlock: entryBlock,
                            isFFS: isFFS,
                            totalBlocks: totalBlocks
                        ),
                           let extracted = probeAudioData(
                               fileData,
                               rawName: name,
                               sourceLocation: fullPath
                           ) {
                            let digest = Data(SHA256.hash(data: extracted.data))
                            if seenHashes.insert(digest).inserted {
                                tracks.append(extracted)
                            }
                        }
                    }
                }

                entryBlock = nextChain
            }
        }
    }

    nonisolated private static func readFileData(
        bytes: [UInt8],
        headerBlock: Int,
        isFFS: Bool,
        totalBlocks: Int
    ) -> Data? {
        let headerBase = headerBlock * blockSize
        guard headerBase + blockSize <= bytes.count else { return nil }

        let byteSize = Int(readUInt32BE(bytes, at: headerBase + 324))
        guard byteSize >= 12, byteSize <= maxAudioEntrySize else { return nil }

        var output = Data()
        output.reserveCapacity(byteSize)

        var currentBlock = headerBlock
        var visitedMetaBlocks: Set<Int> = []

        while currentBlock > 0 && currentBlock < totalBlocks && output.count < byteSize {
            if !visitedMetaBlocks.insert(currentBlock).inserted {
                break
            }
            let metaBase = currentBlock * blockSize
            guard metaBase + blockSize <= bytes.count else { break }

            let metaType = readUInt32BE(bytes, at: metaBase)
            let expectedType: UInt32 = currentBlock == headerBlock ? typeShort : typeList
            guard metaType == expectedType,
                  readUInt32BE(bytes, at: metaBase + 508) == secTypeFile else {
                break
            }

            let highSeq = min(Int(readUInt32BE(bytes, at: metaBase + 8)), hashTableCount)
            for index in 0..<highSeq {
                guard output.count < byteSize else { break }
                // AmigaDOS stores data block pointers in reverse order starting at offset 308 down to 24.
                let pointerOffset = metaBase + 308 - index * 4
                let dataBlock = Int(readUInt32BE(bytes, at: pointerOffset))
                guard dataBlock > 0 && dataBlock < totalBlocks else { continue }

                let dataBase = dataBlock * blockSize
                guard dataBase + blockSize <= bytes.count else { continue }

                if isFFS {
                    let remaining = byteSize - output.count
                    let copyCount = min(blockSize, remaining)
                    output.append(contentsOf: bytes[dataBase..<(dataBase + copyCount)])
                } else {
                    let blockType = readUInt32BE(bytes, at: dataBase)
                    guard blockType == typeData else { continue }
                    let rawDataSize = Int(readUInt32BE(bytes, at: dataBase + 12))
                    let dataSize = min(max(rawDataSize, 0), ofsMaxPayload)
                    let remaining = byteSize - output.count
                    let copyCount = min(dataSize, remaining)
                    let payloadStart = dataBase + ofsHeaderSize
                    output.append(contentsOf: bytes[payloadStart..<(payloadStart + copyCount)])
                }
            }

            let nextExtBlock = Int(readUInt32BE(bytes, at: metaBase + 504))
            currentBlock = nextExtBlock
        }

        guard output.count == byteSize else { return nil }
        return output
    }

    // MARK: - Raw NDOS / Trackloader Ripper

    nonisolated private static func scanRawBytes(
        bytes: [UInt8],
        tracks: inout [ADFExtractedAudio],
        seenHashes: inout Set<Data>
    ) {
        let count = bytes.count
        var modIndex = 0
        var medIndex = 0
        var svxIndex = 0

        // 1. ProTracker / NoiseTracker MODs (magic tag at offset + 1080)
        if count > 1_084 {
            var offset = 0
            while offset + 1_084 <= count {
                // Quick byte filter for first char of known 4-byte tags: 'M', 'F', '4', '6', '8', 'C', 'O'
                let first = bytes[offset + 1_080]
                if first == 0x4D || first == 0x46 || first == 0x34 || first == 0x36 || first == 0x38 || first == 0x43 || first == 0x4F {
                    let tag = asciiTag(bytes, at: offset + 1_080)
                    if let channels = proTrackerTags[tag],
                       let modSize = estimateProTrackerMODSize(bytes, at: offset, channels: channels),
                       offset + modSize <= count {
                        let slice = Data(bytes[offset..<(offset + modSize)])
                        let digest = Data(SHA256.hash(data: slice))
                        if !seenHashes.contains(digest),
                           let extracted = probeAudioData(
                               slice,
                               rawName: "",
                               sourceLocation: String(format: "Raw offset 0x%X", offset),
                               fallbackIndex: modIndex + 1
                           ) {
                            seenHashes.insert(digest)
                            tracks.append(extracted)
                            modIndex += 1
                            offset += modSize
                            continue
                        }
                    }
                }
                offset += 1
            }
        }

        // 2. OctaMED (MMD0..MMD3) and IFF 8SVX (FORM....8SVX)
        var offset = 0
        while offset + 12 <= count {
            let b0 = bytes[offset]
            if b0 == 0x4D { // 'M'
                let tag = asciiTag(bytes, at: offset)
                if octaMEDTags.contains(tag), offset + 8 <= count {
                    let modLen = Int(readUInt32BE(bytes, at: offset + 4))
                    if modLen >= 64, modLen <= maxAudioEntrySize, offset + modLen <= count {
                        let slice = Data(bytes[offset..<(offset + modLen)])
                        let digest = Data(SHA256.hash(data: slice))
                        if !seenHashes.contains(digest),
                           let extracted = probeAudioData(
                               slice,
                               rawName: "",
                               sourceLocation: String(format: "Raw offset 0x%X", offset),
                               fallbackIndex: medIndex + 1
                           ) {
                            seenHashes.insert(digest)
                            tracks.append(extracted)
                            medIndex += 1
                            offset += modLen
                            continue
                        }
                    }
                }
            } else if b0 == 0x46, // 'F'
                      bytes[offset + 1] == 0x4F, // 'O'
                      bytes[offset + 2] == 0x52, // 'R'
                      bytes[offset + 3] == 0x4D, // 'M'
                      asciiTag(bytes, at: offset + 8) == "8SVX" {
                let formSize = Int(readUInt32BE(bytes, at: offset + 4))
                let totalSize = 8 + formSize
                if formSize >= 24, totalSize <= maxAudioEntrySize, offset + totalSize <= count {
                    let slice = Data(bytes[offset..<(offset + totalSize)])
                    let digest = Data(SHA256.hash(data: slice))
                    if !seenHashes.contains(digest),
                       let extracted = probeAudioData(
                           slice,
                           rawName: "",
                           sourceLocation: String(format: "Raw offset 0x%X", offset),
                           fallbackIndex: svxIndex + 1
                       ) {
                        seenHashes.insert(digest)
                        tracks.append(extracted)
                        svxIndex += 1
                        offset += totalSize
                        continue
                    }
                }
            }
            offset += 1
        }
    }

    nonisolated private static func estimateProTrackerMODSize(
        _ bytes: [UInt8],
        at offset: Int,
        channels: Int
    ) -> Int? {
        guard offset + 1_084 <= bytes.count else { return nil }
        let songLength = Int(bytes[offset + 950])
        guard songLength >= 1 && songLength <= 128 else { return nil }

        var maxPattern = 0
        for index in 0..<128 {
            let patternIndex = Int(bytes[offset + 952 + index])
            guard patternIndex < 128 else { return nil }
            if patternIndex > maxPattern {
                maxPattern = patternIndex
            }
        }

        var totalSampleBytes = 0
        for sampleIndex in 0..<31 {
            let sampleOffset = offset + 20 + sampleIndex * 30
            let lengthWords = Int(readUInt16BE(bytes, at: sampleOffset + 22))
            totalSampleBytes += lengthWords * 2
        }

        let patternBytes = (maxPattern + 1) * 64 * channels * 4
        let totalSize = 1_084 + patternBytes + totalSampleBytes
        guard totalSize > 1_084, totalSize <= maxAudioEntrySize else { return nil }
        return totalSize
    }

    // MARK: - Audio Probing & Naming

    nonisolated private static func probeAudioData(
        _ data: Data,
        rawName: String,
        sourceLocation: String,
        fallbackIndex: Int? = nil
    ) -> ADFExtractedAudio? {
        guard data.count >= 12, data.count <= maxAudioEntrySize else { return nil }

        if let audio = IFF8SVXDecoder.decode(data) {
            let fallbackBase = fallbackIndex.map { String(format: "sample_%02d", $0) } ?? "sample"
            let baseName = rawName.isEmpty ? (audio.title ?? fallbackBase) : rawName
            let filename = ModuleFormat.normalizedFilename(for: baseName, fallbackExtension: "8svx")
            let displayTitle = audio.title ?? (filename as NSString).deletingPathExtension
            return ADFExtractedAudio(
                suggestedFilename: filename,
                displayTitle: displayTitle,
                formatLabel: "8SVX",
                sourceLocation: sourceLocation,
                kind: .iff8SVX,
                durationSeconds: audio.durationSeconds,
                byteCount: data.count,
                data: data
            )
        }

        let modulePtr = data.withUnsafeBytes { buffer -> OpaquePointer? in
            guard let baseAddress = buffer.baseAddress else { return nil }
            return openmpt_module_create_from_memory2(baseAddress, buffer.count, nil, nil, nil, nil, nil, nil, nil)
        }
        guard let mod = modulePtr else { return nil }
        defer { openmpt_module_destroy(mod) }

        let duration = max(openmpt_module_get_duration_seconds(mod), 0)
        let numPatterns = openmpt_module_get_num_patterns(mod)
        guard duration > 0 || numPatterns > 0 else { return nil }

        let typeString = readOpenMPTMetadata(mod, key: "type").lowercased()
        let ext = typeString.isEmpty ? "mod" : typeString
        let moduleTitle = readOpenMPTMetadata(mod, key: "title")
        let fallbackBase = fallbackIndex.map { String(format: "ripped_%02d", $0) } ?? "track"
        let baseName: String
        if !rawName.isEmpty {
            baseName = rawName
        } else if !moduleTitle.isEmpty {
            baseName = moduleTitle
        } else {
            baseName = fallbackBase
        }
        let filename = ModuleFormat.normalizedFilename(for: baseName, fallbackExtension: ext)
        let displayTitle = moduleTitle.isEmpty ? (filename as NSString).deletingPathExtension : moduleTitle

        return ADFExtractedAudio(
            suggestedFilename: filename,
            displayTitle: displayTitle,
            formatLabel: ext.uppercased(),
            sourceLocation: sourceLocation,
            kind: .trackerModule,
            durationSeconds: duration,
            byteCount: data.count,
            data: data
        )
    }

    nonisolated private static func readOpenMPTMetadata(_ mod: OpaquePointer, key: String) -> String {
        guard let cString = openmpt_module_get_metadata(mod, key) else { return "" }
        defer { openmpt_free_string(cString) }
        return String(cString: cString).trimmingCharacters(in: .whitespacesAndNewlines)
    }

    nonisolated private static func uniqueDestinationURL(
        in directoryURL: URL,
        preferredFilename: String,
        usedNames: inout Set<String>
    ) -> URL {
        let ext = (preferredFilename as NSString).pathExtension
        let stem = (preferredFilename as NSString).deletingPathExtension
        let fm = FileManager.default

        var candidate = preferredFilename
        var suffix = 2
        while usedNames.contains(candidate.lowercased()) || fm.fileExists(atPath: directoryURL.appendingPathComponent(candidate).path) {
            if ext.isEmpty {
                candidate = "\(stem) (\(suffix))"
            } else {
                candidate = "\(stem) (\(suffix)).\(ext)"
            }
            suffix += 1
        }
        usedNames.insert(candidate.lowercased())
        return directoryURL.appendingPathComponent(candidate)
    }

    // MARK: - Low-level Byte Helpers

    nonisolated private static func verifyBlockChecksum(_ bytes: [UInt8], base: Int) -> Bool {
        guard base >= 0, base + blockSize <= bytes.count else { return false }
        var sum: UInt32 = 0
        for offset in stride(from: 0, to: blockSize, by: 4) {
            sum = sum &+ readUInt32BE(bytes, at: base + offset)
        }
        return sum == 0
    }

    nonisolated private static func readUInt16BE(_ bytes: [UInt8], at offset: Int) -> UInt16 {
        (UInt16(bytes[offset]) << 8) | UInt16(bytes[offset + 1])
    }

    nonisolated private static func readUInt32BE(_ bytes: [UInt8], at offset: Int) -> UInt32 {
        (UInt32(bytes[offset]) << 24)
            | (UInt32(bytes[offset + 1]) << 16)
            | (UInt32(bytes[offset + 2]) << 8)
            | UInt32(bytes[offset + 3])
    }

    nonisolated private static func asciiTag(_ bytes: [UInt8], at offset: Int) -> String {
        guard offset >= 0, offset + 4 <= bytes.count else { return "" }
        return String(bytes: bytes[offset..<(offset + 4)], encoding: .ascii) ?? ""
    }

    nonisolated private static func readBCPLString(_ bytes: [UInt8], at offset: Int, maxLength: Int) -> String {
        guard offset >= 0, offset < bytes.count else { return "" }
        let length = min(Int(bytes[offset]), maxLength)
        guard length > 0, offset + 1 + length <= bytes.count else { return "" }
        return String(bytes: bytes[(offset + 1)..<(offset + 1 + length)], encoding: .isoLatin1) ?? ""
    }
}
