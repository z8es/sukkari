import SwiftUI
import UIKit

@main
struct SukkariApp: App {
    // Made at launch, before any screen: iOS relaunches the app in the background for the sensor's
    // Bluetooth and expects the listener to be there.
    @StateObject private var model: AppModel
    @Environment(\.scenePhase) private var phase

    init() {
        let model = Self.make()
        _model = StateObject(wrappedValue: model)
        Self.dress()
    }

    /// Unit tests run inside the app; it stays blank for them.
    private static let isTested = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil

    private static func make() -> AppModel {
        #if DEBUG
        if Demo.has("demo") { return Demo.model() }
        #endif
        if isTested {
            return AppModel(defaults: UserDefaults(suiteName: "tests")!, database: try! Database(url: nil), live: false)
        }
        let model = AppModel()
        MainActor.assumeIsolated { OpenCameraIntent.open = { [weak model] in model?.openCamera() }; TakeSugarIntent.take = { [weak model] in model?.takeSugar() } }
        return model
    }

    /// The tab bar is UIKit's, so its font is set there.
    private static func dress() {
        if let f = UIFont(name: "thmanyahsans-Medium", size: 12) {
            UITabBarItem.appearance().setTitleTextAttributes([.font: f], for: .normal)
            UITabBarItem.appearance().setTitleTextAttributes([.font: f], for: .selected)
        }
    }

    var body: some Scene {
        WindowGroup {
            if Self.isTested { Color.clear } else {
                RootView()
                    .environmentObject(model)
                    .app()
                    .onOpenURL { model.open($0) }
                    .alert(model.notice ?? "", isPresented: Binding(get: { model.notice != nil }, set: { if !$0 { model.notice = nil } })) { Button("حسناً") {} }
            }
        }
        .onChange(of: phase) { _, new in
            StallWatch.shared.watch(new == .active)
            if new == .active { model.appeared() }
        }
    }
}

struct RootView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        if model.settings.finishedSetup {
            TabView(selection: $model.tab) {
                NowView().tabItem { Label("الآن", systemImage: "drop") }.tag(AppModel.Tab.now)
                InsightsView().tabItem { Label("التحليل", systemImage: "chart.xyaxis.line") }.tag(AppModel.Tab.insights)
                CoachView(coach: model.coach).tabItem { Label("Claude", systemImage: "bubble.left.and.text.bubble.right") }.tag(AppModel.Tab.coach)
            }
        } else {
            SetupView()
        }
    }
}
