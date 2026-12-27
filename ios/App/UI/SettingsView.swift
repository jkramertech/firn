import FirnCore
import SwiftUI
import UniformTypeIdentifiers

let importTypes: [UTType] = [.zip, UTType(filenameExtension: "skiz") ?? .data, UTType(filenameExtension: "gpx") ?? .xml, .data]

struct SettingsView: View {
    @Environment(Store.self) private var store
    @AppStorage("imperial") private var imperial = false
    @AppStorage("satellite") private var satellite = false
    @AppStorage("awake") private var awake = false
    @AppStorage("backupName") private var backupName = ""
    private enum Picking { case files, folder, restore }
    @State private var picking = Picking.files
    @State private var open = false
    @State private var result: Store.ImportResult?
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if backupName.isEmpty {
                        Button(L("Choose a backup folder")) { pick(.folder) }
                    } else {
                        LabeledContent(L("Folder"), value: backupName)
                        if let d = Backup.last { LabeledContent(L("Last backup"), value: d.formatted(date: .abbreviated, time: .shortened)) }
                        Button(L("Back up all days now")) { store.backupAll() }
                        Button(L("Turn off backup"), role: .destructive) { Backup.turnOff() }
                    }
                    Button(L("Restore from a backup")) { pick(.restore) }
                } header: { Text(L("Backup")) } footer: {
                    if let p = store.backupProblem { Text(L("The last backup failed: %@", p)).foregroundStyle(Ink.accent) }
                    else { Text(L("After every ski day, Firn saves a copy to this folder. A folder in iCloud Drive also survives a lost phone.")) }
                }
                Section {
                    Button(L("Import from Ski Tracks or GPX")) { pick(.files) }
                } header: { Text(L("Import")) } footer: {
                    Text(L("In Ski Tracks, choose Settings, Tools, Backup. Then pick Backup.zip here, in On My iPhone, Ski Tracks. Days that are already here are skipped."))
                }
                Section(L("Display")) {
                    Picker(L("Units"), selection: $imperial) { Text(L("Kilometres and metres")).tag(false); Text(L("Miles and feet")).tag(true) }
                    Toggle(L("Satellite maps"), isOn: $satellite)
                    Toggle(L("Keep the screen on while recording"), isOn: $awake)
                }
                Section {
                    NavigationLink(L("Sources and licences")) { SourcesView() }
                    LabeledContent(L("Version"), value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
                } footer: { Text(L("No account, no feed, no subscription. Your days stay on this phone and in the backup folder you choose.")) }
            }
            .navigationTitle(L("Settings"))
        }
        .fileImporter(isPresented: $open, allowedContentTypes: picking == .files ? importTypes : [.folder], allowsMultipleSelection: picking == .files) { r in
            switch r {
            case .failure(let e): problem = e.localizedDescription
            case .success(let urls):
                guard let u = urls.first else { return }
                switch picking {
                case .files: Task { result = await store.importFiles(urls) }
                case .restore: Task { result = await store.restore(from: u) }
                case .folder: do { try Backup.choose(u); store.backupAll() } catch { problem = error.localizedDescription }
                }
            }
        }
        .importResult($result)
        .alert(L("That did not work"), isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) { Button("OK") {} } message: { Text(problem ?? "") }
    }

    private func pick(_ p: Picking) { picking = p; open = true }
}

struct SourcesView: View {
    var body: some View {
        List {
            Section(L("Pistes and lifts")) {
                Text(L("Runs, lifts and ski areas: OpenSkiData and OpenSkiMap.org, © OpenStreetMap contributors, Open Database License (ODbL)."))
                Link("openskidata.org", destination: URL(string: "https://openskidata.org")!)
                Link("openstreetmap.org/copyright", destination: URL(string: "https://www.openstreetmap.org/copyright")!)
            }
            Section(L("Typeface")) {
                Text("Archivo, © The Archivo Project Authors, SIL Open Font License 1.1")
                if let u = Bundle.main.url(forResource: "OFL", withExtension: "txt"), let t = try? String(contentsOf: u, encoding: .utf8) { Text(t).font(.system(size: 12)) }
            }
            Section(L("Safety")) { Text(L("Piste data can be wrong or out of date. Follow the signs on the mountain. Firn does not replace an avalanche report.")) }
        }
        .navigationTitle(L("Sources and licences")).navigationBarTitleDisplayMode(.inline)
    }
}
