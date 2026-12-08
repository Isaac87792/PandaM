//
//  CompactPlayer.swift
//  PandaM
//
//  The compact player, PandaM's default window (mockup v10, part 2): about
//  420 × 116 points. Window buttons and the song title sit top-left, the
//  controls under them, and the artwork fills the right edge, so the window
//  buttons never cover it.
//

import AppKit
import SwiftUI

struct CompactPlayerView: View {
  @ObservedObject var model: PlayerModel
  let hide: () -> Void
  let expand: () -> Void
  let openSettings: () -> Void
  /// Opens the expanded window with the stations list showing.
  var showStations: () -> Void = {}

  static let size = CGSize(width: 420, height: 116)
  private let artSide: CGFloat = 116

  var body: some View {
    HStack(spacing: 0) {
      VStack(alignment: .leading, spacing: 2) {
        // The window buttons sit on this first row, top-left.
        Color.clear.frame(height: 16)
        // Song title left-aligned, directly above the artist.
        Text(title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
          .frame(maxWidth: .infinity, alignment: .leading)
          .help(title)
        // Artist, then the station: a menu to switch stations from here.
        HStack(spacing: 4) {
          if let artist = model.track?.artist, !artist.isEmpty {
            Text(artist).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
              .help(artist)
            Text("·").font(.system(size: 11)).foregroundStyle(.secondary)
          }
          stationMenu
          Spacer(minLength: 0)
        }
        statusOrProgress.padding(.top, 3)
        HStack(spacing: 2) {
          TransportControls(model: model, showTired: false, size: 26)
          Divider().frame(height: 18).padding(.horizontal, 4)
          VolumeSlider(model: model, compact: true).frame(width: 64)
          IconButton(symbol: "gearshape", help: "Settings (⌘,)", size: 24, action: openSettings)
          IconButton(symbol: "menubar.arrow.up.rectangle",
                     help: "Hide to menu bar (music keeps playing)", size: 24, action: hide)
          IconButton(symbol: "arrow.up.left.and.arrow.down.right",
                     help: "Expand to full window (⌘E)", size: 24, action: expand)
        }
        .padding(.top, 2)
      }
      .padding(.leading, 12)
      .padding(.trailing, 10)
      .padding(.top, 6)
      .padding(.bottom, 8)
      .frame(maxWidth: .infinity, alignment: .leading)

      ArtworkView(image: model.artwork, corner: 0)
        .frame(width: artSide, height: artSide)
        .contextMenu { artworkMenu }
    }
    .frame(width: Self.size.width, height: Self.size.height)
  }

  private var title: String {
    model.track?.title ?? model.statusTitle
  }

  private var stationName: String? {
    model.stations.first { $0.id == model.currentStationID }?.name
  }

  /// The station name, opening a list of your stations.
  private var stationMenu: some View {
    Menu {
      ForEach(model.stations) { station in
        Button {
          model.play(stationID: station.id)
        } label: {
          if station.id == model.currentStationID {
            Label(station.name, systemImage: "checkmark")
          } else {
            Text(station.name)
          }
        }
      }
      if !model.stations.isEmpty { Divider() }
      Button("Show all stations…", action: showStations)
    } label: {
      HStack(spacing: 2) {
        Text(stationName.map { $0.count > 32 ? $0.prefix(31) + "…" : $0 } ?? "Stations").lineLimit(1)
        Image(systemName: "chevron.down").font(.system(size: 8, weight: .semibold))
      }
      .font(.system(size: 11))
      .foregroundStyle(.secondary)
      .contentShape(Rectangle())
    }
    .menuStyle(.button)
    .buttonStyle(.plain)
    .menuIndicator(.hidden)
    .fixedSize()
    .layoutPriority(1)
    .help("Switch station")
  }

  @ViewBuilder private var statusOrProgress: some View {
    if case .error(let message) = model.status {
      HStack(spacing: 6) {
        Text(message).font(.system(size: 11)).foregroundStyle(PM.dislike).lineLimit(1)
          .help(message)
        Button("Try again") { model.retry() }.controlSize(.small)
      }
      .frame(height: 14)
    } else {
      HStack(spacing: 6) {
        ProgressBar(fraction: model.duration > 0 ? model.elapsed / model.duration : 0)
        Text(PM.time(model.elapsed)).font(.system(size: 10).monospacedDigit())
          .foregroundStyle(.secondary)
      }
      .frame(height: 14)
    }
  }

  @ViewBuilder private var artworkMenu: some View {
    Button("Tired of it (not for a month)") { model.tired() }.disabled(model.track == nil)
    Button("Open in Pandora") { model.openSongInPandora() }.disabled(model.track?.titleURL == nil)
    Button("Copy song name") { model.copySongName() }.disabled(model.track == nil)
  }
}

/// The compact player's window. Borderless look, standard window buttons.
final class CompactPlayerWindow: NSWindow {
  init(rootView: some View) {
    super.init(
      contentRect: NSRect(origin: .zero, size: CompactPlayerView.size),
      styleMask: [.titled, .closable, .miniaturizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    title = "PandaM"
    isMovableByWindowBackground = true
    isReleasedWhenClosed = false
    standardWindowButton(.zoomButton)?.isHidden = true
    contentView = NSHostingView(rootView: rootView)
    setContentSize(CompactPlayerView.size)
    setFrameAutosaveName("PandaMCompactPlayer")
    if !setFrameUsingName("PandaMCompactPlayer") { center() }
  }
}
