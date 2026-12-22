import SwiftUI

struct PasswordDraft: Identifiable {
    let account: Account
    var suggested: String?
    var id: UUID { account.id }
}

struct PasswordsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var search = ""

    var body: some View {
        let accounts = store.data.accounts.filter { !$0.isArchived && (search.isEmpty || $0.service.localizedStandardContains(search) || $0.username.localizedStandardContains(search)) }
            .sorted { $0.service.localizedStandardCompare($1.service) == .orderedAscending }
        let saved = accounts.filter(\.hasPassword), missing = accounts.filter { !$0.hasPassword && $0.signIn == .password }
        GeometryReader { geo in
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    PageHeader(title: String(localized: "Passwords"), detail: String(localized: "Locked in your Mac's Keychain. Each one opens only with Touch ID or your Mac password")) {
                        if saved.count > 1 { Button("Check for reuse") { Task { await store.checkReuse() } }.buttonStyle(QuietButton()) }
                    }
                    let wide = geo.size.width > 820
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                    layout {
                        VStack(alignment: .leading, spacing: 16) {
                            if store.data.accounts.count > 8 { TextField("Search", text: $search).textFieldStyle(.roundedBorder).accessibilityLabel("Search passwords") }
                            if store.data.accounts.isEmpty {
                                EmptyState(title: String(localized: "No passwords yet"), text: String(localized: "Passwords belong to accounts. Add an account first, or import a file from the Passwords app."),
                                           button: String(localized: "Add account")) { store.editingAccount = Account() }.card()
                            }
                            if !saved.isEmpty { group(saved) }
                            if !missing.isEmpty {
                                Text("No password saved").font(.system(size: 13, weight: .medium)).foregroundStyle(look.secondary).padding(.leading, 4).padding(.top, 8)
                                group(missing)
                            }
                        }
                        .frame(maxWidth: .infinity)
                        GeneratorCard().frame(width: wide ? 320 : nil)
                    }
                }
                .padding(.horizontal, 24).padding(.top, 44).padding(.bottom, 24)
            }
        }
    }

    private func group(_ accounts: [Account]) -> some View {
        VStack(spacing: 0) {
            ForEach(accounts) { account in
                PasswordRow(account: account)
                if account.id != accounts.last?.id { Rectangle().fill(look.hairline).frame(height: 1).padding(.leading, 48) }
            }
        }
        .card(padding: 0)
    }
}

/// Shows a password for at most 30 seconds, then forgets it.
@MainActor @Observable
final class Reveal {
    private(set) var text: String?
    @ObservationIgnored private var timer: Task<Void, Never>?
    func toggle(_ account: Account, _ store: AppStore) async {
        if text != nil { return hide() }
        await store.attempt {
            text = try await store.revealPassword(for: account, reason: String(localized: "show the password for \(account.service)"))
            timer = Task { try? await Task.sleep(for: .seconds(30)); if !Task.isCancelled { text = nil } }
        }
    }
    func hide() { timer?.cancel(); text = nil }
}

struct PasswordRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let account: Account
    @State private var reveal = Reveal()

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: account.category.symbol).font(.system(size: 14)).foregroundStyle(look.muted).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(account.service).font(.system(size: 14, weight: .medium))
                if let text = reveal.text {
                    // Not selectable: Cmd+C would skip the 30 second clearing. The copy button is the way out.
                    Text(text).font(.system(size: 13, design: .monospaced)).foregroundStyle(look.text).lineLimit(2)
                } else { Text(account.username).font(.system(size: 12)).foregroundStyle(look.muted).lineLimit(1) }
            }
            Spacer(minLength: 12)
            if account.hasPassword {
                if account.passwordReused { Text("Reused").font(.system(size: 13)).foregroundStyle(look.accentText) }
                else if let level = account.passwordStrength {
                    Text(PasswordStrength.label(level)).font(.system(size: 13)).foregroundStyle(level < 2 ? look.accentText : look.muted)
                }
                IconButton(label: reveal.text == nil ? String(localized: "Show password for \(account.service)") : String(localized: "Hide password"), symbol: reveal.text == nil ? "eye" : "eye.slash") {
                    Task { await reveal.toggle(account, store) }
                }
                IconButton(label: String(localized: "Copy password for \(account.service)"), symbol: "doc.on.doc") { Task { await store.copyPassword(for: account) } }
                IconButton(label: String(localized: "Change password for \(account.service)"), symbol: "pencil") { store.editingPassword = PasswordDraft(account: account) }
            } else {
                Button("Add password") { store.editingPassword = PasswordDraft(account: account) }.buttonStyle(QuietButton()).accessibilityLabel("Add password for \(account.service)")
            }
        }
        .padding(.horizontal, 16).frame(minHeight: 52)
        .onDisappear { reveal.hide() }
    }
}

struct PasswordField: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let account: Account
    @State private var reveal = Reveal()
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text("Password").font(.system(size: 12)).foregroundStyle(look.muted)
            HStack(spacing: 4) {
                if account.hasPassword {
                    Text(reveal.text ?? "••••••••••").font(.system(size: 14, design: reveal.text == nil ? .default : .monospaced))
                        .accessibilityLabel(reveal.text ?? String(localized: "Hidden password"))
                    Spacer()
                    IconButton(label: reveal.text == nil ? String(localized: "Show password") : String(localized: "Hide password"), symbol: reveal.text == nil ? "eye" : "eye.slash") {
                        Task { await reveal.toggle(account, store) }
                    }
                    IconButton(label: String(localized: "Copy password"), symbol: "doc.on.doc") { Task { await store.copyPassword(for: account) } }
                    IconButton(label: String(localized: "Change password"), symbol: "pencil") { store.editingPassword = PasswordDraft(account: account) }
                } else {
                    Button("Add password") { store.editingPassword = PasswordDraft(account: account) }.buttonStyle(QuietButton()).padding(.top, 4)
                }
            }
        }
        .id(account.id)
        .onDisappear { reveal.hide() }
    }
}

