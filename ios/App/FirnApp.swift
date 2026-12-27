import FirnCore
import SwiftUI

@main
struct FirnApp: App {
    @State private var store: Store
    @State private var recorder: Recorder
    @Environment(\.scenePhase) private var phase

    init() {
        let r = Recorder()
        _recorder = State(initialValue: r)
        #if DEBUG
        // Screenshots start from an empty folder of their own.
        if ProcessInfo.processInfo.environment["FIRN_IMPORT"] != nil {
            let u = URL.temporaryDirectory.appending(path: "Days")
            try? FileManager.default.removeItem(at: u)
            _store = State(initialValue: Store(folder: u))
            return
        }
        #endif
        _store = State(initialValue: Store())
        // Here and not in a view: iOS can restart the app in the background, where no view appears.
        r.resume()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(store).environment(recorder)
                .tint(Ink.accent)
                .task {
                    await store.start()
                    #if DEBUG
                    await demo()
                    #endif
                }
                .onChange(of: phase) { stayAwake() }
                .onChange(of: recorder.isRecording) { stayAwake() }
        }
    }

    private func stayAwake() { UIApplication.shared.isIdleTimerDisabled = recorder.isRecording && UserDefaults.standard.bool(forKey: "awake") }

    #if DEBUG
    private func demo() async {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["FIRN_IMPORT"] else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: URL(fileURLWithPath: path), includingPropertiesForKeys: nil)) ?? []
        _ = await store.importFiles(files.sorted { $0.path < $1.path })
        if env["FIRN_LIVE"] != nil, let d = store.days.first {
            let p = await store.points(d)
            recorder.pretend(Array(p.prefix(p.count * 47 / 100)))
        }
    }
    #endif
}

struct RootView: View {
    @Environment(Store.self) private var store
    @State private var tab = 0
    @State private var importing: Store.ImportResult?

    var body: some View {
        TabView(selection: $tab) {
            SkiView(open: { tab = 1 }).tabItem { Label(L("Ski"), systemImage: "figure.skiing.downhill") }.tag(0)
            DaysView().tabItem { Label(L("Days"), systemImage: "mountain.2.fill") }.tag(1)
            StatsView().tabItem { Label(L("Stats"), systemImage: "chart.bar.fill") }.tag(2)
            MapScreen().tabItem { Label(L("Map"), systemImage: "map.fill") }.tag(3)
            SettingsView().tabItem { Label(L("Settings"), systemImage: "gearshape.fill") }.tag(4)
        }
        .font(.archivo(16, 500))
        .foregroundStyle(Ink.text)
        // A Ski Tracks file opened from Files or AirDrop.
        .onOpenURL { u in Task { importing = await store.importFiles([u]); tab = 1 } }
        .overlay { if let w = store.working { Working(text: w) } }
        .importResult($importing)
    }
}

struct Working: View {
    let text: String
    var body: some View {
        VStack(spacing: 14) { ProgressView().controlSize(.large); Text(text).font(.archivo(16, 650)).monospacedDigit() }
            .padding(28).background(Ink.card, in: RoundedRectangle(cornerRadius: 20))
            .frame(maxWidth: .infinity, maxHeight: .infinity).background(.black.opacity(0.35)).ignoresSafeArea()
    }
}

extension View {
    func importResult(_ r: Binding<Store.ImportResult?>) -> some View {
        alert(L("Import finished"), isPresented: Binding(get: { r.wrappedValue != nil }, set: { if !$0 { r.wrappedValue = nil } }), presenting: r.wrappedValue) { _ in
            Button("OK") {}
        } message: { x in
            Text([L("%d days added.", x.added), x.known > 0 ? L("%d were already here.", x.known) : nil, x.failed > 0 ? L("%d files could not be read.", x.failed) : nil]
                .compactMap { $0 }.joined(separator: " "))
        }
    }
}
