import AVFoundation
import AVKit
import Flutter
import JavaScriptCore
import MediaPlayer
import UIKit
import UserNotifications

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

    // Video player gestures: system brightness + system volume.
    // Volume goes through an off-screen MPVolumeView slider, the
    // standard way to set output volume on iOS.
    let playerChannel = FlutterMethodChannel(
      name: "omniverse/player_controls",
      binaryMessenger: registrar.messenger())
    playerChannel.setMethodCallHandler { call, result in
      let args = call.arguments as? [String: Any] ?? [:]
      switch call.method {
      case "getBrightness":
        result(Double(UIScreen.main.brightness))
      case "setBrightness":
        if let v = (args["value"] as? NSNumber)?.doubleValue {
          UIScreen.main.brightness = CGFloat(min(max(v, 0), 1))
        }
        result(Double(UIScreen.main.brightness))
      case "getVolume":
        result(Double(AVAudioSession.sharedInstance().outputVolume))
      case "setVolume":
        if let v = (args["value"] as? NSNumber)?.doubleValue {
          let volumeView = MPVolumeView(frame: CGRect(x: -100, y: -100, width: 1, height: 1))
          if let slider = volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider {
            slider.value = Float(min(max(v, 0), 1))
          }
        }
        result(Double(AVAudioSession.sharedInstance().outputVolume))
      default:
        result(FlutterMethodNotImplemented)
      }
    }

    // TVBox drpy JS spider sandbox (JavaScriptCore, synchronous host req).
    let jsChannel = FlutterMethodChannel(
      name: "omniverse/js_spider",
      binaryMessenger: registrar.messenger())
    jsChannel.setMethodCallHandler { call, result in
      guard call.method == "run",
        let args = call.arguments as? [String: Any],
        let script = args["script"] as? String
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let timeoutMs = (args["timeoutMs"] as? NSNumber)?.intValue ?? 45000
      JsSpiderRunner.run(script: script, timeoutMs: timeoutMs) { output in
        DispatchQueue.main.async { result(output) }
      }
    }

    // IPTV EPG programme reminders (local notifications).
    let reminderChannel = FlutterMethodChannel(
      name: "omniverse/reminders",
      binaryMessenger: registrar.messenger())
    reminderChannel.setMethodCallHandler { call, result in
      guard call.method == "schedule",
        let args = call.arguments as? [String: Any],
        let id = args["id"] as? String,
        let title = args["title"] as? String,
        let epoch = (args["epochSeconds"] as? NSNumber)?.doubleValue
      else {
        result(FlutterMethodNotImplemented)
        return
      }
      let body = args["body"] as? String ?? ""
      let center = UNUserNotificationCenter.current()
      center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
        guard granted else {
          DispatchQueue.main.async { result(false) }
          return
        }
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let interval = max(1, epoch - Date().timeIntervalSince1970)
        let trigger = UNTimeIntervalNotificationTrigger(
          timeInterval: interval, repeats: false)
        let request = UNNotificationRequest(
          identifier: id, content: content, trigger: trigger)
        center.add(request) { error in
          DispatchQueue.main.async { result(error == nil) }
        }
      }
    }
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

// MARK: - TVBox drpy JS spider sandbox
//
// Runs the drpy2 engine + rule in a fresh JavaScriptCore context per call.
// JS gets no filesystem and no direct network: the only way out is the
// synchronous __hostReq bridge below (http/https only, request count and
// response size capped, per-request timeout, overall deadline after which
// req returns empty). A pure-JS infinite loop cannot be interrupted in
// JSC; the Dart side times out and unblocks the UI, and the orphaned
// background thread dies with its next req deadline check in practice.
final class JsSpiderRunner: NSObject, URLSessionTaskDelegate {
  private let deadline: Date
  private var requestCount = 0
  private var totalBytes = 0
  private var redirectAllowed = true
  private lazy var session: URLSession = {
    let config = URLSessionConfiguration.ephemeral
    config.httpCookieStorage = HTTPCookieStorage.shared
    config.httpShouldSetCookies = true
    config.requestCachePolicy = .reloadIgnoringLocalCacheData
    return URLSession(configuration: config, delegate: self, delegateQueue: nil)
  }()

