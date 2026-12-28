//
//  TimeFormatter.swift
//  AuDeluxe
//

import Foundation

enum TimeFormatter {
    static func format(_ time: TimeInterval) -> String {
        guard time.isFinite, time > 0 else {
            return "00:00"
        }
        let totalSeconds = Int(min(time, Double(Int32.max)))
        let minutes = totalSeconds / 60
        let seconds = totalSeconds % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }
}
