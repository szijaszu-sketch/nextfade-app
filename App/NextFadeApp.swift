import SwiftUI

@main
struct NextFadeApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        let m = AppModel(api: AppModel.makeAPI())
        _model = State(initialValue: m)
        Watcher.register()
        Theme.styleBars()
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(model)
                .tint(Theme.fg)
                .preferredColorScheme(.light)
                .task { Watcher.planExpiry(); await model.start() }
                .task(id: phase) { if phase == .active { await model.keepFresh() } }
                .onChange(of: phase) { _, p in if p == .background { Watcher.schedule() } }
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.bg.ignoresSafeArea()
            switch model.phase {
            case .starting: Brand().transition(.opacity)
            case .login: LoginView().transition(.opacity)
            case .failed(let text): FailedView(text: text).transition(.opacity)
            case .ready: MainView().transition(.opacity)
            }
        }
        .animation(.smooth(duration: 0.35), value: model.phase)
        .overlay(alignment: .bottom) { ToastView() }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            CalendarView().tabItem { Label("Naptár", systemImage: "calendar") }.tag(AppModel.Tab.calendar)
            SearchView().tabItem { Label("Keresés", systemImage: "magnifyingglass") }.tag(AppModel.Tab.search)
            FeedView().tabItem { Label("Események", systemImage: "bell") }.badge(model.unseen).tag(AppModel.Tab.feed)
            SettingsView().tabItem { Label("Beállítás", systemImage: "gearshape") }.tag(AppModel.Tab.settings)
        }
        .sensoryFeedback(.selection, trigger: model.tab)
        .sensoryFeedback(.success, trigger: model.landed) { _, id in id != nil }
        .sheet(isPresented: $model.askWho) { WhoView() }
    }
}

struct Brand: View {
    var body: some View {
        VStack(spacing: 14) {
            Image("Scissors").resizable().scaledToFit().frame(width: 92, height: 92).foregroundStyle(Theme.fg)
            Text("NEXT FADE").font(.head(30)).kerning(1)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Next Fade")
    }
}

struct FailedView: View {
    @Environment(AppModel.self) private var model
    let text: String
    var body: some View {
        VStack(spacing: 24) {
            Brand()
            Text(text).multilineTextAlignment(.center).foregroundStyle(Theme.fg2)
            Button("Újra") { Task { await model.start() } }.buttonStyle(MainButton())
        }
        .font(.text(17)).padding(28)
    }
}