  private init(timeoutMs: Int) {
    deadline = Date().addingTimeInterval(Double(timeoutMs) / 1000.0)
    super.init()
  }

  static func run(
    script: String, timeoutMs: Int, completion: @escaping (String) -> Void
  ) {
    DispatchQueue.global(qos: .userInitiated).async {
      let runner = JsSpiderRunner(timeoutMs: timeoutMs)
      completion(runner.evaluate(script: script))
    }
  }

  func urlSession(
    _ session: URLSession, task: URLSessionTask,
    willPerformHTTPRedirection response: HTTPURLResponse,
    newRequest request: URLRequest,
    completionHandler: @escaping (URLRequest?) -> Void
  ) {
    completionHandler(redirectAllowed ? request : nil)
  }

  private func evaluate(script: String) -> String {
    guard let context = JSContext() else {
      return envelope(ok: false, error: "JavaScriptCore 上下文创建失败")
    }
    var jsException: String?
    context.exceptionHandler = { _, exception in
      if jsException == nil {
        jsException = exception?.toString() ?? "未知 JS 异常"
      }
    }
    let hostReq: @convention(block) (String) -> String = { [weak self] payload in
      self?.performRequest(payloadJson: payload)
        ?? "{\"content\":\"\",\"headers\":{},\"status\":0}"
    }
    context.setObject(hostReq, forKeyedSubscript: "__hostReq" as NSString)
    let localGet: @convention(block) (String) -> String? = { key in
      UserDefaults.standard.string(forKey: "js_spider_local_" + key)
    }
    let localSet: @convention(block) (String, String) -> Void = { key, value in
      if value.count <= 65536 {
        UserDefaults.standard.set(value, forKey: "js_spider_local_" + key)
      }
    }
    let localDelete: @convention(block) (String) -> Void = { key in
      UserDefaults.standard.removeObject(forKey: "js_spider_local_" + key)
    }
    context.setObject(localGet, forKeyedSubscript: "__hostLocalGet" as NSString)
    context.setObject(localSet, forKeyedSubscript: "__hostLocalSet" as NSString)
    context.setObject(
      localDelete, forKeyedSubscript: "__hostLocalDelete" as NSString)
    let hostSleep: @convention(block) (Double) -> Void = { [weak self] ms in
      guard let self = self else { return }
      let capped = min(max(ms, 0), 3000) / 1000.0
      let remaining = self.deadline.timeIntervalSinceNow
      if remaining > 0 {
        Thread.sleep(forTimeInterval: min(capped, remaining))
      }
    }
    context.setObject(hostSleep, forKeyedSubscript: "__hostSleep" as NSString)
    let hostLog: @convention(block) (String) -> Void = { _ in }
    context.setObject(hostLog, forKeyedSubscript: "__hostLog" as NSString)

    let value = context.evaluateScript(script)
    session.invalidateAndCancel()
    if let text = value?.toString(), !text.isEmpty, text != "undefined" {
      return text
    }
    return envelope(ok: false, error: jsException ?? "JS 执行没有返回结果")
  }

  private func envelope(ok: Bool, error: String) -> String {
    let obj: [String: Any] = ["ok": ok, "error": error]
    let data = (try? JSONSerialization.data(withJSONObject: obj)) ?? Data()
    return String(data: data, encoding: .utf8) ?? "{\"ok\":false}"
  }

