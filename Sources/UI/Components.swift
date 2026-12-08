//
//  Components.swift
//  PandaM
//
//  Small SwiftUI pieces shared by the menu bar panel, the compact player and
//  the expanded window, so the three always look and behave alike.
//

import SwiftUI

enum PM {
  static let accent = Color(red: 0x5b / 255, green: 0x8c / 255, blue: 0xff / 255)
  static let like = Color(red: 0x3f / 255, green: 0xcf / 255, blue: 0x8e / 255)
  static let dislike = Color(red: 0xff / 255, green: 0x6b / 255, blue: 0x6b / 255)

  /// A stable two-colour gradient for things without artwork (stations).
  static func gradient(for seed: String) -> LinearGradient {
    var hash: UInt64 = 1469598103934665603
    for byte in seed.utf8 { hash = (hash ^ UInt64(byte)) &* 1099511628211 }
    let hue = Double(hash % 360) / 360
    return LinearGradient(
      colors: [Color(hue: hue, saturation: 0.55, brightness: 0.85),
               Color(hue: (hue + 0.12).truncatingRemainder(dividingBy: 1), saturation: 0.6, brightness: 0.4)],
      startPoint: .topLeading, endPoint: .bottomTrailing)
  }

  static func time(_ seconds: Double) -> String {
    guard seconds.isFinite, seconds >= 0 else { return "0:00" }
    let s = Int(seconds.rounded())
    return String(format: "%d:%02d", s / 60, s % 60)
  }
}

/// A round icon button used for every playback control.
struct IconButton: View {
  let symbol: String
  let help: String
  var tint: Color? = nil
  var size: CGFloat = 28
  var prominent = false
  let action: () -> Void

  @State private var hovering = false

  var body: some View {
    Button(action: action) {
      Image(systemName: symbol)
        .font(.system(size: size * (prominent ? 0.46 : 0.5), weight: .semibold))
        .foregroundStyle(prominent ? Color.white : (tint ?? Color.primary))
        .frame(width: size, height: size)
        .background(
          Circle().fill(prominent ? PM.accent
                        : Color.primary.opacity(hovering ? 0.12 : 0.0)))
        .contentShape(Circle())
    }
    .buttonStyle(.plain)
    .help(help)
    .accessibilityLabel(help)
    .onHover { hovering = $0 }
  }
}

/// The square artwork, or a placeholder note when there is none.
struct ArtworkView: View {
  let image: NSImage?
  var corner: CGFloat = 6

  var body: some View {
    ZStack {
      if let image {
        Image(nsImage: image).resizable().aspectRatio(contentMode: .fill)
      } else {
        LinearGradient(colors: [PM.accent.opacity(0.7), Color.purple.opacity(0.5)],
                       startPoint: .topLeading, endPoint: .bottomTrailing)
        Image(systemName: "music.note")
          .font(.system(size: 18, weight: .semibold))
          .foregroundStyle(.white.opacity(0.85))
      }
    }
    .clipShape(RoundedRectangle(cornerRadius: corner, style: .continuous))
  }
}

/// A thin progress bar for song position.
struct ProgressBar: View {
  let fraction: Double
  var height: CGFloat = 3

  var body: some View {
    GeometryReader { geo in
      ZStack(alignment: .leading) {
        Capsule().fill(Color.primary.opacity(0.15))
        Capsule().fill(PM.accent)
          .frame(width: max(0, min(1, fraction)) * geo.size.width)
      }
    }
    .frame(height: height)
    .accessibilityElement()
    .accessibilityLabel("Song progress")
    .accessibilityValue("\(Int(fraction * 100)) percent")
  }
}

/// Speaker, slider, louder speaker. Changes go straight to the player.
struct VolumeSlider: View {
  @ObservedObject var model: PlayerModel
  var compact = false

  var body: some View {
    HStack(spacing: compact ? 4 : 6) {
      if !compact {
        Image(systemName: "speaker.fill").font(.system(size: 10)).foregroundStyle(.secondary)
      }
      Slider(value: Binding(
        get: { Double(model.volume) },
        set: { model.setVolume(Int($0.rounded())) }), in: 0...100)
        .controlSize(.mini)
        .accessibilityLabel("Volume")
      Image(systemName: compact ? "speaker.wave.2.fill" : "speaker.wave.3.fill")
        .font(.system(size: 10)).foregroundStyle(.secondary)
    }
    .help("Volume")
  }
}

/// Dislike, Tired, Play/Pause, Next, Like.
struct TransportControls: View {
  @ObservedObject var model: PlayerModel
  var showTired = true
  var size: CGFloat = 28

  var body: some View {
    let rating = model.track?.rating ?? .none
    HStack(spacing: 6) {
      IconButton(symbol: rating == .disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown",
                 help: "Dislike", tint: rating == .disliked ? PM.dislike : nil, size: size) {
        model.dislike()
      }
      if showTired {
        IconButton(symbol: "moon.zzz", help: "Tired of it (not for a month)", size: size) {
          model.tired()
        }
      }
      IconButton(symbol: model.isPlaying ? "pause.fill" : "play.fill",
                 help: model.isPlaying ? "Pause" : "Play", size: size + 6, prominent: true) {
        model.playPause()
      }
      IconButton(symbol: "forward.end.fill", help: "Next", size: size) { model.next() }
      IconButton(symbol: rating == .liked ? "hand.thumbsup.fill" : "hand.thumbsup",
                 help: rating == .liked ? "Liked" : "Like",
                 tint: rating == .liked ? PM.like : nil, size: size) {
        model.like()
      }
    }
    .disabled(model.track == nil)
  }
}

/// One station in a list.
struct StationRow: View {
  let station: PlayerModel.StationInfo
  let isCurrent: Bool
  let isPlaying: Bool

  var body: some View {
    HStack(spacing: 8) {
      RoundedRectangle(cornerRadius: 4, style: .continuous)
        .fill(station.isShuffle
              ? LinearGradient(colors: [PM.accent, .purple], startPoint: .topLeading, endPoint: .bottomTrailing)
              : PM.gradient(for: station.name))
        .overlay(station.isShuffle
                 ? Image(systemName: "shuffle").font(.system(size: 10, weight: .bold)).foregroundStyle(.white)
                 : nil)
        .frame(width: 24, height: 24)
      Text(station.isShuffle ? "Shuffle all" : station.name)
        .lineLimit(1).truncationMode(.tail)
        .fontWeight(isCurrent ? .semibold : .regular)
      Spacer(minLength: 4)
      if isCurrent {
        Image(systemName: isPlaying ? "waveform" : "pause.circle")
          .foregroundStyle(PM.accent)
          .font(.system(size: 11, weight: .semibold))
          .accessibilityLabel(isPlaying ? "Playing" : "Paused")
      }
    }
    .contentShape(Rectangle())
  }
}

/// One song in Recently played.
struct TrackRow: View {
  let track: PlayerModel.Track

  var body: some View {
    HStack(spacing: 8) {
      VStack(alignment: .leading, spacing: 1) {
        Text(track.title).lineLimit(1)
        Text(track.artist).font(.caption).foregroundStyle(.secondary).lineLimit(1)
      }
      Spacer(minLength: 4)
      switch track.rating {
      case .liked:
        Image(systemName: "hand.thumbsup.fill").foregroundStyle(PM.like).font(.caption)
          .accessibilityLabel("Liked")
      case .disliked:
        Image(systemName: "hand.thumbsdown.fill").foregroundStyle(PM.dislike).font(.caption)
          .accessibilityLabel("Disliked")
      case .none:
        EmptyView()
      }
    }
    .contentShape(Rectangle())
  }
}
