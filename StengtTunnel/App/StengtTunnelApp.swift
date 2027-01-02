//
//  StengtTunnelApp.swift
//  Stengt tunnel
//

import GoogleMobileAds
import SwiftUI
import UserNotifications

class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
        // Must be in place before the launch is over, or a tap on a reminder that starts the app is lost.
        UNUserNotificationCenter.current().delegate = ReminderDelegate.shared
        // The ads SDK is started by ConsentManager once consent is collected.
#if DEBUG
        GADMobileAds.sharedInstance().requestConfiguration.testDeviceIdentifiers = ["dd2a8297212c345481b88d737efcb859", "39047ab61ba93265f45268e643febead"]
#endif
        return true
    }
}

@main
struct StengtTunnelApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    init() {
        TunnelShortcuts.updateAppShortcutParameters()
    }

    var body: some Scene {
        WindowGroup {
#if DEBUG
            if let question = DebugLaunch.ask {
                SiriAnswerPreview(question: question)
            } else {
                RootView()
            }
#else
            RootView()
#endif
        }
    }
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject private var consent = ConsentManager.shared
    @ObservedObject private var router = AppRouter.shared

    var body: some View {
        TabView(selection: $router.tab) {
            HomeView()
                .tabItem { Label("Tunnels", systemImage: "list.dash") }
                .tag(0)

            MapScreen()
                .tabItem { Label("Map", systemImage: "map") }
                .tag(1)

            RouteScreen()
                .tabItem { Label("Route", systemImage: "arrow.triangle.turn.up.right.diamond") }
                .tag(3)

            PlusTab()
                .tabItem { Label("Stengt tunnel+", systemImage: "plus.circle") }
                .tag(2)
        }
        .tint(Theme.link)
        .onChange(of: scenePhase) { _, phase in
            phaseChanged(phase)
        }
        .onAppear {
            phaseChanged(scenePhase)
        }
#if DEBUG
        .task {
            if let slug = DebugLaunch.reminder {
                await ReminderStore.shared.startDemo(slug: slug)
            }
        }
#endif
    }

    private func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            TunnelStore.shared.retain("phone")
            consent.gatherIfNeeded()
            Task { await PlusStore.shared.refreshEntitlement() }
            Task { await ReminderStore.shared.load() }
        case .background:
            TunnelStore.shared.release("phone")
        default:
            break
        }
    }
}

private struct PlusTab: View {
    var body: some View {
        NavigationStack {
            PlusView()
                .toolbar(.hidden, for: .navigationBar)
        }
    }
}
