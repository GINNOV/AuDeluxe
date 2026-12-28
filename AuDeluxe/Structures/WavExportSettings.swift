//
//  WavExportSettings.swift
//  AuDeluxe
//

import AVFoundation
import Foundation

enum WavSampleRate: Int, CaseIterable, Identifiable, Codable, Sendable {
    case hz44100 = 44_100
    case hz48000 = 48_000
    case hz96000 = 96_000

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .hz44100: "44.1 kHz"
        case .hz48000: "48 kHz"
        case .hz96000: "96 kHz"
        }
    }
}

enum WavBitDepth: Int, CaseIterable, Identifiable, Codable, Sendable {
    case pcm16 = 16
    case pcm24 = 24
    case float32 = 32

    var id: Int { rawValue }

    var isFloat: Bool {
        self == .float32
    }

    var label: String {
        switch self {
        case .pcm16: "16-bit PCM"
        case .pcm24: "24-bit PCM"
        case .float32: "32-bit Float"
        }
    }
}

enum WavChannelMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case stereo
    case mono

    var id: String { rawValue }

    var channelCount: Int {
        switch self {
        case .stereo: 2
        case .mono: 1
        }
    }

    var label: String {
        switch self {
        case .stereo: "Stereo"
        case .mono: "Mono"
        }
    }
}

enum WavInterpolation: Int32, CaseIterable, Identifiable, Codable, Sendable {
    case none = 1
    case linear = 2
    case cubic = 4
    case sinc8 = 8

    var id: Int32 { rawValue }

    var label: String {
        switch self {
        case .none: "None"
        case .linear: "Linear"
        case .cubic: "Cubic"
        case .sinc8: "8-Tap Sinc"
        }
    }
}

struct WavExportSettings: Codable, Equatable, Sendable {
    static let stereoSeparationRange = 0...200
    static let repeatCountRange = 0...5

    var sampleRate: WavSampleRate = .hz44100
    var bitDepth: WavBitDepth = .pcm16
    var channels: WavChannelMode = .stereo
    var stereoSeparation: Int = 100
    var interpolation: WavInterpolation = .sinc8
    var repeatCount: Int = 0

    static let `default` = WavExportSettings()

    var clampedStereoSeparation: Int {
        min(max(stereoSeparation, Self.stereoSeparationRange.lowerBound), Self.stereoSeparationRange.upperBound)
    }

    var clampedRepeatCount: Int {
        min(max(repeatCount, Self.repeatCountRange.lowerBound), Self.repeatCountRange.upperBound)
    }

    var avAudioFileSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: Double(sampleRate.rawValue),
            AVNumberOfChannelsKey: channels.channelCount,
            AVLinearPCMBitDepthKey: bitDepth.rawValue,
            AVLinearPCMIsFloatKey: bitDepth.isFloat,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false,
        ]
    }
}
