import SwiftUI

struct SubscriptionsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    var body: some View {
        let subs = store.data.subscriptions
        if subs.isEmpty {
            EmptyState(title: String(localized: "See what you pay every month"), text: String(localized: "Add a subscription with its price and next renewal. The app works out the rest."),
                       button: String(localized: "Add subscription")) { store.editingSubscription = Subscription() }
        } else {
            GeometryReader { geo in
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        PageHeader(title: String(localized: "Subscriptions"), detail: summary(subs)) {
                            Button("Add subscription") { store.editingSubscription = Subscription() }.buttonStyle(MainButton())
                        }
                        let wide = geo.size.width > 760
                        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
                        layout {
                            VStack(spacing: 16) { CategoryChart(subscriptions: subs); list(subs) }.frame(maxWidth: .infinity)
                            RenewalCalendar(subscriptions: subs).frame(width: wide ? 312 : nil)
                        }
                    }
                    .padding(.horizontal, 24).padding(.top, 44).padding(.bottom, 24)
                }
            }
        }
    }

    private func summary(_ subs: [Subscription]) -> String {
        let totals = Billing.yearlyTotals(subs)
        guard !totals.isEmpty else { return String(localized: "Nothing is being charged right now") }
        let month = totals.map { Billing.rounded($0.amount / 12, $0.currency) }.joined(separator: " + ")
        let year = totals.map { Billing.rounded($0.amount, $0.currency) }.joined(separator: " + ")
        return String(localized: "\(month) per month, \(year) per year")
    }

    private func list(_ subs: [Subscription]) -> some View {
        let sorted = subs.sorted { a, b in
            a.status == b.status ? Billing.nextRenewal(of: a) < Billing.nextRenewal(of: b)
                : SubscriptionStatus.allCases.firstIndex(of: a.status)! < SubscriptionStatus.allCases.firstIndex(of: b.status)!
        }
        return VStack(spacing: 0) {
            ForEach(sorted) { sub in
                SubscriptionRow(sub: sub, isOpen: store.selectedSubscription == sub.id) { store.selectedSubscription = store.selectedSubscription == sub.id ? nil : sub.id }
                if sub.id != sorted.last?.id { Rectangle().fill(look.hairline).frame(height: 1).padding(.leading, 48) }
            }
        }
        .card(padding: 0)
    }
}

struct SubscriptionRow: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let sub: Subscription
    let isOpen: Bool
    let toggle: () -> Void

    var body: some View {
        let trial = Billing.isInTrial(sub), active = sub.status == .active
        VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(reduceMotion ? nil : .calm) { toggle() } } label: {
                HStack(spacing: 12) {
                    Image(systemName: sub.category.symbol).font(.system(size: 14)).foregroundStyle(look.muted).frame(width: 20)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(sub.service).font(.system(size: 14, weight: .medium)).foregroundStyle(active ? look.text : look.muted)
                        Group {
                            if !active { Text(sub.status.label) }
                            else if trial, let end = sub.trialEnds { Text("Free trial ends \(day(end))").foregroundStyle(look.accentText) }
                            else { Text("Renews \(day(Billing.nextRenewal(of: sub)))") }
                        }
                        .font(.system(size: 12)).foregroundStyle(look.muted)
                    }
                    Spacer()
                    VStack(alignment: .trailing, spacing: 2) {
                        Text(Billing.money(sub.price, sub.currency)).font(.system(size: 14)).monospacedDigit().foregroundStyle(active ? look.text : look.muted)
                        Text(sub.period.label).font(.system(size: 12)).foregroundStyle(look.muted)
                    }
                    Image(systemName: "chevron.down").font(.system(size: 11)).foregroundStyle(look.muted).rotationEffect(.degrees(isOpen ? 180 : 0))
                }
                .lineLimit(1).padding(.horizontal, 16).frame(height: 56).contentShape(.rect)
            }
            .buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityValue(isOpen ? "Open" : "Closed")
            if isOpen {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(alignment: .top, spacing: 16) {
                        Field(label: String(localized: "Paid with"), value: sub.paymentNickname)
                        Field(label: String(localized: "Linked account"), value: store.account(sub.accountID)?.service ?? "")
                        Field(label: String(localized: "Per year"), value: Billing.rounded(Billing.yearly(sub), sub.currency))
                    }
                    Field(label: String(localized: "How to cancel"), value: sub.howToCancel)
                    HStack(spacing: 8) {
                        Button("Edit") { store.editingSubscription = sub }.buttonStyle(QuietButton())
                        if active {
                            Button("Mark as cancelled") { set(.cancelled) }.buttonStyle(QuietButton())
                            Button("Pause") { set(.paused) }.buttonStyle(QuietButton())
                        } else { Button("Mark as active") { set(.active) }.buttonStyle(QuietButton()) }
                        if let account = store.account(sub.accountID) { Button("Open account") { store.open(account) }.buttonStyle(QuietButton()) }
                        Spacer()
                        IconButton(label: String(localized: "Delete \(sub.service)"), symbol: "trash", tint: look.bad) { store.delete(sub) }
                    }
                }
                .padding(.leading, 48).padding(.trailing, 16).padding(.bottom, 16)
            }
        }
    }
    private func day(_ date: Date) -> String { date.formatted(.dateTime.day().month(.wide)) }
    private func set(_ status: SubscriptionStatus) { var s = sub; s.status = status; _ = store.save(s) }
}

