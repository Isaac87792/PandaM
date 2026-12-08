//
//  PlayerModel.swift
//
//  The one place the new SwiftUI interface reads playback state from and sends
//  actions to. It mirrors the Objective-C core (Pandora, Station/ASPlaylist,
//  PlaybackController, HistoryController) by listening to the notifications
//  the core already posts, so every view shows the same state.
//
//  Phase 1: state mirror and action pass-throughs only. No interface uses it
//  yet; in Debug builds a "Debug > Player Model State" menu item shows it.
//

import AppKit
import Combine

@objc(PMPlayerModel)
@MainActor
final class PlayerModel: NSObject, ObservableObject {

  @objc static let shared = PlayerModel()

  /// What the screens need about one song.
  struct Track: Equatable, Identifiable {
    let id: String          // Pandora song token
    let title: String
    let artist: String
    let album: String
    let rating: Rating
    let titleURL: URL?
    let artistURL: URL?
    let albumURL: URL?
    let artURL: URL?
  }

  enum Rating: Equatable {
    case none, liked, disliked
  }

  /// Where the app is, apart from what is playing.
  enum Status: Equatable {
    case starting
    case loading
    case signInNeeded(String?)
    case error(String)
    case ready
  }

  struct StationInfo: Equatable, Identifiable {
    let id: String          // Pandora station token
    let name: String
    let isShuffle: Bool
  }

  // MARK: Published state

  @Published private(set) var track: Track?
  @Published private(set) var artwork: NSImage?
  @Published private(set) var isPlaying = false
  @Published private(set) var elapsed: Double = 0
  @Published private(set) var duration: Double = 0
  @Published private(set) var stations: [StationInfo] = []
  @Published private(set) var currentStationID: String?
  @Published private(set) var recentlyPlayed: [Track] = []
  @Published private(set) var isSignedIn = false
  @Published private(set) var volume: Int = 0
  @Published private(set) var status: Status = .starting

  private var started = false
  private var progressTimer: Timer?

  private override init() {
    super.init()
  }

  // MARK: Lifecycle

