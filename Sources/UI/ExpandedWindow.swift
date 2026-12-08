//
//  ExpandedWindow.swift
//  PandaM
//
//  The expanded window (mockup v10, part 3): stations on the left, the player
//  in the centre, Recently played on the right. Either side hides from its
//  titlebar button. ⌘E goes back to the compact player.
//

import AppKit
import SwiftUI

struct ExpandedPlayerView: View {
  @ObservedObject var model: PlayerModel
  let compact: () -> Void
  let openSettings: () -> Void

  @AppStorage("pandam.showStationsPane") private var showStations = true
  @AppStorage("pandam.showHistoryPane") private var showHistory = true

  var body: some View {
    VStack(spacing: 0) {
      titlebar
      Divider()
      HStack(spacing: 0) {
        if showStations {
          StationsPane(model: model).frame(width: 240)
          Divider()
        }
        NowPlayingPane(model: model).frame(maxWidth: .infinity, maxHeight: .infinity)
        if showHistory {
          Divider()
          HistoryPane(model: model).frame(width: 260)
        }
      }
    }
    .frame(minWidth: 560, minHeight: 460)
  }

  private var titlebar: some View {
    HStack(spacing: 6) {
      // The window buttons sit here.
      Color.clear.frame(width: 70, height: 1)
      IconButton(symbol: "sidebar.left", help: "Show or hide stations", size: 26) {
        withAnimation(.easeOut(duration: 0.15)) { showStations.toggle() }
      }
      Spacer()
      Text("PandaM").font(.system(size: 13, weight: .semibold)).foregroundStyle(.secondary)
      Spacer()
      IconButton(symbol: "gearshape", help: "Settings (⌘,)", size: 26, action: openSettings)
      IconButton(symbol: "arrow.down.right.and.arrow.up.left",
                 help: "Back to compact (⌘E)", size: 26, action: compact)
      IconButton(symbol: "sidebar.right", help: "Show or hide recently played", size: 26) {
        withAnimation(.easeOut(duration: 0.15)) { showHistory.toggle() }
      }
    }
    .padding(.horizontal, 10)
    .frame(height: 38)
  }
}

// MARK: - Stations

private struct StationsPane: View {
  @ObservedObject var model: PlayerModel
  @State private var filter = ""
  @State private var creating = false
  @State private var renaming: PlayerModel.StationInfo?
  @State private var newName = ""
  @State private var deleting: PlayerModel.StationInfo?

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      HStack(spacing: 6) {
        Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
        TextField("Filter stations", text: $filter).textFieldStyle(.plain)
      }
      .padding(6)
      .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))

      HStack {
        Text("Stations").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        Spacer()
        Menu {
          ForEach(PlayerModel.SortOrder.allCases, id: \.self) { order in
            Button {
              model.sort(by: order)
            } label: {
              if order == model.sortOrder { Label(order.label, systemImage: "checkmark") }
              else { Text(order.label) }
            }
          }
        } label: {
          Image(systemName: "arrow.up.arrow.down")
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help("Sort by name or date")
        IconButton(symbol: "plus", help: "New station", size: 22) { creating = true }
      }

      ScrollView {
        LazyVStack(alignment: .leading, spacing: 1) {
          ForEach(filtered) { station in
            Button { model.play(stationID: station.id) } label: {
              StationRow(station: station, isCurrent: station.id == model.currentStationID,
                         isPlaying: model.isPlaying)
                .padding(.vertical, 4).padding(.horizontal, 6)
            }
            .buttonStyle(RowButtonStyle())
            .contextMenu { menu(for: station) }
          }
        }
      }

      Text("\(model.stations.filter { !$0.isShuffle }.count) of 100 stations")
        .font(.caption2).foregroundStyle(.tertiary)
    }
    .padding(10)
    .sheet(isPresented: $creating) { NewStationSheet(model: model, isPresented: $creating) }
    .onAppear { takeNewStationRequest() }
    .onChange(of: model.newStationRequested) { _ in takeNewStationRequest() }
    .sheet(item: $renaming) { station in
      RenameSheet(name: $newName, original: station.name) { model.rename(stationID: station.id, to: $0) }
    }
    .confirmationDialog("Delete \(deleting?.name ?? "this station")?",
                        isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                        titleVisibility: .visible) {
      Button("Delete Station", role: .destructive) {
        if let s = deleting { model.delete(stationID: s.id) }
        deleting = nil
      }
    } message: {
      Text("The station and its likes and dislikes are removed from your Pandora account. This can't be undone.")
    }
  }

  private func takeNewStationRequest() {
    guard model.newStationRequested else { return }
    model.newStationRequested = false
    creating = true
  }

  private var filtered: [PlayerModel.StationInfo] {
    let f = filter.trimmingCharacters(in: .whitespaces)
    guard !f.isEmpty else { return model.stations }
    return model.stations.filter { $0.name.localizedCaseInsensitiveContains(f) }
  }

  @ViewBuilder private func menu(for station: PlayerModel.StationInfo) -> some View {
    Button("Play") { model.play(stationID: station.id) }
    if station.id == model.currentStationID, !model.modes.isEmpty {
      Menu("Change mode") {
        ForEach(model.modes) { mode in
          Button(mode.name) { model.setMode(mode.id) }
        }
      }
    }
    if !station.isShuffle {
      Button("Edit station…") { model.edit(stationID: station.id) }
    }
    if station.canRename {
      Button("Rename…") { newName = station.name; renaming = station }
      Divider()
      Button("Delete…", role: .destructive) { deleting = station }
    }
  }
}

