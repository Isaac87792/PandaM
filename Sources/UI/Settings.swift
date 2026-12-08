//
//  Settings.swift
//  PandaM
//
//  The Settings window (mockup v10, part 4): opened from the cog, ⌘, or the
//  menu bar panel. It reads and writes the same saved settings as the old
//  Preferences window, so nothing resets, and tells the app about changes
//  that need more than a saved value (Dock icon, proxy, sign-out).
//

import AppKit
import Combine
import ServiceManagement
import SwiftUI

enum SettingsSection: String, CaseIterable, Identifiable {
  case general = "General", account = "Account", playback = "Playback",
       notifications = "Notifications", lastfm = "Last.fm", network = "Network"
  var id: String { rawValue }
  var symbol: String {
    switch self {
    case .general: return "gearshape"
    case .account: return "person.crop.circle"
    case .playback: return "play.circle"
    case .notifications: return "bell.badge"
    case .lastfm: return "dot.radiowaves.left.and.right"
    case .network: return "network"
    }
  }
}

/// Where Settings opens, so other windows can ask for a section.
@MainActor
final class SettingsNavigation: ObservableObject {
  @Published var section: SettingsSection = .general
}

struct SettingsView: View {
  @ObservedObject var model: PlayerModel
  @ObservedObject var nav: SettingsNavigation

  var body: some View {
    HStack(spacing: 0) {
      List(SettingsSection.allCases, selection: Binding(
        get: { nav.section }, set: { if let s = $0 { nav.section = s } })) { section in
        Label(section.rawValue, systemImage: section.symbol).tag(section)
      }
      .listStyle(.sidebar)
      .frame(width: 170)

      Divider()

      Group {
        switch nav.section {
        case .general: GeneralSettings()
        case .account: AccountSettings(model: model)
        case .playback: PlaybackSettings()
        case .notifications: NotificationSettings()
        case .lastfm: LastFMSettings()
        case .network: NetworkSettings()
        }
      }
      .formStyle(.grouped)
      .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    .frame(width: 640, height: 460)
  }
}

private var appDelegate: PandaMAppDelegate? { NSApp.delegate as? PandaMAppDelegate }

// MARK: General

private struct GeneralSettings: View {
  @AppStorage(WindowManager.launchViewKey) private var launchView = "compact"
  @AppStorage("statusBarIcon") private var menuBarOnly = false
  @AppStorage("pandam.menuBarIcon") private var menuBarIcon = true
  @AppStorage("statusBarShowSongTitle") private var showSongTitle = false
  @AppStorage("alwaysOnTop") private var alwaysOnTop = false
  @AppStorage("pauseOnScreenLock") private var pauseOnLock = false
  @AppStorage("playOnScreenUnlock") private var playOnUnlock = false
  @State private var openAtLogin = SMAppService.mainApp.status == .enabled
  @State private var loginError: String?

  private enum IconStyle: String { case hidden, icon, iconTitle }

  var body: some View {
    Form {
      Section {
        Picker(selection: $launchView) {
          Text("Compact player").tag("compact")
          Text("Expanded window").tag("expanded")
          Text("Menu bar only").tag("menubar")
          Text("Last used").tag("last")
        } label: {
          Text("Open PandaM in")
          Text("What you see when PandaM launches")
        }

        Picker(selection: Binding(
          get: { menuBarOnly },
          set: { hide in
            menuBarOnly = hide
            if hide { menuBarIcon = true; MenuBarController.shared.setVisible(true) }
            appDelegate?.updateStatusItemVisibility(self)
          })) {
          Text("Show in Dock").tag(false)
          Text("Menu bar only").tag(true)
        } label: {
          Text("Dock icon")
          Text("Menu bar only hides it from the Dock")
        }

        Picker("Menu bar icon", selection: Binding(
          get: { !menuBarIcon ? IconStyle.hidden : (showSongTitle ? .iconTitle : .icon) },
          set: { style in
            menuBarIcon = style != .hidden
            showSongTitle = style == .iconTitle
            MenuBarController.shared.setVisible(menuBarIcon)
            MenuBarController.shared.refreshButton()
          })) {
          Text("Icon").tag(IconStyle.icon)
          Text("Icon + song title").tag(IconStyle.iconTitle)
          Text("Hidden").tag(IconStyle.hidden).disabled(menuBarOnly)
        }

        Toggle("Keep the player on top", isOn: Binding(
          get: { alwaysOnTop },
          set: { alwaysOnTop = $0; appDelegate?.updateAlwaysOnTop(nil) }))

        Toggle(isOn: Binding(get: { openAtLogin }, set: setOpenAtLogin)) {
          Text("Open at login")
          if let loginError { Text(loginError).foregroundStyle(PM.dislike) }
        }
      }
      Section {
        Toggle("Pause when the screen locks", isOn: $pauseOnLock)
        Toggle("Resume when unlocked", isOn: $playOnUnlock)
      }
    }
  }

