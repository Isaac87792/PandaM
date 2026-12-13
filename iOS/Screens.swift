//
//  Screens.swift
//
//  The iOS screens: sign-in, stations, now playing, history, settings.
//

import SwiftUI

// MARK: - Shared pieces

extension View {
  /// Nothing shows behind the tab bar: an opaque strip in the page color
  /// covers the area under the bottom buttons, with a short fade above it,
  /// so rows fade out as they reach the bar instead of sliding behind it.
  func stopsAboveTabBar() -> some View {
    overlay {
      GeometryReader { g in
        VStack(spacing: 0) {
          // Rows fade out just above the buttons instead of stopping hard.
          LinearGradient(colors: [PM.background.opacity(0), PM.background],
                         startPoint: .top, endPoint: .bottom)
            .frame(height: 44)
          PM.background.frame(height: g.safeAreaInsets.bottom)
        }
        .frame(maxHeight: .infinity, alignment: .bottom)
        .offset(y: g.safeAreaInsets.bottom)
      }
      .allowsHitTesting(false)
    }
  }
}

struct ArtworkView: View {
  let image: UIImage?
  var corner: CGFloat = 8

  var body: some View {
    ZStack {
      RoundedRectangle(cornerRadius: corner).fill(PM.card)
      if let image {
        Image(uiImage: image).resizable().scaledToFill()
      } else {
        Image(systemName: "music.note").font(.title).foregroundStyle(.secondary)
      }
    }
    .aspectRatio(1, contentMode: .fit)
    .clipShape(RoundedRectangle(cornerRadius: corner))
  }
}

private func timeText(_ seconds: Double) -> String {
  guard seconds.isFinite, seconds > 0 else { return "0:00" }
  let s = Int(seconds)
  return String(format: "%d:%02d", s / 60, s % 60)
}

struct StatusBanner: View {
  @EnvironmentObject private var model: PlayerModel

  var body: some View {
    switch model.status {
    case .error(let message):
      HStack(alignment: .top, spacing: 10) {
        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        Text(message).font(.footnote).frame(maxWidth: .infinity, alignment: .leading)
        Button("Try again") { model.retry() }.font(.footnote.bold())
      }
      .padding(12)
      .background(PM.card, in: RoundedRectangle(cornerRadius: 10))
    case .loading:
      HStack(spacing: 8) {
        ProgressView()
        Text(model.statusTitle ?? "Loading…").font(.footnote).foregroundStyle(.secondary)
      }
    default:
      EmptyView()
    }
  }
}

/// Settings > Subtle animations (on unless turned off).
let subtleAnimationsKey = "pandam.subtleAnimations"
/// The live bands span this many dB from empty to full (SPECTRUM_RANGE_DB).
let eqRangeDB = 36.0

/// A soft wave of the accent color rolling along the bottom of the playing
/// station's row. It moves only while music plays.
struct PlayingWave: View {
  var moving: Bool

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
      let t = context.date.timeIntervalSinceReferenceDate
      Canvas { canvas, size in
        // Two layers drifting at different speeds read as one gentle swell.
        let layers: [(amplitude: Double, cycles: Double, speed: Double, alpha: Double, phase: Double)] = [
          (5, 1.1, 0.18, 0.22, 0),
          (3.5, 1.7, -0.27, 0.14, 1.9),
        ]
        for layer in layers {
          var path = Path()
          let base = size.height * 0.55
          path.move(to: CGPoint(x: 0, y: size.height))
          for x in stride(from: 0.0, through: Double(size.width), by: 2) {
            let angle = x / Double(size.width) * 2 * .pi * layer.cycles
              + t * 2 * .pi * layer.speed + layer.phase
            path.addLine(to: CGPoint(x: x, y: base + sin(angle) * layer.amplitude))
          }
          path.addLine(to: CGPoint(x: size.width, y: size.height))
          path.closeSubpath()
          canvas.fill(path, with: .linearGradient(
            Gradient(colors: [PM.accent.opacity(layer.alpha), PM.accent.opacity(layer.alpha * 0.3)]),
            startPoint: CGPoint(x: 0, y: base - layer.amplitude),
            endPoint: CGPoint(x: 0, y: size.height)))
        }
      }
    }
    .allowsHitTesting(false)
  }
}

