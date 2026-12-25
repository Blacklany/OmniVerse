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
  private var logPath = ""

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
    if !logPath.isEmpty {
      dict["logPath"] = logPath
      if let data = try? Data(contentsOf: URL(fileURLWithPath: logPath)),
        !data.isEmpty
      {
        let tail = data.suffix(4096)
        dict["logTail"] = String(decoding: tail, as: UTF8.self)
      }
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
    self.logPath = (workDir as NSString).appendingPathComponent("catpaw-node.log")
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
///
/// Crash hardening (v1.2.0 device crash on first CatPaw start):
/// - stdout/stderr are redirected to <workDir>/catpaw-node.log BEFORE
///   node_start. In a home-screen-launched iOS app fd 1/2 can be pipes
///   with no reader; the first console.log then raises SIGPIPE and the
///   whole app dies. SIGPIPE is also ignored process-wide.
/// - Node runs a generated bootstrap instead of index.js directly. The
///   bootstrap implements the CatPawOpen shell contract: it injects
///   the catServerFactory / catDartServerPort globals (the factory
///   pins listen() to the first free port in 9988..9998 that Dart
///   probes), loads the sibling index.config.js, requires the bundle
///   and calls exports.start(config). It also neuters
///   process.exit/process.abort (a source bundle calling exit on a
///   listen/config error would otherwise terminate the whole app),
///   logs uncaughtException/unhandledRejection to the log file, and
///   keeps the loop alive after a startup throw so the Dart side can
///   time out and show the log tail instead of crashing.
func catPawNodeThreadMain(
  _ arg: UnsafeMutableRawPointer
) -> UnsafeMutableRawPointer? {
  let context = Unmanaged<CatPawNodeContext>.fromOpaque(arg).takeRetainedValue()

  signal(SIGPIPE, SIG_IGN)
  let logPath = (context.workDir as NSString)
    .appendingPathComponent("catpaw-node.log")
  let logFd = open(logPath, O_WRONLY | O_CREAT | O_APPEND, 0o644)
  if logFd >= 0 {
    dup2(logFd, STDOUT_FILENO)
    dup2(logFd, STDERR_FILENO)
    if logFd > STDERR_FILENO { close(logFd) }
  }
  let nullFd = open("/dev/null", O_RDONLY)
  if nullFd >= 0 {
    dup2(nullFd, STDIN_FILENO)
    if nullFd > STDERR_FILENO { close(nullFd) }
  }
  setvbuf(stdout, nil, _IONBF, 0)
  setvbuf(stderr, nil, _IONBF, 0)

  setenv("HOME", context.workDir, 1)
  setenv("NODE_PATH", context.workDir, 1)
  setenv("OMNIVERSE_CATPAW_SCRIPT", context.scriptPath, 1)
  chdir(context.workDir)

  let bootstrapPath = (context.workDir as NSString)
    .appendingPathComponent("omniverse-bootstrap.js")
  try? catPawBootstrapSource.write(
    toFile: bootstrapPath, atomically: true, encoding: .utf8)

  NSLog("[CatPaw] node_start script=\(context.scriptPath) workDir=\(context.workDir)")
  var argv: [UnsafeMutablePointer<CChar>?] = [
    strdup("node"),
    strdup("--jitless"),
    strdup("--max-old-space-size=512"),
    strdup(bootstrapPath),
    nil,
  ]
  let code = node_start(4, &argv)
  for pointer in argv {
    if let pointer = pointer { free(pointer) }
  }
  CatPawNodeRunner.shared.noteExited(code: code)
  return nil
}

private let catPawBootstrapSource = """
'use strict';
const fs = require('fs');
const path = require('path');
const http = require('http');
const net = require('net');
function log() {
  try {
    const line = '[bootstrap ' + new Date().toISOString() + '] ' +
      Array.from(arguments).map(String).join(' ') + '\\n';
    fs.appendFileSync(path.join(process.cwd(), 'catpaw-node.log'), line);
  } catch (_) {}
}
let keepAliveTimer = null;
function keepAlive() {
  if (!keepAliveTimer) keepAliveTimer = setInterval(() => {}, 1 << 30);
}
process.on('uncaughtException', (e) => {
  log('uncaughtException:', (e && e.stack) || e);
  keepAlive();
});
process.on('unhandledRejection', (e) => {
  log('unhandledRejection:', (e && e.stack) || e);
  keepAlive();
});
for (const s of [process.stdout, process.stderr]) {
  try { s.on('error', () => {}); } catch (_) {}
}
process.exit = (code) => {
  log('process.exit(' + code + ') blocked; stack:', new Error().stack);
  // Keep the loop alive so the shell can report the log tail instead
  // of the whole app terminating.
  keepAlive();
};
process.abort = () => { log('process.abort() blocked'); keepAlive(); };

// CatPawOpen shell contract (official CatPawApp/CatPawOpen example):
// the host injects catServerFactory + catDartServerPort globals, then
// requires the bundle and calls exports.start(config), where config
// is the default export of the sibling index.config.js. The bundle's
// Fastify instance is created with serverFactory: catServerFactory
// and listens on DEV_HTTP_PORT || 0, so the factory is also where the
// shell pins the service to a discoverable loopback port. Dart probes
// 127.0.0.1:9988..9998, so listen() is redirected to the first free
// port in that range (an explicit in-range request keeps its order).
const FIRST_PORT = 9988;
const LAST_PORT = 9998;
function candidatePorts(requested) {
  const range = [];
  for (let p = FIRST_PORT; p <= LAST_PORT; p++) range.push(p);
  if (requested >= FIRST_PORT && requested <= LAST_PORT) {
    return range.slice(requested - FIRST_PORT)
      .concat(range.slice(0, requested - FIRST_PORT));
  }
  if (requested > 0) return [requested].concat(range);
  return range;
}
function probePort(port) {
  return new Promise((resolve) => {
    const probe = net.createServer();
    probe.once('error', () => resolve(false));
    probe.listen(port, '127.0.0.1', () => {
      probe.close(() => resolve(true));
    });
  });
}
globalThis.catServerFactory = (handler) => {
  const server = http.createServer(handler);
  const originalListen = server.listen.bind(server);
  server.on('error', (e) => {
    log('cat server error:', (e && e.stack) || e);
  });
  server.once('listening', () => {
    const addr = server.address();
    log('cat server listening', addr ? addr.address + ':' + addr.port : '');
  });
  server.listen = function () {
    const args = Array.from(arguments);
    let callback = null;
    if (typeof args[args.length - 1] === 'function') callback = args.pop();
    let requested = 0;
    let backlog = undefined;
    if (args[0] && typeof args[0] === 'object') {
      requested = Number(args[0].port) || 0;
      backlog = args[0].backlog;
    } else {
      for (const a of args) {
        if (typeof a === 'number' && requested === 0) requested = a;
        else if (typeof a === 'number') backlog = a;
      }
    }
    const candidates = candidatePorts(requested);
    (async () => {
      let chosen = candidates[0];
      for (const port of candidates) {
        if (await probePort(port)) { chosen = port; break; }
      }
      log('cat server listen requested=' + requested + ' chosen=' + chosen);
      if (backlog === undefined) {
        originalListen(chosen, '127.0.0.1', callback || undefined);
      } else {
        originalListen(chosen, '127.0.0.1', backlog, callback || undefined);
      }
    })().catch((e) => {
      log('cat server listen failed:', (e && e.stack) || e);
      keepAlive();
    });
    return server;
  };
  return server;
};
// No Dart message server in this shell yet: returning 0 makes the
// bundle's messageToDart a no-op (same as the official dev entry).
globalThis.catDartServerPort = () => 0;
if (typeof globalThis.messageToDart !== 'function') {
  globalThis.messageToDart = async (data) => {
    log('messageToDart (no host handler):',
      data && data.action ? data.action : '');
    return null;
  };
}
if (!process.env.DEV_HTTP_PORT) process.env.DEV_HTTP_PORT = String(FIRST_PORT);
process.env.CATVOD_DISABLE_AUTOSTART = '1';

function unwrapDefault(mod) {
  let cur = mod;
  while (cur && typeof cur === 'object' && 'default' in cur &&
         (Object.keys(cur).length <= 2 || cur.__esModule)) {
    cur = cur.default;
  }
  return cur;
}
async function loadConfig(scriptPath) {
  const dir = path.dirname(scriptPath);
  const names = ['index.config.js',
    path.basename(scriptPath).replace(/\\.js$/i, '.config.js')];
  for (const name of names) {
    const file = path.join(dir, name);
    if (!fs.existsSync(file)) continue;
    try {
      let config = unwrapDefault(require(file));
      if (typeof config === 'function') config = await config();
      config = unwrapDefault(config);
      log('config loaded', file,
        'keys=' + (config && typeof config === 'object'
          ? Object.keys(config).join(',') : typeof config));
      return config && typeof config === 'object' ? config : {};
    } catch (e) {
      log('config failed to load, using {}:', file, (e && e.stack) || e);
      return {};
    }
  }
  log('no index.config.js beside source, using {}');
  return {};
}
function findStart(bundle) {
  if (!bundle) return null;
  if (typeof bundle.start === 'function') return bundle.start;
  if (bundle.default && typeof bundle.default.start === 'function') {
    return bundle.default.start;
  }
  if (typeof bundle === 'function') return bundle;
  if (typeof bundle.default === 'function') return bundle.default;
  return null;
}
(async () => {
  const scriptPath = process.env.OMNIVERSE_CATPAW_SCRIPT || '';
  log('starting', scriptPath);
  try {
    const config = await loadConfig(scriptPath);
    const bundle = require(scriptPath);
    log('source bundle loaded',
      'exports=' + (bundle && typeof bundle === 'object'
        ? Object.keys(bundle).join(',') : typeof bundle));
    const start = findStart(bundle);
    if (!start) {
      log('source bundle has no start export; keeping loop alive');
      keepAlive();
      return;
    }
    log('calling exports.start(config)');
    const result = await start(config);
    log('exports.start resolved',
      result && typeof result === 'object'
        ? 'object keys=' + Object.keys(result).join(',')
        : String(result));
  } catch (e) {
    log('source start failed:', (e && e.stack) || e);
  }
  // The embedded runtime is one-shot; never let Node exit on its own
  // (a listening server also holds the loop, this covers the rest).
  keepAlive();
})();
"""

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
