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

/// The borderless window the panel lives in. It can take keyboard focus (for
/// the ⌘O, ⌘, and ⌘Q buttons) and closes on Esc.
final class MenuBarPanelWindow: NSPanel {
  init() {
    super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
               backing: .buffered, defer: true)
    isFloatingPanel = true
    level = .popUpMenu
    hasShadow = true
    backgroundColor = .clear
    isOpaque = false
    isReleasedWhenClosed = false
    hidesOnDeactivate = false
    collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
  }
  override var canBecomeKey: Bool { true }
  override func cancelOperation(_ sender: Any?) { orderOut(nil) }
}

/// Owns the note icon in the menu bar and the panel it opens.
@objc(PMMenuBarController)
@MainActor
final class MenuBarController: NSObject {

  @objc static let shared = MenuBarController()

  private var statusItem: NSStatusItem?
  private var panel: MenuBarPanelWindow?
  private var observer: Any?
  private var clickMonitor: Any?
  private var resignObserver: Any?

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

    observer = PlayerModel.shared.objectWillChange.sink { [weak self] _ in
      DispatchQueue.main.async { self?.refreshButton() }
    }
    refreshButton()
#if DEBUG
    // Debug builds: `-PMOpenMenuPanel YES` opens the panel at launch, to check
    // where it lands without clicking.
    if UserDefaults.standard.bool(forKey: "PMOpenMenuPanel") {
      DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in self?.open() }
    }
#endif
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
    button.image = Self.glyph
    let showTitle = UserDefaults.standard.bool(forKey: "statusBarShowSongTitle")
    let title = showTitle ? (PlayerModel.shared.track?.title ?? "") : ""
    button.title = title.isEmpty ? "" : " " + String(title.prefix(30))
    button.toolTip = PlayerModel.shared.track.map { "\($0.title) · \($0.artist)" } ?? "PandaM"
  }

  /// The PandaM menu bar symbol: the app icon's panda in headphones, drawn
  /// as a one-colour template so macOS tints it for dark and light menu bars.
  static let glyph: NSImage = {
    let image = NSImage(size: NSSize(width: 16, height: 16), flipped: true) { _ in
      NSColor.black.set()
      let band = NSBezierPath()
      band.move(to: NSPoint(x: 2.6, y: 9))
      band.curve(to: NSPoint(x: 8, y: 2.6), controlPoint1: NSPoint(x: 2.6, y: 4.73),
                 controlPoint2: NSPoint(x: 4.4, y: 2.6))
      band.curve(to: NSPoint(x: 13.4, y: 9), controlPoint1: NSPoint(x: 11.6, y: 2.6),
                 controlPoint2: NSPoint(x: 13.4, y: 4.73))
      band.lineWidth = 1.3
      band.lineCapStyle = .round
      band.stroke()
      for x in [1.6, 11.8] {
        NSBezierPath(roundedRect: NSRect(x: x, y: 7.6, width: 2.6, height: 4.4),
                     xRadius: 1.2, yRadius: 1.2).fill()
      }
      let face = NSBezierPath(ovalIn: NSRect(x: 4.1, y: 5.7, width: 7.8, height: 7.8))
      face.lineWidth = 1.2
      face.stroke()
      for x in [6.6, 9.4] {
        NSBezierPath(ovalIn: NSRect(x: x - 1, y: 8.2, width: 2, height: 2)).fill()
      }
      return true
    }
    image.isTemplate = true
    image.accessibilityDescription = "PandaM"
    return image
  }()

  @objc private func toggle(_ sender: Any?) {
    if panel?.isVisible == true { close() } else { open() }
  }

  private func makePanel() -> MenuBarPanelWindow {
    let window = MenuBarPanelWindow()
    let content = MenuBarPanelView(
      model: PlayerModel.shared,
      openWindow: { [weak self] in self?.close(); WindowManager.shared.showMainWindow() },
      openSettings: { [weak self] in self?.close(); WindowManager.shared.showSettings() })
    let effect = NSVisualEffectView()
    effect.material = .popover
    effect.state = .active
    effect.blendingMode = .behindWindow
    effect.wantsLayer = true
    effect.layer?.cornerRadius = 12
    effect.layer?.masksToBounds = true
    let host = NSHostingView(rootView: content)
    host.translatesAutoresizingMaskIntoConstraints = false
    effect.addSubview(host)
    NSLayoutConstraint.activate([
      host.leadingAnchor.constraint(equalTo: effect.leadingAnchor),
      host.trailingAnchor.constraint(equalTo: effect.trailingAnchor),
      host.topAnchor.constraint(equalTo: effect.topAnchor),
      host.bottomAnchor.constraint(equalTo: effect.bottomAnchor),
    ])
    window.contentView = effect
    return window
  }

  /// Opens the panel just under the icon, kept inside the screen.
  @objc func open() {
    guard let button = statusItem?.button, let buttonWindow = button.window else { return }
    let window = panel ?? makePanel()
    panel = window

    let anchor = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
    let screen = buttonWindow.screen ?? NSScreen.main
    let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
    var size = window.contentView?.fittingSize ?? NSSize(width: 300, height: 480)
    size.height = min(size.height, visible.height - 8)

    var x = anchor.midX - size.width / 2
    x = max(visible.minX + 6, min(x, visible.maxX - size.width - 6))
    // Just below the menu bar (the top of the visible area), never above it.
    let top = min(anchor.minY, visible.maxY) - 4
    let frame = NSRect(x: x, y: top - size.height, width: size.width, height: size.height)
    window.setFrame(frame, display: true)

    NSApp.activate(ignoringOtherApps: true)
    window.makeKeyAndOrderFront(nil)
    button.highlight(true)

    // Close when the user clicks anywhere else or the panel loses focus.
    clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
      [weak self] _ in self?.close()
    }
    resignObserver = NotificationCenter.default.addObserver(
      forName: NSWindow.didResignKeyNotification, object: window, queue: .main) { [weak self] _ in
        MainActor.assumeIsolated { self?.close() }
      }
  }

  func close() {
    panel?.orderOut(nil)
    statusItem?.button?.highlight(false)
    if let monitor = clickMonitor { NSEvent.removeMonitor(monitor) }
    clickMonitor = nil
    if let token = resignObserver { NotificationCenter.default.removeObserver(token) }
    resignObserver = nil
  }
}
