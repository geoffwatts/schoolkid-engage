import SwiftUI
import LMSKit
import CanteenKit

struct AccountsView: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notifier = UpdateNotifier.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var showSignIn = false
    @State private var removing: SavedAccount?
    @State private var showLunchSignIn = false
    @AppStorage(AssessmentMark.hideKey) private var hideMarks = false
    /// "reminders" when Reminders is showing, so a tapped header reminder can open the sheet straight onto it.
    @State private var path: [String] = []
    var body: some View {
        NavigationStack(path: $path) {
            List {
                Section {
                    ForEach(model.accounts) { account in
                        Button {
                            model.selectAccount(account.id); dismiss()
                        } label: {
                            HStack(spacing: 12) {
                                // Parents think of an account by their children, so they lead; the signed-in parent and
                                // school follow. Until the school has listed the children, the parent's name leads.
                                let kids = model.knownChildren(of: account.id).map { ListFormatter.localizedString(byJoining: $0.map(\.name)) }
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(kids.flatMap { $0.isEmpty ? nil : $0 } ?? account.name).font(.body.weight(.medium)).foregroundStyle(.primary)
                                    Text([kids?.isEmpty == false ? account.name : account.username, model.schoolName(of: account)].filter { !$0.isEmpty }.joined(separator: " · "))
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 0)
                                if model.accountID == account.id {
                                    Image(systemName: "checkmark").font(.body.weight(.semibold)).foregroundStyle(.teal)
                                        .accessibilityLabel("Current account")
                                }
                            }
                        }.swipeActions { Button("Remove", role: .destructive) { removing = account } }
                    }
                    Button { showSignIn = true } label: { Label("Add or reconnect an account", systemImage: "plus.circle.fill") }
                } header: { Text("School accounts") } footer: {
                    if !model.accounts.isEmpty { Text("Swipe an account to remove it. Sessions are kept in this device’s Keychain; removing an account deletes its saved session.") }
                }
                if let error = model.error {
                    Section { Label(error, systemImage: "exclamationmark.triangle.fill").foregroundStyle(.red) }
                }
                if let child = model.child {
                    Section {
                        NavigationLink(value: "reminders") {
                            LabeledContent {
                                Text("\(model.reminderRules.filter(\.isEnabled).count) on")
                            } label: { Label("Reminders for \(child.name)", systemImage: "backpack.fill") }
                        }
                    } header: { Text("Reminders") } footer: {
                        Text("Show a note such as “PE uniform” at the top of every screen and on the widget on days with certain lessons.")
                    }
                }
                if model.isDemo || model.account != nil {
                    Section {
                        if model.isDemo {
                            Label("Demo lunch account", systemImage: "fork.knife")
                        } else if let portal = model.canteenLink?.portal {
                            LabeledContent { Text(portal.host).lineLimit(1) } label: { Label("My Student Account", systemImage: "fork.knife") }
                            if model.lunchSignInNeeded {
                                Button { showLunchSignIn = true } label: { Label("Sign in again", systemImage: "lock.open") }
                            }
                        } else {
                            Button { showLunchSignIn = true } label: { Label("Connect My Student Account", systemImage: "fork.knife") }
                                .accessibilityIdentifier("connect-lunch")
                        }
                    } header: { Text("Lunch orders") } footer: {
                        Text("Order lunch and see the balance for this school account’s children. It signs in through your school’s sign-in; topping up opens the canteen’s own page.")
                    }
                }
                Section {
                    Toggle(isOn: $hideMarks) { Label("Hide marks in lists", systemImage: "eye.slash") }
                } header: { Text("Assessments") } footer: {
                    Text("Marks show only when you open an assessment. In lists, a speech bubble shows there’s a result or feedback to read.")
                }
                if !model.accounts.isEmpty {
                    Section {
                        Toggle(isOn: $notifier.isEnabled) {
                            Label("Assessment updates", systemImage: "bell.badge.fill")
                        }
                        if notifier.isEnabled && notifier.authorization == .denied {
                            Button {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            } label: {
                                Label("Notifications are off for this app. Turn them on in Settings", systemImage: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                            }
                        }
                        #if DEBUG
                        Button("Test: announce the newest assessment update") { Task { await notifier.debugAnnounceNewest() } }
                        #endif
                    } header: { Text("Notifications") } footer: {
                        Text("Get an alert when results or feedback are released. iOS checks in the background from time to time while your device is unlocked; anything you’ve already seen in the app isn’t announced.")
                    }
                }
                Section {
                    if model.isDemo {
                        Button { model.endDemo(); dismiss() } label: { Label("Leave demo", systemImage: "xmark.circle") }
                    } else {
                        Button { model.startDemo(); dismiss() } label: { Label("Explore demo", systemImage: "sparkles") }
                    }
                } header: { Text("Demo") } footer: {
                    if !model.isDemo { Text("Try the app with sample data. Your accounts aren’t affected.") }
                }
                Section {} footer: {
                    Text("Independent. Reads your school portal; the only thing it sends is a lunch order you place.")
                        .frame(maxWidth: .infinity).multilineTextAlignment(.center).padding(.top, 8)
                }
            }.listStyle(.insetGrouped).navigationTitle("Accounts")
                .navigationDestination(for: String.self) { _ in RemindersView() }
                .onAppear { if model.reminderToOpen != nil { path = ["reminders"] } }
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
                .sheet(isPresented: $showSignIn, onDismiss: { if model.accountID != nil { dismiss() } }) { SignInView() }
                .sheet(isPresented: $showLunchSignIn) { CanteenSignInView(portal: model.canteenLink?.portal) }
                .confirmationDialog("Remove this saved account?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } })) {
                    Button("Remove account", role: .destructive) { if let account = removing { Task { await model.remove(account) } }; removing = nil }
                } message: { Text("You can sign in again later. This does not revoke sessions on other devices.") }
        }
    }
}

