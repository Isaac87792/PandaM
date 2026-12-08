//
//  MenuBarPanel.swift
//  PandaM
//
//  The menu bar icon and the panel it opens (mockup v10, part 1): the song,
//  progress, the five controls, volume, Stations and Recently played tabs,
//  and Open window, Settings and Quit.
//

import AppKit
import Combine
import SwiftUI

struct MenuBarPanelView: View {
  @ObservedObject var model: PlayerModel
  let openWindow: () -> Void
  let openSettings: () -> Void

  enum Tab: String, CaseIterable { case stations = "Stations", recent = "Recently played" }
  @State private var tab: Tab = .stations

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      header
      ProgressBar(fraction: model.duration > 0 ? model.elapsed / model.duration : 0)
      HStack { Spacer(); TransportControls(model: model); Spacer() }
      VolumeSlider(model: model).padding(.horizontal, 4)

      Picker("", selection: $tab) {
        ForEach(Tab.allCases, id: \.self) { Text($0.rawValue).tag($0) }
      }
      .pickerStyle(.segmented)
      .labelsHidden()

      list.frame(height: 210)

      Divider()
      footer
    }
    .padding(12)
    .frame(width: 300)
  }

  private var header: some View {
    HStack(spacing: 10) {
      ArtworkView(image: model.artwork).frame(width: 44, height: 44)
      VStack(alignment: .leading, spacing: 2) {
        Text(model.track?.title ?? (model.isSignedIn ? "Nothing playing" : "Not signed in"))
          .font(.system(size: 13, weight: .semibold)).lineLimit(1)
        Text(subtitle).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 0)
    }
  }

  private var subtitle: String {
    let station = model.stations.first { $0.id == model.currentStationID }?.name
    return [model.track?.artist, station].compactMap { $0 }.filter { !$0.isEmpty }
      .joined(separator: " · ")
  }

  @ViewBuilder private var list: some View {
    ScrollView {
      LazyVStack(alignment: .leading, spacing: 2) {
        switch tab {
        case .stations:
          if model.stations.isEmpty {
            placeholder("No stations yet")
          }
          ForEach(model.stations) { station in
            Button { model.play(stationID: station.id) } label: {
              StationRow(station: station,
                         isCurrent: station.id == model.currentStationID,
                         isPlaying: model.isPlaying)
                .padding(.vertical, 3).padding(.horizontal, 6)
            }
            .buttonStyle(RowButtonStyle())
          }
        case .recent:
          if model.recentlyPlayed.isEmpty {
            placeholder("No songs played yet")
          }
          ForEach(Array(model.recentlyPlayed.prefix(20).enumerated()), id: \.offset) { _, track in
            TrackRow(track: track).padding(.vertical, 3).padding(.horizontal, 6)
          }
        }
      }
    }
  }

  private func placeholder(_ text: String) -> some View {
    Text(text).foregroundStyle(.secondary).font(.callout)
      .frame(maxWidth: .infinity).padding(.top, 30)
  }

  private var footer: some View {
    HStack {
      Button("Open window", action: openWindow).keyboardShortcut("o")
      Spacer()
      Button(action: openSettings) { Label("Settings", systemImage: "gearshape") }
        .keyboardShortcut(",")
      Spacer()
      Button("Quit") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }
    .buttonStyle(.plain)
    .font(.system(size: 12))
    .foregroundStyle(.secondary)
  }
}

/// Highlights a list row on hover and press.
struct RowButtonStyle: ButtonStyle {
  @State private var hovering = false
  func makeBody(configuration: Configuration) -> some View {
    configuration.label
      .background(RoundedRectangle(cornerRadius: 6)
        .fill(Color.primary.opacity(configuration.isPressed ? 0.15 : (hovering ? 0.08 : 0))))
      .onHover { hovering = $0 }
  }
}

/// Owns the note icon in the menu bar and the panel it opens.
@objc(PMMenuBarController)
@MainActor
final class MenuBarController: NSObject {

  @objc static let shared = MenuBarController()

  private var statusItem: NSStatusItem?
  private let popover = NSPopover()
  private var observer: Any?

  /// Shows or hides the icon (Settings > General > Menu bar icon).
  @objc func setVisible(_ visible: Bool) {
    if visible { install() } else { remove() }
  }

  private func install() {
    guard statusItem == nil else { return }
    let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
    item.button?.target = self
    item.button?.action = #selector(toggle(_:))
    item.button?.imagePosition = .imageLeft
    item.button?.lineBreakMode = .byTruncatingTail
    statusItem = item

    popover.behavior = .transient
    popover.animates = true
    popover.contentViewController = NSHostingController(rootView: MenuBarPanelView(
      model: PlayerModel.shared,
      openWindow: { [weak self] in self?.close(); WindowManager.shared.showMainWindow() },
      openSettings: { [weak self] in self?.close(); WindowManager.shared.showSettings() }))

    observer = PlayerModel.shared.objectWillChange.sink { [weak self] _ in
      DispatchQueue.main.async { self?.refreshButton() }
    }
    refreshButton()
  }

  private func remove() {
    close()
    if let item = statusItem { NSStatusBar.system.removeStatusItem(item) }
    statusItem = nil
    observer = nil
  }

  /// Keeps the icon (and the song title, if that setting is on) current.
  @objc func refreshButton() {
    guard let button = statusItem?.button else { return }
    let image = NSImage(systemSymbolName: "music.note", accessibilityDescription: "PandaM")
    image?.isTemplate = true
    button.image = image
    let showTitle = UserDefaults.standard.bool(forKey: "statusBarShowSongTitle")
    let title = showTitle ? (PlayerModel.shared.track?.title ?? "") : ""
    button.title = title.isEmpty ? "" : " " + String(title.prefix(30))
    button.toolTip = PlayerModel.shared.track.map { "\($0.title) · \($0.artist)" } ?? "PandaM"
  }

  @objc private func toggle(_ sender: Any?) {
    if popover.isShown { close() } else { open() }
  }

  @objc func open() {
    guard let button = statusItem?.button else { return }
    popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    popover.contentViewController?.view.window?.makeKey()
    NSApp.activate(ignoringOtherApps: true)
  }

  func close() { popover.performClose(nil) }
}