  private func performRequest(payloadJson: String) -> String {
    let empty = "{\"content\":\"\",\"headers\":{},\"status\":0}"
    requestCount += 1
    if requestCount > 80 || Date() > deadline || totalBytes > 16 * 1024 * 1024 {
      return empty
    }
    guard let data = payloadJson.data(using: .utf8),
      let payload = (try? JSONSerialization.jsonObject(with: data))
        as? [String: Any],
      let rawUrl = payload["url"] as? String
    else { return empty }
    // Percent-encode non-ASCII (rules pass raw Chinese keywords) while
    // preserving existing %XX escapes and URL punctuation.
    var allowed = CharacterSet.alphanumerics
    allowed.insert(charactersIn: "-._~:/?#[]@!$&'()*+,;=%")
    guard let encoded = rawUrl.addingPercentEncoding(withAllowedCharacters: allowed),
      let url = URL(string: encoded),
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    else { return empty }

    var request = URLRequest(url: url)
    request.httpMethod = (payload["method"] as? String) ?? "GET"
    if let headers = payload["headers"] as? [String: Any] {
      for (key, value) in headers {
        let lower = key.lowercased()
        if lower == "host" || lower == "content-length" || lower == "connection" {
          continue
        }
        request.setValue("\(value)", forHTTPHeaderField: key)
      }
    }
    var bodyText = (payload["body"] as? String) ?? ""
    if bodyText.isEmpty, let form = payload["data"] as? [String: Any] {
      bodyText = form.map { key, value in
        let k = key.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? key
        let v = "\(value)".addingPercentEncoding(
          withAllowedCharacters: .alphanumerics) ?? "\(value)"
        return "\(k)=\(v)"
      }.joined(separator: "&")
      if request.value(forHTTPHeaderField: "Content-Type") == nil {
        request.setValue(
          "application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
      }
    }
    if !bodyText.isEmpty {
      request.httpBody = bodyText.data(using: .utf8)
    }
    let objTimeout = (payload["timeout"] as? NSNumber)?.doubleValue ?? 0
    let remaining = deadline.timeIntervalSinceNow
    if remaining <= 0 { return empty }
    request.timeoutInterval = min(
      max(objTimeout > 0 ? objTimeout / 1000.0 : 12, 1), min(remaining, 20))
    redirectAllowed = (payload["redirect"] as? NSNumber)?.intValue != 0
    let bufferMode = (payload["buffer"] as? NSNumber)?.intValue ?? 0

    let semaphore = DispatchSemaphore(value: 0)
    var responseData: Data?
    var response: URLResponse?
    let task = session.dataTask(with: request) { data, resp, _ in
      responseData = data
      response = resp
      semaphore.signal()
    }
    task.resume()
    if semaphore.wait(timeout: .now() + request.timeoutInterval + 2) == .timedOut {
      task.cancel()
      return empty
    }
    guard let http = response as? HTTPURLResponse else { return empty }
    let body = responseData ?? Data()
    totalBytes += body.count
    var headers: [String: String] = [:]
    for (key, value) in http.allHeaderFields {
      headers["\(key)"] = "\(value)"
    }
    let content: String
    if bufferMode == 2 {
      content = body.base64EncodedString()
    } else {
      content = decodeBody(body, contentType: headers["Content-Type"] ?? "")
    }
    let obj: [String: Any] = [
      "content": content, "headers": headers, "status": http.statusCode,
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: obj),
      let text = String(data: json, encoding: .utf8)
    else { return empty }
    return text
  }

  private func decodeBody(_ data: Data, contentType: String) -> String {
    let lower = contentType.lowercased()
    if lower.contains("gbk") || lower.contains("gb2312")
      || lower.contains("gb18030")
    {
      let cfEncoding = CFStringEncoding(
        CFStringEncodings.GB_18030_2000.rawValue)
      let nsEncoding = CFStringConvertEncodingToNSStringEncoding(cfEncoding)
      if let text = String(
        data: data, encoding: String.Encoding(rawValue: nsEncoding))
      {
        return text
      }
    }
    if let text = String(data: data, encoding: .utf8) {
      return text
    }
    // Lossy UTF-8 fallback so binary-ish pages still yield parseable text.
    return String(decoding: data, as: UTF8.self)
  }
}
