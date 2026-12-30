import BackgroundTasks
import Flutter
import UIKit

/// Keeps downloads going after the app is left (`soplay/download_keepalive`).
///
/// The transfers run in Dart, so they last as long as the process does. From
/// iOS 26 a continued-processing task keeps it running and shows the system's
/// own progress card. Before that there is only the half minute a background
/// task gives. When either runs out Dart is told, and hands what is left to
/// `BackgroundDownloads`.
final class DownloadKeepAlive {
  static let shared = DownloadKeepAlive()

  private var wanted = false
  private var title = ""
  private var subtitle = ""
  private var fraction = 0.0

  /// The BGContinuedProcessingTask in hand, and the id of one asked for.
  private var task: BGTask?
  private var requested: String?
  private var grace: UIBackgroundTaskIdentifier = .invalid
  private var channel: FlutterMethodChannel?

  static func register(messenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(
      name: "soplay/download_keepalive", binaryMessenger: messenger)
    shared.channel = channel
    channel.setMethodCallHandler { call, result in
      switch call.method {
      case "update":
        let args = call.arguments as? [String: Any] ?? [:]
        shared.update(
          title: args["title"] as? String ?? "",
          subtitle: args["subtitle"] as? String ?? "",
          fraction: args["fraction"] as? Double ?? 0)
        result(nil)
      case "end":
        shared.end()
        result(nil)
      case "isHeld":
        result(shared.task != nil)
      default:
        result(FlutterMethodNotImplemented)
      }
    }
    let center = NotificationCenter.default
    center.addObserver(
      forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main
    ) { _ in shared.left() }
    center.addObserver(
      forName: UIApplication.didBecomeActiveNotification, object: nil, queue: .main
    ) { _ in shared.returned() }
  }

  private func update(title: String, subtitle: String, fraction: Double) {
    self.title = title
    self.subtitle = subtitle
    self.fraction = fraction
    if !wanted {
      wanted = true
      ask()
    }
    report()
  }

  private func end() {
    wanted = false
    if let id = requested { BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: id) }
    requested = nil
    fraction = 1
    report()
    task?.setTaskCompleted(success: true)
    task = nil
    endGrace()
  }

  /// Only from the foreground: the system refuses it otherwise.
  private func ask() {
    guard #available(iOS 26.0, *),
      wanted, task == nil, requested == nil,
      UIApplication.shared.applicationState != .background,
      let bundle = Bundle.main.bundleIdentifier
    else { return }
    // A new id each time: a handler can be registered once per id.
    let id = "\(bundle).downloads.\(UUID().uuidString)"
    let registered = BGTaskScheduler.shared.register(
      forTaskWithIdentifier: id, using: .main
    ) { [weak self] task in
      self?.run(task, id: id)
    }
    guard registered else { return }
    let request = BGContinuedProcessingTaskRequest(
      identifier: id, title: title, subtitle: subtitle)
    do {
      try BGTaskScheduler.shared.submit(request)
      requested = id
    } catch {
      NSLog("[downloads] no background time: \(error)")
    }
  }

  private func run(_ task: BGTask, id: String) {
    guard wanted, requested == id else {
      task.setTaskCompleted(success: true)
      return
    }
    requested = nil
    self.task = task
    // Out of time, or stopped from the system's card, and nothing says which.
    // Nobody pressed Stop on a locked phone, so there the downloads go on
    // without the app; otherwise they wait until it is opened again.
    task.expirationHandler = { [weak self] in
      DispatchQueue.main.async {
        guard let self, self.task === task else { return task.setTaskCompleted(success: false) }
        self.task = nil
        guard !UIApplication.shared.isProtectedDataAvailable else {
          return task.setTaskCompleted(success: false)
        }
        stayAwake(for: 5, then: { task.setTaskCompleted(success: false) }) { done in
          self.lastCall(done)
        }
      }
    }
    report()
  }

  private func report() {
    guard #available(iOS 26.0, *), let task = task as? BGContinuedProcessingTask else { return }
    task.progress.totalUnitCount = 1000
    task.progress.completedUnitCount = Int64(fraction * 1000)
    task.updateTitle(title, subtitle: subtitle)
  }

  private func left() {
    guard wanted, task == nil, grace == .invalid else { return }
    grace = UIApplication.shared.beginBackgroundTask(withName: "downloads") { [weak self] in
      self?.endGrace()
    }
    watchGrace()
  }

  /// Seconds of background time Dart needs to hand its downloads over.
  private static let handOver: TimeInterval = 10

  /// Not a timer for the whole of it: with sound playing, or picture in
  /// picture, the time does not run at all.
  private func watchGrace() {
    let watched = grace
    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
      guard let self, watched != .invalid, self.grace == watched else { return }
      if UIApplication.shared.backgroundTimeRemaining > Self.handOver {
        self.watchGrace()
      } else {
        self.lastCall {}
      }
    }
  }

  private func lastCall(_ done: @escaping () -> Void) {
    guard let channel else { return done() }
    channel.invokeMethod("expiring", arguments: nil) { _ in done() }
  }

  private func returned() {
    endGrace()
    ask()
  }

  private func endGrace() {
    guard grace != .invalid else { return }
    UIApplication.shared.endBackgroundTask(grace)
    grace = .invalid
  }
}
