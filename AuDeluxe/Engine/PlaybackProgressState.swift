//
//  PlaybackProgressState.swift
//  AuDeluxe
//

import Combine
import Foundation

@MainActor
final class PlaybackProgressState: ObservableObject {
    @Published var currentPlaybackTime: TimeInterval = 0
    @Published var visiblePatternRows: [PatternRow] = []
    @Published var allPatternRows: [PatternRow] = []
    @Published var currentRow: Int32 = -1
    @Published var currentPattern: Int32 = -1
    @Published var currentOrder: Int32 = 0
    @Published var numOrders: Int32 = 0
    @Published var numRows: Int32 = 0
    @Published var currentBPM: Double = 0
    @Published var currentSpeed: Int32 = 0
    @Published var numChannels: Int32 = 0
    @Published var channelVUs: [Float] = []
    @Published var waveformLeft: [Float] = []
    @Published var waveformRight: [Float] = []
    @Published var mutedChannels: Set<Int> = []

    func reset() {
        currentPlaybackTime = 0
        visiblePatternRows = []
        allPatternRows = []
        currentRow = -1
        currentPattern = -1
        currentOrder = 0
        numOrders = 0
        numRows = 0
        currentBPM = 0
        currentSpeed = 0
        numChannels = 0
        channelVUs = []
        waveformLeft = []
        waveformRight = []
        mutedChannels = []
    }
}
