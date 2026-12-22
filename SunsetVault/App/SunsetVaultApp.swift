import SwiftUI

@main
struct SunsetVaultApp: App {
    @NSApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var store: AppStore

    init() {
        #if DEBUG
        let store = DemoMode.store() ?? .standard()
        #else
        let store = AppStore.standard()
        #endif
        _store = State(initialValue: store)
        AppDelegate.store = store
    }

    var body: some Scene {
        Window("Sunset Vault", id: "main") {
            RootView()
                .environment(store)
                .frame(minWidth: 860, minHeight: 560)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 780)
        .commands { AppCommands(store: store) }
    }
}

struct AppCommands: Commands {
    let store: AppStore
    var body: some Commands {
        CommandGroup(after: .appInfo) {
            Button("Lock Sunset Vault") { store.lock() }
                .keyboardShortcut("l", modifiers: [.command, .shift])
                .disabled(store.phase != .unlocked)
        }
        CommandGroup(replacing: .appSettings) {
            Button("Settings") { store.section = .settings }
                .keyboardShortcut(",")
                .disabled(store.phase != .unlocked)
        }
        CommandGroup(replacing: .newItem) {
            Button("New account") { store.editingAccount = Account() }
                .keyboardShortcut("n")
                .disabled(store.phase != .unlocked)
        }
        CommandMenu("Go") {
            ForEach(Array(AppSection.allCases.enumerated()), id: \.element) { i, section in
                Button(section.label) { store.section = section }
                    .keyboardShortcut(KeyEquivalent(Character("\(i + 1)")))
                    .disabled(store.phase != .unlocked)
            }
        }
    }
}

/// Locks on inactivity, sleep, screen lock and user switching.
@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    static var store: AppStore?
    private var idleTimer: Timer?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let workspace = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.screensDidSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { _ in MainActor.assumeIsolated { Self.store?.lock() } }
        }
        DistributedNotificationCenter.default().addObserver(forName: .init("com.apple.screenIsLocked"), object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { Self.store?.lock() }
        }
        NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .mouseMoved, .scrollWheel]) { event in
            MainActor.assumeIsolated { Self.store?.noteActivity() }
            return event
        }
        idleTimer = .scheduledTimer(withTimeInterval: 5, repeats: true) { _ in MainActor.assumeIsolated { Self.store?.lockIfIdle() } }
        #if DEBUG
        DemoMode.startSnapshotsIfAsked()
        #endif
    }
    func applicationWillTerminate(_ notification: Notification) { Self.store?.lock() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
