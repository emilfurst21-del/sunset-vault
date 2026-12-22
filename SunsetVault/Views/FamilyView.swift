import SwiftUI

struct FamilyView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: String(localized: "Family"), detail: String(localized: "Accounts you look after for someone else, and what is left before they take over")) {}
                ForEach([Owner.dad, .brother]) { person($0) }
            }
            .padding(.horizontal, 24).padding(.top, 44).padding(.bottom, 24)
        }
    }

    private func person(_ owner: Owner) -> some View {
        let active = store.data.accounts.filter { !$0.isArchived }.sorted { $0.service.localizedStandardCompare($1.service) == .orderedAscending }
        let theirs = active.filter { $0.owner == owner }, others = active.filter { $0.owner != owner }
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardTitle(owner.label)
                Text(theirs.count == 1 ? String(localized: "1 account") : String(localized: "\(theirs.count) accounts")).font(.system(size: 13)).foregroundStyle(look.muted)
                Spacer()
                Menu("Add account") {
                    ForEach(others) { a in Button(a.service) { set(a) { $0.owner = owner } } }
                    if others.isEmpty { Button("New account") { store.editingAccount = Account(owner: owner) } }
                }
                .menuStyle(.button).buttonStyle(QuietButton()).fixedSize().accessibilityLabel("Add an account for \(owner.label)")
            }
            if theirs.isEmpty {
                Text("Nothing here yet. Add an account that belongs to \(owner.label) and a handover checklist appears.").font(.system(size: 14)).foregroundStyle(look.secondary)
            }
            ForEach(theirs) { HandoverRow(account: $0) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
    private func set(_ account: Account, _ body: (inout Account) -> Void) { var a = account; body(&a); store.save(a) }
}

struct HandoverRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let account: Account
    @State private var open = false

    var body: some View {
        let done = account.handoverSteps.count, all = HandoverStep.allCases.count
        VStack(alignment: .leading, spacing: 12) {
            Button { withAnimation(reduceMotion ? nil : .calm) { open.toggle() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: account.category.symbol).font(.system(size: 14)).foregroundStyle(look.muted).frame(width: 20)
                    Text(account.service).font(.system(size: 14, weight: .medium)).frame(width: 160, alignment: .leading).lineLimit(1)
                    HorizonBar(value: Double(done) / Double(all), label: String(localized: "Handover progress"))
                    Text(done == all ? String(localized: "Handed over") : String(localized: "\(done) of \(all)")).font(.system(size: 13)).monospacedDigit()
                        .foregroundStyle(done == all ? look.good : look.secondary).frame(width: 88, alignment: .trailing)
                    Image(systemName: "chevron.down").font(.system(size: 11)).foregroundStyle(look.muted).rotationEffect(.degrees(open ? 180 : 0))
                }
                .frame(height: 36).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityValue(open ? "Open" : "Closed")
            if open {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(HandoverStep.allCases) { step in
                        let on = account.handoverSteps.contains(step)
                        Button { edit { if on { $0.handoverSteps.remove(step) } else { $0.handoverSteps.insert(step) } } } label: {
                            HStack(spacing: 12) {
                                CheckMark(done: on).frame(width: 20, height: 20)
                                Text(step.label).font(.system(size: 14)).foregroundStyle(on ? look.secondary : look.text)
                                Spacer()
                            }
                            .frame(height: 32).contentShape(.rect)
                        }
                        .buttonStyle(.plain).accessibilityValue(on ? "Done" : "Not done")
                    }
                    HStack {
                        if done == all { Button("Archive it here") { store.setArchived(account, true) }.buttonStyle(QuietButton()) }
                        Button("It is mine after all") { edit { $0.owner = .me; $0.handoverSteps = [] } }.buttonStyle(QuietButton())
                        Button("See details") { store.open(account) }.buttonStyle(QuietButton())
                    }
                    .padding(.top, 8)
                }
                .padding(.leading, 32)
            }
        }
    }
    private func edit(_ body: (inout Account) -> Void) { var a = account; body(&a); store.save(a) }
}