/// Settings > Show EQ instead of artwork (off unless turned on).
let eqInsteadOfArtworkKey = "pandam.eqInsteadOfArtwork"

/// Settings > EQ style, for the large equalizer shown instead of artwork.
let eqStyleKey = "pandam.eqStyle"
/// Retro look for the large equalizer: more, narrower, square bars and a
/// jagged line with less smoothing. Off by default.
let eqGranularKey = "pandam.eqGranular"
/// The small equalizer under the song title, shown with the artwork.
let smallEQKey = "pandam.smallEQ"

enum EQStyle: String, CaseIterable, Identifiable {
  case bars, mirrored, wave  // Radial dropped
  var id: String { rawValue }
  var label: String {
    switch self {
    case .bars: return "Bars"
    case .mirrored: return "Mirrored"
    case .wave: return "Wave"
    }
  }
}

/// Shapes the live bands so bars punch up on a beat and drop quickly after.
/// Each band keeps a slow running average; how far the band jumps above it
/// (a kick, a snare) is exaggerated, and steady sound sits lower.
final class SpectrumFollower {
  private(set) var levels: [Double] = []
  private var average: [Double] = []

  /// Calm: slow, smooth motion for when Subtle animations is off.
  /// Headroom: taken off after the beat is exaggerated and before the top is
  /// clamped, so loud peaks drop under the top instead of sitting flat on it.
  func update(_ target: [Double], granular: Bool = false, calm: Bool = false,
              headroom: Double = 0) -> [Double] {
    guard levels.count == target.count else {
      levels = target
      average = target
      return levels
    }
    average = zip(average, target).map { a, b in a + (b - a) * 0.06 }
    // Calm rests lower, so full-sounding music doesn't fill the box, and
    // lets the beat lift the bars from there.
    let rest = calm ? 0.4 : 0.75, punch = calm ? 1.8 : 2.4
    let punched = zip(target, average).map { now, avg in
      min(1, max(0, avg * rest + (now - avg) * punch - headroom))
    }
    // Granular: almost no easing, so the bars twitch like an old hi-fi.
    // Calm: eased at 60 frames a second, about a quarter of a second to rise
    // and a third to fall, so bars drop between beats.
    let rise = calm ? 0.15 : granular ? 1.0 : 0.85
    let fall = calm ? 0.1 : granular ? 0.55 : 0.3
    levels = zip(levels, punched).map { a, b in a + (b - a) * (b > a ? rise : fall) }
    return levels
  }
}

