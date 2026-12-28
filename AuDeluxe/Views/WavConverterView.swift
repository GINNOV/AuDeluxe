//
//  WavConverterView.swift
//  AuDeluxe
//

import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct WavConverterView: View {
    @EnvironmentObject private var engine: OpenMPTEngine
    @EnvironmentObject private var settings: SettingsStore
    @Environment(\.dismiss) private var dismiss

    let initialSourceURL: URL?

    @State private var sourceURL: URL?
    @State private var isExporting = false
    @State private var progress: Double = 0
    @State private var exportedURL: URL?
    @State private var errorMessage: String?
    @State private var exportTask: Task<Void, Never>?

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Module") {
                    LabeledContent("Source file") {
                        Text(sourceURL?.lastPathComponent ?? "No file selected")
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .foregroundStyle(sourceURL == nil ? .secondary : .primary)
                    }
                    if let sourceURL {
                        Text(sourceURL.path)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    Button("Choose File…", systemImage: "doc", action: chooseSourceFile)
                        .disabled(isExporting)
                }

                WavExportOptionsSection(settings: $settings.wavExportSettings)
                    .disabled(isExporting)

                if isExporting {
                    Section("Progress") {
                        ProgressView(value: progress) {
                            Text("Converting to WAV…")
                        } currentValueLabel: {
                            Text("\(Int((progress * 100).rounded()))%")
                                .monospacedDigit()
                        }
                    }
                } else if let exportedURL {
                    Section("Completed") {
                        LabeledContent("Saved file") {
                            Text(exportedURL.lastPathComponent)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                        Button("Reveal in Finder", systemImage: "folder") {
                            NSWorkspace.shared.activateFileViewerSelecting([exportedURL])
                        }
                    }
                } else if let errorMessage {
                    Section {
                        Label(errorMessage, systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.red)
                    }
                }
            }
            .formStyle(.grouped)

            Divider()

            HStack {
                if isExporting {
                    Button("Cancel", role: .cancel, action: cancelExport)
                }
                Spacer()
                Button("Done") {
                    cancelExport()
                    dismiss()
                }
                .keyboardShortcut(.cancelAction)

                Button("Convert to WAV…", action: startExportFlow)
                    .buttonStyle(.borderedProminent)
                    .disabled(sourceURL == nil || isExporting)
            }
            .padding()
        }
        .frame(width: 520, height: 490)
        .onAppear {
            if sourceURL == nil {
                sourceURL = initialSourceURL
            }
        }
        .onDisappear {
            cancelExport()
        }
    }

    private func chooseSourceFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = ModuleFormat.supportedExtensions.compactMap { UTType(filenameExtension: $0) }

        if panel.runModal() == .OK, let url = panel.url {
            sourceURL = url
            exportedURL = nil
            errorMessage = nil
        }
    }

    private func startExportFlow() {
        guard let sourceURL else { return }

        let panel = NSSavePanel()
        panel.allowedContentTypes = [.wav]
        panel.nameFieldStringValue = WavExporter.suggestedFilename(for: sourceURL)
        panel.canCreateDirectories = true

        guard panel.runModal() == .OK, let destinationURL = panel.url else { return }

        let exportSettings = settings.wavExportSettings
        let musicFolderURL = settings.musicFolderURL
        exportedURL = nil
        errorMessage = nil
        progress = 0
        isExporting = true

        exportTask = Task {
            do {
                let result = try await WavExporter.export(
                    sourceURL: sourceURL,
                    to: destinationURL,
                    settings: exportSettings,
                    musicFolderURL: musicFolderURL
                ) { value in
                    Task { @MainActor in
                        progress = value
                    }
                }
                exportedURL = result.destinationURL
                progress = 1
            } catch is CancellationError {
                progress = 0
            } catch {
                errorMessage = error.localizedDescription
            }
            isExporting = false
            exportTask = nil
        }
    }

    private func cancelExport() {
        exportTask?.cancel()
        exportTask = nil
        isExporting = false
    }
}
