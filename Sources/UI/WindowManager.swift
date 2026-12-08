//
//  WindowManager.swift
//  PandaM
//
//  Decides which window opens and brings windows back (⌘O, the menu bar
//  panel, the Dock). Later phases add the compact player, the expanded
//  window, the sign-in screen and Settings here.
//

import AppKit

@objc(PMWindowManager)
@MainActor
final class WindowManager: NSObject {

  @objc static let shared = WindowManager()

  private var appDelegate: PandaMAppDelegate? { NSApp.delegate as? PandaMAppDelegate }

  /// Brings back the main window.
  @objc func showMainWindow() {
    appDelegate?.activate(nil)
  }

  @objc func showSettings() {
    NSApp.activate(ignoringOtherApps: true)
    appDelegate?.preferences?.show(nil)
  }
}
