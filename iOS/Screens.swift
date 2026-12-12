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

/// Animated equalizer bars for the player page. It is decoration: the bars
/// dance while music plays and settle low when paused; they do not follow
/// the actual sound.
struct EqualizerBars: View {
  var moving: Bool
  var bars = 28

  var body: some View {
    TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { context in
      let t = context.date.timeIntervalSinceReferenceDate
      Canvas { canvas, size in
        let gap: CGFloat = 3
        let width = (size.width - gap * CGFloat(bars - 1)) / CGFloat(bars)
        for i in 0..<bars {
          let n = Double(i)
          // A few slow sines per bar, out of step with each other, give an
          // irregular but smooth bounce; middle bars run a little taller.
          let wave = 0.45 * sin(t * (2.1 + n.truncatingRemainder(dividingBy: 5) * 0.37) + n * 1.7)
            + 0.35 * sin(t * (3.3 + n.truncatingRemainder(dividingBy: 3) * 0.51) + n * 0.9)
            + 0.20 * sin(t * 5.7 + n * 2.3)
          let centre = 1 - abs(n - Double(bars - 1) / 2) / Double(bars)
          let level = moving ? (0.25 + 0.75 * (wave + 1) / 2) * (0.55 + 0.45 * centre) : 0.12
          let height = max(3, size.height * level)
          let rect = CGRect(x: CGFloat(i) * (width + gap), y: size.height - height,
                            width: width, height: height)
          canvas.fill(Path(roundedRect: rect, cornerRadius: width / 2),
                      with: .linearGradient(
                        Gradient(colors: [PM.accent, PM.accent.opacity(0.35)]),
                        startPoint: CGPoint(x: 0, y: size.height - height),
                        endPoint: CGPoint(x: 0, y: size.height)))
        }
      }
    }
    .allowsHitTesting(false)
    .accessibilityHidden(true)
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

  var body: some View {
    // Everything fits on one screen: the artwork gives up space first, so
    // long titles never push the controls under the tab bar.
    VStack(spacing: 18) {
        ArtworkView(image: model.artwork, corner: 14)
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

        if subtleAnimations && model.track != nil {
          EqualizerBars(moving: model.isPlaying)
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
          control("forward.fill") { model.next() }
          control("hand.thumbsup\(model.track?.rating == .liked ? ".fill" : "")") {
            model.like()
          }
        }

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
        } footer: {
          Text("A gentle wave behind the playing station and an equalizer on the player page.")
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
