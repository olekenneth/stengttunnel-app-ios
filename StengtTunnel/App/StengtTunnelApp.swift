//
//  StengtTunnelApp.swift
//  Stengt tunnel
//

import GoogleMobileAds
import SwiftUI

class AppDelegate: UIResponder, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?) -> Bool {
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
    @State private var tab = DebugLaunch.tab

    var body: some View {
        TabView(selection: $tab) {
            HomeView()
                .tabItem { Label("Tunnels", systemImage: "list.dash") }
                .tag(0)

            MapScreen()
                .tabItem { Label("Map", systemImage: "map") }
                .tag(1)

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
    }

    private func phaseChanged(_ phase: ScenePhase) {
        switch phase {
        case .active:
            TunnelStore.shared.retain("phone")
            consent.gatherIfNeeded()
            Task { await PlusStore.shared.refreshEntitlement() }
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
