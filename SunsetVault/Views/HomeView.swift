import SwiftUI

struct HomeView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var showScore = false

    var body: some View {
        let insights = store.insights, moving = insights.moving
        GeometryReader { geo in
            let sceneHeight = min(max(geo.size.height * 0.46, 290), 420)
            ScrollView {
                ZStack(alignment: .top) {
                    SunsetScene(progress: insights.moveProgress, theme: look.theme)
                        .frame(height: sceneHeight)
                        .mask(LinearGradient(stops: [.init(color: .black, location: 0.80), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                        .animation(reduceMotion ? nil : .easeInOut(duration: 1.2), value: insights.moveProgress)

                    VStack(alignment: .leading, spacing: 0) {
                        headline(insights, moving).frame(height: sceneHeight - 86, alignment: .topLeading)
                        stats(insights)
                        let wide = geo.size.width > 740
                        let columns = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                        columns {
                            FixFirstCard(fixes: insights.fixes).frame(maxWidth: .infinity)
                            UpcomingCard().frame(width: wide ? max(280, (geo.size.width - 64) * 0.40) : nil)
                        }
                        .padding(.top, 16)
                        if store.backupIsDue {
                            HStack {
                                Text(store.prefs.lastBackup == nil ? "You have no backup yet. If this Mac breaks, your data is gone." : "Your last backup is more than a month old.").font(.system(size: 14))
                                Spacer()
                                Button("Make a backup") { store.transfer = .backup }.buttonStyle(QuietButton())
                            }
                            .card().padding(.top, 16)
                        }
                    }
                    .padding(.horizontal, 24).padding(.bottom, 24)
                }
            }
            .scrollIndicators(.automatic)
        }
    }

    private func headline(_ insights: Insights, _ moving: [Account]) -> some View {
        let title: String, detail: String, left = moving.count - insights.movedCount
        if store.data.accounts.isEmpty {
            title = String(localized: "Nothing in the vault yet"); detail = String(localized: "Add your accounts to see what needs moving")
        } else if moving.isEmpty {
            title = String(localized: "No old emails in use"); detail = String(localized: "None of your accounts are on an old or hacked email")
        } else if left == 0 {
            title = String(localized: "The sun has set on your old email"); detail = String(localized: "All \(moving.count) accounts are moved")
        } else {
            title = left == 1 ? String(localized: "1 account left to move") : String(localized: "\(left) accounts left to move")
            detail = String(localized: "\(insights.movedCount) of \(moving.count) are off your old email")
        }
        return VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.heading(44)).accessibilityAddTraits(.isHeader)
            Text(detail).font(.system(size: 16))
        }
        .foregroundStyle(SunsetScene.ink(look.theme, insights.moveProgress, at: 0.42).color)
        .padding(.top, 52).padding(.leading, 4)
    }

    private func stats(_ insights: Insights) -> some View {
        let totals = Billing.yearlyTotals(store.data.subscriptions)
        let main = totals.first ?? (currency: "SEK", amount: 0)
        let trials = store.data.subscriptions.filter { $0.status == .active && Billing.isInTrial($0) }
        return HStack(spacing: 0) {
            Stat(label: String(localized: "Costs per month"), value: Billing.rounded(main.amount / 12, main.currency),
                 detail: totals.count > 1 ? totals.dropFirst().map { "+ " + Billing.rounded($0.amount / 12, $0.currency) }.joined(separator: " ")
                    : trials.isEmpty ? String(localized: "No free trials") : trials.count == 1 ? String(localized: "Without 1 free trial") : String(localized: "Without \(trials.count) free trials"))
            divider
            Stat(label: String(localized: "Costs per year"), value: Billing.rounded(main.amount, main.currency),
                 detail: String(localized: "Active subscriptions"))
            divider
            Stat(label: String(localized: "Need attention"), value: "\(insights.fixes.count)",
                 detail: String(localized: "of \(insights.accounts.count) accounts"))
            divider
            Button { showScore = true } label: {
                Stat(label: String(localized: "Security score"), value: insights.score.map { "\($0)" } ?? "–",
                     detail: String(localized: "See how it is counted"), isLink: true)
            }
            .buttonStyle(.plain)
            .popover(isPresented: $showScore, arrowEdge: .bottom) { ScoreDetail(insights: insights).environment(\.look, look) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .card(padding: 0, overPicture: true)
    }
    private var divider: some View { Rectangle().fill(look.hairline).frame(width: 1).padding(.vertical, 16) }
}

struct Stat: View {
    @Environment(\.look) private var look
    let label: String
    let value: String
    let detail: String
    var isLink = false
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13)).foregroundStyle(look.secondary)
            Text(value).font(.figure).foregroundStyle(look.text).contentTransition(.numericText())
            Text(detail).font(.system(size: 12)).foregroundStyle(isLink ? look.accentText : look.muted)
        }
        .lineLimit(1).minimumScaleFactor(0.8)
        .padding(.horizontal, 20).padding(.vertical, 16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

struct ScoreDetail: View {
    @Environment(\.look) private var look
    let insights: Insights
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .firstTextBaseline) {
                CardTitle(String(localized: "Security score"))
                Spacer()
                Text("\(insights.score ?? 0) of 100").font(.system(size: 14)).monospacedDigit().foregroundStyle(look.secondary)
            }
            ForEach(insights.scoreParts) { part in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Text(part.name).font(.system(size: 14))
                        Spacer()
                        Text("\(part.points) of \(part.max)").font(.system(size: 13)).monospacedDigit().foregroundStyle(look.secondary)
                    }
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(look.text.opacity(0.12))
                            Capsule().fill(look.accent).frame(width: geo.size.width * Double(part.points) / Double(part.max))
                        }
                    }
                    .frame(height: 4).accessibilityHidden(true)
                    Text(part.explanation).font(.system(size: 12)).foregroundStyle(look.muted)
                }
                .accessibilityElement(children: .combine)
            }
            if let first = insights.fixes.first {
                Text("Fix first: \(first.account.service). \(first.title)").font(.system(size: 13)).foregroundStyle(look.text)
                    .padding(.top, 4)
            }
        }
        .padding(20).frame(width: 340).background(look.card).foregroundStyle(look.text)
    }
}

