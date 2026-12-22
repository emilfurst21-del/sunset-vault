import SwiftUI

struct MoveView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let insights = store.insights, moving = insights.moving, finished = !moving.isEmpty && insights.movedCount == moving.count
        if moving.isEmpty {
            EmptyState(title: String(localized: "Nothing to move"),
                       text: store.data.emails.contains { $0.label.needsMove }
                        ? String(localized: "No accounts use your old email. Add accounts and pick the email each one uses.")
                        : String(localized: "Label an email as old or compromised in Settings. Accounts that use it will show up here."),
                       button: String(localized: "Open settings")) { store.section = .settings }
        } else {
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        ZStack(alignment: .topLeading) {
                            SunsetScene(progress: insights.moveProgress, theme: look.theme)
                                .animation(reduceMotion ? nil : .easeInOut(duration: finished ? 2.4 : 1), value: insights.moveProgress)
                            VStack(alignment: .leading, spacing: 6) {
                                Text(finished ? "The sun has set on your old email" : "Move checklist").font(.heading(32)).accessibilityAddTraits(.isHeader)
                                Text(finished ? "All \(moving.count) accounts are moved. You can close the old inbox now."
                                     : "\(insights.movedCount) of \(moving.count) accounts moved. Start at the top.").font(.system(size: 15))
                            }
                            .foregroundStyle(.white).shadow(color: .black.opacity(0.22), radius: 6)
                            .padding(.leading, 28).padding(.top, 48)
                            .contentTransition(.opacity)
                        }
                        .frame(height: 230).clipped()
                        HorizonBar(value: insights.moveProgress, label: String(localized: "Move progress")).padding(.horizontal, 24).padding(.vertical, 4)
                        ForEach(Category.allCases) { category in
                            let accounts = moving.filter { $0.category == category }
                            if !accounts.isEmpty {
                                VStack(alignment: .leading, spacing: 8) {
                                    Text(category.label).font(.system(size: 13, weight: .medium)).foregroundStyle(look.secondary).padding(.leading, 4).accessibilityAddTraits(.isHeader)
                                    ForEach(accounts) { account in
                                        MoveCard(account: account, insights: insights, isOpen: store.selectedAccount == account.id).id(account.id)
                                    }
                                }
                                .padding(.horizontal, 24).padding(.top, 4)
                            }
                        }
                    }
                    .padding(.bottom, 24)
                }
                .onAppear {
                    if store.account(store.selectedAccount).map({ a in !moving.contains { $0.id == a.id } }) ?? true {
                        store.selectedAccount = moving.first { !insights.isMoved($0) }?.id
                    } else { scroll.scrollTo(store.selectedAccount, anchor: .center) }
                }
                .onChange(of: finished) { if finished { withAnimation(reduceMotion ? nil : .calm) { scroll.scrollTo(moving[0].id, anchor: .bottom) }
                    AccessibilityNotification.Announcement(String(localized: "All accounts are moved")).post() } }
            }
        }
    }
}

struct MoveCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let account: Account
    let insights: Insights
    let isOpen: Bool

    var body: some View {
        let steps = insights.steps(for: account), done = steps.filter { insights.isDone($0, account) }.count
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : .calm) { store.selectedAccount = isOpen ? nil : account.id } } label: {
                HStack(spacing: 12) {
                    Image(systemName: account.category.symbol).font(.system(size: 14)).foregroundStyle(look.muted).frame(width: 20)
                    Text(account.service).font(.system(size: 14, weight: .medium))
                    Spacer()
                    Text(done == steps.count ? String(localized: "Moved") : String(localized: "\(done) of \(steps.count) steps"))
                        .font(.system(size: 13)).monospacedDigit().foregroundStyle(done == steps.count ? look.good : look.secondary)
                    Image(systemName: "chevron.down").font(.system(size: 11)).foregroundStyle(look.muted).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .padding(.horizontal, 16).frame(height: 48).contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                VStack(alignment: .leading, spacing: 16) {
                    ForEach(steps) { MoveStepRow(account: account, step: $0, done: insights.isDone($0, account)) }
                    if let url = account.url { Link(destination: url) { Text("Open \(Account.site(account.website))") }.buttonStyle(QuietButton()) }
                }
                .padding(.horizontal, 16).padding(.bottom, 16).padding(.top, 4)
            }
        }
        .card(padding: 0)
    }
}

struct MoveStepRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let account: Account
    let step: MoveStep
    let done: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            CheckMark(done: done).frame(width: 20, height: 20)
            VStack(alignment: .leading, spacing: 2) {
                Text(step.label).font(.system(size: 14))
                if !done { Text(step.hint).font(.system(size: 13)).foregroundStyle(look.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityElement(children: .combine).accessibilityValue(done ? "Done" : "Not done")
            control
        }
    }

    @ViewBuilder private var control: some View {
        switch step {
        case .changeEmail:
            let safe = store.data.emails.filter { !$0.label.needsMove }
            Menu(done ? "Change" : "I moved it to") {
                ForEach(safe) { email in Button(email.address) { edit { $0.emailID = email.id } } }
                if safe.isEmpty { Button("Add a new email in Settings") { store.section = .settings } }
                if done, let from = account.movingFrom { Divider(); Button("Not moved yet") { edit { $0.emailID = from } } }
            }
            .menuStyle(.button).buttonStyle(QuietButton()).fixedSize().accessibilityLabel(done ? "Change the email for \(account.service)" : "Choose the email you moved \(account.service) to")
        case .twoFactor:
            Menu(done ? account.twoFactor.label : String(localized: "I turned on")) {
                ForEach(TwoFactor.allCases.filter { $0 != .off }) { method in Button(method.label) { edit { $0.twoFactor = method } } }
                if done { Divider(); Button("It is off") { edit { $0.twoFactor = .off } } }
            }
            .menuStyle(.button).buttonStyle(QuietButton()).fixedSize().accessibilityLabel("Two-factor for \(account.service)")
        default:
            Button(done ? "Undo" : "Done") {
                edit { a in
                    if done { a.moveSteps.remove(step) } else {
                        a.moveSteps.insert(step)
                        if step == .changePassword { a.passwordChanged = .now }
                    }
                }
            }
            .buttonStyle(QuietButton())
            .accessibilityLabel(done ? "Mark \(step.label) as not done" : "Mark \(step.label) as done")
        }
    }
    private func edit(_ body: (inout Account) -> Void) { var a = account; body(&a); a.lastChanged = .now; store.save(a) }
}

struct CheckMark: View {
    @Environment(\.look) private var look
    let done: Bool
    var body: some View {
        ZStack {
            Circle().strokeBorder(done ? look.accent : look.muted.opacity(0.7), lineWidth: 1.5)
            if done { Circle().fill(look.accent); Image(systemName: "checkmark").font(.system(size: 10, weight: .semibold)).foregroundStyle(look.onAccent) }
        }
        .animation(.quick, value: done).accessibilityHidden(true)
    }
}