/// Ranked bars: the biggest category gets the accent, the rest stay quiet.
struct CategoryChart: View {
    @Environment(\.look) private var look
    let subscriptions: [Subscription]
    var body: some View {
        let totals = Billing.yearlyTotals(subscriptions)
        VStack(alignment: .leading, spacing: 16) {
            CardTitle(String(localized: "Per month by category"))
            if totals.isEmpty { Text("Paused, cancelled and trial subscriptions are not counted.").font(.system(size: 14)).foregroundStyle(look.secondary) }
            ForEach(totals, id: \.currency) { total in
                let rows = Dictionary(grouping: Billing.paying(subscriptions).filter { $0.currency == total.currency }, by: \.category)
                    .map { (category: $0.key, amount: $0.value.reduce(0) { $0 + Billing.yearly($1) } / 12) }
                    .sorted { ($1.amount, $0.category.importance) < ($0.amount, $1.category.importance) }
                let most = rows.first?.amount ?? 1
                VStack(spacing: 12) {
                    ForEach(rows, id: \.category) { row in
                        HStack(spacing: 12) {
                            Text(row.category.label).font(.system(size: 14)).frame(width: 130, alignment: .leading).lineLimit(1)
                            GeometryReader { geo in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(row.category == rows[0].category ? look.accent : look.text.opacity(0.28))
                                    .frame(width: max(3, geo.size.width * (most == 0 ? 0 : NSDecimalNumber(decimal: row.amount / most).doubleValue)), height: 10)
                                    .frame(maxHeight: .infinity)
                            }
                            .frame(height: 20)
                            Text(Billing.rounded(row.amount, total.currency)).font(.system(size: 13)).monospacedDigit().foregroundStyle(look.secondary).frame(width: 84, alignment: .trailing)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }
            if totals.count > 1 { Text("Currencies are shown apart, because the app has no internet access to look up exchange rates.").font(.system(size: 12)).foregroundStyle(look.muted) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct RenewalCalendar: View {
    @Environment(\.look) private var look
    let subscriptions: [Subscription]
    @State private var offset = 0
    @State private var picked: Date?

    var body: some View {
        let cal = Calendar.current
        let month = cal.date(byAdding: .month, value: offset, to: cal.dateInterval(of: .month, for: .now)!.start)!
        let days = cal.range(of: .day, in: .month, for: month)!.count
        let blanks = (cal.component(.weekday, from: month) - cal.firstWeekday + 7) % 7
        let end = cal.date(byAdding: .month, value: 1, to: month)!
        let events = Billing.events(subscriptions, days: 372).filter { $0.date >= month && $0.date < end }
        let byDay = Dictionary(grouping: events, by: \.date)
        let shown = picked.flatMap { byDay[$0] } ?? events

        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 4) {
                CardTitle(month.formatted(.dateTime.month(.wide).year()))
                Spacer()
                IconButton(label: String(localized: "Previous month"), symbol: "chevron.left") { offset -= 1; picked = nil }.disabled(offset == 0)
                IconButton(label: String(localized: "Next month"), symbol: "chevron.right") { offset += 1; picked = nil }.disabled(offset == 11)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 0), count: 7), spacing: 4) {
                ForEach(0..<7, id: \.self) { i in
                    Text(cal.veryShortStandaloneWeekdaySymbols[(cal.firstWeekday - 1 + i) % 7]).font(.system(size: 12)).foregroundStyle(look.muted).frame(height: 20).accessibilityHidden(true)
                }
                ForEach(0..<blanks, id: \.self) { i in Color.clear.frame(height: 34).id("blank\(i)") }
                ForEach(1...days, id: \.self) { n in
                    let date = cal.date(byAdding: .day, value: n - 1, to: month)!
                    DayCell(number: n, isToday: cal.isDateInToday(date), events: byDay[date] ?? [], isPicked: picked == date) { picked = picked == date ? nil : date }
                }
            }
            Rectangle().fill(look.hairline).frame(height: 1)
            if shown.isEmpty { Text("Nothing renews this month").font(.system(size: 14)).foregroundStyle(look.secondary) }
            VStack(spacing: 8) {
                ForEach(shown) { event in
                    HStack {
                        Text(event.date.formatted(.dateTime.day())).monospacedDigit().foregroundStyle(look.muted).frame(width: 24, alignment: .leading)
                        Text(event.subscription.service).lineLimit(1)
                        Spacer()
                        Text(event.kind == .trialEnd ? String(localized: "Trial ends") : Billing.money(event.subscription.price, event.subscription.currency))
                            .monospacedDigit().foregroundStyle(event.kind == .trialEnd ? look.accentText : look.secondary)
                    }
                    .font(.system(size: 13)).accessibilityElement(children: .combine)
                }
            }
        }
        .card()
    }
}

struct DayCell: View {
    @Environment(\.look) private var look
    let number: Int
    let isToday: Bool
    let events: [BillingEvent]
    let isPicked: Bool
    let action: () -> Void
    var body: some View {
        let face = VStack(spacing: 3) {
            Text("\(number)").font(.system(size: 13, weight: isToday ? .semibold : .regular)).monospacedDigit()
                .foregroundStyle(events.isEmpty && !isToday ? look.secondary : look.text)
            Circle().fill(events.isEmpty ? .clear : look.accent).frame(width: 5, height: 5)
        }
        .frame(maxWidth: .infinity).frame(height: 34)
        .background(isPicked || isToday ? look.raised : .clear, in: .rect(cornerRadius: 7))
        if events.isEmpty { face.accessibilityHidden(true) } else {
            Button(action: action) { face.contentShape(.rect) }.buttonStyle(.plain)
                .accessibilityLabel("\(events[0].date.formatted(date: .long, time: .omitted)), \(events.map(\.subscription.service).joined(separator: ", "))")
                .accessibilityAddTraits(isPicked ? .isSelected : [])
        }
    }
}

struct SubscriptionEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State var draft: Subscription
    private static let common = ["SEK", "EUR", "USD", "GBP", "NOK", "DKK"]

    var body: some View {
        let isNew = !store.data.subscriptions.contains { $0.id == draft.id }
        let ready = !draft.service.trimmingCharacters(in: .whitespaces).isEmpty && draft.price >= 0
        VStack(spacing: 0) {
            Text(isNew ? "New subscription" : "Edit subscription").font(.heading(24)).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28).padding(.top, 24)
            Form {
                Section {
                    TextField("Service", text: $draft.service, prompt: Text(verbatim: "Tune Box"))
                    TextField("Price", value: $draft.price, format: .number.precision(.fractionLength(0...2)))
                    if draft.price < 0 { Text("The price can't be below zero.").font(.system(size: 13)).foregroundStyle(look.bad) }
                    Picker("Currency", selection: $draft.currency) {
                        ForEach(Self.common, id: \.self) { Text($0).tag($0) }
                        Divider()
                        ForEach(Locale.commonISOCurrencyCodes.filter { !Self.common.contains($0) }, id: \.self) { Text($0).tag($0) }
                    }
                    Picker("Billing period", selection: $draft.period) { ForEach(BillingPeriod.allCases) { Text($0.label).tag($0) } }
                    Picker("Category", selection: $draft.category) { ForEach(Category.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    DatePicker("Next renewal", selection: $draft.renewal, displayedComponents: .date)
                    Toggle("In a free trial", isOn: .init(get: { draft.trialEnds != nil }, set: { draft.trialEnds = $0 ? draft.renewal : nil }))
                    if draft.trialEnds != nil {
                        DatePicker("Free trial ends", selection: .init(get: { draft.trialEnds ?? .now }, set: { draft.trialEnds = $0 }), displayedComponents: .date)
                    }
                    Picker("Status", selection: $draft.status) { ForEach(SubscriptionStatus.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    TextField("Paid with", text: $draft.paymentNickname, prompt: Text("Blue card"))
                    if looksLikeCard { Text("Use a nickname only. Never write a card number here.").font(.system(size: 13)).foregroundStyle(look.bad) }
                    Picker("Linked account", selection: $draft.accountID) {
                        Text("None").tag(UUID?.none)
                        ForEach(store.data.accounts.sorted { $0.service < $1.service }) { Text($0.service).tag(UUID?.some($0.id)) }
                    }
                    TextField("How to cancel", text: $draft.howToCancel, axis: .vertical).lineLimit(2...4)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add subscription" : "Save") {
                    draft.service = draft.service.trimmingCharacters(in: .whitespaces)
                    if store.save(draft) { dismiss() }
                }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction).disabled(!ready || looksLikeCard)
            }
            .padding(20)
        }
        .frame(width: 500, height: 660).background(look.card).foregroundStyle(look.text)
    }
    private var looksLikeCard: Bool { draft.paymentNickname.filter(\.isNumber).count >= 8 }
}
