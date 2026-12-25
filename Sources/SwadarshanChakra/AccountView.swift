import SwiftUI
import MeditationCore

struct AccountButton: View {
    @ObservedObject var account: AccountController
    let image: NSImage
    var body: some View {
        Button(account.email == nil ? "Sign in to sync" : "Your account") { account.showing = true }
            .buttonStyle(QuietButtonStyle())
            .sheet(isPresented: $account.showing) { AccountView(account: account, image: image) }
    }
}

private struct AccountView: View {
    @ObservedObject var account: AccountController
    let image: NSImage
    @State private var selected: Set<String> = []
    @State private var confirmsDeletion = false
    @State private var confirmsCacheRemoval = false
    private var candidates: [PracticeRecord] {
        account.guest.records.filter { account.state?.documents[PracticeOperation.key($0.id)] == nil }
    }
    private var overlaps: Set<String> {
        Set(candidates.filter { record in
            account.state?.history.records.contains { $0.overlap(with: record) > 60 } == true
        }.map(\.id))
    }
    var body: some View {
        AccountPanel(data: AccountPanelData(email: account.email, status: account.status, busy: account.busy,
            canChange: account.canChange, needsMigration: account.state?.migration == nil && account.receivedServer,
            practices: candidates, overlaps: overlaps, hasConflicts: !account.conflicts.isEmpty),
            image: image, selected: $selected, action: perform)
        .onChange(of: account.receivedServer) { ready in if ready { selectNonOverlaps() } }
        .onAppear { selectNonOverlaps() }
        .alert("Delete account and cloud history?", isPresented: $confirmsDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: account.deleteAccount)
        } message: { Text("Export a backup from Your journey first. This removes cloud history and this Mac’s account cache. Old devices cannot upload history again. Offline devices and backups may retain copies. Guest history is kept.") }
        .alert("Remove the saved copy on this Mac?", isPresented: $confirmsCacheRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { account.signOut(removeCache: true) }
        } message: { Text(account.pendingCount > 0 ? "Unsynced practices will be lost. Export a backup first." : "This signs you out. Cloud history and guest history are kept.") }
    }
    private func selectNonOverlaps() { selected = Set(candidates.map(\.id)).subtracting(overlaps) }
    private func perform(_ action: AccountPanelAction) {
        switch action {
        case .signIn: account.signIn()
        case .cancelSignIn: account.cancelSignIn()
        case .addSelected: account.attachGuest(ids: selected)
        case .keepGuest: account.keepGuest()
        case .sync: account.syncNow()
        case .exportConflicts: account.exportConflicts()
        case .signOut: account.signOut()
        case .removeCopy: confirmsCacheRemoval = true
        case .delete: confirmsDeletion = true
        case .close: account.showing = false
        }
    }
}

/// Presentation data lets captures render account screens without opening a real account.
struct AccountPanelData {
    var email: String? = nil
    var status = "Practice stays on this Mac until you sign in."
    var busy = false
    var canChange = true
    var needsMigration = false
    var practices: [PracticeRecord] = []
    var overlaps: Set<String> = []
    var hasConflicts = false
}
enum AccountPanelAction { case signIn, cancelSignIn, addSelected, keepGuest, sync, exportConflicts, signOut, removeCopy, delete, close }