struct SignInView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var school: String
    /// The expired account's own website data store when signing in again, so its lunch-order sign-in carries on.
    /// Adding an account always starts a fresh store: reusing another account's would sign in as that person.
    private let reuseStoreID: UUID?
    /// Opens with `school` filled in when signing in again after a session expires; otherwise empty, with the placeholder.
    init(school: String? = nil, reuseStoreID: UUID? = nil) { _school = State(initialValue: school ?? ""); self.reuseStoreID = reuseStoreID }
    @State private var username = ""
    @State private var password = ""
    @State private var setupLink = ""
    @State private var method = "browser"
    @State private var showSchoolSignIn = false
    @State private var busy = false
    @State private var error: String?
    /// The school chosen from the list, or the address typed in.
    private var target: School? { SchoolPicker.school(for: school) }
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Picker("Sign-in method", selection: $method) {
                        Text("School sign-in").tag("browser"); Text("Password").tag("password"); Text("Setup link").tag("link")
                    }.pickerStyle(.segmented)
                }
                if method == "link" {
                    Section {
                        SecureField("Paste seqtaengage://sso/…", text: $setupLink).textInputAutocapitalization(.never).autocorrectionDisabled()
                    } header: { Text("Connect mobile app link") } footer: { Text("In your school’s SEQTA Engage website, open Settings → Connect mobile app and copy the link. Your link is a credential; keep it private.") }
                    if let parsed = try? SetupLink(setupLink) {
                        Section("Sign in to this school") { Text(parsed.school.url.absoluteString) }
                    }
                } else {
                    SchoolPicker(text: $school)
                    if method == "password" {
                    Section("Your account") {
                        TextField("Username", text: $username).textContentType(.username).textInputAutocapitalization(.never).autocorrectionDisabled()
                        SecureField("Password", text: $password).textContentType(.password)
                    }
                    }
                }
                if method == "browser" {
                    Section {
                        Button { showSchoolSignIn = true } label: {
                            Text("Continue to school sign-in").font(.body.weight(.semibold)).frame(maxWidth: .infinity)
                        }.buttonStyle(.borderedProminent).controlSize(.large).disabled(target == nil)
                            .listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                    } footer: { Text("Use this if your school signs you in through its own login page. A fresh private browser opens for each account. The reader opens automatically once your school confirms sign-in.") }
                } else {
                Section {
                    Button {
                        busy = true; error = nil
                        Task {
                            do {
                                try await model.addAccount(school: target?.url.absoluteString ?? school, username: username, password: password, setupLink: method == "link" ? setupLink : "")
                                password = ""; setupLink = ""; dismiss()
                            } catch { self.error = error.localizedDescription }
                            busy = false
                        }
                    } label: {
                        HStack(spacing: 8) { Text("Sign in").font(.body.weight(.semibold)); if busy { ProgressView().tint(.white) } }.frame(maxWidth: .infinity)
                    }.buttonStyle(.borderedProminent).controlSize(.large)
                        .listRowSeparator(.hidden).listRowInsets(EdgeInsets(top: 12, leading: 16, bottom: 4, trailing: 16))
                        .disabled(busy || (method == "link" ? (try? SetupLink(setupLink)) == nil : target == nil || username.isEmpty || password.isEmpty))
                    if let error { Text(error).foregroundStyle(.red).font(.callout) }
                } footer: { Text("Credentials go directly to the school shown above. Passwords and setup links are not saved; the app stores only your session in Keychain.") }
                }
            }.listStyle(.plain).disabled(busy).navigationTitle("Connect school").navigationBarTitleDisplayMode(.inline)
                .sheet(isPresented: $showSchoolSignIn) {
                    if let target {
                        SchoolSignInView(school: target, storeID: reuseStoreID ?? UUID()) { dismiss() }
                    }
                }
                .interactiveDismissDisabled(busy)
                .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() }.disabled(busy) } }
        }
    }
}

