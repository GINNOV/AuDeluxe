//
//  AuDeluxeApp.swift
//  AuDeluxe
//
//  Created by Mario Esposito on 7/14/25.
//

import AppKit
import SwiftUI

// MARK: - Main App Structure

@main
struct AuDeluxeApp: App {
    @StateObject private var settings = SettingsStore()
    private let engine = OpenMPTEngine()
    @ObservedObject private var dockVisibility = DockVisibilityController.shared

    private let updaterController = UpdaterController()
    private let aboutWindowController = AboutWindowController()
    @State private var selectedFileID: PlaylistItem.ID?
    @State private var didCheckForUpdates = false
    @State private var isShowingSettings = false
    @State private var isShowingWavConverter = false
    @State private var isShowingADFExtractor = false
    @State private var openedExternalFileURL: URL?

    var body: some Scene {
        Window("AuDeluxe", id: "main") {
            // Inject both the settings and the engine into the environment.
            ContentView(
                selectedFileID: $selectedFileID,
                isShowingSettings: $isShowingSettings,
                isShowingWavConverter: $isShowingWavConverter,
                isShowingADFExtractor: $isShowingADFExtractor,
                openedExternalFileURL: $openedExternalFileURL
            )
                .environmentObject(settings)
                .environmentObject(engine)
                .onAppear(perform: checkForUpdatesOnLaunch)
                .onOpenURL { url in
                    openedExternalFileURL = url
                    if dockVisibility.isMinimized {
                        dockVisibility.showMainWindow()
                    }
                    let standardizedURL = url.standardizedFileURL
                    if let matchingItem = engine.playlistItems.first(where: { $0.fileURL.standardizedFileURL == standardizedURL }) {
                        selectedFileID = matchingItem.id
                    }
                    Task {
                        await engine.play(fileURL: url, musicFolderURL: settings.musicFolderURL)
                    }
                }
                .onChange(of: settings.checkForUpdatesOnLaunch) { _, enabled in
                    updaterController.configureAutomaticChecks(enabled: enabled)
                }
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About \(Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "AuDeluxe")") {
                    aboutWindowController.show()
                }
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") {
                    isShowingSettings = true
                }
                .keyboardShortcut(",", modifiers: .command)
            }
            UpdaterCommands(updaterController: updaterController)
            CommandMenu("Tools") {
                Button("Convert to WAV…") {
                    if dockVisibility.isMinimized {
                        dockVisibility.showMainWindow()
                    }
                    isShowingWavConverter = true
                }
                .keyboardShortcut("e", modifiers: .command)

                Button("Extract Audio from ADF…") {
                    if dockVisibility.isMinimized {
                        dockVisibility.showMainWindow()
                    }
                    isShowingADFExtractor = true
                }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            }
            CommandGroup(after: .help) {
                Button("Supported Module Formats") {
                    guard let documentURL = Bundle.main.url(forResource: "formatypes", withExtension: "md") else {
                        NSSound.beep()
                        return
                    }
                    NSWorkspace.shared.open(documentURL)
                }
            }
        }

        MenuBarExtra(isInserted: Binding(get: { dockVisibility.isMinimized }, set: { _ in })) {
            MenuBarView(selectedFileID: $selectedFileID)
                .environmentObject(settings)
                .environmentObject(engine)
        } label: {
            PlaybackMenuBarLabel(engine: engine)
        }
        .menuBarExtraStyle(.window) // This style provides a popover window.
    }

    private func checkForUpdatesOnLaunch() {
        guard !didCheckForUpdates else { return }
        didCheckForUpdates = true
        updaterController.start(automaticChecksEnabled: settings.checkForUpdatesOnLaunch)
        guard settings.checkForUpdatesOnLaunch else { return }
        updaterController.checkForUpdatesInBackground()
    }
}

@MainActor
private final class AboutWindowController {
    private var window: NSWindow?

    func show() {
        if let window {
            window.makeKeyAndOrderFront(nil)
            NSApplication.shared.activate(ignoringOtherApps: true)
            return
        }

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 650, height: 400),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "About AuDeluxe"
        window.isReleasedWhenClosed = false

        let aboutView = AboutView(closeAction: { [weak window] in
            window?.close()
        })

        window.contentView = NSHostingView(rootView: aboutView)
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        self.window = window
    }
}

private struct PlaybackMenuBarLabel: View {
    @ObservedObject var engine: OpenMPTEngine

    var body: some View {
        Image(systemName: engine.isPlaying ? "speaker.wave.2.fill" : "speaker.slash.fill")
    }
}
