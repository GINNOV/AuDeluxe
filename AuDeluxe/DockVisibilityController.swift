import AppKit

@MainActor
final class DockVisibilityController: ObservableObject {
    static let shared = DockVisibilityController()

    @Published private(set) var isMinimized = false

    private(set) weak var hiddenWindow: NSWindow?
    private let setActivationPolicy: @MainActor (NSApplication.ActivationPolicy) -> Void

    init(setActivationPolicy: @escaping @MainActor (NSApplication.ActivationPolicy) -> Void = { policy in
        NSApplication.shared.setActivationPolicy(policy)
    }) {
        self.setActivationPolicy = setActivationPolicy
    }

    private static func isMainAppWindow(_ window: NSWindow) -> Bool {
        !(window is NSPanel)
            && window.sheetParent == nil
            && window.styleMask.contains(.titled)
            && window.title != "About AuDeluxe"
    }

    func handleMinimize(_ notification: Notification) {
        guard let window = notification.object as? NSWindow,
              Self.isMainAppWindow(window) else { return }
        hiddenWindow = window
        isMinimized = true
        window.orderOut(nil)
        setActivationPolicy(.accessory)
    }

    func handleRestore() {
        isMinimized = false
    }

    func showMainWindow() {
        isMinimized = false
        setActivationPolicy(.regular)
        let window = hiddenWindow ?? NSApplication.shared.windows.first(where: Self.isMainAppWindow)
        window?.deminiaturize(nil)
        window?.makeKeyAndOrderFront(nil)
        NSApplication.shared.activate(ignoringOtherApps: true)
        hiddenWindow = nil
    }
}