/// Finds the school's SEQTA Engage address: search the shared list by name, or type the address. `text` holds what's
/// typed until a school is picked, then that school's address.
struct SchoolPicker: View {
    @Binding var text: String
    @ObservedObject private var store = SchoolDirectoryStore.shared
    @FocusState private var focused: Bool

    /// An address only counts once it has a dot, so a search word such as "mlc" isn't taken for a host.
    static func school(for text: String) -> School? {
        text.contains(".") ? try? School(typed: text) : nil
    }
    private var picked: SchoolListing? { Self.school(for: text).flatMap { store.directory.listing(for: $0) } }
    private var matches: [SchoolListing] { picked == nil ? Array(store.directory.search(text).prefix(8)) : [] }

    /// Typing an address rather than a name ("https…", "engage.…"): no "not listed" note while it's being typed.
    private var typingAddress: Bool {
        let t = text.trimmingCharacters(in: .whitespaces).lowercased()
        return t.contains(".") || t.contains("/") || t.hasPrefix("http") || (t.count > 1 && "https://".hasPrefix(t))
    }
    private var note: String? {
        guard picked == nil, matches.isEmpty, !text.trimmingCharacters(in: .whitespaces).isEmpty else { return nil }
        if let typed = Self.school(for: text) { return "Signing in at \(typed.url.host ?? "")." }
        if typingAddress { return nil }
        return "Not listed yet. Type your school’s SEQTA Engage address instead."
    }

    var body: some View {
        // The field's section never changes while typing (no footer, no rows coming and going): matches and notes go
        // in the section below, so the field keeps the keyboard as results update.
        Section {
            if let picked {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(picked.name).font(.body.weight(.medium))
                        Text(picked.seqta.url.host ?? "").font(.caption).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Change") { text = ""; focused = true }.buttonStyle(.borderless)
                }.accessibilityIdentifier("picked-school")
            } else {
                TextField("School name or web address", text: $text)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.webSearch)
                    .focused($focused).accessibilityIdentifier("school-search")
                    // Ready to type as soon as the screen opens. A sheet takes focus only once it's finished
                    // presenting, hence the short wait.
                    .task {
                        guard text.isEmpty else { return }
                        try? await Task.sleep(for: .milliseconds(450))
                        focused = true
                    }
            }
        } header: {
            // Fixed text, so the field's section never changes while typing.
            VStack(alignment: .leading, spacing: 4) {
                Text("Your school")
                Text("Search by name, or type your school’s SEQTA Engage address, such as engage.yourschool.edu.au.")
                    .font(.subheadline).foregroundStyle(Color(.label).opacity(0.75)).textCase(nil)
            }
        }
            .task { await store.refresh() }
        if !matches.isEmpty || note != nil {
            Section {
                ForEach(matches) { listing in
                    Button { text = listing.seqta.url.absoluteString; focused = false } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(listing.name).foregroundStyle(.primary)
                            Text([listing.location, listing.seqta.url.host].compactMap { $0 }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } footer: { if let note { Text(note) } }
        }
    }
}
