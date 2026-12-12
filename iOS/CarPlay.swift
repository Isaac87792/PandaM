//
//  CarPlay.swift
//  PandaM
//
//  The car's screen: a list of stations and CarPlay's own Now Playing
//  screen, which reads the same now-playing info and remote commands the
//  lock screen uses. Thumbs up and down are added as Now Playing buttons.
//

import CarPlay
import Combine
import UIKit

@MainActor
final class CarPlaySceneDelegate: UIResponder, CPTemplateApplicationSceneDelegate {
  private var interface: CPInterfaceController?
  private var stationsTemplate: CPListTemplate?
  private var watchers: Set<AnyCancellable> = []
  private var model: PlayerModel { .shared }

  // MARK: Connect

  func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                didConnect interfaceController: CPInterfaceController) {
    interface = interfaceController

    let list = CPListTemplate(title: "Stations", sections: [])
    list.tabImage = UIImage(systemName: "radio")
    stationsTemplate = list
    interfaceController.setRootTemplate(list, animated: false, completion: nil)

    setUpNowPlaying()
    reloadStations()

    // Keep the list current: stations, the playing one, and sign-in.
    model.$stations.combineLatest(model.$currentStationID, model.$isSignedIn)
      .debounce(for: .milliseconds(150), scheduler: RunLoop.main)
      .sink { [weak self] _ in self?.reloadStations() }
      .store(in: &watchers)
    model.$track
      .receive(on: RunLoop.main)
      .sink { [weak self] _ in self?.updateRatingButtons() }
      .store(in: &watchers)
  }

  func templateApplicationScene(_ scene: CPTemplateApplicationScene,
                                didDisconnectInterfaceController interfaceController: CPInterfaceController) {
    watchers.removeAll()
    interface = nil
    stationsTemplate = nil
  }

  // MARK: Stations

  private func reloadStations() {
    guard let list = stationsTemplate else { return }
    guard model.isSignedIn else {
      list.emptyViewTitleVariants = ["Sign in on your iPhone"]
      list.emptyViewSubtitleVariants = ["Open PandaM on your iPhone to sign in."]
      list.updateSections([])
      return
    }
    list.emptyViewTitleVariants = ["Loading stations"]
    list.emptyViewSubtitleVariants = []

    let items: [CPListItem] = model.stations.map { station in
      let item = CPListItem(
        text: station.isShuffle ? shuffleName(station.name) : station.name,
        detailText: nil,
        image: UIImage(systemName: station.isShuffle ? "shuffle" : "radio"))
      item.isPlaying = station.id == model.currentStationID
      item.playingIndicatorLocation = .trailing
      item.handler = { [weak self] _, done in
        self?.play(station)
        done()
      }
      return item
    }
    list.updateSections([CPListSection(items: items)])
  }

  private func play(_ station: PlayerModel.StationInfo) {
    if station.id != model.currentStationID {
      model.play(stationID: station.id)
    }
    showNowPlaying()
  }

  /// The station name without the shuffle emoji Pandora adds.
  private func shuffleName(_ name: String) -> String {
    name.replacingOccurrences(of: "🔀", with: "").trimmingCharacters(in: .whitespaces)
  }

  // MARK: Now Playing

  private func setUpNowPlaying() {
    let nowPlaying = CPNowPlayingTemplate.shared
    nowPlaying.isUpNextButtonEnabled = false
    nowPlaying.isAlbumArtistButtonEnabled = false
    updateRatingButtons()
  }

  /// Thumbs down and up, filled when the song is rated that way.
  private func updateRatingButtons() {
    let rating = model.track?.rating
    let down = CPNowPlayingImageButton(
      image: UIImage(systemName: rating == .disliked ? "hand.thumbsdown.fill" : "hand.thumbsdown")!
    ) { [weak self] _ in self?.model.dislike() }
    let up = CPNowPlayingImageButton(
      image: UIImage(systemName: rating == .liked ? "hand.thumbsup.fill" : "hand.thumbsup")!
    ) { [weak self] _ in self?.model.like() }
    CPNowPlayingTemplate.shared.updateNowPlayingButtons([down, up])
  }

  private func showNowPlaying() {
    guard let interface else { return }
    if interface.topTemplate === CPNowPlayingTemplate.shared { return }
    interface.pushTemplate(CPNowPlayingTemplate.shared, animated: true, completion: nil)
  }
}
