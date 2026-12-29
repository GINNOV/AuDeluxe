//
//  TrackerView.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 7/16/25.
//

import AppKit
import SwiftUI

struct TrackerView: View {
    @EnvironmentObject private var engine: OpenMPTEngine

    @AppStorage("trackerTheme") private var themeRaw = TrackerTheme.proTracker.rawValue
    @AppStorage("trackerShowScanlines") private var showScanlines = false
    @AppStorage("trackerCompactColumns") private var compactColumns = false
    @AppStorage("trackerShowScope") private var showScope = true

    private var theme: TrackerTheme {
        TrackerTheme(rawValue: themeRaw) ?? .proTracker
    }

    var body: some View {
        VStack(spacing: 0) {
            if engine.currentSongDuration > 0 {
                TrackerControlDeckView(
                    progress: engine.playbackProgress,
                    theme: theme,
                    isPaulaFilterEnabled: engine.isPaulaFilterEnabled,
                    showScope: $showScope,
                    compactColumns: $compactColumns,
                    showScanlines: $showScanlines,
                    onTogglePaula: { engine.togglePaulaFilter() },
                    onToggleTheme: { themeRaw = theme.next.rawValue },
                    onUnmuteAll: { engine.unmuteAllChannels() }
                )

                if showScope {
                    TrackerScopeView(
                        progress: engine.playbackProgress,
                        theme: theme,
                        showScanlines: showScanlines
                    )
                }

                TrackerGridContainerView(
                    progress: engine.playbackProgress,
                    theme: theme,
                    compactColumns: compactColumns,
                    showScanlines: showScanlines,
                    onChannelClick: { channel, isOptionPressed in
                        if isOptionPressed {
                            engine.soloChannel(channel)
                        } else {
                            engine.toggleChannelMute(channel)
                        }
                    }
                )
            } else {
                placeholderView
            }
        }
        .background(theme.gridBackground)
    }

    private var placeholderView: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: "waveform.path.ecg")
                .font(.system(size: 36))
                .foregroundColor(.secondary)
            Text("Play a song to see the tracker data.")
                .font(.title3)
                .foregroundColor(.secondary)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(theme.gridBackground)
    }
}

// MARK: - ProTracker Top Control Deck

private struct TrackerControlDeckView: View {
    @ObservedObject var progress: PlaybackProgressState
    let theme: TrackerTheme
    let isPaulaFilterEnabled: Bool
    @Binding var showScope: Bool
    @Binding var compactColumns: Bool
    @Binding var showScanlines: Bool
    let onTogglePaula: () -> Void
    let onToggleTheme: () -> Void
    let onUnmuteAll: () -> Void

    private var posText: String {
        let total = max(Int(progress.numOrders), 0)
        let current = total > 0 ? min(max(Int(progress.currentOrder) + 1, 1), total) : 0
        return String(format: "%02d/%02d", current, total)
    }

    private var patText: String {
        guard progress.currentPattern >= 0 else { return "--" }
        return String(format: "%02X", progress.currentPattern)
    }

    private var rowText: String {
        guard progress.currentRow >= 0, progress.numRows > 0 else { return "--/--" }
        return String(format: "%02X/%02X", progress.currentRow, max(progress.numRows - 1, 0))
    }

    private var bpmText: String {
        guard progress.currentBPM > 0 else { return "---" }
        return String(format: "%03d", Int(progress.currentBPM.rounded()))
    }

    private var spdText: String {
        guard progress.currentSpeed > 0 else { return "--" }
        return String(format: "%02d", progress.currentSpeed)
    }

