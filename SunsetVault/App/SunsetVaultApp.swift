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

        MenuBarExtra(isInserted: .init(get: { store.prefs.showInMenuBar }, set: { store.prefs.showInMenuBar = $0 })) {
            MenuBarMenu(store: store)
        } label: { MenuBarLabel(store: store) }
    }
}

struct MenuBarLabel: View {
    let store: AppStore
    var body: some View {
        // The menu bar only takes one image or one text, so the date goes next to the sun as a label.
        if let event = store.nextEvent, !store.prefs.hideNames {
            Text("\(event.subscription.service), \(event.date.formatted(.dateTime.day().month(.abbreviated)))")
        } else { Image(systemName: "sun.horizon").accessibilityLabel("Sunset Vault") }
    }
}

struct MenuBarMenu: View {
    let store: AppStore
    @Environment(\.openWindow) private var openWindow
    var body: some View {
        if let event = store.nextEvent {
            let date = event.date.formatted(.dateTime.day().month(.wide))
            if store.prefs.hideNames { Text("Next renewal on \(date)") }
            else if event.kind == .trialEnd { Text("\(event.subscription.service) trial ends on \(date)") }
            else { Text("\(event.subscription.service) renews on \(date), \(Billing.money(event.subscription.price, event.subscription.currency))") }
        } else { Text(store.phase == .unlocked ? "No renewals coming up" : "Unlock to see your next renewal") }
        Divider()
        Button("Open Sunset Vault") { NSApp.activate(); openWindow(id: "main") }
        if store.phase == .unlocked { Button("Lock") { store.lock() } }
        Divider()
        Button("Quit Sunset Vault") { NSApp.terminate(nil) }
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
            Button("New subscription") { store.editingSubscription = Subscription() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
                .disabled(store.phase != .unlocked)
        }
        CommandGroup(replacing: .importExport) {
            Button("Import from Passwords") { store.transfer = .importCSV }.disabled(store.phase != .unlocked)
            Button("Export for Passwords") { store.transfer = .exportCSV }.disabled(store.phase != .unlocked)
            Divider()
            Button("Make a backup") { store.transfer = .backup }.keyboardShortcut("b", modifiers: [.command, .shift]).disabled(store.phase != .unlocked)
            Button("Restore a backup") { store.transfer = .restore }.disabled(store.phase == .locked && !store.needsRescue)
        }
        CommandMenu("Go") {
            Button("Quick search") { store.showPalette.toggle() }
                .keyboardShortcut("k")
                .disabled(store.phase != .unlocked || store.hasOpenSheet)
            Divider()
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
    func applicationWillTerminate(_ notification: Notification) { Clipboard.shared.clearIfOurs(); Self.store?.lock() }
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
}
