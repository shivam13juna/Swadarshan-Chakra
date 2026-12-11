import SwiftUI
import MeditationCore

struct AccountButton: View {
    @ObservedObject var account: AccountController
    var body: some View {
        Button(account.email == nil ? "Sign in to sync" : "Your account") { account.showing = true }
            .buttonStyle(QuietButtonStyle())
            .sheet(isPresented: $account.showing) { AccountView(account: account) }
    }
}

private struct AccountView: View {
    @ObservedObject var account: AccountController
    @State private var selected: Set<String> = []
    @State private var confirmsDeletion = false
    @State private var confirmsCacheRemoval = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text(account.email ?? "Keep your practice together").font(.title2)
                Text(account.status).foregroundColor(Palette.gold).accessibilityAddTraits(.updatesFrequently)
                if account.email == nil {
                    Text("Sign in with Google to sync practice history between your Mac and the website. Guest practice stays local. No Analytics or advertising tracking is added.")
                    Button(action: account.signIn) {
                        if let url = ArtworkLibrary.resourceBundle.url(forResource: "google-sign-in", withExtension: "png", subdirectory: "SignIn"), let image = NSImage(contentsOf: url) {
                            Image(nsImage: image).resizable().scaledToFit().frame(height: 40)
                        } else { Text("Sign in with Google") }
                    }.buttonStyle(.plain).accessibilityLabel("Sign in with Google").disabled(!account.canChange)
                } else {
                    if account.state?.migration == nil && account.receivedServer {
                        Text("Add this Mac’s existing practices? A recovery backup is saved first. Possible duplicates are left unchecked for review; matching IDs keep the cloud copy.")
                        ForEach(account.guest.records.filter { account.state?.documents[PracticeOperation.key($0.id)] == nil }, id: \.id) { record in
                            let overlaps = account.state?.history.records.contains { $0.overlap(with: record) > 60 } == true
                            Toggle("\(record.start.text.prefix(16)) · \(record.cycles) cycles\(overlaps ? " · possible duplicate" : "")", isOn: Binding(
                                get: { selected.contains(record.id) }, set: { value in if value { selected.insert(record.id) } else { selected.remove(record.id) } }))
                        }
                        Button("Add selected practices") { account.attachGuest(ids: selected) }.disabled(!account.canChange)
                        Button("Keep guest history on this Mac", action: account.keepGuest).disabled(!account.canChange)
                    }
                    if !account.conflicts.isEmpty {
                        Text("Some local copies differ from cloud history. They are kept separately for review.")
                        Button("Export local copies for review", action: account.exportConflicts)
                    }
                    Button("Sync now", action: account.syncNow).disabled(account.busy)
                    Button("Sign in again", action: account.signIn).disabled(!account.canChange)
                    Button("Sign out") { account.signOut() }.disabled(!account.canChange)
                    Button("Sign out and remove this account’s local cache") { confirmsCacheRemoval = true }.disabled(!account.canChange)
                    Button("Delete account and cloud history", role: .destructive) { confirmsDeletion = true }.disabled(!account.canChange)
                }
                if account.busy { Button("Cancel browser sign-in", action: account.cancelSignIn) }
                Button("Close") { account.showing = false }.keyboardShortcut(.cancelAction)
            }.padding(28).frame(width: 510, alignment: .leading)
        }
        .frame(maxHeight: 600).background(Palette.background)
        .onChange(of: account.receivedServer) { _ in selectNonOverlaps() }
        .onAppear { selectNonOverlaps() }
        .alert("Delete account and cloud history?", isPresented: $confirmsDeletion) {
            Button("Cancel", role: .cancel) {}
            Button("Delete", role: .destructive, action: account.deleteAccount)
        } message: { Text("Export a backup from Your journey first. This removes cloud history and this Mac’s account cache. Old devices cannot upload history again. Offline devices and backups may retain copies. Guest history is kept.") }
        .alert("Remove this account’s local cache?", isPresented: $confirmsCacheRemoval) {
            Button("Cancel", role: .cancel) {}
            Button("Remove", role: .destructive) { account.signOut(removeCache: true) }
        } message: { Text(account.pendingCount > 0 ? "Unsynced practices will be lost. Export a backup first." : "Cloud history and guest history are kept.") }
    }
    private func selectNonOverlaps() {
        selected = Set(account.guest.records.filter { record in
            account.state?.documents[PracticeOperation.key(record.id)] == nil
                && account.state?.history.records.contains { $0.overlap(with: record) > 60 } != true
        }.map(\.id))
    }
}
