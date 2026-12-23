import AVFoundation
import AVKit
import Flutter
import MediaPlayer
import UIKit

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nowPlayingChannel: FlutterMethodChannel?
  private var artworkCache: [String: MPMediaItemArtwork] = [:]
  private var currentArtworkUrl = ""

  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }

  func didInitializeImplicitFlutterEngine(_ engineBridge: FlutterImplicitEngineBridge) {
    GeneratedPluginRegistrant.register(with: engineBridge.pluginRegistry)
    guard let registrar = engineBridge.pluginRegistry.registrar(forPlugin: "OmniVerseNative")
    else { return }

    // AirPlay audio route picker platform view.
    registrar.register(
      AirPlayRoutePickerFactory(),
      withId: "omniverse/airplay_route_picker")

    // Lock screen / Dynamic Island Now Playing + remote commands.
    let channel = FlutterMethodChannel(
      name: "omniverse/now_playing",
      binaryMessenger: registrar.messenger())
    nowPlayingChannel = channel
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else { result(nil); return }
      switch call.method {
      case "set":
        if let args = call.arguments as? [String: Any] {
          self.updateNowPlaying(args)
        }
        result(nil)
      case "clear":
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
        result(nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    setupRemoteCommands()
  }

  private func sendCommand(_ action: String, positionMs: Int? = nil) {
    var args: [String: Any] = ["action": action]
    if let positionMs = positionMs { args["positionMs"] = positionMs }
    DispatchQueue.main.async { [weak self] in
      self?.nowPlayingChannel?.invokeMethod("command", arguments: args)
    }
  }

  private func setupRemoteCommands() {
    let center = MPRemoteCommandCenter.shared()
    center.playCommand.isEnabled = true
    center.playCommand.addTarget { [weak self] _ in
      self?.sendCommand("play")
      return .success
    }
    center.pauseCommand.isEnabled = true
    center.pauseCommand.addTarget { [weak self] _ in
      self?.sendCommand("pause")
      return .success
    }
    center.togglePlayPauseCommand.isEnabled = true
    center.togglePlayPauseCommand.addTarget { [weak self] _ in
      self?.sendCommand("toggle")
      return .success
    }
    center.nextTrackCommand.isEnabled = true
    center.nextTrackCommand.addTarget { [weak self] _ in
      self?.sendCommand("next")
      return .success
    }
    center.previousTrackCommand.isEnabled = true
    center.previousTrackCommand.addTarget { [weak self] _ in
      self?.sendCommand("previous")
      return .success
    }
    center.changePlaybackPositionCommand.isEnabled = true
    center.changePlaybackPositionCommand.addTarget { [weak self] event in
      if let event = event as? MPChangePlaybackPositionCommandEvent {
        self?.sendCommand("seek", positionMs: Int(event.positionTime * 1000))
      }
      return .success
    }
  }

  private func updateNowPlaying(_ args: [String: Any]) {
    try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default)
    try? AVAudioSession.sharedInstance().setActive(true)

    var info: [String: Any] = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
    info[MPMediaItemPropertyTitle] = args["title"] as? String ?? ""
    info[MPMediaItemPropertyArtist] = args["artist"] as? String ?? ""
    info[MPMediaItemPropertyAlbumTitle] = args["album"] as? String ?? ""
    let durationMs = (args["durationMs"] as? NSNumber)?.doubleValue ?? 0
    let positionMs = (args["positionMs"] as? NSNumber)?.doubleValue ?? 0
    if durationMs > 0 {
      info[MPMediaItemPropertyPlaybackDuration] = durationMs / 1000.0
    }
    info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = positionMs / 1000.0
    let playing = args["playing"] as? Bool ?? false
    let rate = (args["rate"] as? NSNumber)?.doubleValue ?? 1.0
    info[MPNowPlayingInfoPropertyPlaybackRate] = playing ? rate : 0.0
    info[MPNowPlayingInfoPropertyMediaType] =
      MPNowPlayingInfoMediaType.audio.rawValue

    let artworkUrl = args["artworkUrl"] as? String ?? ""
    if let cached = artworkCache[artworkUrl] {
      info[MPMediaItemPropertyArtwork] = cached
    }
    MPNowPlayingInfoCenter.default().nowPlayingInfo = info

    if !artworkUrl.isEmpty, artworkUrl != currentArtworkUrl,
      artworkCache[artworkUrl] == nil,
      let url = URL(string: artworkUrl)
    {
      currentArtworkUrl = artworkUrl
      URLSession.shared.dataTask(with: url) { [weak self] data, _, _ in
        guard let self = self, let data = data,
          let image = UIImage(data: data)
        else { return }
        let artwork = MPMediaItemArtwork(boundsSize: image.size) { _ in image }
        DispatchQueue.main.async {
          self.artworkCache[artworkUrl] = artwork
          var current = MPNowPlayingInfoCenter.default().nowPlayingInfo ?? [:]
          current[MPMediaItemPropertyArtwork] = artwork
          MPNowPlayingInfoCenter.default().nowPlayingInfo = current
        }
      }.resume()
    }
  }
}

final class AirPlayRoutePickerFactory: NSObject, FlutterPlatformViewFactory {
  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    return AirPlayRoutePickerView(frame: frame)
  }
}

final class AirPlayRoutePickerView: NSObject, FlutterPlatformView {
  private let picker: AVRoutePickerView

  init(frame: CGRect) {
    picker = AVRoutePickerView(frame: frame)
    picker.tintColor = .white
    picker.activeTintColor = .systemBlue
    picker.prioritizesVideoDevices = false
    super.init()
  }

  func view() -> UIView {
    return picker
  }
}