private struct RenameSheet: View {
  @Binding var name: String
  let original: String
  let save: (String) -> Void
  @Environment(\.dismiss) private var dismiss

  var body: some View {
    VStack(alignment: .leading, spacing: 12) {
      Text("Rename “\(original)”").font(.headline)
      TextField("Station name", text: $name).textFieldStyle(.roundedBorder).frame(width: 280)
      HStack {
        Spacer()
        Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
        Button("Rename") { save(name); dismiss() }.keyboardShortcut(.defaultAction)
          .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
      }
    }
    .padding(18)
  }
}

private struct NewStationSheet: View {
  @ObservedObject var model: PlayerModel
  @Binding var isPresented: Bool
  @State private var query = ""

  var body: some View {
    VStack(alignment: .leading, spacing: 10) {
      Text("New station").font(.headline)
      Text("Search for an artist or song to start a station from.")
        .font(.callout).foregroundStyle(.secondary)
      HStack {
        TextField("Artist or song", text: $query).textFieldStyle(.roundedBorder)
          .onSubmit { model.search(query) }
        Button("Search") { model.search(query) }
          .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty)
      }
      ZStack {
        List(model.searchResults) { result in
          Button {
            model.createStation(from: result)
            isPresented = false
          } label: {
            Label(result.name, systemImage: result.isArtist ? "person.fill" : "music.note")
          }
          .buttonStyle(.plain)
        }
        if model.isSearching { ProgressView().controlSize(.small) }
      }
      .frame(height: 220)
      HStack { Spacer(); Button("Cancel") { isPresented = false }.keyboardShortcut(.cancelAction) }
    }
    .padding(18)
    .frame(width: 380)
  }
}

// MARK: - Now playing

private struct NowPlayingPane: View {
  @ObservedObject var model: PlayerModel

  var body: some View {
    ZStack {
      GeometryReader { geo in
        let side = max(140, min(geo.size.width - 80, geo.size.height - 250, 340))
        VStack(spacing: 14) {
          Spacer(minLength: 0)
          ArtworkView(image: model.artwork, corner: 12)
            .frame(width: side, height: side)
            .shadow(color: .black.opacity(0.35), radius: 18, y: 8)
            .contextMenu {
              Button("Open in Pandora") { model.openSongInPandora() }.disabled(model.track?.titleURL == nil)
              Button("Copy song name") { model.copySongName() }.disabled(model.track == nil)
            }
          VStack(spacing: 3) {
            Text(model.track?.title ?? model.statusTitle)
              .font(.system(size: 20, weight: .semibold)).lineLimit(1)
            Text([model.track?.artist, model.track?.album].compactMap { $0 }
                  .filter { !$0.isEmpty }.joined(separator: " · "))
              .foregroundStyle(.secondary).lineLimit(1)
          }
          chips
          statusLine
          VStack(spacing: 4) {
            ProgressBar(fraction: model.duration > 0 ? model.elapsed / model.duration : 0, height: 4)
            HStack {
              Text(PM.time(model.elapsed))
              Spacer()
              Text("−" + PM.time(max(0, model.duration - model.elapsed)))
            }
            .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
          }
          .frame(maxWidth: 360)
          TransportControls(model: model, size: 34)
          VolumeSlider(model: model).frame(maxWidth: 220)
          Spacer(minLength: 0)
        }
        .padding(.horizontal, 30)
        .frame(width: geo.size.width, height: geo.size.height)
      }
    }
    // The artwork, blurred, tints the background. As a background it takes
    // the pane's size and can never widen it.
    .background {
      if let art = model.artwork {
        Color.clear.overlay(
          Image(nsImage: art).resizable().aspectRatio(contentMode: .fill)
            .blur(radius: 60).opacity(0.35))
          .clipped()
      }
    }
    .clipped()
  }

