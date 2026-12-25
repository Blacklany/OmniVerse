import AVFoundation
import CommonCrypto
import CryptoKit
import AVKit
import Flutter
import JavaScriptCore
import MediaPlayer
import UIKit
import UniformTypeIdentifiers
import UserNotifications

@main
@objc class AppDelegate: FlutterAppDelegate, FlutterImplicitEngineDelegate {
  private var nowPlayingChannel: FlutterMethodChannel?
  private var catPawChannel: FlutterMethodChannel?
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

    // CatPawOpen: embedded Node.js (NodeMobile) + native WKWebView for
    // the config center. See CatPawBridge.swift for the channel contract.
    registrar.register(
      CatPawWebViewFactory(),
      withId: "omniverse/webview")
    let catPaw = FlutterMethodChannel(
      name: "omniverse/catpaw",
      binaryMessenger: registrar.messenger())
    catPawChannel = catPaw
    CatPawNodeRunner.shared.register(channel: catPaw)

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

    // Text file picker for importing .webox.js sources.
    let filePickChannel = FlutterMethodChannel(
      name: "omniverse/file_pick",
      binaryMessenger: registrar.messenger())
    filePickChannel.setMethodCallHandler { call, result in
      guard call.method == "pickTextFile" else {
        result(FlutterMethodNotImplemented)
        return
      }
      TextFilePicker.shared.pick { text in result(text) }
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
    let hostCrypto: @convention(block) (String) -> String = { payload in
      JsSpiderRunner.performCrypto(payloadJson: payload)
    }
    context.setObject(hostCrypto, forKeyedSubscript: "__hostCrypto" as NSString)

    let value = context.evaluateScript(script)
    // WeBox sources are async: ctx.http resolves synchronously, so the
    // Promise settles in a microtask. Poll the harvest flag (each
    // evaluateScript drains microtasks) until it flips or we hit the
    // deadline. drpy scripts never clear the flag from its initial
    // `true`, so they return immediately below.
    var guardRounds = 0
    while Date() < deadline, guardRounds < 20000 {
      let done = context.evaluateScript(
        "typeof __omniWeboxDone === 'undefined' ? true : __omniWeboxDone")
      if done?.toBool() != false { break }
      guardRounds += 1
      Thread.sleep(forTimeInterval: 0.01)
    }
    let harvested = context.evaluateScript(
      "typeof __omniWeboxOut === 'string' ? __omniWeboxOut : ''")?.toString()
    session.invalidateAndCancel()
    if let harvested = harvested, !harvested.isEmpty {
      return harvested
    }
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
    let timeoutCap = min(
      max((payload["timeoutCap"] as? NSNumber)?.doubleValue ?? 20, 1), 60)
    request.timeoutInterval = min(
      max(objTimeout > 0 ? objTimeout / 1000.0 : 12, 1),
      min(remaining, timeoutCap))
    redirectAllowed = (payload["redirect"] as? NSNumber)?.intValue != 0
    let bufferMode = (payload["buffer"] as? NSNumber)?.intValue ?? 0

    let semaphore = DispatchSemaphore(value: 0)
    var responseData: Data?
    var response: URLResponse?
    var responseError: Error?
    let task = session.dataTask(with: request) { data, resp, err in
      responseData = data
      response = resp
      responseError = err
      semaphore.signal()
    }
    task.resume()
    if semaphore.wait(timeout: .now() + request.timeoutInterval + 2) == .timedOut {
      task.cancel()
      return errorEnvelope("network timeout: \(rawUrl)")
    }
    guard let http = response as? HTTPURLResponse else {
      let msg = responseError?.localizedDescription ?? "network error"
      let timedOut = (responseError as? URLError)?.code == .timedOut
      return errorEnvelope(timedOut ? "network timeout: \(msg)" : msg)
    }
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
      "url": http.url?.absoluteString ?? rawUrl,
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

  private func errorEnvelope(_ message: String) -> String {
    let obj: [String: Any] = [
      "content": "", "headers": [String: String](), "status": 0,
      "error": message,
    ]
    guard let json = try? JSONSerialization.data(withJSONObject: obj),
      let text = String(data: json, encoding: .utf8)
    else { return "{\"content\":\"\",\"headers\":{},\"status\":0}" }
    return text
  }

  // MARK: - __hostCrypto (WeBox ctx.crypto.aesDecrypt)

  private static func decodeBytes(_ text: String, encoding: String) -> Data? {
    switch encoding.lowercased() {
    case "hex":
      var data = Data()
      var chars = Array(text.trimmingCharacters(in: .whitespacesAndNewlines))
      if chars.count % 2 == 1 { chars.insert("0", at: 0) }
      var i = 0
      while i < chars.count {
        guard let byte = UInt8(String(chars[i...(i + 1)]), radix: 16) else {
          return nil
        }
        data.append(byte)
        i += 2
      }
      return data
    case "base64":
      return Data(base64Encoded: text)
    default:
      return text.data(using: .utf8)
    }
  }

  private static func encodeBytes(_ data: Data, encoding: String) -> String {
    switch encoding.lowercased() {
    case "hex":
      return data.map { String(format: "%02x", $0) }.joined()
    case "base64":
      return data.base64EncodedString()
    default:
      return String(decoding: data, as: UTF8.self)
    }
  }

  static func performCrypto(payloadJson: String) -> String {
    func reply(ok: Bool, result: String = "", error: String = "") -> String {
      let obj: [String: Any] = ["ok": ok, "result": result, "error": error]
      guard let json = try? JSONSerialization.data(withJSONObject: obj),
        let text = String(data: json, encoding: .utf8)
      else { return "{\"ok\":false,\"error\":\"crypto bridge\"} " }
      return text
    }
    guard let data = payloadJson.data(using: .utf8),
      let payload = (try? JSONSerialization.jsonObject(with: data))
        as? [String: Any],
      ["aesDecrypt", "aesEncrypt"].contains(payload["op"] as? String ?? ""),
      let cipherText = payload["data"] as? String,
      let keyText = payload["key"] as? String
    else { return reply(ok: false, error: "bad crypto payload") }
    let encrypt = (payload["op"] as? String) == "aesEncrypt"
    let options = payload["options"] as? [String: Any] ?? [:]
    let mode = ((options["mode"] as? String) ?? "GCM").uppercased()
    let inputEnc = (options["inputEncoding"] as? String) ?? "hex"
    let keyEnc = (options["keyEncoding"] as? String) ?? "hex"
    let ivEnc = (options["ivEncoding"] as? String) ?? "hex"
    let outputEnc = (options["outputEncoding"] as? String) ?? "utf8"
    guard let cipher = decodeBytes(cipherText, encoding: inputEnc),
      let key = decodeBytes(keyText, encoding: keyEnc),
      [16, 24, 32].contains(key.count)
    else { return reply(ok: false, error: "bad key/cipher encoding") }
    let iv = decodeBytes((payload["iv"] as? String) ?? "", encoding: ivEnc)
      ?? Data()
    do {
      let plain: Data
      if mode == "GCM" {
        // Wire format: ciphertext || 16-byte tag, 12-byte nonce.
        guard iv.count == 12 else {
          return reply(ok: false, error: "bad GCM nonce length")
        }
        if encrypt {
          let sealed = try AES.GCM.seal(
            cipher, using: SymmetricKey(data: key),
            nonce: AES.GCM.Nonce(data: iv))
          plain = sealed.ciphertext + sealed.tag
        } else {
          guard cipher.count > 16 else {
            return reply(ok: false, error: "bad GCM cipher length")
          }
          let body = cipher.prefix(cipher.count - 16)
          let tag = cipher.suffix(16)
          let box = try AES.GCM.SealedBox(
            nonce: AES.GCM.Nonce(data: iv), ciphertext: body, tag: tag)
          plain = try AES.GCM.open(box, using: SymmetricKey(data: key))
        }
      } else if mode == "CBC" || mode == "ECB" {
        let padding = ((options["padding"] as? String) ?? "Pkcs7")
          .lowercased()
        var outBytes = [UInt8](
          repeating: 0, count: cipher.count + kCCBlockSizeAES128)
        var moved = 0
        let outCapacity = outBytes.count
        let status = cipher.withUnsafeBytes { cipherBuf in
          key.withUnsafeBytes { keyBuf in
            iv.withUnsafeBytes { ivBuf in
              CCCrypt(
                CCOperation(encrypt ? kCCEncrypt : kCCDecrypt), CCAlgorithm(kCCAlgorithmAES),
                CCOptions(
                  (padding == "nopadding" ? 0 : kCCOptionPKCS7Padding)
                    | (mode == "ECB" ? kCCOptionECBMode : 0)),
                keyBuf.baseAddress, key.count,
                mode == "ECB" ? nil : ivBuf.baseAddress,
                cipherBuf.baseAddress, cipher.count,
                &outBytes, outCapacity, &moved)
            }
          }
        }
        guard status == kCCSuccess else {
          return reply(ok: false, error: "CCCrypt status \(status)")
        }
        plain = Data(outBytes.prefix(moved))
      } else {
        return reply(ok: false, error: "unsupported AES mode \(mode)")
      }
      return reply(ok: true, result: encodeBytes(plain, encoding: outputEnc))
    } catch {
      return reply(ok: false, error: "\(error)")
    }
  }
}

// MARK: - Text file picker (WeBox source import)

final class TextFilePicker: NSObject, UIDocumentPickerDelegate {
  static let shared = TextFilePicker()
  private var completion: ((String?) -> Void)?

  func pick(completion: @escaping (String?) -> Void) {
    self.completion = completion
    let types: [UTType] = [.plainText, .text, .sourceCode, .data]
    let picker = UIDocumentPickerViewController(
      forOpeningContentTypes: types, asCopy: true)
    picker.delegate = self
    picker.allowsMultipleSelection = false
    DispatchQueue.main.async {
      let scene = UIApplication.shared.connectedScenes
        .compactMap { $0 as? UIWindowScene }.first
      var top = scene?.windows.first(where: { $0.isKeyWindow })?
        .rootViewController
      while let presented = top?.presentedViewController {
        top = presented
      }
      top?.present(picker, animated: true)
    }
  }

  func documentPicker(
    _ controller: UIDocumentPickerViewController,
    didPickDocumentsAt urls: [URL]
  ) {
    guard let url = urls.first else {
      completion?(nil)
      completion = nil
      return
    }
    let scoped = url.startAccessingSecurityScopedResource()
    defer {
      if scoped { url.stopAccessingSecurityScopedResource() }
    }
    let text = try? String(contentsOf: url, encoding: .utf8)
    completion?(text)
    completion = nil
  }

  func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
    completion?(nil)
    completion = nil
  }
}
