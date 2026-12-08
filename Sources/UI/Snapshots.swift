//
//  Snapshots.swift
//  PandaM
//
//  Debug builds only: `PandaM -PMSnapshotDir <folder>` draws each new screen
//  with sample data into PNG files and quits, without signing in. Used to
//  check the interface without touching a Pandora account.
//

#if DEBUG
import AppKit
import SwiftUI

@objc(PMSnapshots)
@MainActor
final class Snapshots: NSObject {

  /// Returns YES when snapshot mode ran (the app then quits).
  @objc static func runIfRequested() -> Bool {
    guard let dir = UserDefaults.standard.string(forKey: "PMSnapshotDir") else { return false }
    let model = PlayerModel.shared
    model.loadSampleData()
    for scheme in [ColorScheme.dark, .light] {
      let suffix = scheme == .dark ? "dark" : "light"
      NSApp.appearance = NSAppearance(named: scheme == .dark ? .darkAqua : .aqua)
      for (name, view) in views(model) {
        render(view.environment(\.colorScheme, scheme), to: "\(dir)/\(name)-\(suffix).png")
      }
    }
    // Last, the sign-in window's "Can't reach Pandora" state.
    model.noteError("The network request timed out.")
    NSApp.appearance = NSAppearance(named: .darkAqua)
    render(SignInView(model: model, signIn: { _, _ in }, openNetworkSettings: {})
      .environment(\.colorScheme, .dark), to: "\(dir)/signin-error-dark.png")
    return true
  }

  private static func views(_ model: PlayerModel) -> [(String, AnyView)] {
    [
      ("menubar-panel", AnyView(MenuBarPanelView(model: model, openWindow: {}, openSettings: {}))),
      ("compact", AnyView(CompactPlayerView(model: model, hide: {}, expand: {}, openSettings: {}))),
      ("settings-general", AnyView(SettingsView(model: model, nav: SettingsNavigation()))),
      ("settings-account", AnyView(SettingsView(model: model, nav: { let n = SettingsNavigation(); n.section = .account; return n }()))),
      ("signin", AnyView(SignInView(model: model, signIn: { _, _ in }, openNetworkSettings: {}))),
      ("expanded", AnyView(ExpandedPlayerView(model: model, compact: {}, openSettings: {})
        .frame(width: 980, height: 600))),
      ("expanded-narrow", AnyView(ExpandedPlayerView(model: model, compact: {}, openSettings: {})
        .frame(width: 790, height: 600))),
    ]
  }

  private static func render<V: View>(_ view: V, to path: String) {
    // Draw through a real window so materials and controls look as they do on screen.
    let host = NSHostingView(rootView: view.background(Color(nsColor: .windowBackgroundColor)))
    host.frame.size = host.fittingSize
    let window = NSWindow(contentRect: host.frame, styleMask: [.borderless],
                          backing: .buffered, defer: false)
    window.contentView = host
    host.layoutSubtreeIfNeeded()
    host.display()
    guard let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds) else { return }
    host.cacheDisplay(in: host.bounds, to: rep)
    try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
  }
}
#endif
