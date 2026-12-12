//
//  PandaMiOSApp.swift
//
//  The iOS app: one SwiftUI scene over the shared core. The core's
//  PlayerModel drives every screen; PandaMAppDelegate (Objective-C) starts
//  the core and owns the controllers.
//

import SwiftUI

@main
struct PandaMiOSApp: App {
  @UIApplicationDelegateAdaptor(PandaMAppDelegate.self) private var appDelegate

  var body: some Scene {
    WindowGroup {
      RootView()
        .environmentObject(PlayerModel.shared)
        .preferredColorScheme(.dark)
        .tint(PM.accent)
    }
  }
}

/// The Mac core asks its window manager to show windows; on iOS the screens
/// follow PlayerModel.status instead, so these do nothing.
@objc(PMWindowManager)
@MainActor
final class WindowManager: NSObject {
  @objc static let shared = WindowManager()
  @objc func showSignIn() {}
  @objc func showNetworkSettings() {}
  @objc func showAttention() {}
  @objc func showLaunchWindow() {}
}

enum PM {
  static let accent = Color(red: 0.36, green: 0.55, blue: 1.0)
  static let background = Color(red: 0.07, green: 0.07, blue: 0.09)
  static let card = Color(white: 1, opacity: 0.06)
}

struct RootView: View {
  @EnvironmentObject private var model: PlayerModel
  @State private var tab: Tab = .stations
  /// The Stations tab's pages; holds `.playing` while the playing page shows.
  @State private var stationsPath: [StationsPage] = []

  enum Tab { case stations, player, history, settings }

  var body: some View {
    Group {
      switch model.status {
      case .signInNeeded(let message):
        SignInView(message: message)
      case .starting where !model.isSignedIn:
        ProgressView("Starting…")
      default:
        mainTabs
      }
    }
    .frame(maxWidth: .infinity, maxHeight: .infinity)
    .background(PM.background.ignoresSafeArea())
  }

  private var mainTabs: some View {
    // Tapping Stations at the bottom always returns to the station list,
    // even when the Stations tab is already selected.
    let selection = Binding<Tab>(
      get: { tab },
      set: { newTab in
        // Coming back from another tab shows the list; tapping Stations while
        // it is open is handled by the tab bar itself (pops to the list).
        if newTab == .stations && tab != .stations { stationsPath.removeAll() }
        tab = newTab
      })
    return TabView(selection: selection) {
      StationsView(path: $stationsPath)
        .stopsAboveTabBar()
        .tabItem { Label("Stations", systemImage: "radio") }
        .tag(Tab.stations)
      NavigationStack {
        NowPlayingView()
          .navigationTitle(model.stations.first { $0.id == model.currentStationID }?.name ?? "Player")
          .navigationBarTitleDisplayMode(.inline)
      }
        .stopsAboveTabBar()
        .tabItem { Label("Player", systemImage: "play.circle") }
        .tag(Tab.player)
      HistoryView()
        .stopsAboveTabBar()
        .tabItem { Label("History", systemImage: "clock") }
        .tag(Tab.history)
      SettingsView()
        .stopsAboveTabBar()
        .tabItem { Label("Settings", systemImage: "gearshape") }
        .tag(Tab.settings)
    }
  }
}

enum StationsPage: Hashable { case playing }
