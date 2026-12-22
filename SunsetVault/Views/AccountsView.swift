import SwiftUI

struct AccountsView: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var query = AccountQuery()
    @FocusState private var searching: Bool
    @State private var listWidth = 600.0

    var body: some View {
        let groups = query.groups(store.data), count = groups.reduce(0) { $0 + $1.accounts.count }
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 16) {
                PageHeader(title: String(localized: "Accounts"), detail: count == 1 ? String(localized: "1 account") : String(localized: "\(count) accounts")) {
                    Button("Add account") { store.editingAccount = Account() }.buttonStyle(MainButton())
                }
                .padding(.horizontal, 24)
                if !store.data.accounts.isEmpty { controls.padding(.horizontal, 24) }
                if store.data.accounts.isEmpty {
                    EmptyState(title: String(localized: "Add your first account"), text: String(localized: "Start with your bank and your main email. Those matter most if someone gets in."),
                               button: String(localized: "Add account")) { store.editingAccount = Account() }
                } else if count == 0 {
                    EmptyState(title: String(localized: "No accounts match"), text: String(localized: "Try another word, or clear the filters."),
                               button: String(localized: "Clear search and filters")) { query.text = ""; query.clearFilters() }
                } else { list(groups) }
            }
            .padding(.top, 44)
            .onGeometryChange(for: Double.self) { $0.size.width } action: { listWidth = $0 }
            if let account = store.account(store.selectedAccount) {
                Rectangle().fill(look.hairline).frame(width: 1)
                AccountDetail(account: account).frame(width: 320)
            }
        }
        .background { Button("Search accounts") { searching = true }.keyboardShortcut("f").opacity(0).accessibilityHidden(true) }
    }

    private var controls: some View {
        HStack(spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").font(.system(size: 13)).foregroundStyle(look.muted)
                TextField("Search", text: $query.text).textFieldStyle(.plain).font(.system(size: 14)).focused($searching).accessibilityLabel("Search accounts")
                if !query.text.isEmpty { IconButton(label: String(localized: "Clear search"), symbol: "xmark") { query.text = "" } }
            }
            .padding(.leading, 10).frame(height: 32)
            .background(look.raised.opacity(0.65), in: .rect(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(searching ? look.accent : look.hairline, lineWidth: 1))

            Menu {
                Picker("Category", selection: $query.category) { Text("All categories").tag(Category?.none); ForEach(Category.allCases) { Text($0.label).tag(Category?.some($0)) } }
                Picker("Belongs to", selection: $query.owner) { Text("Everyone").tag(Owner?.none); ForEach(Owner.allCases) { Text($0.label).tag(Owner?.some($0)) } }
                Picker("Email", selection: $query.emailID) { Text("All emails").tag(UUID?.none); ForEach(store.data.emails) { Text($0.address).tag(UUID?.some($0.id)) } }
                Divider()
                Toggle("Two-factor is off", isOn: $query.withoutTwoFactor)
                Toggle("Favorites", isOn: $query.favorites)
                Toggle("Archived", isOn: $query.archived)
                if query.hasFilters { Divider(); Button("Clear filters") { query.clearFilters() } }
            } label: { Text(query.hasFilters ? "Filtered" : "Filter") }
                .menuStyle(.button).buttonStyle(QuietButton()).fixedSize().accessibilityLabel("Filter accounts")
            Menu {
                Picker("Sort by", selection: $query.sort) { ForEach(AccountSort.allCases) { Text($0.label).tag($0) } }.pickerStyle(.inline)
                Toggle("Group by email", isOn: $query.groupByEmail)
            } label: { Text("Sort") }
                .menuStyle(.button).buttonStyle(QuietButton()).fixedSize().accessibilityLabel("Sort and group accounts")
        }
    }

    private func list(_ groups: [(title: String?, email: EmailAddress?, accounts: [Account])]) -> some View {
        List(selection: .init(get: { store.selectedAccount }, set: { store.selectedAccount = $0 })) {
            ForEach(groups, id: \.title) { group in
                Section {
                    ForEach(group.accounts) { account in
                        AccountRow(account: account, email: store.data.emails.first { $0.id == account.emailID }, narrow: listWidth < 440)
                            .tag(account.id)
                            .listRowSeparator(.hidden)
                            .listRowInsets(EdgeInsets(top: 0, leading: 12, bottom: 0, trailing: 12))
                            .listRowBackground(RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(store.selectedAccount == account.id ? look.raised : .clear).padding(.horizontal, 12)
                                .background(NoSystemHighlight()))
                            .contextMenu { AccountMenu(account: account) }
                    }
                } header: {
                    if let title = group.title {
                        HStack {
                            Text(title).font(.system(size: 13, weight: .medium)).foregroundStyle(look.secondary)
                            if let label = group.email?.label, label.needsMove { Text(label.label).font(.system(size: 13)).foregroundStyle(look.accentText) }
                        }
                        .padding(.leading, 12)
                    }
                }
            }
        }
        .listStyle(.plain).scrollContentBackground(.hidden).environment(\.defaultMinListRowHeight, 48)
        .onDeleteCommand { if let a = store.account(store.selectedAccount) { store.delete(a) } }
    }
}