struct AccountPanel: View {
    let data: AccountPanelData
    let image: NSImage
    @Binding var selected: Set<String>
    var initiallyExpanded = false
    let action: (AccountPanelAction) -> Void
    @State private var settingsExpanded = false
    private var migrating: Bool { data.needsMigration && !data.practices.isEmpty }
    private var selectedCount: Int { data.practices.filter { selected.contains($0.id) }.count }
    private var panelHeight: CGFloat {
        let desired: CGFloat = data.email == nil ? 406 : migrating ? 500 + min(198, CGFloat(data.practices.count) * 66) : settingsExpanded ? 568 : 336
        return min(desired + (data.hasConflicts ? 60 : 0), (NSScreen.main?.visibleFrame.height ?? 900) - 100)
    }
    private var guestNotice: Bool {
        data.busy || !["Practice stays on this Mac until you sign in.", "Signed out. Guest history stays on this Mac."].contains(data.status)
    }
    var body: some View {
        ZStack(alignment: .topTrailing) {
            if data.email == nil { welcome }
            else {
                VStack(spacing: 0) {
                    accountHeading.padding(.horizontal, 28).padding(.top, 28).padding(.bottom, 20)
                    Divider().overlay(Palette.gold.opacity(0.12))
                    ScrollView {
                        VStack(alignment: .leading, spacing: 20) {
                            if migrating { migration }
                            else { Text("Your practice history stays in sync across your devices.").foregroundColor(Palette.muted).lineSpacing(4) }
                            if data.hasConflicts {
                                Text("Some practices need a review. Your local copies have been kept.").foregroundColor(Palette.muted)
                                accountButton("Export local copies for review", "square.and.arrow.up", .exportConflicts, fullWidth: true)
                            }
                            HStack {
                                accountButton("Sync now", "arrow.triangle.2.circlepath", .sync)
                                Spacer()
                                accountButton("Sign out", "rectangle.portrait.and.arrow.right", .signOut)
                            }.padding(.top, 4)
                            settings
                            if data.busy { accountButton("Cancel browser sign-in", "xmark", .cancelSignIn, availableWhileBusy: true) }
                        }.padding(.horizontal, 28).padding(.vertical, 20)
                    }
                }
            }
            Button { action(.close) } label: {
                Image(systemName: "xmark").font(.system(size: 12, weight: .medium)).frame(width: 12, height: 14)
            }.buttonStyle(QuietButtonStyle(compact: true)).keyboardShortcut(.cancelAction).accessibilityLabel("Close account").help("Close account").padding(10)
        }
        .font(.system(size: 13)).foregroundColor(Palette.ivory)
        .frame(width: 480, height: panelHeight).background(Palette.panel)
        .tint(Palette.gold).accentColor(Palette.gold).preferredColorScheme(.dark)
        .onAppear { settingsExpanded = initiallyExpanded }
    }
    private var welcome: some View {
        ScrollView {
            VStack(spacing: 22) {
                BrandMark(image: image).frame(width: 56, height: 56).background(BrandHalo(size: 40))
                Text("Keep your practice together").font(.system(size: 27, design: .serif))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                Text("Bring your practice history with you, on your Mac, your phone, and the web.")
                    .font(.system(size: 14)).foregroundColor(Palette.muted).multilineTextAlignment(.center).lineSpacing(4).frame(maxWidth: 300)
                if guestNotice {
                    Text(data.busy ? "Continue in your browser to sign in…" : data.status)
                        .font(.system(size: 12)).foregroundColor(Palette.gold).multilineTextAlignment(.center).accessibilityAddTraits(.updatesFrequently)
                }
                Button { action(.signIn) } label: {
                    if let image = Self.googleImage { Image(nsImage: image).resizable().scaledToFit().frame(height: 40) }
                    else { Text("Sign in with Google") }
                }.buttonStyle(.plain).keyboardShortcut(.defaultAction).accessibilityLabel("Sign in with Google").disabled(!data.canChange).padding(.vertical, 4)
                if data.busy { accountButton("Cancel browser sign-in", "xmark", .cancelSignIn, availableWhileBusy: true) }
                Divider().overlay(Palette.gold.opacity(0.12))
                Text("You choose which existing practices to sync.").font(.system(size: 11)).foregroundColor(Palette.muted)
            }.frame(maxWidth: .infinity).padding(.horizontal, 36).padding(.top, 36).padding(.bottom, 24)
        }
    }
    private var accountHeading: some View {
        HStack(alignment: .top, spacing: 16) {
            BrandMark(image: image).frame(width: 44, height: 44).background(BrandHalo(size: 30))
            VStack(alignment: .leading, spacing: 6) {
                Text("Your account").font(.system(size: 27, design: .serif))
                Text(data.email ?? "").font(.system(size: 12)).foregroundColor(Palette.muted).textSelection(.enabled)
                if data.status == "Synced" {
                    Label("Synced", systemImage: "checkmark.circle").font(.system(size: 11)).foregroundColor(Palette.gold)
                        .padding(.horizontal, 9).padding(.vertical, 5).background(Palette.gold.opacity(0.08), in: Capsule()).padding(.top, 4)
                } else {
                    Text(data.status).font(.system(size: 12)).foregroundColor(Palette.gold)
                        .fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.updatesFrequently)
                }
            }
            Spacer(minLength: 0)
        }.padding(.trailing, 14)
    }
    private var migration: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add your existing practice").font(.system(size: 21, design: .serif))
            Text("Choose what to bring from this Mac. A backup is saved first.").foregroundColor(Palette.muted).lineSpacing(3)
            Text("\(selectedCount) of \(HistoryText.count(data.practices.count, "practice")) selected").font(.system(size: 11)).foregroundColor(Palette.muted)
            ScrollView {
                VStack(spacing: 0) {
                    ForEach(data.practices, id: \.id) { record in
                        Toggle(isOn: Binding(get: { selected.contains(record.id) }, set: { value in
                            if value { selected.insert(record.id) } else { selected.remove(record.id) }
                        })) {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(HistoryText.date(record.start.dayNumber)).font(.system(size: 13))
                                    Text("\(HistoryText.time(hour: record.start.hour, minute: record.start.minute)) · \(HistoryText.minutes(record.seconds))\(data.overlaps.contains(record.id) ? " · possible duplicate" : "")")
                                        .font(.system(size: 11)).foregroundColor(Palette.muted)
                                }
                                Spacer(minLength: 0)
                                Text(HistoryText.count(record.cycles, "cycle")).font(.system(size: 12)).foregroundColor(Palette.cycles)
                            }.padding(.leading, 6)
                        }.toggleStyle(.checkbox).disabled(!data.canChange).padding(12)
                        if record.id != data.practices.last?.id { Divider().overlay(Palette.ivory.opacity(0.04)) }
                    }
                }
            }.frame(height: min(198, CGFloat(data.practices.count) * 66))
                .background(Palette.background.opacity(0.6), in: RoundedRectangle(cornerRadius: 12))
                .overlay(RoundedRectangle(cornerRadius: 12).stroke(Palette.ivory.opacity(0.09), lineWidth: 1))
            Button { action(.addSelected) } label: { Text("Add selected practices").frame(maxWidth: .infinity) }
                .buttonStyle(GoldButtonStyle()).disabled(!data.canChange || selectedCount == 0)
            accountButton("Keep guest history on this Mac", "desktopcomputer", .keepGuest, fullWidth: true)
        }
    }
    private var settings: some View {
        VStack(alignment: .leading, spacing: 14) {
            Divider().overlay(Palette.ivory.opacity(0.05))
            Button { settingsExpanded.toggle() } label: {
                HStack(spacing: 10) {
                    Image(systemName: "gearshape").frame(width: 16)
                    Text("Account settings")
                    Spacer()
                    Image(systemName: settingsExpanded ? "chevron.up" : "chevron.down").font(.system(size: 10, weight: .semibold))
                }
            }.buttonStyle(QuietButtonStyle(compact: true)).accessibilityValue(settingsExpanded ? "Expanded" : "Collapsed")
            if settingsExpanded {
                VStack(alignment: .leading, spacing: 10) {
                    accountButton("Sign in again", "arrow.clockwise", .signIn, fullWidth: true)
                    accountButton("Remove this Mac’s saved copy", "externaldrive.badge.minus", .removeCopy, fullWidth: true)
                    Text("Removing the saved copy signs you out. Your cloud history is kept.").font(.system(size: 11)).foregroundColor(Palette.muted).lineSpacing(3)
                        .padding(.horizontal, 3)
                    accountButton("Delete account and cloud history", "trash", .delete, fullWidth: true, tint: Palette.error).padding(.top, 4)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
    private func accountButton(_ title: String, _ symbol: String, _ target: AccountPanelAction,
                               fullWidth: Bool = false, tint: Color = Palette.ivory, availableWhileBusy: Bool = false) -> some View {
        Button { action(target) } label: {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 16).accessibilityHidden(true)
                Text(title).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: fullWidth ? .infinity : nil, alignment: .leading).multilineTextAlignment(.leading)
        }.buttonStyle(QuietButtonStyle(tint: tint)).disabled(!availableWhileBusy && !data.canChange)
    }
    @MainActor private static let googleImage: NSImage? = {
        guard let url = ArtworkLibrary.resourceBundle.url(forResource: "google-sign-in", withExtension: "png", subdirectory: "SignIn") else { return nil }
        return NSImage(contentsOf: url)
    }()
}