  private func setOpenAtLogin(_ on: Bool) {
    do {
      if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
      loginError = nil
    } catch {
      loginError = "macOS didn't allow it: \(error.localizedDescription)"
    }
    openAtLogin = SMAppService.mainApp.status == .enabled
  }
}

// MARK: Account

private struct AccountSettings: View {
  @ObservedObject var model: PlayerModel
  @AppStorage("audioQuality") private var quality = 1
  @State private var confirmSignOut = false

  var body: some View {
    Form {
      Section {
        LabeledContent {
          Button("Sign out", role: .destructive) { confirmSignOut = true }
            .disabled(!model.isSignedIn)
        } label: {
          Text(model.isSignedIn ? "Signed in to Pandora" : "Not signed in")
          if let user = UserDefaults.standard.string(forKey: "pandora.username"), !user.isEmpty {
            Text(user)
          }
        }
        LabeledContent("Subscription") {
          Text(subscription).foregroundStyle(.secondary)
        }
      }
      Section {
        Picker(selection: $quality) {
          Text("High").tag(0)
          Text("Medium").tag(1)
          Text("Low").tag(2)
        } label: {
          Text("Audio quality")
          Text("Higher uses more data. Applies from the next song.")
        }
        Picker("Stations sort order", selection: Binding(
          get: { model.sortOrder }, set: { model.sort(by: $0) })) {
          ForEach(PlayerModel.SortOrder.allCases, id: \.self) { Text($0.label).tag($0) }
        }
      }
    }
    .confirmationDialog("Sign out of Pandora?", isPresented: $confirmSignOut, titleVisibility: .visible) {
      Button("Sign Out", role: .destructive) { appDelegate?.auth?.logout(NSApp as Any) }
    } message: {
      Text("Music stops, and the saved password is removed from this Mac's keychain.")
    }
  }

  private var subscription: String {
    guard model.isSignedIn, let status = appDelegate?.pandora?.cachedSubscriberStatus else {
      return "—"
    }
    return status.boolValue ? "Pandora Plus or Premium" : "Free"
  }
}

// MARK: Playback

private struct PlaybackSettings: View {
  @AppStorage("pauseOnScreensaverStart") private var pauseOnSaver = false
  @AppStorage("playOnScreensaverStop") private var playAfterSaver = false
  @AppStorage("dockIconAlbumArt") private var dockArt = false
  @AppStorage("albumArtPlayPause") private var artPlayPause = false

  var body: some View {
    Form {
      Section {
        Toggle("Pause when the screen saver starts", isOn: $pauseOnSaver)
        Toggle("Resume when the screen saver stops", isOn: $playAfterSaver)
      }
      Section {
        Toggle("Show the album art as the Dock icon", isOn: Binding(
          get: { dockArt }, set: { dockArt = $0; appDelegate?.updateDockIcon(nil) }))
        Toggle("Show play or pause over that art", isOn: Binding(
          get: { artPlayPause }, set: { artPlayPause = $0; appDelegate?.updateDockIcon(nil) }))
          .disabled(!dockArt)
      }
    }
  }
}

// MARK: Notifications

private struct NotificationSettings: View {
  @AppStorage("pleaseGrowl") private var enabled = true
  @AppStorage("pleaseGrowlNew") private var onNewSong = true
  @AppStorage("pleaseGrowlPlay") private var onPlayPause = false