/// Turns off the square highlight macOS draws behind our rounded one. Keyboard selection still works.
struct NoSystemHighlight: NSViewRepresentable {
    final class Finder: NSView {
        override func viewDidMoveToWindow() {
            var view = superview
            while let v = view, !(v is NSTableView) { view = v.superview }
            (view as? NSTableView)?.selectionHighlightStyle = .none
        }
    }
    func makeNSView(context: Context) -> Finder { Finder() }
    func updateNSView(_ view: Finder, context: Context) {}
}

struct AccountRow: View {
    @Environment(\.look) private var look
    let account: Account
    let email: EmailAddress?
    var narrow = false
    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: account.category.symbol).font(.system(size: 14)).foregroundStyle(look.muted).frame(width: 20)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(account.service).font(.system(size: 14, weight: .medium)).foregroundStyle(look.text)
                    if account.isFavorite { Image(systemName: "star").font(.system(size: 11)).foregroundStyle(look.accentText).accessibilityLabel("Favorite") }
                }
                Text(email?.address ?? account.username).font(.system(size: 12))
                    .foregroundStyle(email?.label.needsMove == true ? look.accentText : look.muted)
            }
            .lineLimit(1)
            Spacer(minLength: 12)
            if !narrow {
                if account.owner != .me { Text(account.owner.label).font(.system(size: 13)).foregroundStyle(look.secondary) }
                Text(account.twoFactor == .off ? String(localized: "Two-factor off") : account.twoFactor.label)
                    .font(.system(size: 13)).foregroundStyle(account.twoFactor == .off ? look.text : look.muted).lineLimit(1)
                    .frame(width: 128, alignment: .trailing)
            }
        }
        .padding(.horizontal, 12).frame(height: 48)
        .accessibilityElement(children: .combine)
    }
}

struct AccountMenu: View {
    @Environment(AppStore.self) private var store
    let account: Account
    var body: some View {
        Button("Edit") { store.editingAccount = account }
        Button(account.isFavorite ? "Remove from favorites" : "Add to favorites") {
            var a = account; a.isFavorite.toggle(); store.save(a)
        }
        if let url = account.url { Link("Open website", destination: url) }
        Divider()
        Button(account.isArchived ? "Restore from archive" : "Archive") { store.setArchived(account, !account.isArchived) }
        Button("Delete", role: .destructive) { store.delete(account) }
    }
}

struct Field: View {
    @Environment(\.look) private var look
    let label: String
    let value: String
    var warn = false
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.system(size: 12)).foregroundStyle(look.muted)
            Text(value.isEmpty ? "–" : value).font(.system(size: 14)).foregroundStyle(warn ? look.accentText : look.text).textSelection(.enabled)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

