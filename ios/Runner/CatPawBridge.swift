import Darwin
import Flutter
import Foundation
import UIKit
import WebKit

// MARK: - CatPawOpen embedded Node.js (nodejs-mobile NodeMobile.xcframework)
//
// MethodChannel "omniverse/catpaw":
//   start({scriptPath, workDir}) -> String
//     "started"              first call, Node thread spawned
//     "already_running"      repeat call while Node is alive
//     "already_exited:<n>"   repeat call after Node exited with code n
//     FlutterError           bad_args / script_not_found / start_failed
//   status() -> {state, started, running, scriptPath, workDir[, exitCode]}
//     state: "not_started" | "running" | "exited"
//
// NodeMobile can only be started once per process and cannot be restarted
// after it exits, so start is strictly one-shot: repeat calls only report
// the existing state and never spawn a second thread. (If pthread_create
// itself fails Node never ran, so that case rolls back to not_started and
// may be retried.)
//
// node_start is declared in Runner-Bridging-Header.h
// (int node_start(int argc, char *argv[]);) and resolved at link time from
// the embedded NodeMobile.xcframework; no NodeMobile module import needed.

final class CatPawNodeRunner {
  static let shared = CatPawNodeRunner()

  private let lock = NSLock()
  private var state = "not_started"
  private var exitCode: Int32?
  private var scriptPath = ""
  private var workDir = ""

  private init() {}

  func register(channel: FlutterMethodChannel) {
    channel.setMethodCallHandler { [weak self] call, result in
      guard let self = self else {
        result(FlutterError(code: "unavailable", message: "CatPaw runner gone", details: nil))
        return
      }
      switch call.method {
      case "start":
        let args = call.arguments as? [String: Any] ?? [:]
        self.start(
          scriptPath: args["scriptPath"] as? String ?? "",
          workDir: args["workDir"] as? String ?? "",
          result: result)
      case "status":
        result(self.status())
      default:
        result(FlutterMethodNotImplemented)
      }
    }
  }

  private func status() -> [String: Any] {
    lock.lock()
    defer { lock.unlock() }
    var dict: [String: Any] = [
      "state": state,
      "started": state != "not_started",
      "running": state == "running",
      "scriptPath": scriptPath,
      "workDir": workDir,
    ]
    if let exitCode = exitCode {
      dict["exitCode"] = Int(exitCode)
    }
    return dict
  }

  private func start(scriptPath: String, workDir: String, result: @escaping FlutterResult) {
    guard !scriptPath.isEmpty, !workDir.isEmpty else {
      result(FlutterError(
        code: "bad_args",
        message: "start 需要 scriptPath 与 workDir",
        details: nil))
      return
    }

    lock.lock()
    switch state {
    case "running":
      lock.unlock()
      result("already_running")
      return
    case "exited":
      let code = exitCode ?? -1
      lock.unlock()
      result("already_exited:\(code)")
      return
    default:
      break
    }

    guard FileManager.default.fileExists(atPath: scriptPath) else {
      lock.unlock()
      result(FlutterError(
        code: "script_not_found",
        message: "脚本不存在: \(scriptPath)",
        details: nil))
      return
    }
    do {
      try FileManager.default.createDirectory(
        atPath: workDir, withIntermediateDirectories: true)
    } catch {
      lock.unlock()
      result(FlutterError(
        code: "bad_workdir",
        message: "workDir 创建失败: \(error.localizedDescription)",
        details: nil))
      return
    }

    state = "running"
    self.scriptPath = scriptPath
    self.workDir = workDir
    lock.unlock()

    if let failure = spawnNodeThread(scriptPath: scriptPath, workDir: workDir) {
      // Node never ran; allow a later retry.
      lock.lock()
      state = "not_started"
      lock.unlock()
      result(FlutterError(code: "start_failed", message: failure, details: nil))
      return
    }
    result("started")
  }