  /// Called once from the app delegate after launch.
  @objc func start() {
    guard !started else { return }
    started = true

    let names: [NSNotification.Name] = [
      .StationDidPlaySong,
      .PlaybackArtworkDidChange,
      .PandoraDidRateSong,
      .PandoraDidTireSong,
      .PandoraDidLoadStations,
      .PandoraDidCreateStation,
      .PandoraDidDeleteStation,
      .PandoraDidRenameStation,
      .PandoraDidAuthenticate,
      .PandoraDidLogOut,
      .HistoryControllerDidPlaySongDistributed,
      .ASStatusChanged,
      NSNotification.Name(ASNewSongPlaying),
    ]
    for name in names {
      NotificationCenter.default.addObserver(
        self, selector: #selector(coreDidChange(_:)), name: name, object: nil)
    }

    // Progress isn't announced by the core, so read it twice a second.
    progressTimer = Timer.scheduledTimer(
      timeInterval: 0.5, target: self, selector: #selector(tick),
      userInfo: nil, repeats: true)

    refreshAll()
#if DEBUG
    installDebugMenu()
#endif
  }

  // Notifications may arrive on any thread; state is only touched on main.
  @objc nonisolated private func coreDidChange(_ note: Notification) {
    let name = note.name
    Task { @MainActor in
      if name == .StationDidPlaySong || name == .PandoraDidLoadStations
          || name == .PandoraDidAuthenticate || name == NSNotification.Name(ASNewSongPlaying) {
        self.status = .ready
      }
      if name == .PandoraDidLogOut { self.status = .signInNeeded(nil) }
      self.refreshAll()
    }
  }

  // MARK: Status reported by the app delegate

  @objc func noteLoading() {
    if case .ready = status, track != nil { return }   // keep playing view
    status = .loading
  }

  @objc func noteError(_ message: String) { status = .error(message) }

  @objc func noteSignInNeeded(_ message: String?) { status = .signInNeeded(message) }

  @objc func noteReady() { status = .ready }

  /// The line shown where a song title would be when nothing is playing.
  var statusTitle: String {
    switch status {
    case .starting, .loading: return "Signing in…"
    case .signInNeeded: return "Not signed in"
    case .error: return "Can't reach Pandora"
    case .ready: return stations.isEmpty ? "Loading stations…" : "Pick a station"
    }
  }

  @objc private func tick() {
    refreshProgress()
  }

  // MARK: Reading the core

  private var appDelegate: PandaMAppDelegate? {
    NSApp.delegate as? PandaMAppDelegate
  }

  private var playingStation: Station? {
    appDelegate?.playback?.playing
  }

  private func refreshAll() {
    guard let app = appDelegate else { return }

    isSignedIn = app.pandora?.isAuthenticated() ?? false

    let station = playingStation
    currentStationID = station?.token
    track = station?.playingSong.map(Self.track(from:))
    artwork = app.playback?.artImage

    stations = (app.pandora?.stations as? [Station] ?? []).map {
      StationInfo(id: $0.token ?? "", name: $0.name ?? "", isShuffle: $0.isQuickMix)
    }

    recentlyPlayed = (app.history?.songs as? [Song] ?? []).map(Self.track(from:))
    volume = app.playback?.integerVolume() ?? 0

    refreshProgress()
  }

  private func refreshProgress() {
    guard let station = playingStation else {
      isPlaying = false
      elapsed = 0
      duration = 0
      return
    }
    isPlaying = station.isPlaying()
    var value: Double = 0
    elapsed = station.progress(&value) ? value : 0
    duration = station.duration(&value) ? value : 0
  }

  private static func track(from song: Song) -> Track {
    // Pandora's rating: 1 = liked, -1 = disliked, 0 or nil = none.
    let rating: Rating
    switch song.nrating?.intValue ?? 0 {
    case 1: rating = .liked
    case -1: rating = .disliked
    default: rating = .none
    }
    return Track(
      id: song.token ?? UUID().uuidString,
      title: song.title ?? "",
      artist: song.artist ?? "",
      album: song.album ?? "",
      rating: rating,
      titleURL: song.titleUrl.flatMap(URL.init(string:)),
      artistURL: song.artistUrl.flatMap(URL.init(string:)),
      albumURL: song.albumUrl.flatMap(URL.init(string:)),
      artURL: song.art.flatMap(URL.init(string:)))
  }

  // MARK: Actions (pass straight through to the existing controller)

  func playPause() { appDelegate?.playback?.playpause(nil) }
  func next() { appDelegate?.playback?.next(nil) }
  func like() { appDelegate?.playback?.like(nil) }
  func dislike() { appDelegate?.playback?.dislike(nil) }
  func tired() { appDelegate?.playback?.tired(nil) }

  /// Resends the request that failed (Try again).
  func retry() {
    status = .loading
    appDelegate?.retry(nil)
  }

  func openSongInPandora() {
    if let url = track?.titleURL { NSWorkspace.shared.open(url) }
  }

  func copySongName() {
    guard let t = track else { return }
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("\(t.title) — \(t.artist)", forType: .string)
  }

  func setVolume(_ value: Int) {
    appDelegate?.playback?.setIntegerVolume(value)
    volume = value
  }

  func play(stationID: String) {
    guard let station = (appDelegate?.pandora?.stations as? [Station])?
      .first(where: { $0.token == stationID }) else { return }
    appDelegate?.playback?.play(station)
  }

  // MARK: Debug

#if DEBUG
  /// Fills the model with made-up data so the screens can be drawn without
  /// signing in (snapshot mode, see Snapshots.swift).
  func loadSampleData() {
    let names = ["The Piano Guys Radio", "George Winston Radio", "Classical Crossover",
                 "Yiruma Radio", "Ludovico Einaudi Radio", "Lo-fi Beats"]
    stations = [StationInfo(id: "shuffle", name: "Shuffle", isShuffle: true)]
      + names.map { StationInfo(id: $0, name: $0, isShuffle: false) }
    currentStationID = names[0]
    track = Track(id: "1", title: "The Cello Song", artist: "The Piano Guys",
                  album: "The Piano Guys", rating: .liked, titleURL: nil,
                  artistURL: nil, albumURL: nil, artURL: nil)
    recentlyPlayed = [
      ("Variations on the Kanon", "George Winston", Rating.none),
      ("Canon in D", "Brian Crain", .liked),
      ("Kiss the Rain", "Yiruma", .none),
      ("Nuvole Bianche", "Ludovico Einaudi", .disliked),
    ].enumerated().map { i, t in
      Track(id: "r\(i)", title: t.0, artist: t.1, album: "", rating: t.2,
            titleURL: nil, artistURL: nil, albumURL: nil, artURL: nil)
    }
    isPlaying = true
    isSignedIn = true
    elapsed = 84
    duration = 220
    volume = 65
    started = true   // keep the core from overwriting the sample
  }

  private func installDebugMenu() {
    guard let mainMenu = NSApp.mainMenu,
          mainMenu.item(withTitle: "Debug") == nil else { return }
    let menu = NSMenu(title: "Debug")
    let item = NSMenuItem(
      title: "Player Model State", action: #selector(showDebugState),
      keyEquivalent: "")
    item.target = self
    menu.addItem(item)
    let top = NSMenuItem(title: "Debug", action: nil, keyEquivalent: "")
    top.submenu = menu
    mainMenu.addItem(top)
  }

  @objc private func showDebugState() {
    refreshAll()
    let alert = NSAlert()
    alert.messageText = "Player Model State"
    alert.informativeText = debugDescriptionText
    alert.runModal()
  }

  private var debugDescriptionText: String {
    var lines: [String] = []
    lines.append("Signed in: \(isSignedIn)")
    lines.append("Playing: \(isPlaying)")
    if let t = track {
      lines.append("Song: \(t.title), \(t.artist), \(t.album)")
      lines.append("Rating: \(t.rating)")
    } else {
      lines.append("Song: none")
    }
    lines.append(String(format: "Progress: %.0f of %.0f s", elapsed, duration))
    lines.append("Artwork: \(artwork == nil ? "none" : "loaded")")
    lines.append("Volume: \(volume)")
    let current = stations.first { $0.id == currentStationID }?.name ?? "none"
    lines.append("Station: \(current) (\(stations.count) stations)")
    lines.append("Recently played: \(recentlyPlayed.count) songs")
    return lines.joined(separator: "\n")
  }
#endif
}
