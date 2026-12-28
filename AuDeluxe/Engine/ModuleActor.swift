//
//  ModuleActor.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 8/16/25.
//

import Foundation
import AVFoundation

// This actor safely encapsulates all direct interactions with the libopenmpt C library.
// It's marked internal so it can be accessed by OpenMPTEngine from another file.
actor ModuleActor {
    var module: OpaquePointer?
    private var patternCache: [Int32: [PatternRow]] = [:]
    private var debug = false

    deinit {
        if let mod = module {
            openmpt_module_destroy(mod)
        }
    }

    func setDebug(_ enabled: Bool) {
        self.debug = enabled
    }

    func create(from data: Data) -> (module: OpaquePointer?, channels: Int32, duration: Double) {
        let modulePtr = data.withUnsafeBytes { buffer -> OpaquePointer? in
            guard let baseAddress = buffer.baseAddress else { return nil }
            return openmpt_module_create_from_memory2(baseAddress, buffer.count, nil, nil, nil, nil, nil, nil, nil)
        }
        guard let newModule = modulePtr else { return (nil, 0, 0) }

        destroy()
        self.module = newModule
        openmpt_module_set_render_param(newModule, OPENMPT_MODULE_RENDER_STEREOSEPARATION_PERCENT, 100)
        openmpt_module_set_render_param(newModule, OPENMPT_MODULE_RENDER_INTERPOLATIONFILTER_LENGTH, 8)
        
        let channels = openmpt_module_get_num_channels(newModule)
        let duration = openmpt_module_get_duration_seconds(newModule)
        
        return (newModule, channels, duration)
    }

    func destroy() {
        if let mod = module {
            openmpt_module_destroy(mod)
            module = nil
        }
        patternCache.removeAll()
    }

    func setRepeat(count: Int32) {
        guard let mod = module else { return }
        openmpt_module_set_repeat_count(mod, count)
    }

    func setPosition(seconds: Double) {
        guard let mod = module else { return }
        openmpt_module_set_position_seconds(mod, seconds)
    }

    func getPlaybackState() -> (pattern: Int32, row: Int32, time: Double, numRows: Int32) {
        guard let mod = module else { return (-1, -1, 0, 0) }
        let pattern = openmpt_module_get_current_pattern(mod)
        let row = openmpt_module_get_current_row(mod)
        let time = openmpt_module_get_position_seconds(mod)
        let numRows = pattern >= 0 ? openmpt_module_get_pattern_num_rows(mod, pattern) : 0
        return (pattern, row, time, numRows)
    }

    func getNumPatterns() -> Int32 {
        guard let mod = module else { return 0 }
        return openmpt_module_get_num_patterns(mod)
    }

    func getPatternNumRows(_ pattern: Int32) -> Int32 {
        guard let mod = module else { return 0 }
        return openmpt_module_get_pattern_num_rows(mod, pattern)
    }

    func formatRow(pattern: Int32, row: Int32, numChannels: Int32) -> [PatternCell] {
        if debug { print("Formatting row \(row) in pattern \(pattern)") }
        guard let mod = module, pattern >= 0, row >= 0, numChannels > 0 else { return [] }
        var rowCells: [PatternCell] = []
        rowCells.append(PatternCell(text: String(format: "%02X", row), type: .rowNumber, position: 0))
        for channel in 0..<numChannels {
            let notePtr = openmpt_module_format_pattern_row_channel_command(mod, pattern, row, channel, OPENMPT_MODULE_COMMAND_NOTE)
            let instPtr = openmpt_module_format_pattern_row_channel_command(mod, pattern, row, channel, OPENMPT_MODULE_COMMAND_INSTRUMENT)
            let volPtr = openmpt_module_format_pattern_row_channel_command(mod, pattern, row, channel, OPENMPT_MODULE_COMMAND_VOLUMEEFFECT)
            let effPtr = openmpt_module_format_pattern_row_channel_command(mod, pattern, row, channel, OPENMPT_MODULE_COMMAND_EFFECT)
            let effParamPtr = openmpt_module_format_pattern_row_channel_command(mod, pattern, row, channel, OPENMPT_MODULE_COMMAND_PARAMETER)
            
            let note = notePtr != nil ? String(cString: notePtr!) : ""
            let inst = instPtr != nil ? String(cString: instPtr!) : ""
            let vol = volPtr != nil ? String(cString: volPtr!) : ""
            let eff = effPtr != nil ? String(cString: effPtr!) : ""
            let effParam = effParamPtr != nil ? String(cString: effParamPtr!) : ""
            
            if let notePtr = notePtr { openmpt_free_string(notePtr) }
            if let instPtr = instPtr { openmpt_free_string(instPtr) }
            if let volPtr = volPtr { openmpt_free_string(volPtr) }
            if let effPtr = effPtr { openmpt_free_string(effPtr) }
            if let effParamPtr = effParamPtr { openmpt_free_string(effParamPtr) }
            
            let basePosition = 1 + Int(channel) * 5
            rowCells.append(contentsOf: [
                PatternCell(text: note, type: .note, position: basePosition),
                PatternCell(text: inst, type: .instrument, position: basePosition + 1),
                PatternCell(text: vol, type: .volume, position: basePosition + 2),
                PatternCell(text: eff, type: .effect, position: basePosition + 3),
                PatternCell(text: effParam, type: .effectParam, position: basePosition + 4)
            ])
        }
        return rowCells
    }
    
    func getFormattedPattern(pattern: Int32, numRows: Int32, numChannels: Int32) -> [PatternRow] {
        guard module != nil, pattern >= 0, numRows > 0, numChannels > 0 else { return [] }
        let startTime = Date()
        if let cached = patternCache[pattern] {
            if debug { print("Pattern \(pattern) fetched from cache in \(Date().timeIntervalSince(startTime)) seconds") }
            return cached
        }
        
        if debug { print("Formatting pattern \(pattern) with \(numRows) rows") }
        var rows: [PatternRow] = []
        for r in 0..<numRows {
            let rowCells = formatRow(pattern: pattern, row: r, numChannels: numChannels)
            rows.append(PatternRow(rowNumber: Int(r), cells: rowCells))
        }
        
        patternCache[pattern] = rows
        if debug { print("Pattern \(pattern) formatted and cached in \(Date().timeIntervalSince(startTime)) seconds") }
        return rows
    }

    func render(format: AVAudioFormat, frameCount: Int) -> AVAudioPCMBuffer? {
        if debug { print("Rendering audio buffer with \(frameCount) frames") }
        guard let mod = module,
              frameCount > 0,
              format.commonFormat == .pcmFormatFloat32 else {
            return nil
        }

        let channelCount = Int(format.channelCount)
        guard channelCount >= 1,
              format.sampleRate.isFinite,
              format.sampleRate >= 1,
              format.sampleRate <= Double(Int32.max) else {
            return nil
        }

        let sampleRate = Int32(format.sampleRate)
        guard let frameCapacity = AVAudioFrameCount(exactly: frameCount),
              let pcmBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frameCapacity) else {
            return nil
        }
        pcmBuffer.frameLength = frameCapacity

        let framesRendered: Int
        if format.isInterleaved {
            let (totalSamples, samplesOverflow) = frameCount.multipliedReportingOverflow(by: channelCount)
            guard !samplesOverflow,
                  pcmBuffer.mutableAudioBufferList.pointee.mNumberBuffers >= 1 else {
                return nil
            }
            let audioBuffer = pcmBuffer.mutableAudioBufferList.pointee.mBuffers
            guard let rawData = audioBuffer.mData else { return nil }
            let availableSamples = Int(audioBuffer.mDataByteSize) / MemoryLayout<Float>.size
            guard availableSamples >= totalSamples else { return nil }
            let dest = rawData.assumingMemoryBound(to: Float.self)

            if channelCount == 1 {
                framesRendered = Int(openmpt_module_read_float_mono(mod, sampleRate, frameCount, dest))
            } else if channelCount == 2 {
                framesRendered = Int(openmpt_module_read_interleaved_float_stereo(mod, sampleRate, frameCount, dest))
            } else {
                let (stereoSamples, stereoOverflow) = frameCount.multipliedReportingOverflow(by: 2)
                guard !stereoOverflow else { return nil }
                var stereoBuffer = [Float](repeating: 0, count: stereoSamples)
                let rendered = stereoBuffer.withUnsafeMutableBufferPointer { stereoPtr -> Int in
                    guard let baseAddress = stereoPtr.baseAddress else { return 0 }
                    return Int(openmpt_module_read_interleaved_float_stereo(mod, sampleRate, frameCount, baseAddress))
                }
                framesRendered = rendered
                if rendered > 0 && rendered <= frameCount {
                    for frame in 0..<rendered {
                        let dstBase = frame * channelCount
                        let srcBase = frame * 2
                        dest[dstBase] = stereoBuffer[srcBase]
                        dest[dstBase + 1] = stereoBuffer[srcBase + 1]
                        for channel in 2..<channelCount {
                            dest[dstBase + channel] = 0
                        }
                    }
                }
            }
        } else {
            guard let channelData = pcmBuffer.floatChannelData else { return nil }
            if channelCount == 1 {
                framesRendered = Int(openmpt_module_read_float_mono(mod, sampleRate, frameCount, channelData[0]))
            } else {
                framesRendered = Int(openmpt_module_read_float_stereo(mod, sampleRate, frameCount, channelData[0], channelData[1]))
                if framesRendered > 0 && framesRendered <= frameCount && channelCount > 2 {
                    for channel in 2..<channelCount {
                        for frame in 0..<framesRendered {
                            channelData[channel][frame] = 0
                        }
                    }
                }
            }
        }

        guard framesRendered > 0, framesRendered <= frameCount else {
            if debug { print("Failed to render buffer or framesRendered <= 0") }
            return nil
        }

        pcmBuffer.frameLength = AVAudioFrameCount(framesRendered)
        if debug { print("Buffer rendered with \(framesRendered) frames") }
        return pcmBuffer
    }
}