struct StrengthMeter: View {
    @Environment(\.look) private var look
    let password: String
    var body: some View {
        let level = PasswordStrength(password).level, empty = password.isEmpty
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(0..<5, id: \.self) { i in
                    RoundedRectangle(cornerRadius: 2).fill(!empty && i <= level ? (level < 2 ? look.bad : level < 3 ? look.theme.sun.color : look.good) : look.text.opacity(0.14)).frame(height: 4)
                }
            }
            Text(empty ? " " : PasswordStrength.label(level)).font(.system(size: 13)).foregroundStyle(look.secondary).frame(width: 80, alignment: .trailing)
        }
        .animation(.quick, value: level)
        .accessibilityElement().accessibilityLabel("Password strength").accessibilityValue(empty ? "" : PasswordStrength.label(level))
    }
}

struct RecipeControls: View {
    @Environment(\.look) private var look
    @Binding var recipe: PasswordRecipe
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Length").font(.system(size: 14))
                Slider(value: .init(get: { Double(recipe.length) }, set: { recipe.length = Int($0) }), in: 8...64).accessibilityLabel("Length").accessibilityValue("\(recipe.length)")
                Text("\(recipe.length)").font(.system(size: 14)).monospacedDigit().foregroundStyle(look.secondary).frame(width: 24, alignment: .trailing)
            }
            row("Capital letters", $recipe.upper)
            row("Small letters", $recipe.lower)
            row("Numbers", $recipe.digits)
            row("Symbols", $recipe.symbols)
            row("Skip look-alikes, like 0 and O", $recipe.easyToRead)
        }
    }
    private func row(_ label: LocalizedStringKey, _ on: Binding<Bool>) -> some View {
        // The last character kind can't be turned off.
        let isLast = on.wrappedValue && recipe.sets.count == 1 && label != "Skip look-alikes, like 0 and O"
        return Toggle(isOn: on) { Text(label).font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading) }.toggleStyle(.switch).controlSize(.small).disabled(isLast)
    }
}

struct GeneratorCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var recipe = PasswordRecipe()
    @State private var password = PasswordRecipe().make()
    @State private var visible = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            CardTitle(String(localized: "New password"))
            HStack(alignment: .top, spacing: 0) {
                Text(visible ? password : String(repeating: "•", count: min(password.count, 24)))
                    .font(.system(size: 15, design: .monospaced)).frame(maxWidth: .infinity, minHeight: 40, alignment: .leading)
                    .accessibilityLabel(visible ? password : String(localized: "Hidden new password"))
                IconButton(label: visible ? String(localized: "Hide") : String(localized: "Show"), symbol: visible ? "eye.slash" : "eye") { visible.toggle() }
                IconButton(label: String(localized: "Make another"), symbol: "arrow.clockwise") { password = recipe.make() }
            }
            .padding(12).background(look.raised.opacity(0.6), in: .rect(cornerRadius: 9, style: .continuous))
            StrengthMeter(password: password)
            RecipeControls(recipe: $recipe)
            HStack {
                Button("Copy") {
                    Clipboard.shared.copySecret(password)
                    store.show(Toast(text: String(localized: "Copied. The clipboard is cleared in 30 seconds")))
                }
                .buttonStyle(QuietButton())
                Spacer()
                Menu("Save to account") {
                    ForEach(store.data.accounts.filter { !$0.isArchived }.sorted { $0.service < $1.service }) { account in
                        Button(account.service) { store.editingPassword = PasswordDraft(account: account, suggested: password) }
                    }
                }
                .menuStyle(.button).buttonStyle(MainButton()).fixedSize().disabled(store.data.accounts.isEmpty).accessibilityLabel("Save this password to an account")
            }
        }
        .card()
        .onChange(of: recipe) { password = recipe.make() }
    }
}

struct PasswordEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    let account: Account
    @State var typed: String
    @State private var visible = false
    @State private var confirmRemove = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(account.hasPassword ? "Change password" : "Add password").font(.heading(24))
            Text("For \(account.service). Change it on the website too, this app can't do that for you.").font(.system(size: 14)).foregroundStyle(look.secondary)
            HStack(spacing: 4) {
                SecureField("New password", text: $typed).textFieldStyle(.roundedBorder).font(.system(size: 14))
                IconButton(label: visible ? String(localized: "Hide") : String(localized: "Show"), symbol: visible ? "eye.slash" : "eye") { visible.toggle() }
                IconButton(label: String(localized: "Make one for me"), symbol: "wand.and.rays") { typed = PasswordRecipe().make() }
            }
            if visible, !typed.isEmpty {
                Text(typed).font(.system(size: 15, design: .monospaced)).fixedSize(horizontal: false, vertical: true)
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(look.raised.opacity(0.6), in: .rect(cornerRadius: 9, style: .continuous))
            }
            StrengthMeter(password: typed)
            HStack {
                if account.hasPassword { Button("Remove") { confirmRemove = true }.buttonStyle(QuietButton(danger: true)) }
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button("Save") { if store.setPassword(typed, for: account) { dismiss() } }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(typed.isEmpty)
            }
            .padding(.top, 8)
        }
        .padding(24).frame(width: 440).background(look.card).foregroundStyle(look.text)
        .confirmationDialog("Remove the saved password for \(account.service)?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive) { if store.setPassword(nil, for: account) { dismiss() } }
        } message: { Text("Make sure you have it somewhere else.") }
    }
}
