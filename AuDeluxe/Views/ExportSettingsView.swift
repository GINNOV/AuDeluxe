//
//  ExportSettingsView.swift
//  AuDeluxe
//

import SwiftUI

struct ExportSettingsView: View {
    @EnvironmentObject private var settings: SettingsStore

    var body: some View {
        Form {
            WavExportOptionsSection(settings: $settings.wavExportSettings)
        }
        .formStyle(.grouped)
        .padding()
    }
}

struct WavExportOptionsSection: View {
    @Binding var settings: WavExportSettings

    var body: some View {
        Section("WAV Output") {
            Picker("Sample rate", selection: $settings.sampleRate) {
                ForEach(WavSampleRate.allCases) { rate in
                    Text(rate.label).tag(rate)
                }
            }

            Picker("Bit depth", selection: $settings.bitDepth) {
                ForEach(WavBitDepth.allCases) { depth in
                    Text(depth.label).tag(depth)
                }
            }

            Picker("Channels", selection: $settings.channels) {
                ForEach(WavChannelMode.allCases) { mode in
                    Text(mode.label).tag(mode)
                }
            }

            LabeledContent("Stereo separation") {
                HStack(spacing: 12) {
                    Slider(
                        value: Binding(
                            get: { Double(settings.clampedStereoSeparation) },
                            set: { settings.stereoSeparation = Int($0.rounded()) }
                        ),
                        in: Double(WavExportSettings.stereoSeparationRange.lowerBound)...Double(WavExportSettings.stereoSeparationRange.upperBound),
                        step: 10
                    )
                    .frame(width: 180)
                    Text("\(settings.clampedStereoSeparation)%")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 44, alignment: .trailing)
                }
            }
            .disabled(settings.channels == .mono)

            Picker("Interpolation", selection: $settings.interpolation) {
                ForEach(WavInterpolation.allCases) { filter in
                    Text(filter.label).tag(filter)
                }
            }

            Stepper(
                value: $settings.repeatCount,
                in: WavExportSettings.repeatCountRange
            ) {
                LabeledContent("Extra loops") {
                    Text(settings.clampedRepeatCount == 0 ? "None" : "\(settings.clampedRepeatCount)")
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                }
            }
        }
    }
}