    var body: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                TrackerCounterBox(label: "POS", value: posText, theme: theme)
                TrackerCounterBox(label: "PAT", value: patText, theme: theme)
                TrackerCounterBox(label: "ROW", value: rowText, theme: theme)
                TrackerCounterBox(label: "BPM", value: bpmText, theme: theme)
                TrackerCounterBox(label: "SPD", value: spdText, theme: theme)
            }

            Spacer(minLength: 8)

            HStack(spacing: 4) {
                if !progress.mutedChannels.isEmpty {
                    TrackerDeckButton(
                        title: "UNMUTE",
                        isActive: true,
                        ledColor: .orange,
                        theme: theme,
                        action: onUnmuteAll
                    )
                    .help("Restore all muted channels")
                }

                TrackerDeckButton(
                    title: "A500",
                    isActive: isPaulaFilterEnabled,
                    ledColor: Color(red: 0.28, green: 0.96, blue: 0.42),
                    theme: theme,
                    action: onTogglePaula
                )
                .help("Toggle Amiga A500 Paula low-pass filter emulation")

                TrackerDeckButton(
                    title: "SCOPE",
                    isActive: showScope,
                    ledColor: nil,
                    theme: theme,
                    action: { showScope.toggle() }
                )
                .help("Show or hide stereo Paula oscilloscope")

                TrackerDeckButton(
                    title: "PT",
                    isActive: compactColumns,
                    ledColor: nil,
                    theme: theme,
                    action: { compactColumns.toggle() }
                )
                .help("Compact ProTracker layout (hides volume column)")

                TrackerDeckButton(
                    title: "CRT",
                    isActive: showScanlines,
                    ledColor: nil,
                    theme: theme,
                    action: { showScanlines.toggle() }
                )
                .help("Toggle subtle CRT scanlines")

                TrackerDeckButton(
                    title: theme == .proTracker ? "CLASSIC" : "DARK",
                    isActive: false,
                    ledColor: nil,
                    theme: theme,
                    action: onToggleTheme
                )
                .help("Switch between ProTracker Classic and Modern Dark themes")
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
        .background(theme.chromeBackground)
        .trackerBevel(theme, inset: false)
    }
}

private struct TrackerCounterBox: View {
    let label: String
    let value: String
    let theme: TrackerTheme

    var body: some View {
        HStack(spacing: 4) {
            Text(label)
                .font(.system(size: 9, weight: .bold, design: .monospaced))
                .foregroundColor(theme.lcdLabel)
            Text(value)
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundColor(theme.lcdValue)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .background(theme.lcdBackground)
        .trackerBevel(theme, inset: true)
    }
}

private struct TrackerDeckButton: View {
    let title: String
    let isActive: Bool
    let ledColor: Color?
    let theme: TrackerTheme
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                if let ledColor {
                    Circle()
                        .fill(isActive ? ledColor : Color.black.opacity(0.45))
                        .frame(width: 6, height: 6)
                        .shadow(color: isActive ? ledColor.opacity(0.85) : .clear, radius: 3)
                }
                Text(title)
                    .font(.system(size: 9.5, weight: .heavy, design: .monospaced))
                    .foregroundColor(isActive && theme == .proTracker ? .white : theme.chromeText)
            }
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(isActive ? theme.buttonActiveFill : theme.buttonFill)
            .trackerBevel(theme, inset: isActive)
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Live Stereo Paula Oscilloscope

private struct TrackerScopeView: View {
    @ObservedObject var progress: PlaybackProgressState
    let theme: TrackerTheme
    let showScanlines: Bool

    var body: some View {
        Canvas { context, size in
            let rect = CGRect(origin: .zero, size: size)
            context.fill(Path(rect), with: .color(theme.lcdBackground))

            let midX = size.width / 2
            let midY = size.height / 2

            // Center divider & zero lines
            var gridPath = Path()
            gridPath.move(to: CGPoint(x: 0, y: midY))
            gridPath.addLine(to: CGPoint(x: size.width, y: midY))
            gridPath.move(to: CGPoint(x: midX, y: 0))
            gridPath.addLine(to: CGPoint(x: midX, y: size.height))
            context.stroke(gridPath, with: .color(theme.gridRail.opacity(0.5)), lineWidth: 1)

            drawWaveform(
                context: &context,
                samples: progress.waveformLeft,
                in: CGRect(x: 4, y: 3, width: max(midX - 8, 1), height: max(size.height - 6, 1)),
                color: theme.scopeLeftColor
            )
            drawWaveform(
                context: &context,
                samples: progress.waveformRight,
                in: CGRect(x: midX + 4, y: 3, width: max(midX - 8, 1), height: max(size.height - 6, 1)),
                color: theme.scopeRightColor
            )

            // L / R corner labels
            context.draw(
                Text("L").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundColor(theme.scopeLeftColor.opacity(0.75)),
                at: CGPoint(x: 10, y: 9)
            )
            context.draw(
                Text("R").font(.system(size: 9, weight: .bold, design: .monospaced)).foregroundColor(theme.scopeRightColor.opacity(0.75)),
                at: CGPoint(x: midX + 10, y: 9)
            )

            if showScanlines {
                drawScanlines(context: &context, size: size)
            }
        }
        .frame(height: 38)
        .trackerBevel(theme, inset: true)
    }

