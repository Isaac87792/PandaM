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

enum EQStyle: String, CaseIterable, Identifiable {
  case bars, mirrored, radial, wave
  var id: String { rawValue }
  var label: String {
    switch self {
    case .bars: return "Bars"
    case .mirrored: return "Mirrored"
    case .radial: return "Radial"
    case .wave: return "Wave"
    }
  }
}

/// Live bands for the equalizer: music and estimated vocals, each 0 to 1.
typealias Spectrum = (music: [Double], vocals: [Double])

/// Smooths the bands so bars jump up on a beat and fall back gently.
final class SpectrumFollower {
  private(set) var music: [Double] = []
  private(set) var vocals: [Double] = []

  func update(_ target: Spectrum) -> Spectrum {
    music = follow(music, target.music)
    vocals = follow(vocals, target.vocals)
    return (music, vocals)
  }

  private func follow(_ now: [Double], _ target: [Double]) -> [Double] {
    guard now.count == target.count else { return target }
    return zip(now, target).map { a, b in a + (b - a) * (b > a ? 0.55 : 0.18) }
  }
}

/// Equalizer for the player page. While music plays it shows the real
/// frequencies (lows on the left) and, in white, an estimate of the vocals
/// (see ASSpectrumTap). If no live analysis is available it falls back to a
/// gentle decorative bounce. Paused: everything settles low.
struct EqualizerBars: View {
  var moving: Bool
  var bars = 28
  var spacing: CGFloat = 3
  var style: EQStyle = .bars
  /// Live bands for a number of bars; nil when there are none.
  var spectrum: ((Int) -> Spectrum?)? = nil
  @State private var follower = SpectrumFollower()

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
      let t = context.date.timeIntervalSinceReferenceDate
      let shown = levels(at: t)
      Canvas { canvas, size in
        switch style {
        case .bars: drawBars(canvas, size, shown.music, shown.vocals)
        case .mirrored: drawMirrored(canvas, size, shown.music, shown.vocals)
        case .radial: drawRadial(canvas, size, shown.music, shown.vocals)
        case .wave: drawWave(canvas, size, shown.music, shown.vocals)
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
  }

  private func levels(at t: Double) -> Spectrum {
    guard moving else {
      return (Array(repeating: 0.08, count: bars), Array(repeating: 0, count: bars))
    }
    if let live = spectrum?(bars) {
      let smooth = follower.update(live)
      return (smooth.music.map { 0.04 + 0.96 * $0 }, smooth.vocals)
    }
    // No live analysis: each bar bounces on a few slow sines out of step
    // with the others; middle bars run a little taller.
    let music: [Double] = (0..<bars).map { i in
      let n = Double(i)
      let wobble = 0.45 * sin(t * (2.1 + n.truncatingRemainder(dividingBy: 5) * 0.37) + n * 1.7)
        + 0.35 * sin(t * (3.3 + n.truncatingRemainder(dividingBy: 3) * 0.51) + n * 0.9)
        + 0.20 * sin(t * 5.7 + n * 2.3)
      let centre = 1 - abs(n - Double(bars - 1) / 2) / Double(bars)
      return 0.12 + 0.88 * (0.25 + 0.75 * (wobble + 1) / 2) * (0.55 + 0.45 * centre)
    }
    return (music, Array(repeating: 0, count: bars))
  }

  private var vocalColor: Color { .white }

  private func slotWidth(_ size: CGSize) -> CGFloat {
    (size.width - spacing * CGFloat(bars - 1)) / CGFloat(bars)
  }

  /// Music bars rise from the bottom; vocals are thinner white bars in front.
  private func drawBars(_ canvas: GraphicsContext, _ size: CGSize,
                        _ music: [Double], _ vocals: [Double]) {
    let width = slotWidth(size)
    for (i, level) in music.enumerated() {
      let x = CGFloat(i) * (width + spacing)
      let height = max(3, size.height * level)
      let rect = CGRect(x: x, y: size.height - height, width: width, height: height)
      canvas.fill(Path(roundedRect: rect, cornerRadius: min(width / 2, 6)),
                  with: .linearGradient(Gradient(colors: [PM.accent, PM.accent.opacity(0.35)]),
                                        startPoint: CGPoint(x: 0, y: rect.minY),
                                        endPoint: CGPoint(x: 0, y: size.height)))
      let vocal = vocals[i]
      if vocal > 0.02 {
        let vWidth = max(2, width * 0.45)
        let vHeight = size.height * vocal
        let vRect = CGRect(x: x + (width - vWidth) / 2, y: size.height - vHeight,
                           width: vWidth, height: vHeight)
        canvas.fill(Path(roundedRect: vRect, cornerRadius: vWidth / 2),
                    with: .color(vocalColor.opacity(0.85)))
      }
    }
  }

  /// Music grows up from the middle line, vocals grow down from it.
  private func drawMirrored(_ canvas: GraphicsContext, _ size: CGSize,
                            _ music: [Double], _ vocals: [Double]) {
    let width = slotWidth(size)
    let middle = size.height / 2
    for (i, level) in music.enumerated() {
      let x = CGFloat(i) * (width + spacing)
      let up = max(2, middle * level)
      canvas.fill(Path(roundedRect: CGRect(x: x, y: middle - up, width: width, height: up),
                       cornerRadius: min(width / 2, 6)),
                  with: .linearGradient(Gradient(colors: [PM.accent, PM.accent.opacity(0.4)]),
                                        startPoint: CGPoint(x: 0, y: middle - up),
                                        endPoint: CGPoint(x: 0, y: middle)))
      let down = max(2, middle * vocals[i])
      canvas.fill(Path(roundedRect: CGRect(x: x, y: middle + 2, width: width, height: down),
                       cornerRadius: min(width / 2, 6)),
                  with: .linearGradient(Gradient(colors: [vocalColor.opacity(0.85), vocalColor.opacity(0.2)]),
                                        startPoint: CGPoint(x: 0, y: middle),
                                        endPoint: CGPoint(x: 0, y: middle + down)))
    }
  }

  /// Music points out from a circle; vocals point in from it, in white.
  private func drawRadial(_ canvas: GraphicsContext, _ size: CGSize,
                          _ music: [Double], _ vocals: [Double]) {
    let centre = CGPoint(x: size.width / 2, y: size.height / 2)
    let radius = min(size.width, size.height) * 0.26
    let room = min(size.width, size.height) / 2 - radius
    let count = music.count * 2  // left and right halves mirror each other
    let width = max(3, 2 * .pi * radius / CGFloat(count) * 0.55)
    func point(_ angle: Double, _ r: CGFloat) -> CGPoint {
      CGPoint(x: centre.x + cos(angle) * r, y: centre.y + sin(angle) * r)
    }
    for k in 0..<count {
      let i = k < music.count ? k : count - 1 - k
      let angle = Double(k) / Double(count) * 2 * .pi - .pi / 2
      var out = Path()
      out.move(to: point(angle, radius))
      out.addLine(to: point(angle, radius + max(4, room * music[i])))
      canvas.stroke(out, with: .color(PM.accent.opacity(0.5 + 0.5 * music[i])),
                    style: StrokeStyle(lineWidth: width, lineCap: .round))
      if vocals[i] > 0.02 {
        var inward = Path()
        inward.move(to: point(angle, radius - 6))
        inward.addLine(to: point(angle, radius - 6 - radius * 0.7 * vocals[i]))
        canvas.stroke(inward, with: .color(vocalColor.opacity(0.4 + 0.5 * vocals[i])),
                      style: StrokeStyle(lineWidth: width * 0.7, lineCap: .round))
      }
    }
  }

  /// Music as a blue line filled below; vocals as a white line over it.
  private func drawWave(_ canvas: GraphicsContext, _ size: CGSize,
                        _ music: [Double], _ vocals: [Double]) {
    func curve(_ values: [Double]) -> Path {
      let step = size.width / CGFloat(max(1, values.count - 1))
      let points = values.enumerated().map {
        CGPoint(x: CGFloat($0.offset) * step, y: size.height * (1 - $0.element * 0.9))
      }
      var line = Path()
      line.move(to: points[0])
      for i in 1..<points.count {
        let a = points[i - 1], b = points[i]
        line.addQuadCurve(to: CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2), control: a)
      }
      line.addLine(to: points[points.count - 1])
      return line
    }
    let musicLine = curve(music)
    var area = musicLine
    area.addLine(to: CGPoint(x: size.width, y: size.height))
    area.addLine(to: CGPoint(x: 0, y: size.height))
    area.closeSubpath()
    canvas.fill(area, with: .linearGradient(
      Gradient(colors: [PM.accent.opacity(0.35), PM.accent.opacity(0)]),
      startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
    canvas.stroke(musicLine, with: .color(PM.accent),
                  style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
    if vocals.contains(where: { $0 > 0.02 }) {
      canvas.stroke(curve(vocals), with: .color(vocalColor.opacity(0.85)),
                    style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
    }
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
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = true
  /// Owned by RootView so the Stations tab button can return to the list.
  @Binding var path: [StationsPage]
  @State private var renaming: PlayerModel.StationInfo?
  @State private var newName = ""
  @State private var deleting: PlayerModel.StationInfo?
  @State private var showNewStation = false

  var body: some View {
    NavigationStack(path: $path) {
      List {
        Section { StatusBanner() }
          .listRowBackground(Color.clear)
          .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))

        ForEach(model.stations) { station in
          Button {
            model.play(stationID: station.id)
            path = [.playing]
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
      .navigationDestination(for: StationsPage.self) { _ in
        NowPlayingView()
          .navigationTitle(model.stations.first { $0.id == model.currentStationID }?.name ?? "")
          .navigationBarTitleDisplayMode(.inline)
      }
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

// MARK: - Now playing

struct NowPlayingView: View {
  @EnvironmentObject private var model: PlayerModel
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = true
  @AppStorage(eqInsteadOfArtworkKey) private var eqInsteadOfArtwork = false
  @AppStorage(eqStyleKey) private var eqStyle: EQStyle = .bars

  /// Small button in the EQ card's corner: change the EQ style here, or go
  /// back to the artwork, without a trip to Settings (Isaac).
  private var eqOptionsButton: some View {
    Menu {
      Picker("EQ style", selection: $eqStyle) {
        ForEach(EQStyle.allCases) { style in
          Text(style.label).tag(style)
        }
      }
      .pickerStyle(.inline)
      Divider()
      Button {
        eqInsteadOfArtwork = false
      } label: {
        Label("Show artwork", systemImage: "photo")
      }
    } label: {
      Image(systemName: "slider.horizontal.3")
        .font(.system(size: 14, weight: .semibold))
        .foregroundStyle(.white.opacity(0.8))
        .frame(width: 30, height: 30)
        .background(.white.opacity(0.1), in: Circle())
        .frame(width: 44, height: 44)  // easy to hit
        .contentShape(Rectangle())
    }
    .padding(6)
    .accessibilityLabel("EQ options")
  }

  var body: some View {
    // Everything fits on one screen: the artwork gives up space first, so
    // long titles never push the controls under the tab bar.
    VStack(spacing: 18) {
        Group {
          if eqInsteadOfArtwork {
            // A large equalizer on a card the size of the artwork.
            RoundedRectangle(cornerRadius: 14)
              .fill(PM.card)
              .overlay {
                EqualizerBars(moving: model.isPlaying, bars: 16, spacing: 6,
                              style: eqStyle, spectrum: model.spectrum(bands:))
                  .padding(22)
              }
              .overlay(alignment: .topTrailing) { eqOptionsButton }
              .aspectRatio(1, contentMode: .fit)
          } else {
            // Tap the artwork to switch to an equalizer animation (Isaac).
            Menu {
              Section("Equalizer animations") {
                ForEach(EQStyle.allCases) { style in
                  Button(style.label) {
                    eqStyle = style
                    eqInsteadOfArtwork = true
                  }
                }
              }
            } label: {
              ArtworkView(image: model.artwork, corner: 14)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Shows equalizer animations")
          }
        }
          .frame(maxWidth: 360, maxHeight: 360)
          .shadow(radius: 20)
          // Pulled up under the station name (Isaac: gap 70% smaller).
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

        if subtleAnimations && !eqInsteadOfArtwork && model.track != nil {
          EqualizerBars(moving: model.isPlaying, spectrum: model.spectrum(bands:))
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
          .tint(PM.accent)  // Play/Pause stays blue (Isaac)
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
  @AppStorage(subtleAnimationsKey) private var subtleAnimations = true
  @AppStorage(eqInsteadOfArtworkKey) private var eqInsteadOfArtwork = false
  @AppStorage(eqStyleKey) private var eqStyle: EQStyle = .bars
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
          Text("Applies from the next song.")
        }
        Section {
          Toggle("Subtle animations", isOn: $subtleAnimations)
          Toggle("Show EQ instead of artwork", isOn: $eqInsteadOfArtwork)
          if eqInsteadOfArtwork {
            Picker("EQ style", selection: $eqStyle) {
              ForEach(EQStyle.allCases) { Text($0.label).tag($0) }
            }
          }
        } footer: {
          Text("Subtle animations: a gentle wave behind the playing station and an equalizer on the player page. The equalizer follows the music; white shows an estimate of the vocals.")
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
