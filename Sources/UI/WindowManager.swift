//
//  WindowManager.swift
//  PandaM
//
//  Decides which window opens and brings windows back: ⌘O, the menu bar
//  panel, the Dock, and ⌘E between the compact player and the expanded
//  window.
//

import AppKit
import Combine
import SwiftUI

@objc(PMWindowManager)
@MainActor
final class WindowManager: NSObject, NSWindowDelegate {

  @objc static let shared = WindowManager()

  /// Which window PandaM shows: also what "Last used" restores.
  enum View: String { case compact, expanded }

  static let lastViewKey = "pandam.lastView"

  private var appDelegate: PandaMAppDelegate? { NSApp.delegate as? PandaMAppDelegate }
  private var compactWindow: NSWindow?
  private var expandedWindow: NSWindow?
  private var signInWindow: NSWindow?
  private var statusWatch: AnyCancellable?

  private var lastView: View {
    get { View(rawValue: UserDefaults.standard.string(forKey: Self.lastViewKey) ?? "") ?? .compact }
    set { UserDefaults.standard.set(newValue.rawValue, forKey: Self.lastViewKey) }
  }

  // MARK: Launch

  /// Called once at launch, after the menu bar icon is set up.
  @objc func showLaunchWindow() {
    installMenuItems()
    // When a sign-in succeeds, swap the sign-in window for the player.
    statusWatch = PlayerModel.shared.$status.removeDuplicates().sink { [weak self] status in
      guard status == .ready, let self, self.signInWindow?.isVisible == true else { return }
      self.signInWindow?.orderOut(nil)
      self.show(self.lastView)
    }
    if case .signInNeeded = PlayerModel.shared.status { return }
    // Menu-bar-only mode starts with no window; the icon brings one back.
    if UserDefaults.standard.bool(forKey: "statusBarIcon") { return }
    show(lastView)
  }

  // MARK: Showing windows

  /// ⌘O, the menu bar panel's "Open window" and a click on the Dock icon.
  @objc func showMainWindow() {
    if case .signInNeeded = PlayerModel.shared.status { showSignIn(); return }
    show(lastView)
  }

  /// No saved sign-in, Pandora refused it, or the user signed out.
  @objc func showSignIn() {
    compactWindow?.orderOut(nil)
    expandedWindow?.orderOut(nil)
    if signInWindow == nil {
      let auth = appDelegate?.auth
      let window = SignInWindow(rootView: SignInView(
        model: PlayerModel.shared,
        signIn: { user, pass in auth?.authenticate(withUsername: user, password: pass) },
        openNetworkSettings: { [weak self] in self?.showSettings(section: "network") }))
      window.delegate = self
      signInWindow = window
    }
    NSApp.activate(ignoringOtherApps: true)
    signInWindow?.makeKeyAndOrderFront(nil)
  }

  @objc func toggleExpanded() { show(lastView == .compact ? .expanded : .compact) }

  func show(_ view: View) {
    lastView = view
    NSApp.activate(ignoringOtherApps: true)
    switch view {
    case .compact:
      expandedWindow?.orderOut(nil)
      compact.makeKeyAndOrderFront(nil)
    case .expanded:
      compactWindow?.orderOut(nil)
      expanded.makeKeyAndOrderFront(nil)
    }
    applyAlwaysOnTop()
  }

  /// Hide to menu bar: the window goes, the music keeps playing.
  @objc func hideToMenuBar() {
    compactWindow?.orderOut(nil)
    expandedWindow?.orderOut(nil)
  }

  /// Something needs the user's attention (an error): bring a window up.
  @objc func showAttention() {
    if compactWindow?.isVisible == true || expandedWindow?.isVisible == true
        || signInWindow?.isVisible == true { return }
    show(lastView)
  }

  @objc func showSettings() { showSettings(section: nil) }

  func showSettings(section: String?) {
    NSApp.activate(ignoringOtherApps: true)
    appDelegate?.preferences?.show(nil)
    if section == "network" { appDelegate?.preferences?.showNetwork(nil) }
  }

  @objc func applyAlwaysOnTop() {
    let onTop = UserDefaults.standard.bool(forKey: "alwaysOnTop")
    compactWindow?.level = onTop ? .floating : .normal
  }

  private var expanded: NSWindow {
    if let window = expandedWindow { return window }
    let window = ExpandedPlayerWindow(rootView: ExpandedPlayerView(
      model: PlayerModel.shared,
      compact: { [weak self] in self?.show(.compact) },
      openSettings: { [weak self] in self?.showSettings() }))
    window.delegate = self
    expandedWindow = window
    return window
  }

  private var compact: NSWindow {
    if let window = compactWindow { return window }
    let window = CompactPlayerWindow(rootView: CompactPlayerView(
      model: PlayerModel.shared,
      hide: { [weak self] in self?.hideToMenuBar() },
      expand: { [weak self] in self?.show(.expanded) },
      openSettings: { [weak self] in self?.showSettings() }))
    window.delegate = self
    compactWindow = window
    return window
  }

  // MARK: Menu items

  /// Adds "Open Player ⌘O" and "Compact / Expanded ⌘E" to the Window menu.
  private func installMenuItems() {
    guard let windowMenu = NSApp.windowsMenu ?? NSApp.mainMenu?.item(withTitle: "Window")?.submenu,
          windowMenu.item(withTitle: "Open Player") == nil else { return }
    let open = NSMenuItem(title: "Open Player", action: #selector(menuOpen(_:)), keyEquivalent: "o")
    open.target = self
    let toggle = NSMenuItem(title: "Switch Compact / Expanded", action: #selector(menuToggle(_:)),
                            keyEquivalent: "e")
    toggle.target = self
    windowMenu.insertItem(.separator(), at: 0)
    windowMenu.insertItem(toggle, at: 0)
    windowMenu.insertItem(open, at: 0)
  }

  @objc private func menuOpen(_ sender: Any?) { showMainWindow() }
  @objc private func menuToggle(_ sender: Any?) { toggleExpanded() }
}