    private func drawWaveform(
        context: inout GraphicsContext,
        samples: [Float],
        in rect: CGRect,
        color: Color
    ) {
        let midY = rect.midY
        var path = Path()
        if samples.count < 2 {
            path.move(to: CGPoint(x: rect.minX, y: midY))
            path.addLine(to: CGPoint(x: rect.maxX, y: midY))
        } else {
            let amp = rect.height * 0.46
            let stepX = rect.width / CGFloat(samples.count - 1)
            for (index, value) in samples.enumerated() {
                let x = rect.minX + CGFloat(index) * stepX
                let y = midY - CGFloat(min(max(value, -1), 1)) * amp
                if index == 0 {
                    path.move(to: CGPoint(x: x, y: y))
                } else {
                    path.addLine(to: CGPoint(x: x, y: y))
                }
            }
        }
        context.stroke(path, with: .color(color), lineWidth: 1.4)
    }
}

// MARK: - Unified Channel Headers + Locked Center Playhead Grid

private struct TrackerGridContainerView: View {
    @ObservedObject var progress: PlaybackProgressState
    let theme: TrackerTheme
    let compactColumns: Bool
    let showScanlines: Bool
    let onChannelClick: (Int, Bool) -> Void

    private let rowColWidth: CGFloat = 42
    private var channelColWidth: CGFloat { compactColumns ? 128 : 162 }
    private let rowHeight: CGFloat = 20

    var body: some View {
        let channelCount = max(0, Int(progress.numChannels))
        let totalWidth = rowColWidth + CGFloat(channelCount) * channelColWidth

        ScrollView(.horizontal, showsIndicators: true) {
            VStack(spacing: 0) {
                TrackerChannelHeaderRow(
                    progress: progress,
                    theme: theme,
                    rowColWidth: rowColWidth,
                    channelColWidth: channelColWidth,
                    onChannelClick: onChannelClick
                )

                ZStack {
                    GeometryReader { geometry in
                        let visibleCount = max(5, Int(geometry.size.height / rowHeight))
                        let centerSlot = visibleCount / 2
                        let activeRow = Int(progress.currentRow)
                        let allRows = progress.allPatternRows

                        VStack(spacing: 0) {
                            ForEach(0..<visibleCount, id: \.self) { slot in
                                let rowIndex = activeRow - centerSlot + slot
                                let isCenter = slot == centerSlot
                                let patternRow: PatternRow? = (rowIndex >= 0 && rowIndex < allRows.count) ? allRows[rowIndex] : nil

                                TrackerPatternRowLine(
                                    row: patternRow,
                                    channelCount: channelCount,
                                    mutedChannels: progress.mutedChannels,
                                    theme: theme,
                                    compactColumns: compactColumns,
                                    isActive: isCenter,
                                    rowColWidth: rowColWidth,
                                    channelColWidth: channelColWidth,
                                    rowHeight: rowHeight
                                )
                            }
                        }
                        .frame(width: totalWidth, height: geometry.size.height, alignment: .center)
                    }
                    .frame(minWidth: totalWidth)

                    if showScanlines {
                        Canvas { context, size in
                            drawScanlines(context: &context, size: size)
                        }
                        .allowsHitTesting(false)
                    }
                }
                .background(theme.gridBackground)
            }
            .frame(minWidth: totalWidth, alignment: .leading)
        }
    }
}

private struct TrackerChannelHeaderRow: View {
    @ObservedObject var progress: PlaybackProgressState
    let theme: TrackerTheme
    let rowColWidth: CGFloat
    let channelColWidth: CGFloat
    let onChannelClick: (Int, Bool) -> Void