  /// Spawns the dedicated Node thread with an 8 MB stack (the default
  /// secondary-thread stack is too small for V8). Returns an error
  /// message on failure, nil on success.
  private func spawnNodeThread(scriptPath: String, workDir: String) -> String? {
    let context = CatPawNodeContext(scriptPath: scriptPath, workDir: workDir)
    let pointer = Unmanaged.passRetained(context).toOpaque()

    var attr = pthread_attr_t()
    pthread_attr_init(&attr)
    pthread_attr_setstacksize(&attr, 8 * 1024 * 1024)
    pthread_attr_setdetachstate(&attr, PTHREAD_CREATE_DETACHED)
    var thread: pthread_t? = nil
    let rc = pthread_create(&thread, &attr, catPawNodeThreadMain, pointer)
    pthread_attr_destroy(&attr)

    if rc != 0 {
      Unmanaged<CatPawNodeContext>.fromOpaque(pointer).release()
      return "pthread_create 失败 rc=\(rc)"
    }
    return nil
  }

  fileprivate func noteExited(code: Int32) {
    lock.lock()
    state = "exited"
    exitCode = code
    lock.unlock()
    NSLog("[CatPaw] node_start exited code=\(code)")
  }
}

private final class CatPawNodeContext {
  let scriptPath: String
  let workDir: String

  init(scriptPath: String, workDir: String) {
    self.scriptPath = scriptPath
    self.workDir = workDir
  }
}

/// C entry point for the Node thread. Blocks in node_start for the whole
/// lifetime of the embedded Node.js runtime.
func catPawNodeThreadMain(
  _ arg: UnsafeMutableRawPointer?
) -> UnsafeMutableRawPointer? {
  guard let arg = arg else { return nil }
  let context = Unmanaged<CatPawNodeContext>.fromOpaque(arg).takeRetainedValue()

  setenv("HOME", context.workDir, 1)
  setenv("NODE_PATH", context.workDir, 1)
  chdir(context.workDir)

  NSLog("[CatPaw] node_start script=\(context.scriptPath) workDir=\(context.workDir)")
  var argv: [UnsafeMutablePointer<CChar>?] = [
    strdup("node"),
    strdup(context.scriptPath),
    nil,
  ]
  let code = node_start(2, &argv)
  for pointer in argv {
    if let pointer = pointer { free(pointer) }
  }
  CatPawNodeRunner.shared.noteExited(code: code)
  return nil
}

// MARK: - Native WKWebView platform view (CatPaw config center)
//
// viewType "omniverse/webview", creationParams {url: String}.
// Only http/https URLs are loaded (the config center is a local
// http://127.0.0.1 page); anything else shows a placeholder.

final class CatPawWebViewFactory: NSObject, FlutterPlatformViewFactory {
  func create(
    withFrame frame: CGRect,
    viewIdentifier viewId: Int64,
    arguments args: Any?
  ) -> FlutterPlatformView {
    let params = args as? [String: Any] ?? [:]
    return CatPawWebView(frame: frame, urlString: params["url"] as? String ?? "")
  }

  func createArgsCodec() -> FlutterMessageCodec & NSObjectProtocol {
    return FlutterStandardMessageCodec.sharedInstance()
  }
}

final class CatPawWebView: NSObject, FlutterPlatformView {
  private let webView: WKWebView

  init(frame: CGRect, urlString: String) {
    let config = WKWebViewConfiguration()
    config.allowsInlineMediaPlayback = true
    config.mediaTypesRequiringUserActionForPlayback = []
    config.defaultWebpagePreferences.allowsContentJavaScript = true
    webView = WKWebView(frame: frame, configuration: config)
    webView.scrollView.contentInsetAdjustmentBehavior = .never
    super.init()

    if let url = URL(string: urlString),
      let scheme = url.scheme?.lowercased(),
      scheme == "http" || scheme == "https"
    {
      webView.load(URLRequest(url: url))
    } else if !urlString.isEmpty {
      webView.loadHTMLString(
        "<html><body style=\"font-family:-apple-system;padding:16px\">无效的 URL</body></html>",
        baseURL: nil)
    }
  }

  func view() -> UIView {
    return webView
  }
}