struct AccountDetail: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    let account: Account

    var body: some View {
        let insights = store.insights, email = insights.email(of: account)
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(account.service).font(.heading(24)).accessibilityAddTraits(.isHeader)
                        if let url = account.url { Link(Account.site(account.website), destination: url).font(.system(size: 14)).tint(look.accentText) }
                    }
                    Spacer()
                    IconButton(label: String(localized: "Close"), symbol: "xmark") { store.selectedAccount = nil }
                }
                HStack(spacing: 8) {
                    Button("Edit") { store.editingAccount = account }.buttonStyle(QuietButton())
                    Button(account.isArchived ? "Restore" : "Archive") { store.setArchived(account, !account.isArchived) }.buttonStyle(QuietButton())
                    Spacer()
                    IconButton(label: String(localized: "Delete \(account.service)"), symbol: "trash", tint: look.bad) { store.delete(account) }
                }
                if insights.onUnsafeEmail(account) {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("This account is still on your old email.").font(.system(size: 14))
                        Button("Open move checklist") { store.section = .move }.buttonStyle(QuietButton())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading).card(padding: 14)
                }
                Field(label: String(localized: "Username"), value: account.username)
                Field(label: String(localized: "Email"), value: email.map { "\($0.address) (\($0.label.label))" } ?? "", warn: email?.label.needsMove ?? false)
                if account.signIn == .password || account.hasPassword { PasswordField(account: account) }
                Field(label: String(localized: "Sign-in method"), value: account.signIn.label)
                Field(label: String(localized: "Two-factor"), value: account.twoFactor.label, warn: account.twoFactor == .off)
                Field(label: String(localized: "Category"), value: account.category.label)
                Field(label: String(localized: "Belongs to"), value: account.owner.label)
                Field(label: String(localized: "Last changed"), value: account.lastChanged.formatted(date: .long, time: .omitted))
                if !account.notes.isEmpty { Field(label: String(localized: "Notes"), value: account.notes) }
            }
            .padding(20).padding(.top, 24)
        }
    }
}

struct AccountEditor: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State var draft: Account

    var body: some View {
        let isNew = store.account(draft.id) == nil
        VStack(spacing: 0) {
            Text(isNew ? "New account" : "Edit account").font(.heading(24)).frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 28).padding(.top, 24)
            Form {
                Section {
                    TextField("Service", text: $draft.service, prompt: Text("Fjord Bank"))
                    TextField("Website", text: $draft.website, prompt: Text(verbatim: "example.com"))
                    if !draft.website.isEmpty, draft.url == nil { Text("This does not look like a web address.").font(.system(size: 13)).foregroundStyle(look.bad) }
                    TextField("Username", text: $draft.username)
                    Picker("Email used", selection: $draft.emailID) {
                        Text("Not set").tag(UUID?.none)
                        ForEach(store.data.emails) { Text("\($0.address) (\($0.label.label))").tag(UUID?.some($0.id)) }
                    }
                }
                Section {
                    Picker("Sign-in method", selection: $draft.signIn) { ForEach(SignInMethod.allCases) { Text($0.label).tag($0) } }
                    Picker("Two-factor", selection: $draft.twoFactor) { ForEach(TwoFactor.allCases) { Text($0.label).tag($0) } }
                }
                Section {
                    Picker("Category", selection: $draft.category) { ForEach(Category.allCases) { Text($0.label).tag($0) } }
                    Picker("Belongs to", selection: $draft.owner) { ForEach(Owner.allCases) { Text($0.label).tag($0) } }
                    Toggle("Favorite", isOn: $draft.isFavorite)
                    DatePicker("Last changed", selection: $draft.lastChanged, in: ...Date.now, displayedComponents: .date)
                }
                Section {
                    TextField("Notes", text: $draft.notes, axis: .vertical).lineLimit(3...6).writingToolsBehavior(.disabled)
                    Text("Don't write passwords here. Notes are not protected as strongly as passwords.").font(.system(size: 12)).foregroundStyle(look.muted)
                }
            }
            .formStyle(.grouped).scrollContentBackground(.hidden)
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.buttonStyle(QuietButton()).keyboardShortcut(.cancelAction)
                Button(isNew ? "Add account" : "Save") {
                    draft.service = draft.service.trimmingCharacters(in: .whitespacesAndNewlines)
                    if store.save(draft) { store.selectedAccount = draft.id; dismiss() }
                }
                .buttonStyle(MainButton()).keyboardShortcut(.defaultAction)
                .disabled(draft.service.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            .padding(20)
        }
        .frame(width: 500, height: 640).background(look.card).foregroundStyle(look.text)
    }
}