    private func paulaPanLabel(channel: Int, totalChannels: Int) -> String? {
        guard totalChannels == 4 else { return nil }
        // Classic Amiga Paula hardware panning: L - R - R - L
        switch channel {
        case 0, 3: return "L"
        case 1, 2: return "R"
        default: return nil
        }
    }

    var body: some View {
        let count = max(0, Int(progress.numChannels))

        HStack(spacing: 0) {
            VStack(spacing: 2) {
                Text("ROW")
                    .font(.system(size: 10, weight: .heavy, design: .monospaced))
                    .foregroundColor(theme.chromeText)
            }
            .frame(width: rowColWidth, height: 34)
            .background(theme.chromeBackground)
            .trackerBevel(theme, inset: false)

            ForEach(0..<count, id: \.self) { channel in
                let isMuted = progress.mutedChannels.contains(channel)
                let vuLevel: Float = channel < progress.channelVUs.count ? progress.channelVUs[channel] : 0
                let pan = paulaPanLabel(channel: channel, totalChannels: count)

                Button {
                    let isOptionPressed = NSEvent.modifierFlags.contains(.option)
                    onChannelClick(channel, isOptionPressed)
                } label: {
                    VStack(spacing: 3) {
                        HStack(spacing: 4) {
                            Text("CH \(channel + 1)")
                                .font(.system(size: 10, weight: .heavy, design: .monospaced))
                                .foregroundColor(isMuted ? .red.opacity(0.9) : theme.chromeText)
                            if let pan {
                                Text("[\(pan)]")
                                    .font(.system(size: 9, weight: .bold, design: .monospaced))
                                    .foregroundColor(theme.chromeSecondaryText)
                            }
                            Spacer()
                            if isMuted {
                                Text("MUTE")
                                    .font(.system(size: 8.5, weight: .heavy, design: .monospaced))
                                    .foregroundColor(.white)
                                    .padding(.horizontal, 4)
                                    .padding(.vertical, 1)
                                    .background(Color.red.opacity(0.85), in: RoundedRectangle(cornerRadius: 2))
                            }
                        }

                        TrackerVUMeterBar(level: isMuted ? 0 : vuLevel, theme: theme)
                    }
                    .padding(.horizontal, 6)
                    .frame(width: channelColWidth, height: 34)
                    .background(isMuted ? theme.chromeBackground.opacity(0.72) : theme.chromeBackground)
                    .trackerBevel(theme, inset: isMuted)
                }
                .buttonStyle(.plain)
                .help("Click to mute · Option-click to solo")
            }
        }
    }
}

private struct TrackerVUMeterBar: View {
    let level: Float
    let theme: TrackerTheme
    private let segmentCount = 8

    var body: some View {
        let clamped = min(max(level, 0), 1)
        let activeSegments = Int((clamped * Float(segmentCount)).rounded(.up))

        HStack(spacing: 2) {
            ForEach(0..<segmentCount, id: \.self) { index in
                let lit = index < activeSegments && clamped > 0.01
                RoundedRectangle(cornerRadius: 1)
                    .fill(lit ? segmentColor(for: index) : theme.lcdBackground.opacity(0.75))
                    .frame(height: 5)
            }
        }
    }

    private func segmentColor(for index: Int) -> Color {
        if index >= 7 {
            return Color(red: 1.0, green: 0.25, blue: 0.25)
        } else if index >= 5 {
            return Color(red: 1.0, green: 0.84, blue: 0.20)
        } else {
            return Color(red: 0.24, green: 0.92, blue: 0.44)
        }
    }
}

private struct TrackerPatternRowLine: View {
    let row: PatternRow?
    let channelCount: Int
    let mutedChannels: Set<Int>
    let theme: TrackerTheme
    let compactColumns: Bool
    let isActive: Bool
    let rowColWidth: CGFloat
    let channelColWidth: CGFloat
    let rowHeight: CGFloat

