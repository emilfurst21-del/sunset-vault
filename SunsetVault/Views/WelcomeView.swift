import SwiftUI

struct WelcomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var step = 0
    @State private var emails = [EmailAddress(address: "", label: .main)]
    @State private var demo = false
    @State private var working = false

    var body: some View {
        ZStack(alignment: .leading) {
            SunsetScene(progress: Double(step) * 0.2, theme: look.theme)
                .animation(reduceMotion ? nil : .easeInOut(duration: 1), value: step)
            VStack(alignment: .leading, spacing: 24) {
                HorizonBar(value: Double(step + 1) / 4, label: String(localized: "Setup, step \(step + 1) of 4"))
                Group {
                    switch step {
                    case 0: intro
                    case 1: emailStep
                    case 2: themeStep
                    default: protect
                    }
                }
                .frame(maxHeight: .infinity, alignment: .topLeading)
                HStack {
                    if step > 0 { Button("Back") { step -= 1 }.buttonStyle(QuietButton()) }
                    else { Button("Restore a backup") { store.transfer = .restore }.buttonStyle(QuietButton()) }
                    Spacer()
                    if step < 3 {
                        Button("Continue") { step += 1 }.buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                            .disabled(step == 1 && !emailsAreValid)
                    } else {
                        Button("Set up unlock") {
                            working = true
                            Task { await store.finishSetup(emails: filled, demo: demo); working = false }
                        }
                        .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(working)
                    }
                }
            }
            .frame(width: 400, height: 460)
            .card(padding: 28, overPicture: true)
            .padding(.leading, 56)
        }
    }

    private var filled: [EmailAddress] {
        emails.map { var e = $0; e.address = e.address.trimmingCharacters(in: .whitespaces); return e }.filter { !$0.address.isEmpty }
    }
    private var emailsAreValid: Bool { filled.allSatisfy { EmailRules.isValid($0.address) } }

    private func title(_ text: String) -> some View { Text(text).font(.heading(28)).accessibilityAddTraits(.isHeader) }
    private func line(_ symbol: String, _ head: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).font(.system(size: 15)).foregroundStyle(look.accentText).frame(width: 22, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(head).font(.system(size: 14, weight: .medium))
                Text(text).font(.system(size: 13)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var intro: some View {
        VStack(alignment: .leading, spacing: 20) {
            title(String(localized: "Leave your old email behind"))
            line("list.bullet", String(localized: "One list of your accounts"), String(localized: "Accounts, passwords and subscriptions in one place."))
            line("arrow.right", String(localized: "Moved one step at a time"), String(localized: "A checklist takes each account off an old or hacked email."))
            line("lock", String(localized: "Only on this Mac"), String(localized: "Nothing is sent anywhere. The app has no internet access and collects no statistics."))
            line("key", String(localized: "Passwords stay in the Keychain"), String(localized: "Your Mac's security chip locks each one, and opens it only for you."))
        }
    }

    private var emailStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title(String(localized: "Your email addresses"))
            Text("Label each one. Accounts on an old or compromised email go on your move checklist.")
                .font(.system(size: 14)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true)
            ScrollView {
                VStack(spacing: 8) {
                    ForEach($emails) { $email in
                        EmailRow(email: $email) { emails.removeAll { $0.id == email.id } }
                    }
                    Button { emails.append(EmailAddress(address: "", label: .signups)) } label: { Label("Add another email", systemImage: "plus") }
                        .buttonStyle(QuietButton()).frame(maxWidth: .infinity, alignment: .leading).padding(.top, 4)
                }
            }
            if !emailsAreValid { Text("Check the addresses. One of them is not a full email address.").font(.system(size: 13)).foregroundStyle(look.bad) }
        }
    }

    private var themeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            title(String(localized: "Pick a look"))
            Text("You can change this later, or make your own theme.").font(.system(size: 14)).foregroundStyle(look.secondary)
            VStack(spacing: 8) { ForEach(ThemeSpec.builtIn) { ThemeRow(theme: $0) } }
            AppearancePicker()
        }
    }

    private var protect: some View {
        VStack(alignment: .leading, spacing: 20) {
            title(String(localized: "Lock it to you"))
            line("touchid", String(localized: "Touch ID or your Mac password"), String(localized: "You use it to open the app, and again each time you show, copy or export a password."))
            line("moon", String(localized: "Locks by itself"), String(localized: "After 5 minutes without use, and when your Mac sleeps."))
            Toggle(isOn: $demo) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Add demo data").font(.system(size: 14, weight: .medium))
                    Text("Made-up accounts to try things out. One button removes them.").font(.system(size: 13)).foregroundStyle(look.secondary)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .toggleStyle(.switch)
        }
    }
}

enum EmailRules {
    static func isValid(_ text: String) -> Bool { text.wholeMatch(of: /[^\s@,;]+@[^\s@,;]+\.[^\s@,;]{2,}/) != nil }
}

struct EmailRow: View {
    @Environment(\.look) private var look
    @Binding var email: EmailAddress
    let remove: () -> Void
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                TextField("Email address", text: $email.address, prompt: Text(verbatim: "name@example.com")).labelsHidden().textFieldStyle(.roundedBorder).accessibilityLabel("Email address")
                Picker("Label", selection: $email.label) { ForEach(EmailLabel.allCases) { Text($0.label).tag($0) } }
                    .labelsHidden().frame(width: 130).accessibilityLabel("Label for this email")
                IconButton(label: String(localized: "Remove this email"), symbol: "minus.circle", action: remove)
            }
            if email.label == .compromised {
                DatePicker("Hacked around", selection: .init(get: { email.compromisedSince ?? .now }, set: { email.compromisedSince = $0 }),
                           in: ...Date.now, displayedComponents: .date)
                    .font(.system(size: 13)).foregroundStyle(look.secondary)
            }
        }
        .onChange(of: email.label) {
            if email.label == .compromised { email.compromisedSince = email.compromisedSince ?? .now } else { email.compromisedSince = nil }
        }
    }
}

struct AppearancePicker: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        @Bindable var themes = store.themes
        Picker("Appearance", selection: $themes.appearance) { ForEach(Appearance.allCases) { Text($0.label).tag($0) } }
            .pickerStyle(.segmented).labelsHidden().fixedSize().accessibilityLabel("Appearance")
    }
}

struct ThemeRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let theme: ThemeSpec
    var body: some View {
        let on = store.themes.selectedID == theme.id
        Button { store.themes.selectedID = theme.id } label: {
            HStack(spacing: 12) {
                SunsetScene(progress: 0.2, theme: theme).frame(width: 104, height: 52).clipShape(.rect(cornerRadius: 6))
                Text(theme.name).font(.system(size: 14, weight: on ? .medium : .regular))
                Spacer()
                if on { Image(systemName: "checkmark").font(.system(size: 13)).foregroundStyle(look.accentText) }
            }
            .padding(8).padding(.trailing, 8)
            .background(look.raised.opacity(on ? 1 : 0.4), in: .rect(cornerRadius: 12, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(theme.name).accessibilityAddTraits(on ? .isSelected : [])
    }
}