/// Equalizer for the player page. While music plays it shows the real
/// frequencies, lows on the left (see ASSpectrumTap). If no live analysis is
/// available it falls back to a gentle decorative bounce. Paused: everything
/// settles low.
struct EqualizerBars: View {
  var moving: Bool
  var bars = 28
  var spacing: CGFloat = 3
  var style: EQStyle = .bars
  /// Retro look: square bars, straight-segment line, less easing.
  var granular = false
  /// Slow, smooth motion (Subtle animations off).
  var calm = false
  /// Live bands for a number of bars; nil when there are none.
  var spectrum: ((Int) -> [Double]?)? = nil
  @State private var follower = SpectrumFollower()

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 60, paused: !moving)) { context in
      let shown = levels(at: context.date.timeIntervalSinceReferenceDate)
      Canvas { canvas, size in
        if !moving { return drawIdle(canvas, size) }
        switch style {
        case .bars: drawBars(canvas, size, shown, mirrored: false)
        case .mirrored: drawBars(canvas, size, shown, mirrored: true)
        case .wave: drawWave(canvas, size, shown)
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func levels(at t: Double) -> [Double] {
    guard moving else { return Array(repeating: 0.08, count: bars) }
    // Attenuation keeps loud peaks off the top: -15 dB with Subtle
    // animations on, -5 dB when calm (Subtle animations off).
    let cut = (calm ? 5.0 : 15.0) / eqRangeDB
    if let live = spectrum?(bars) {
      return follower.update(live, granular: granular, calm: calm, headroom: cut)
        .map { 0.04 + 0.96 * $0 }
    }
    // No live analysis: each bar bounces on a few slow sines out of step
    // with the others; middle bars run a little taller. Calm runs at half speed.
    let t = calm ? t / 2 : t
    return (0..<bars).map { i in
      let n = Double(i)
      let wobble = 0.45 * sin(t * (2.1 + n.truncatingRemainder(dividingBy: 5) * 0.37) + n * 1.7)
        + 0.35 * sin(t * (3.3 + n.truncatingRemainder(dividingBy: 3) * 0.51) + n * 0.9)
        + 0.20 * sin(t * 5.7 + n * 2.3)
      let centre = 1 - abs(n - Double(bars - 1) / 2) / Double(bars)
      return 0.12 + 0.88 * (0.25 + 0.75 * (wobble + 1) / 2) * (0.55 + 0.45 * centre)
    }
  }

  /// Bars rising from the bottom, or growing both ways from the middle.
  private func drawBars(_ canvas: GraphicsContext, _ size: CGSize,
                        _ levels: [Double], mirrored: Bool) {
    let width = (size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars)
    for (i, level) in levels.enumerated() {
      let x = CGFloat(i) * (width + spacing)
      let height = max(3, size.height * level)
      let y = mirrored ? (size.height - height) / 2 : size.height - height
      let rect = CGRect(x: x, y: y, width: width, height: height)
      let gradient = mirrored
        ? Gradient(colors: [PM.accent.opacity(0.4), PM.accent, PM.accent.opacity(0.4)])
        : Gradient(colors: [PM.accent, PM.accent.opacity(0.35)])
      canvas.fill(Path(roundedRect: rect, cornerRadius: granular ? 1 : min(width / 2, 6)),
                  with: .linearGradient(gradient,
                                        startPoint: CGPoint(x: 0, y: rect.minY),
                                        endPoint: CGPoint(x: 0, y: rect.maxY)))
    }
  }

  /// Nothing playing: a dot at the foot of each bar, a dotted line through
  /// the middle for mirrored, a flat line through the middle for the wave.
  private func drawIdle(_ canvas: GraphicsContext, _ size: CGSize) {
    if style == .wave {
      var line = Path()
      line.move(to: CGPoint(x: 0, y: size.height / 2))
      line.addLine(to: CGPoint(x: size.width, y: size.height / 2))
      canvas.stroke(line, with: .color(PM.accent),
                    style: StrokeStyle(lineWidth: granular ? 2 : 3,
                                       lineCap: granular ? .square : .round))
      return
    }
    let width = (size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars)
    let dot = min(width, 6)
    for i in 0..<bars {
      let centreX = CGFloat(i) * (width + spacing) + width / 2
      let centreY = style == .mirrored ? size.height / 2 : size.height - dot / 2
      let rect = CGRect(x: centreX - dot / 2, y: centreY - dot / 2, width: dot, height: dot)
      canvas.fill(granular ? Path(rect) : Path(ellipseIn: rect), with: .color(PM.accent))
    }
  }

  /// A smooth line through the levels, mirrored about the middle like the
  /// mirrored bars, filled between the two lines.
  private func drawWave(_ canvas: GraphicsContext, _ size: CGSize, _ levels: [Double]) {
    let step = size.width / CGFloat(max(1, levels.count - 1))
    let mid = size.height / 2
    let half = levels.map { max(1.5, size.height * $0 * 0.9 / 2) }
    let top = half.enumerated().map { CGPoint(x: CGFloat($0.offset) * step, y: mid - $0.element) }
    let bottom = half.enumerated().map { CGPoint(x: CGFloat($0.offset) * step, y: mid + $0.element) }
    let upper = trace(top), lower = trace(bottom)
    var area = upper
    trace(Array(bottom.reversed()), onto: &area)
    area.closeSubpath()
    canvas.fill(area, with: .linearGradient(
      Gradient(colors: [PM.accent.opacity(0.1), PM.accent.opacity(0.45), PM.accent.opacity(0.1)]),
      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    let style = granular
      ? StrokeStyle(lineWidth: 2, lineCap: .square, lineJoin: .miter)
      : StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round)
    canvas.stroke(upper, with: .color(PM.accent), style: style)
    canvas.stroke(lower, with: .color(PM.accent), style: style)
  }

  /// A line through the points: straight segments when granular (a jagged,
  /// retro trace), otherwise smooth curves.
  private func trace(_ points: [CGPoint]) -> Path {
    var line = Path()
    line.move(to: points[0])
    trace(points, onto: &line)
    return line
  }

  /// Continues a path through the points, starting with a line to the first.
  private func trace(_ points: [CGPoint], onto line: inout Path) {
    line.addLine(to: points[0])
    for i in 1..<points.count {
      let a = points[i - 1], b = points[i]
      if granular {
        line.addLine(to: b)
      } else {
        line.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
      }
    }
    line.addLine(to: points[points.count - 1])
  }
}

// MARK: - Sign in

struct SignInView: View {
  @EnvironmentObject private var model: PlayerModel
  let message: String?

  @State private var email = UserDefaults.standard.string(forKey: "pandora.username") ?? ""
  @State private var password = ""
  @State private var working = false
  @FocusState private var focus: Field?
  private enum Field { case email, password }

  private var canSignIn: Bool {
    !working && !email.trimmingCharacters(in: .whitespaces).isEmpty && !password.isEmpty
  }

  var body: some View {
    ScrollView {
      VStack(spacing: 18) {
        Image(systemName: "radio.fill")
          .font(.system(size: 52))
          .foregroundStyle(PM.accent)
          .padding(.top, 60)
        Text("Sign in to Pandora").font(.title2.bold())
        Text("PandaM is an unofficial client.\nUse your Pandora account.")
          .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)

        if let message, !message.isEmpty {
          Text(message)
            .font(.footnote).foregroundStyle(.red)
            .multilineTextAlignment(.center)
        }

        VStack(spacing: 10) {
          TextField("Email", text: $email)
            .textContentType(.username)
            .keyboardType(.emailAddress)
            .textInputAutocapitalization(.never)
            .autocorrectionDisabled()
            .focused($focus, equals: .email)
            .submitLabel(.next)
            .onSubmit { focus = .password }
          SecureField("Password", text: $password)
            .textContentType(.password)
            .focused($focus, equals: .password)
            .submitLabel(.go)
            .onSubmit(submit)
        }
        .textFieldStyle(.roundedBorder)

        Button(action: submit) {
          HStack {
            if working { ProgressView().tint(.white) }
            Text(working ? "Signing in…" : "Sign In").bold()
          }
          .frame(maxWidth: .infinity)
          .padding(.vertical, 6)
        }
        .buttonStyle(.borderedProminent)
        .disabled(!canSignIn)
      }
      .padding(.horizontal, 24)
      .frame(maxWidth: 420)
      .frame(maxWidth: .infinity)
    }
    .onChange(of: model.status) { _, status in
      if case .signInNeeded = status { working = false; password = ""; focus = .password }
      if status == .ready { working = false }
      if case .error = status { working = false }
    }
  }

  private func submit() {
    guard canSignIn else { return }
    working = true
    PandaMAppDelegate.shared?.auth?.authenticate(
      withUsername: email.trimmingCharacters(in: .whitespaces), password: password)
  }
}

// MARK: - Stations

struct StationsView: View {
  @EnvironmentObject private var model: PlayerModel
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = false
  /// Switches to the Player tab, so the tab bar shows where you are.
  let showPlayer: () -> Void
  @State private var renaming: PlayerModel.StationInfo?
  @State private var newName = ""
  @State private var deleting: PlayerModel.StationInfo?
  @State private var showNewStation = false

  var body: some View {
    NavigationStack {
      List {
        Section { StatusBanner() }
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

        ForEach(model.stations) { station in
          Button {
            model.play(stationID: station.id)
            showPlayer()
          } label: {
            HStack(spacing: 12) {
              // Pandora names the shuffle station "🔀 Shuffle"; the name drops
              // the emoji so the row has one shuffle icon, this one.
              Image(systemName: station.isShuffle ? "shuffle" : "radio")
                .foregroundStyle(station.id == model.currentStationID ? PM.accent : .white)
                .frame(width: 24)
              Text(station.isShuffle ? shuffleName(station.name) : station.name)
                .foregroundStyle(station.id == model.currentStationID ? PM.accent : .white)
                .lineLimit(2)
              Spacer(minLength: 8)
              if station.id == model.currentStationID {
                Image(systemName: model.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                  .foregroundStyle(PM.accent)
              }
            }
          }
          .listRowBackground(
            ZStack {
              Color(.secondarySystemGroupedBackground)
              if subtleAnimations && station.id == model.currentStationID {
                PlayingWave(moving: model.isPlaying)
              }
            })
          .swipeActions {
            Button(role: .destructive) { deleting = station } label: {
              Label("Delete", systemImage: "trash")
            }
            if station.canRename {
              Button { newName = station.name; renaming = station } label: {
                Label("Rename", systemImage: "pencil")
              }.tint(.gray)
            }
          }
        }
      }
      .listStyle(.insetGrouped)
      .scrollContentBackground(.hidden)
      .background(PM.background)
      .navigationTitle("Stations")
      .refreshable { PandaMAppDelegate.shared?.stations?.refreshList(nil) }
      .toolbar {
        ToolbarItem(placement: .topBarLeading) {
          Menu {
            Picker("Sort", selection: Binding(
              get: { model.sortOrder }, set: { model.sort(by: $0) })) {
              ForEach(PlayerModel.SortOrder.allCases, id: \.self) { Text($0.label).tag($0) }
            }
          } label: { Image(systemName: "arrow.up.arrow.down") }
        }
        ToolbarItem(placement: .topBarTrailing) {
          Button { showNewStation = true } label: { Image(systemName: "plus") }
        }
      }
      .alert("Rename station", isPresented: Binding(
        get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
        TextField("Name", text: $newName)
        Button("Cancel", role: .cancel) {}
        Button("Rename") {
          if let s = renaming { model.rename(stationID: s.id, to: newName) }
        }
      }
      .confirmationDialog(
        "Delete \(deleting?.name ?? "station")?", isPresented: Binding(
          get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
        titleVisibility: .visible) {
        Button("Delete", role: .destructive) {
          if let s = deleting { model.delete(stationID: s.id) }
        }
      } message: {
        Text("This removes the station from your account.")
      }
      .sheet(isPresented: $showNewStation) { NewStationView() }
    }
  }
}

/// The shuffle station's name without the 🔀 Pandora puts in front of it.
private func shuffleName(_ name: String) -> String {
  let trimmed = name.replacingOccurrences(of: "🔀", with: "")
    .trimmingCharacters(in: .whitespaces)
  return trimmed.isEmpty ? "Shuffle" : trimmed
}

struct NewStationView: View {
  @EnvironmentObject private var model: PlayerModel
  @Environment(\.dismiss) private var dismiss
  @State private var query = ""

  var body: some View {
    NavigationStack {
      List {
        if model.isSearching {
          HStack { ProgressView(); Text("Searching…").foregroundStyle(.secondary) }
        }
        ForEach(model.searchResults) { result in
          Button {
            model.createStation(from: result)
            dismiss()
          } label: {
            Label(result.name, systemImage: result.isArtist ? "person" : "music.note")
              .foregroundStyle(.primary)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(PM.background)
      .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always),
                  prompt: "Artist or song")
      .onSubmit(of: .search) { model.search(query) }
      .navigationTitle("New Station")
      .navigationBarTitleDisplayMode(.inline)
      .toolbar {
        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
      }
    }
  }
}

/// The artwork, or the large equalizer in its place, with the equalizer menu
/// behind a tap on the card itself (no corner button). Equatable so the
/// progress timer's redraws leave an open menu alone.
struct NowPlayingCard: View, Equatable {
  let isPlaying: Bool
  let artwork: UIImage?
  /// Read live by the equalizer; always the model's, so not compared.
  let spectrum: (Int) -> [Double]?
  @AppStorage(eqInsteadOfArtworkKey) private var eqInsteadOfArtwork = false
  @AppStorage(eqStyleKey) private var eqStyle: EQStyle = .mirrored
  @AppStorage(eqGranularKey) private var eqGranular = true
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = false
  @AppStorage(smallEQKey) private var smallEQ = true

  static func == (a: Self, b: Self) -> Bool {
    a.isPlaying == b.isPlaying && a.artwork === b.artwork
  }

  /// One menu for both taps: the style and Granular EQ apply to
  /// whichever equalizer is showing, small or large; the last item swaps
  /// between the artwork and the large equalizer.
  @ViewBuilder private var eqMenuItems: some View {
    Picker("Equalizer animations", selection: $eqStyle) {
      ForEach(EQStyle.allCases) { style in
        Text(style.label).tag(style)
      }
    }
    .pickerStyle(.inline)
    Divider()
    Toggle("Granular EQ", isOn: $eqGranular)
    // The small equalizer only shows beside the artwork.
    if !eqInsteadOfArtwork {
      Toggle("Small EQ", isOn: $smallEQ)
    }
    Divider()
    if eqInsteadOfArtwork {
      Button {
        eqInsteadOfArtwork = false
      } label: {
        Label("Show artwork", systemImage: "photo")
      }
    } else {
      Button {
        eqInsteadOfArtwork = true
      } label: {
        Label("Show equalizer", systemImage: "chart.bar.fill")
      }
    }
  }

  var body: some View {
    Group {
      if eqInsteadOfArtwork {
        // A large equalizer on a card the size of the artwork; tap it
        // for its options.
        Menu {
          eqMenuItems
        } label: {
          RoundedRectangle(cornerRadius: 14)
            .fill(PM.card)
            .overlay {
              EqualizerBars(moving: isPlaying,
                            bars: eqGranular ? 80 : 16,
                            spacing: eqGranular ? 1 : 6,
                            style: eqStyle, granular: eqGranular,
                            calm: !subtleAnimations,
                            spectrum: spectrum)
                .padding(22)
            }
            .aspectRatio(1, contentMode: .fit)
            .contentShape(RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Equalizer")
        .accessibilityHint("Shows equalizer options")
      } else {
        // Tap the artwork for the equalizer menu.
        Menu {
          eqMenuItems
        } label: {
          ArtworkView(image: artwork, corner: 14)
        }
        .buttonStyle(.plain)
        .accessibilityHint("Shows equalizer animations")
      }
    }
  }
}

// MARK: - Now playing

struct NowPlayingView: View {
  @EnvironmentObject private var model: PlayerModel
  @AppStorage(smallEQKey) private var smallEQ = true
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = false
  @AppStorage(eqInsteadOfArtworkKey) private var eqInsteadOfArtwork = false
  @AppStorage(eqStyleKey) private var eqStyle: EQStyle = .mirrored
  @AppStorage(eqGranularKey) private var eqGranular = true

  var body: some View {
    // Everything fits on one screen: the artwork gives up space first, so
    // long titles never push the controls under the tab bar.
    VStack(spacing: 18) {
        // Its own equatable view: the progress timer redraws this screen
        // twice a second, and an open menu rebuilt each time pulses.
        NowPlayingCard(isPlaying: model.isPlaying, artwork: model.artwork,
                       spectrum: model.spectrum(bands:))
          .equatable()
          .frame(maxWidth: 360, maxHeight: 360)
          .shadow(radius: 20)
          // Pulled up under the station name (gap 70% smaller).
          .padding(.top, -8)
          .layoutPriority(-1)

        VStack(spacing: 4) {
          Text(model.track?.title ?? "Nothing playing")
            .font(.title3.bold())
            .lineLimit(3)
            .minimumScaleFactor(0.8)
          Text(model.track?.artist ?? "")
            .foregroundStyle(.secondary)
            .lineLimit(2)
            .minimumScaleFactor(0.8)
          Text(model.track?.album ?? "")
            .font(.footnote).foregroundStyle(.tertiary)
            .lineLimit(2)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)

        if smallEQ && !eqInsteadOfArtwork && model.track != nil {
          EqualizerBars(moving: model.isPlaying,
                        bars: eqGranular ? 96 : 28,
                        spacing: eqGranular ? 0.75 : 3,
                        style: eqStyle, granular: eqGranular,
                        calm: !subtleAnimations,
                        spectrum: model.spectrum(bands:))
            .frame(height: 32)
        }

        VStack(spacing: 4) {
          ProgressView(value: min(model.elapsed, max(model.duration, 1)),
                       total: max(model.duration, 1))
          HStack {
            Text(timeText(model.elapsed))
            Spacer()
            Text(timeText(model.duration))
          }
          .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
        }

        HStack(spacing: 0) {
          control("hand.thumbsdown\(model.track?.rating == .disliked ? ".fill" : "")") {
            model.dislike()
          }
          control(model.isPlaying ? "pause.circle.fill" : "play.circle.fill", size: 64) {
            model.playPause()
          }
          .tint(PM.accent)  // Play/Pause stays blue
          control("forward.fill") { model.next() }
          control("hand.thumbsup\(model.track?.rating == .liked ? ".fill" : "")") {
            model.like()
          }
        }
        .tint(.white)

        StatusBanner()

        HStack(spacing: 24) {
          Button { model.tired() } label: { Label("Tired of song", systemImage: "moon.zzz") }
          if !model.modes.isEmpty {
            Menu {
              ForEach(model.modes) { mode in
                Button {
                  model.setMode(mode.id)
                } label: {
                  if mode.id == model.currentModeID {
                    Label(mode.name, systemImage: "checkmark")
                  } else {
                    Text(mode.name)
                  }
                }
              }
            } label: {
              Label(model.currentModeName ?? "Mode", systemImage: "dial.medium")
            }
          }
        }
        .font(.footnote)
        .tint(.white)
        // Clear of the fade above the tab bar (stopsAboveTabBar).
        .padding(.bottom, 50)
    }
    .padding(.horizontal, 28)
    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    .background(PM.background.ignoresSafeArea())
  }

  private func control(_ symbol: String, size: CGFloat = 26,
                       action: @escaping () -> Void) -> some View {
    Button(action: action) {
      Image(systemName: symbol).font(.system(size: size))
    }
    .frame(maxWidth: .infinity, minHeight: 70)
    .disabled(model.track == nil)
  }
}

// MARK: - History

struct HistoryView: View {
  @EnvironmentObject private var model: PlayerModel

  var body: some View {
    NavigationStack {
      List {
        if model.recentlyPlayed.isEmpty {
          Text("Songs you play show up here.").foregroundStyle(.secondary)
        }
        ForEach(model.recentlyPlayed) { track in
          VStack(alignment: .leading, spacing: 2) {
            Text(track.title).lineLimit(1)
            Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          .swipeActions(edge: .leading) {
            Button { model.rate(historyTrack: track, liked: true) } label: {
              Label("Like", systemImage: "hand.thumbsup")
            }.tint(.green)
          }
          .swipeActions(edge: .trailing) {
            Button { model.rate(historyTrack: track, liked: false) } label: {
              Label("Dislike", systemImage: "hand.thumbsdown")
            }.tint(.red)
          }
        }
      }
      .scrollContentBackground(.hidden)
      .background(PM.background)
      .navigationTitle("History")
    }
  }
}

// MARK: - Settings

struct SettingsView: View {
  @EnvironmentObject private var model: PlayerModel
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = false
  @AppStorage("audioQuality") private var quality = 1
  @State private var confirmSignOut = false

  var body: some View {
    NavigationStack {
      Form {
        Section("Account") {
          LabeledContent("Signed in as",
                         value: UserDefaults.standard.string(forKey: "pandora.username") ?? "—")
          Button("Sign Out", role: .destructive) { confirmSignOut = true }
        }
        Section {
          Picker("Audio quality", selection: $quality) {
            Text("High").tag(0)
            Text("Medium").tag(1)
            Text("Low").tag(2)
          }
        } footer: {
          Text("Audio quality applies from the next song.")
        }
        Section {
          // Stored as the old Subtle animations switch: Lively is on.
          Picker("Animations", selection: $subtleAnimations) {
            Text("Lively").tag(true)
            Text("Calm").tag(false)
          }
        } footer: {
          Text("Lively: a gentle wave behind the playing station and lively equalizers. Calm: no station wave, and the equalizers move slowly. Tap the artwork to show the large equalizer.")
        }
        Section("Stations") {
          Picker("Sort", selection: Binding(
            get: { model.sortOrder }, set: { model.sort(by: $0) })) {
            ForEach(PlayerModel.SortOrder.allCases, id: \.self) { Text($0.label).tag($0) }
          }
        }
        Section {
          LabeledContent("Version",
                         value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        }
      }
      .scrollContentBackground(.hidden)
      .background(PM.background)
      .navigationTitle("Settings")
      .confirmationDialog("Sign out?", isPresented: $confirmSignOut,
                          titleVisibility: .visible) {
        Button("Sign Out", role: .destructive) {
          PandaMAppDelegate.shared?.auth?.logout(UIApplication.shared)
        }
      }
    }
  }
}