    var body: some View {
        let isBar = row.map { $0.rowNumber % 16 == 0 } ?? false
        let isBeat = row.map { $0.rowNumber % 4 == 0 } ?? false

        HStack(spacing: 0) {
            Text(row.map { String(format: "%02X", $0.rowNumber) } ?? "  ")
                .font(.system(size: 13, weight: isActive || isBeat ? .bold : .regular, design: .monospaced))
                .foregroundColor(
                    isActive
                        ? .white
                        : (isBeat ? theme.rowBeatNumberColor : theme.rowNumberColor)
                )
                .frame(width: rowColWidth, height: rowHeight)
                .overlay(alignment: .trailing) {
                    Rectangle().fill(theme.gridRail).frame(width: 1)
                }

            ForEach(0..<channelCount, id: \.self) { channel in
                let isMuted = mutedChannels.contains(channel)
                let text = attributedChannelText(for: channel, isMuted: isMuted)

                Text(text)
                    .font(.system(size: 13, weight: isActive ? .semibold : .regular, design: .monospaced))
                    .lineLimit(1)
                    .frame(width: channelColWidth, height: rowHeight, alignment: .center)
                    .opacity(isMuted ? 0.30 : 1.0)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(theme.gridRail).frame(width: 1)
                    }
            }
        }
        .background(backgroundColor(isActive: isActive, isBar: isBar, isBeat: isBeat))
        .overlay(alignment: .top) {
            if isActive {
                Rectangle().fill(theme.activeRowBorderTop).frame(height: 1)
            }
        }
        .overlay(alignment: .bottom) {
            if isActive {
                Rectangle().fill(theme.activeRowBorderBottom).frame(height: 1)
            }
        }
    }

    private func backgroundColor(isActive: Bool, isBar: Bool, isBeat: Bool) -> Color {
        if isActive { return theme.activeRowBackground }
        if isBar { return theme.barRowBackground }
        if isBeat { return theme.beatRowBackground }
        return .clear
    }

    private func attributedChannelText(for channel: Int, isMuted: Bool) -> AttributedString {
        guard let row else {
            return AttributedString(" ")
        }

        let base = 1 + channel * 5
        guard base + 4 < row.cells.count else {
            return AttributedString(" ")
        }

        let noteText = row.cells[base].text
        let instText = row.cells[base + 1].text
        let volText = row.cells[base + 2].text
        let effText = row.cells[base + 3].text
        let paramText = row.cells[base + 4].text

        var result = AttributedString()
        appendSegment(&result, text: noteText.isEmpty ? "---" : noteText, color: theme.noteColor, isEmpty: isEmptyToken(noteText))
        result.append(AttributedString(" "))
        appendSegment(&result, text: instText.isEmpty ? ".." : instText, color: theme.instrumentColor, isEmpty: isEmptyToken(instText))

        if !compactColumns {
            result.append(AttributedString(" "))
            appendSegment(&result, text: volText.isEmpty ? ".." : volText, color: theme.volumeColor, isEmpty: isEmptyToken(volText))
        }

        result.append(AttributedString(" "))
        let combinedEffect = (effText.isEmpty ? "." : effText) + (paramText.isEmpty ? ".." : paramText)
        let effectEmpty = isEmptyToken(effText) && isEmptyToken(paramText)
        appendSegment(&result, text: combinedEffect, color: theme.effectColor, isEmpty: effectEmpty)

        if isMuted {
            return result
        }
        return result
    }

    private func appendSegment(
        _ target: inout AttributedString,
        text: String,
        color: Color,
        isEmpty: Bool
    ) {
        var piece = AttributedString(text)
        let dimFactor: Double = isActive ? 0.50 : 0.25
        piece.foregroundColor = isEmpty ? color.opacity(dimFactor) : color
        target.append(piece)
    }

    private func isEmptyToken(_ text: String) -> Bool {
        text.isEmpty || text.allSatisfy { $0 == "." || $0 == "-" || $0 == " " }
    }
}

private func drawScanlines(context: inout GraphicsContext, size: CGSize) {
    var path = Path()
    var y: CGFloat = 0
    while y < size.height {
        path.move(to: CGPoint(x: 0, y: y))
        path.addLine(to: CGPoint(x: size.width, y: y))
        y += 3
    }
    context.stroke(path, with: .color(.black.opacity(0.22)), lineWidth: 1)
}
