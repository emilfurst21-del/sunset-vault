import SwiftUI

struct RootView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var store = store
        let look = Look(store.themes.current, dark: (store.themes.scheme ?? scheme) == .dark)
        Group {
            switch store.phase {
            case .welcome: WelcomeView()
            case .locked: LockView()
            case .unlocked: MainView()
            }
        }
        .environment(\.look, look)
        .foregroundStyle(look.text)
        .tint(look.accent)
        .background(look.page)
        .ignoresSafeArea()
        .sheet(item: .init(get: { store.transfer }, set: { store.transfer = $0 })) { TransferSheet(transfer: $0).environment(\.look, look) }
        .preferredColorScheme(store.themes.scheme)
        .alert("Something went wrong", isPresented: .init(get: { store.errorText != nil }, set: { if !$0 { store.errorText = nil } })) {
            Button("OK") {}
        } message: { Text(store.errorText ?? "") }
    }
}

struct MainView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.undoManager) private var undo
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            Sidebar().frame(width: 240)
            Rectangle().fill(look.hairline).frame(width: 1)
            Group {
                switch store.section {
                case .home: HomeView()
                case .accounts: AccountsView()
                case .move: MoveView()
                case .passwords: PasswordsView()
                case .subscriptions: SubscriptionsView()
                case .family: FamilyView()
                case .settings: SettingsView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .id(store.section)
            .transition(.opacity)
        }
        .animation(reduceMotion ? nil : .quick, value: store.section)
        .background { PageBackground() }
        .overlay(alignment: .bottom) { ToastView() }
        .overlay { if store.showPalette { PaletteView() } }
        .sheet(item: .init(get: { store.editingAccount }, set: { store.editingAccount = $0 })) { AccountEditor(draft: $0).environment(\.look, look) }
        .sheet(item: .init(get: { store.editingSubscription }, set: { store.editingSubscription = $0 })) { SubscriptionEditor(draft: $0).environment(\.look, look) }
        .sheet(item: .init(get: { store.editingPassword }, set: { store.editingPassword = $0 })) { PasswordEditor(account: $0.account, typed: $0.suggested ?? "").environment(\.look, look) }
        .onAppear { store.undo = undo }
        .onChange(of: undo) { store.undo = undo }
    }
}

/// The user's own picture, when a theme has one. Blur and dimming keep text readable.
struct PageBackground: View {
    @Environment(\.look) private var look
    var body: some View {
        ZStack {
            look.page
            if let data = look.theme.image, let image = NSImage(data: data) {
                GeometryReader { geo in
                    Image(nsImage: image).resizable().scaledToFill()
                        .frame(width: geo.size.width, height: geo.size.height)
                        .blur(radius: look.theme.blur * 40, opaque: true)
                        .overlay(look.page.opacity(0.35 + look.theme.dimming * 0.6))
                        .clipped()
                }
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

struct Sidebar: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                KeyholeMark().fill(look.accent).frame(width: 20, height: 20).accessibilityHidden(true)
                Text(verbatim: "Sunset Vault").font(.heading(18))
            }
            .padding(.horizontal, 12).padding(.top, 52).padding(.bottom, 20)

            VStack(spacing: 2) {
                ForEach(AppSection.allCases) { section in SidebarRow(section: section) }
            }
            Spacer()
            Button { store.showPalette = true } label: {
                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").font(.system(size: 14)).frame(width: 20)
                    Text("Quick search").font(.system(size: 14))
                    Spacer()
                    Keycap("⌘K")
                }
                .foregroundStyle(look.secondary)
                .padding(.horizontal, 12).frame(height: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
            Button { store.lock() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "lock").font(.system(size: 14)).frame(width: 20)
                    Text("Lock").font(.system(size: 14))
                    Spacer()
                    Keycap("⇧⌘L")
                }
                .foregroundStyle(look.secondary)
                .padding(.horizontal, 12).frame(height: 34).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Lock Sunset Vault")
        }
        .padding(12)
        .background(look.sidebar.opacity(look.hasImage ? 0.82 : 1))
    }
}

struct SidebarRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let section: AppSection
    @State private var hover = false

    var body: some View {
        let on = store.section == section
        Button { store.section = section } label: {
            HStack(spacing: 10) {
                Image(systemName: section.symbol).font(.system(size: 14)).frame(width: 20)
                    .foregroundStyle(on ? look.accentText : look.muted)
                Text(section.label).font(.system(size: 14, weight: on ? .medium : .regular))
                    .foregroundStyle(on ? look.text : look.secondary)
                Spacer()
            }
            .padding(.horizontal, 12).frame(height: 34)
            .background {
                let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
                if on {
                    shape.fill(look.raised)
                        .overlay(shape.strokeBorder(look.accent.opacity(0.25 + look.theme.glow * 0.45), lineWidth: 1))
                        .shadow(color: look.accent.opacity(look.theme.glow * 0.7), radius: 9)
                } else if hover { shape.fill(look.raised.opacity(0.5)) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onHover { hover = $0 }
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct ToastView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        Group {
            if let toast = store.toast {
                HStack(spacing: 16) {
                    Text(toast.text).font(.system(size: 14)).foregroundStyle(look.text)
                    if toast.canUndo {
                        Button("Undo") { store.undo?.undo(); store.toast = nil }
                            .buttonStyle(.plain).font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentText)
                    }
                }
                .padding(.horizontal, 16).frame(height: 40)
                .background(look.raised, in: .rect(cornerRadius: 10, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(look.hairline, lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 14, y: 6)
                .padding(.bottom, 24)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 8)))
            }
        }
        .animation(.calm, value: store.toast)
    }
}

struct LockView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var startingOver = false
    var body: some View {
        let ink = SunsetScene.ink(look.theme, 0.55, at: 0.4).color
        ZStack(alignment: .topLeading) {
            SunsetScene(progress: 0.55, theme: look.theme)
            VStack(alignment: .leading, spacing: 16) {
                KeyholeMark().fill(ink).frame(width: 36, height: 36).accessibilityHidden(true)
                Text("Sunset Vault is locked").font(.heading(40)).foregroundStyle(ink)
                Button("Unlock") { Task { await store.unlock() } }
                    .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                Text("Use Touch ID or your Mac password").font(.system(size: 14)).foregroundStyle(ink)
                if store.needsRescue {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Your data can't be opened on this Mac").font(.system(size: 14, weight: .medium))
                        Text("Restore a backup to get everything back, or start over with an empty app.").font(.system(size: 14)).foregroundStyle(look.secondary)
                        HStack(spacing: 8) {
                            Button("Restore a backup") { store.transfer = .restore }.buttonStyle(QuietButton())
                            Button("Start over") { startingOver = true }.buttonStyle(QuietButton(danger: true))
                        }
                    }
                    .frame(width: 340, alignment: .leading).card(overPicture: true)
                }
            }
            .padding(.leading, 64).padding(.top, 96)
        }
        .task { await store.unlock() }
        .sheet(isPresented: $startingOver) { EraseSheet().environment(\.look, look) }
    }
}
