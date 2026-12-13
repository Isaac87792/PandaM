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

#if os(macOS)
import AppKit
typealias PlatformImage = NSImage
#else
import UIKit
typealias PlatformImage = UIImage
#endif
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
    var canRename = true
  }

  struct StationMode: Equatable, Identifiable {
    let id: String
    let name: String
  }

  struct SearchResult: Equatable, Identifiable {
    let id: String          // Pandora music token
    let name: String
    let isArtist: Bool
  }

  enum SortOrder: Int, CaseIterable {
    // Values match SORT_* in PreferencesController.h.
    case recent = 4, nameAZ = 2, nameZA = 3, dateNewest = 1, dateOldest = 0
    var label: String {
      switch self {
      case .recent: return "Recently played"
      case .nameAZ: return "Name A–Z"
      case .nameZA: return "Name Z–A"
      case .dateNewest: return "Newest first"
      case .dateOldest: return "Oldest first"
      }
    }
  }

  // MARK: Published state

  @Published private(set) var track: Track?
  @Published private(set) var artwork: PlatformImage?
  @Published private(set) var isPlaying = false
  @Published private(set) var elapsed: Double = 0
  @Published private(set) var duration: Double = 0
  @Published private(set) var stations: [StationInfo] = []
  @Published private(set) var currentStationID: String?
  @Published private(set) var recentlyPlayed: [Track] = []
  @Published private(set) var isSignedIn = false
  @Published private(set) var volume: Int = 0
  @Published private(set) var status: Status = .starting
  @Published private(set) var modes: [StationMode] = []
  @Published private(set) var currentModeID: String?
  @Published private(set) var searchResults: [SearchResult] = []
  @Published private(set) var isSearching = false
  /// Set by ⌘N; the expanded window's stations pane opens New station.
  @Published var newStationRequested = false
  /// Recently played first unless a sort was chosen.
  @Published private(set) var sortOrder: SortOrder =
    (UserDefaults.standard.object(forKey: "sortStations") as? Int).flatMap(SortOrder.init(rawValue:))
      ?? .recent

  private var started = false
  private var historySongs: [String: Song] = [:]
  private var modesStationID: String?
  private var progressTimer: Timer?

  private override init() {
    super.init()
  }

  // MARK: Lifecycle

  /// Called once from the app delegate after launch.
  @objc func start() {
    guard !started else { return }
    started = true
#if os(iOS)
    SoundStyle.standard.apply()  // iOS has no Sound style setting
#else
    SoundStyle.current.apply()
#endif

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
      .PandoraDidLoadStationModes,
      .PandoraDidLoadSearchResults,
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
#if DEBUG && os(macOS)
    installDebugMenu()
#endif
  }

  // Notifications may arrive on any thread; state is only touched on main.
  @objc nonisolated private func coreDidChange(_ note: Notification) {
    let name = note.name
    let info = note.userInfo
    Task { @MainActor in
      if name == .PandoraDidLoadStationModes { self.takeModes(info) }
      if name == .PandoraDidLoadSearchResults { self.takeSearchResults(info) }
      if name == .StationDidPlaySong {
        self.fetchModesIfNeeded()
        self.notePlayed(note: nil)
      }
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
#if os(macOS)
    NSApp.delegate as? PandaMAppDelegate
#else
    PandaMAppDelegate.shared
#endif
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
      StationInfo(id: $0.token ?? "", name: $0.name ?? "", isShuffle: $0.isQuickMix,
                  canRename: $0.allowRename && !$0.isQuickMix)
    }

    let songs = app.history?.songs as? [Song] ?? []
    recentlyPlayed = songs.map(Self.track(from:))
    historySongs = Dictionary(songs.compactMap { s in s.token.map { ($0, s) } },
                              uniquingKeysWith: { a, _ in a })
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
    if let url = track?.titleURL { Self.open(url) }
  }

  func copySongName() {
    guard let t = track else { return }
#if os(macOS)
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString("\(t.title) — \(t.artist)", forType: .string)
#else
    UIPasteboard.general.string = "\(t.title) — \(t.artist)"
#endif
  }

  private static func open(_ url: URL) {
#if os(macOS)
    NSWorkspace.shared.open(url)
#else
    UIApplication.shared.open(url)
#endif
  }

  // MARK: Stations

  private var pandora: Pandora? { appDelegate?.pandora }

  private func station(_ id: String) -> Station? {
    (pandora?.stations as? [Station])?.first { $0.token == id }
  }

  /// Remembers when the playing station last played, for "Recently played".
  private func notePlayed(note: Notification?) {
    guard let token = playingStation?.token else { return }
    var played = UserDefaults.standard.dictionary(forKey: "pandam.stationLastPlayed") ?? [:]
    played[token] = Date()
    // Forget stations that no longer exist on the account.
    let known = Set((pandora?.stations as? [Station] ?? []).compactMap { $0.token })
    if !known.isEmpty { played = played.filter { known.contains($0.key) } }
    UserDefaults.standard.set(played, forKey: "pandam.stationLastPlayed")
    if sortOrder == .recent { pandora?.sortStations(SortOrder.recent.rawValue) }
  }

  func sort(by order: SortOrder) {
    sortOrder = order
    UserDefaults.standard.set(order.rawValue, forKey: "sortStations")
    pandora?.sortStations(order.rawValue)
    refreshAll()
  }

  func rename(stationID: String, to name: String) {
    let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty, let token = station(stationID)?.token else { return }
    pandora?.renameStation(token, to: trimmed)
  }

  /// The station's seeds, likes and dislikes (the Edit Station window).
  func edit(stationID: String) {
#if os(macOS)
    guard let station = station(stationID) else { return }
    NSApp.activate(ignoringOtherApps: true)
    appDelegate?.station?.edit(station)
#endif
  }

  func delete(stationID: String) {
    guard let token = station(stationID)?.token else { return }
    pandora?.removeStation(token)
  }

  func search(_ text: String) {
    let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !query.isEmpty else { searchResults = []; return }
    isSearching = true
    pandora?.search(query)
  }

  func createStation(from result: SearchResult) {
    searchResults = []
    pandora?.createStation(result.id)
  }

  private func takeSearchResults(_ info: [AnyHashable: Any]?) {
    isSearching = false
    let artists = (info?["Artists"] as? [PandoraSearchResult] ?? []).map {
      SearchResult(id: $0.value ?? "", name: $0.name ?? "", isArtist: true)
    }
    let songs = (info?["Songs"] as? [PandoraSearchResult] ?? []).map {
      SearchResult(id: $0.value ?? "", name: $0.name ?? "", isArtist: false)
    }
    searchResults = (artists + songs).filter { !$0.id.isEmpty }
  }

  // MARK: Station modes

  private func fetchModesIfNeeded() {
    guard let station = playingStation, station.token != modesStationID else { return }
    modesStationID = station.token
    modes = []
    currentModeID = nil
    pandora?.fetchStationModes(for: station)
  }

  private func takeModes(_ info: [AnyHashable: Any]?) {
    let list = info?["modes"] as? [[String: Any]] ?? []
    modes = list.compactMap { entry in
      guard let id = entry["identifier"] as? String, let name = entry["name"] as? String,
            !id.isEmpty, !name.isEmpty else { return nil }
      return StationMode(id: id, name: name)
    }
    let current = info?["currentModeId"] as? String
    currentModeID = (current?.isEmpty == false) ? current
      : list.first(where: { ($0["current"] as? Bool) == true })?["identifier"] as? String
  }

  func setMode(_ id: String) {
    guard let station = playingStation else { return }
    currentModeID = id
    pandora?.setMode(id, for: station)
  }

  var currentModeName: String? {
    modes.first { $0.id == currentModeID }?.name
  }

  // MARK: Recently played

  func rate(historyTrack track: Track, liked: Bool) {
    guard let song = historySongs[track.id] else { return }
    pandora?.rateSong(song, as: liked)
  }

  func openInPandora(_ track: Track) {
    if let url = track.titleURL { Self.open(url) }
  }

  /// Equalizer bands for what is playing, each 0 to 1, low to high. Nil
  /// when there is no live analysis (always on the Mac, which never turns it
  /// on). Read every frame, so not published.
  func spectrum(bands: Int) -> [Double]? {
    guard bands > 0, let station = playingStation else { return nil }
    var levels = [Float](repeating: 0, count: bands)
    let ok = levels.withUnsafeMutableBufferPointer {
      station.spectrumBands($0.baseAddress!, count: UInt(bands))
    }
    return ok ? levels.map(Double.init) : nil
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

#if DEBUG && os(macOS)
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
    artwork = NSImage(size: NSSize(width: 600, height: 600), flipped: false) { rect in
      NSGradient(colors: [.systemRed, .systemPurple])?.draw(in: rect, angle: 45)
      return true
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

// MARK: - Sound style

/// Presets for the 10-band equalizer in the audio path (see ASAudioTap):
/// they change what you hear, on the Mac and iPhone alike. Gains are in dB
/// for 32, 64, 125, 250, 500 Hz and 1, 2, 4, 8, 16 kHz.
enum SoundStyle: String, CaseIterable, Identifiable {
  /// Default plays the music as it was mixed ("Default", not "Off").
  case standard = "default"
  case vocals, rock, pop, jazz, classical, bassBoost, trebleBoost, lateNight

  /// UserDefaults key, shared by both apps.
  static let key = "soundStyle"

  static var current: SoundStyle {
    UserDefaults.standard.string(forKey: key).flatMap(SoundStyle.init(rawValue:)) ?? .standard
  }

  var id: String { rawValue }

  var label: String {
    switch self {
    case .standard: return "Default"
    case .vocals: return "Vocals"
    case .rock: return "Rock"
    case .pop: return "Pop"
    case .jazz: return "Jazz"
    case .classical: return "Classical"
    case .bassBoost: return "Bass Boost"
    case .trebleBoost: return "Treble Boost"
    case .lateNight: return "Late Night"
    }
  }

  var gains: [Float] {
    switch self {
    case .standard: return [0, 0, 0, 0, 0, 0, 0, 0, 0, 0]
    case .vocals: return [-3, -3, -2, -1, 1, 3, 4, 3, 1, 0]
    case .rock: return [5, 4, 3, 1, -1, -1, 1, 3, 4, 5]
    case .pop: return [-1, 1, 3, 4, 3, 0, -1, -1, 1, 2]
    case .jazz: return [3, 2, 1, 2, -1, -1, 0, 1, 2, 3]
    case .classical: return [3, 3, 2, 1, -1, -1, 0, 2, 3, 3]
    case .bassBoost: return [6, 5, 4, 2, 1, 0, 0, 0, 0, 0]
    case .trebleBoost: return [0, 0, 0, 0, 0, 1, 2, 4, 5, 6]
    case .lateNight: return [-2, -1, 0, 0, 0, 0, 0, 0, 0, 0]
    }
  }

  /// Sends this style to the audio path; it takes effect mid-song.
  func apply() {
    var levels = gains
    levels.withUnsafeMutableBufferPointer {
      ASAudioTap.setStyleGains($0.baseAddress, lateNight: self == .lateNight)
    }
  }

  /// Saves and applies a style.
  static func choose(_ style: SoundStyle) {
    UserDefaults.standard.set(style.rawValue, forKey: key)
    style.apply()
  }
}