  @ViewBuilder private var chips: some View {
    HStack(spacing: 6) {
      if let station = model.stations.first(where: { $0.id == model.currentStationID }) {
        chip(station.isShuffle ? "Shuffle all" : station.name)
      }
      if !model.modes.isEmpty {
        Menu {
          ForEach(model.modes) { mode in
            Button {
              model.setMode(mode.id)
            } label: {
              if mode.id == model.currentModeID { Label(mode.name, systemImage: "checkmark") }
              else { Text(mode.name) }
            }
          }
        } label: {
          Text("Mode: \(model.currentModeName ?? "—")")
        }
        .menuStyle(.borderlessButton).fixedSize()
        .padding(.horizontal, 10).padding(.vertical, 3)
        .background(Capsule().fill(Color.primary.opacity(0.08)))
        .help("Station mode")
      }
    }
    .font(.system(size: 11))
  }

  private func chip(_ text: String) -> some View {
    Text(text).lineLimit(1)
      .padding(.horizontal, 10).padding(.vertical, 4)
      .background(Capsule().fill(Color.primary.opacity(0.08)))
  }

  @ViewBuilder private var statusLine: some View {
    if case .error(let message) = model.status {
      HStack(spacing: 8) {
        Text(message).foregroundStyle(PM.dislike).font(.callout).lineLimit(2)
        Button("Try again") { model.retry() }
      }
    }
  }
}

// MARK: - Recently played

private struct HistoryPane: View {
  @ObservedObject var model: PlayerModel

  var body: some View {
    VStack(alignment: .leading, spacing: 8) {
      Text("Recently played").font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary)
        .padding(.top, 4)
      if model.recentlyPlayed.isEmpty {
        Text("Songs you play show up here.").font(.callout).foregroundStyle(.secondary)
          .frame(maxWidth: .infinity).padding(.top, 30)
      }
      ScrollView {
        LazyVStack(alignment: .leading, spacing: 2) {
          ForEach(Array(model.recentlyPlayed.prefix(20).enumerated()), id: \.offset) { _, track in
            HistoryRow(model: model, track: track)
          }
        }
      }
      Text("The last 20 songs.").font(.caption2).foregroundStyle(.tertiary)
    }
    .padding(10)
  }
}

private struct HistoryRow: View {
  @ObservedObject var model: PlayerModel
  let track: PlayerModel.Track
  @State private var hovering = false

  var body: some View {
    HStack(spacing: 8) {
      AsyncImage(url: track.artURL) { image in
        image.resizable().aspectRatio(contentMode: .fill)
      } placeholder: {
        RoundedRectangle(cornerRadius: 4).fill(PM.gradient(for: track.artist))
      }
      .frame(width: 30, height: 30)
      .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))

      VStack(alignment: .leading, spacing: 1) {
        Text(track.title).lineLimit(1)
        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 2)
      if hovering {
        IconButton(symbol: "hand.thumbsdown", help: "Dislike", size: 22) {
          model.rate(historyTrack: track, liked: false)
        }
        IconButton(symbol: "hand.thumbsup", help: "Like", size: 22) {
          model.rate(historyTrack: track, liked: true)
        }
        IconButton(symbol: "arrow.up.forward.square", help: "Open in Pandora", size: 22) {
          model.openInPandora(track)
        }
        .disabled(track.titleURL == nil)
      } else if track.rating == .liked {
        Image(systemName: "hand.thumbsup.fill").foregroundStyle(PM.like).font(.caption)
      } else if track.rating == .disliked {
        Image(systemName: "hand.thumbsdown.fill").foregroundStyle(PM.dislike).font(.caption)
      }
    }
    .padding(.vertical, 3).padding(.horizontal, 6)
    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.07 : 0)))
    .onHover { hovering = $0 }
  }
}

// MARK: - Window

final class ExpandedPlayerWindow: NSWindow {
  init(rootView: some View) {
    super.init(
      contentRect: NSRect(x: 0, y: 0, width: 980, height: 600),
      styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
      backing: .buffered, defer: false)
    titlebarAppearsTransparent = true
    titleVisibility = .hidden
    title = "PandaM"
    isReleasedWhenClosed = false
    minSize = NSSize(width: 560, height: 460)
    contentView = NSHostingView(rootView: rootView)
    setFrameAutosaveName("PandaMExpandedPlayer")
    if !setFrameUsingName("PandaMExpandedPlayer") { center() }
  }
}