struct FixFirstCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let fixes: [Fix]
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Fix first"))
            if fixes.isEmpty {
                Text(store.data.accounts.isEmpty ? "Accounts that need work will show up here, most important first." : "Nothing needs fixing right now.")
                    .font(.system(size: 14)).foregroundStyle(look.secondary)
            }
            VStack(spacing: 0) {
                ForEach(fixes.prefix(6)) { fix in
                    Button {
                        store.selectedAccount = fix.account.id
                        store.section = fix.kind == .moveEmail ? .move : .accounts
                    } label: {
                        HStack(spacing: 12) {
                            CategoryTile(category: fix.account.category)
                            Text(fix.account.service).font(.system(size: 14, weight: .medium)).lineLimit(1)
                            Spacer(minLength: 12)
                            if fix.kind == .moveEmail { StepMarks(done: fix.stepsTotal - fix.stepsLeft, total: fix.stepsTotal) }
                            Text(fix.title).font(.system(size: 13)).foregroundStyle(look.secondary).lineLimit(1)
                            Image(systemName: "chevron.right").font(.system(size: 11)).foregroundStyle(look.muted)
                        }
                        .frame(height: 44).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                    if fix.id != fixes.prefix(6).last?.id { Rectangle().fill(look.hairline).frame(height: 1).padding(.leading, 42) }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct UpcomingCard: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        let events = Billing.events(store.data.subscriptions, days: 30)
        VStack(alignment: .leading, spacing: 12) {
            CardTitle(String(localized: "Next 30 days"))
            if events.isEmpty {
                Text("No renewals or trials end in the next 30 days.").font(.system(size: 14)).foregroundStyle(look.secondary)
            }
            VStack(spacing: 0) {
                ForEach(events.prefix(6)) { event in
                    Button { store.open(event.subscription) } label: {
                    HStack(spacing: 12) {
                        Text(event.date.formatted(.dateTime.day().month(.abbreviated))).font(.system(size: 13)).monospacedDigit()
                            .foregroundStyle(look.muted).frame(width: 52, alignment: .leading)
                        Text(event.subscription.service).font(.system(size: 14)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(event.kind == .trialEnd ? String(localized: "Trial ends") : Billing.money(event.subscription.price, event.subscription.currency))
                            .font(.system(size: 13)).monospacedDigit()
                            .foregroundStyle(event.kind == .trialEnd ? look.accentText : look.secondary)
                    }
                    .frame(height: 36).contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}
