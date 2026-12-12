//
//  Screens.swift
//
//  The iOS screens: sign-in, stations, now playing, history, settings.
//

import SwiftUI

// MARK: - Shared pieces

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
          Button { model.play(stationID: station.id) } label: {
            HStack(spacing: 12) {
              Image(systemName: station.isShuffle ? "shuffle" : "radio")
                .foregroundStyle(station.id == model.currentStationID ? PM.accent : .secondary)
                .frame(width: 24)
              Text(station.name)
                .foregroundStyle(.primary)
                .lineLimit(2)
              Spacer(minLength: 8)
              if station.id == model.currentStationID {
                Image(systemName: model.isPlaying ? "speaker.wave.2.fill" : "pause.fill")
                  .foregroundStyle(PM.accent)
              }
            }
          }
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
        Text("This removes the station from your Pandora account.")
      }
      .sheet(isPresented: $showNewStation) { NewStationView() }
    }
  }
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

// MARK: - Mini player and now playing

struct MiniPlayer: View {
  @EnvironmentObject private var model: PlayerModel
  let open: () -> Void

  var body: some View {
    HStack(spacing: 12) {
      Button(action: open) {
        HStack(spacing: 12) {
          ArtworkView(image: model.artwork, corner: 6).frame(width: 44, height: 44)
          VStack(alignment: .leading, spacing: 2) {
            Text(model.track?.title ?? "").font(.subheadline.bold()).lineLimit(1)
            Text(model.track?.artist ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(1)
          }
          Spacer(minLength: 0)
        }
        .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      Button { model.playPause() } label: {
        Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").font(.title3)
      }
      .frame(width: 40, height: 40)
      Button { model.next() } label: { Image(systemName: "forward.fill").font(.title3) }
        .frame(width: 40, height: 40)
    }
    .foregroundStyle(.primary)
    .padding(.horizontal, 12)
    .padding(.vertical, 8)
    .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14))
    .padding(.horizontal, 8)
    .padding(.bottom, 4)
  }
}

struct NowPlayingView: View {
  @EnvironmentObject private var model: PlayerModel

  var body: some View {
    ScrollView {
      VStack(spacing: 22) {
        ArtworkView(image: model.artwork, corner: 14)
          .frame(maxWidth: 360)
          .shadow(radius: 20)
          .padding(.top, 30)

        VStack(spacing: 4) {
          Text(model.track?.title ?? "Nothing playing")
            .font(.title3.bold()).multilineTextAlignment(.center)
          Text(model.track?.artist ?? "").foregroundStyle(.secondary)
          Text(model.track?.album ?? "").font(.footnote).foregroundStyle(.tertiary)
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

        if model.track?.titleURL != nil {
          Button("Open in Pandora") { model.openSongInPandora() }.font(.footnote)
        }
      }
      .padding(.horizontal, 28)
      .padding(.bottom, 30)
    }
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
            if track.titleURL != nil {
              Button { model.openInPandora(track) } label: {
                Label("Pandora", systemImage: "safari")
              }
            }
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
        Section("Stations") {
          Picker("Sort", selection: Binding(
            get: { model.sortOrder }, set: { model.sort(by: $0) })) {
            ForEach(PlayerModel.SortOrder.allCases, id: \.self) { Text($0.label).tag($0) }
          }
        }
        Section {
          LabeledContent("Version",
                         value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")
        } footer: {
          Text("PandaM is unofficial and not affiliated with Pandora.")
        }
      }
      .scrollContentBackground(.hidden)
      .background(PM.background)
      .navigationTitle("Settings")
      .confirmationDialog("Sign out of Pandora?", isPresented: $confirmSignOut,
                          titleVisibility: .visible) {
        Button("Sign Out", role: .destructive) {
          PandaMAppDelegate.shared?.auth?.logout(UIApplication.shared)
        }
      }
    }
  }
}