  var body: some View {
    Form {
      Section {
        Toggle("Show notifications", isOn: $enabled)
        Toggle("When a new song starts", isOn: $onNewSong).disabled(!enabled)
        Toggle("When music is paused or resumed", isOn: $onPlayPause).disabled(!enabled)
      } footer: {
        Text("Notifications include the album art. macOS can also turn them off in System Settings › Notifications.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

// MARK: Last.fm

private struct LastFMSettings: View {
  @AppStorage("pleaseScrobble") private var scrobble = false
  @AppStorage("onlyScrobbleLiked") private var onlyLiked = false
  @AppStorage("pleaseScrobbleLikes") private var sendLikes = false

  var body: some View {
    Form {
      Section {
        Toggle("Scrobble songs to Last.fm", isOn: $scrobble)
        Toggle("Only songs I've liked", isOn: $onlyLiked).disabled(!scrobble)
        Toggle("Send my likes to Last.fm as loved tracks", isOn: $sendLikes).disabled(!scrobble)
      } footer: {
        Text("Off by default. The first time a song is scrobbled, PandaM asks you to allow it on the Last.fm website.")
          .font(.caption).foregroundStyle(.secondary)
      }
    }
  }
}

// MARK: Network

private struct NetworkSettings: View {
  @AppStorage("enabledProxy") private var proxyType = 0
  @AppStorage("httpProxyHost") private var httpHost = ""
  @AppStorage("httpProxyPort") private var httpPort = 0
  @AppStorage("socksProxyHost") private var socksHost = ""
  @AppStorage("socksProxyPort") private var socksPort = 0
  @AppStorage("proxyAudio") private var proxyAudio = false
  @State private var problem: String?

  var body: some View {
    Form {
      Section {
        Picker("Proxy", selection: Binding(get: { proxyType }, set: { proxyType = $0; apply() })) {
          Text("Use the system's settings").tag(0)
          Text("HTTP proxy").tag(1)
          Text("SOCKS proxy").tag(2)
        }
        if proxyType == 1 {
          TextField("Server", text: $httpHost, prompt: Text("proxy.example.com"))
          TextField("Port", value: $httpPort, format: .number.grouping(.never))
        } else if proxyType == 2 {
          TextField("Server", text: $socksHost, prompt: Text("proxy.example.com"))
          TextField("Port", value: $socksPort, format: .number.grouping(.never))
        }
        Toggle("Send the music through the proxy too", isOn: $proxyAudio).disabled(proxyType == 0)
      } footer: {
        if let problem {
          Text(problem).foregroundStyle(PM.dislike).font(.caption)
        }
      }
      if proxyType != 0 {
        Section { HStack { Spacer(); Button("Apply", action: apply) } }
      }
    }
    .onReceive(NotificationCenter.default.publisher(for: .URLConnectionProxyValidityChanged)) { note in
      let valid = (note.userInfo?["isValid"] as? Bool) ?? true
      problem = valid ? nil : "PandaM can't reach that proxy server. Check the server and port."
    }
  }

  private func apply() {
    problem = nil
    appDelegate?.preferences?.proxySettingsChanged(nil)
  }
}

// MARK: Window

final class SettingsWindow: NSWindow {
  init(rootView: some View) {
    super.init(contentRect: NSRect(x: 0, y: 0, width: 640, height: 460),
               styleMask: [.titled, .closable, .miniaturizable],
               backing: .buffered, defer: false)
    title = "Settings"
    isReleasedWhenClosed = false
    contentView = NSHostingView(rootView: rootView)
    setFrameAutosaveName("PandaMSettings")
    if !setFrameUsingName("PandaMSettings") { center() }
  }
}
