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
    @Published var currentRow: Int32 = -1
    @Published var currentPattern: Int32 = -1
    @Published var numChannels: Int32 = 0

    func reset() {
        currentPlaybackTime = 0
        visiblePatternRows = []
        currentRow = -1
        currentPattern = -1
        numChannels = 0
    }
}
