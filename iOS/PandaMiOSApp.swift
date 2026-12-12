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
  @State private var showNowPlaying = false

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
    TabView {
      StationsView()
        .safeAreaInset(edge: .bottom) { miniPlayer }
        .tabItem { Label("Stations", systemImage: "radio") }
      HistoryView()
        .safeAreaInset(edge: .bottom) { miniPlayer }
        .tabItem { Label("History", systemImage: "clock") }
      SettingsView()
        .tabItem { Label("Settings", systemImage: "gearshape") }
    }
    .sheet(isPresented: $showNowPlaying) {
      NowPlayingView()
        .presentationDragIndicator(.visible)
    }
  }

  @ViewBuilder private var miniPlayer: some View {
    if model.track != nil {
      MiniPlayer { showNowPlaying = true }
    }
  }
}
